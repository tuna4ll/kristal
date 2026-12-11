lib FS
  struct Node
    name : UInt8*
    length : UInt64
    parent : UInt64
    mode : UInt32
    links : UInt32
    size : UInt64
    data : UInt8*
    capacity : UInt64
  end
end

# a filesystem in memory; files seeded from the initrd point at it until their first write
module Ram
  NODES = 4096_u64
  @@nodes = uninitialized FS::Node[4096]
  @@used = 0_u64

  def self.node(inode : UInt64) : FS::Node*
    pointerof(@@nodes).as(FS::Node*) + (inode &- 1).to_i64!
  end

  def self.allocate(parent : UInt64, name : UInt8*, length : UInt64, mode : UInt32) : UInt64
    inode = 1_u64
    while inode <= NODES && node(inode).value.mode != 0
      inode = inode &+ 1
    end
    return 0_u64 if inode > NODES
    entry = node(inode)
    memset(entry.as(UInt8*), 0, sizeof(FS::Node).to_u64!)
    entry.value.name = Heap.string(name, length)
    entry.value.length = length
    entry.value.parent = parent == 0 ? inode : parent
    entry.value.mode = mode
    entry.value.links = 1_u32
    @@used = @@used &+ 1
    inode
  end

  def self.mount : UInt64
    allocate(0_u64, "".to_unsafe, 0_u64, Mode::DIRECTORY | 0o755_u32)
  end

  def self.directory?(inode : UInt64) : Bool
    node(inode).value.mode & Mode::TYPE == Mode::DIRECTORY
  end

  def self.lookup(directory : UInt64, name : UInt8*, length : UInt64) : UInt64
    inode = 1_u64
    while inode <= NODES
      entry = node(inode)
      if entry.value.mode != 0 && entry.value.links != 0 && entry.value.parent == directory && inode != directory
        return inode if entry.value.length == length && memcmp(entry.value.name, name, length) == 0
      end
      inode = inode &+ 1
    end
    0_u64
  end

  def self.create(directory : UInt64, name : UInt8*, length : UInt64, mode : UInt32) : Int64
    return 0_i64 &- Errno::ENAMETOOLONG if length > 255
    inode = allocate(directory, name, length, mode)
    inode == 0 ? 0_i64 &- Errno::ENOSPC : inode.to_i64!
  end

  def self.stat(inode : UInt64, info : ABI::Stat*)
    entry = node(inode)
    info.value.ino = inode
    info.value.nlink = entry.value.links.to_u64!
    info.value.mode = entry.value.mode
    info.value.size = entry.value.size.to_i64!
    info.value.blksize = 4096_i64
    info.value.blocks = ((entry.value.size &+ 511) >> 9).to_i64!
  end

  def self.read(inode : UInt64, offset : UInt64, target : UInt8*, count : UInt64) : Int64
    entry = node(inode)
    return 0_i64 if offset >= entry.value.size
    count = entry.value.size &- offset if count > entry.value.size &- offset
    memcpy(target, entry.value.data + offset.to_i64!, count)
    count.to_i64!
  end

  # copies seeded data out of the initrd the first time a file needs room of its own
  def self.reserve(entry : FS::Node*, size : UInt64) : Bool
    return true if size <= entry.value.capacity
    capacity = entry.value.capacity == 0 ? 4096_u64 : entry.value.capacity
    while capacity < size
      capacity = capacity << 1
    end
    block = Posix.mmap(0_u64, capacity, 3_u64, 0x22_u64, -1_i64)
    return false if block < 0
    target = Pointer(UInt8).new(block.to_u64!)
    memcpy(target, entry.value.data, entry.value.size) if entry.value.size != 0
    Posix.munmap(entry.value.data.address, entry.value.capacity) if entry.value.capacity != 0
    entry.value.data = target
    entry.value.capacity = capacity
    true
  end

  def self.write(inode : UInt64, offset : UInt64, source : UInt8*, count : UInt64) : Int64
    entry = node(inode)
    finish = offset &+ count
    return 0_i64 &- Errno::ENOSPC unless reserve(entry, finish > entry.value.size ? finish : entry.value.size)
    memset(entry.value.data + entry.value.size.to_i64!, 0, offset &- entry.value.size) if offset > entry.value.size
    memcpy(entry.value.data + offset.to_i64!, source, count)
    entry.value.size = finish if finish > entry.value.size
    count.to_i64!
  end

  def self.truncate(inode : UInt64, size : UInt64) : Int64
    entry = node(inode)
    if size > entry.value.size
      return 0_i64 &- Errno::ENOSPC unless reserve(entry, size)
      memset(entry.value.data + entry.value.size.to_i64!, 0, size &- entry.value.size)
    elsif size < entry.value.size && entry.value.capacity == 0
      return 0_i64 &- Errno::ENOSPC unless reserve(entry, size)
    end
    entry.value.size = size
    0_i64
  end

  def self.empty?(directory : UInt64) : Bool
    inode = 1_u64
    while inode <= NODES
      entry = node(inode)
      return false if entry.value.mode != 0 && entry.value.links != 0 && entry.value.parent == directory && inode != directory
      inode = inode &+ 1
    end
    true
  end

  def self.free(inode : UInt64)
    entry = node(inode)
    Posix.munmap(entry.value.data.address, entry.value.capacity) if entry.value.capacity != 0
    entry.value.mode = 0_u32
    @@used = @@used &- 1
  end

  # the node outlives its name while some file description still has it open
  def self.unlink(directory : UInt64, name : UInt8*, length : UInt64, remove_directory : Bool, mount : UInt64) : Int64
    inode = lookup(directory, name, length)
    return 0_i64 &- Errno::ENOENT if inode == 0
    folder = directory?(inode)
    return 0_i64 &- Errno::EISDIR if folder && !remove_directory
    return 0_i64 &- Errno::ENOTDIR if !folder && remove_directory
    return 0_i64 &- Errno::ENOTEMPTY if folder && !empty?(inode)
    node(inode).value.links = 0_u32
    free(inode) unless Files.busy?(mount, inode)
    0_i64
  end

  def self.closed(inode : UInt64)
    free(inode) if node(inode).value.links == 0 && node(inode).value.mode != 0
  end

  def self.rename(directory : UInt64, name : UInt8*, length : UInt64, target : UInt64, other : UInt8*, size : UInt64, mount : UInt64) : Int64
    inode = lookup(directory, name, length)
    return 0_i64 &- Errno::ENOENT if inode == 0
    return 0_i64 &- Errno::ENAMETOOLONG if size > 255
    # a directory cannot move below itself
    walk = target
    while true
      return 0_i64 &- Errno::EINVAL if walk == inode
      break if node(walk).value.parent == walk
      walk = node(walk).value.parent
    end
    existing = lookup(target, other, size)
    if existing != 0 && existing != inode
      return 0_i64 &- Errno::EISDIR if directory?(existing) && !directory?(inode)
      return 0_i64 &- Errno::ENOTDIR if !directory?(existing) && directory?(inode)
      return 0_i64 &- Errno::ENOTEMPTY if directory?(existing) && !empty?(existing)
      node(existing).value.links = 0_u32
      free(existing) unless Files.busy?(mount, existing)
    end
    entry = node(inode)
    entry.value.name = Heap.string(other, size)
    entry.value.length = size
    entry.value.parent = target
    0_i64
  end

  def self.readdir(directory : UInt64, position : UInt64, inode : UInt64*) : UInt8*
    seen = 0_u64
    index = 1_u64
    while index <= NODES
      entry = node(index)
      if entry.value.mode != 0 && entry.value.links != 0 && entry.value.parent == directory && index != directory
        if seen == position
          inode.value = index
          return entry.value.name
        end
        seen = seen &+ 1
      end
      index = index &+ 1
    end
    Pointer(UInt8).new(0_u64)
  end

  def self.symlink(directory : UInt64, name : UInt8*, length : UInt64, target : UInt8*, size : UInt64) : Int64
    inode = create(directory, name, length, Mode::LINK | 0o777_u32)
    return inode if inode < 0
    entry = node(inode.to_u64!)
    entry.value.data = Heap.string(target, size)
    entry.value.size = size
    0_i64
  end

  def self.readlink(inode : UInt64, target : UInt8*, capacity : UInt64) : Int64
    entry = node(inode)
    return 0_i64 &- Errno::EINVAL if entry.value.mode & Mode::TYPE != Mode::LINK
    count = entry.value.size < capacity ? entry.value.size : capacity
    memcpy(target, entry.value.data, count)
    count.to_i64!
  end

  def self.chmod(inode : UInt64, mode : UInt32)
    entry = node(inode)
    entry.value.mode = (entry.value.mode & Mode::TYPE) | (mode & 0o7777_u32)
  end

  def self.statfs(info : UInt64*)
    info[0] = 0x01021994_u64
    info[1] = 4096_u64
    info[5] = NODES
    info[6] = NODES &- @@used
  end

  # creates every missing directory on the way, like mkdir -p
  def self.path(root : UInt64, name : UInt8*, last : Bool) : UInt64
    directory = root
    start = 0_u64
    while true
      finish = start
      while name[finish] != 0 && name[finish] != 47
        finish = finish &+ 1
      end
      break if name[finish] == 0 && last
      length = finish &- start
      if length != 0
        child = lookup(directory, name + start.to_i64!, length)
        child = allocate(directory, name + start.to_i64!, length, Mode::DIRECTORY | 0o755_u32) if child == 0
        directory = child
      end
      break if name[finish] == 0
      start = finish &+ 1
    end
    directory
  end

  def self.seed(root : UInt64, base : UInt8*, size : UInt64)
    scratch = uninitialized UInt8[260]
    name = pointerof(scratch).as(UInt8*)
    Tar.each(base, size) do |header, length, data|
      Tar.name(header, name)
      next if name[0] == 0
      permission = Text.octal(header + 100_i64, 8_u64).to_u32! & 0o7777_u32
      kind = header[156]
      if kind == 53
        directory = path(root, name, false)
        chmod(directory, permission)
      else
        directory = path(root, name, true)
        slash = Text.length(name)
        while slash > 0 && name[slash &- 1] != 47
          slash = slash &- 1
        end
        leaf = name + slash.to_i64!
        if kind == 50
          symlink(directory, leaf, Text.length(leaf), header + 157_i64, Text.length(header + 157_i64))
        elsif kind == 48 || kind == 0
          inode = allocate(directory, leaf, Text.length(leaf), Mode::REGULAR | permission)
          if inode != 0
            node(inode).value.data = data
            node(inode).value.size = length
          end
        end
      end
    end
  end
end
