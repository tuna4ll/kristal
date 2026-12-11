lib FS
  struct Mount
    kind : UInt64
    root : UInt64
    path : UInt8[64]
    length : UInt64
  end

  struct Where
    mount : UInt64
    inode : UInt64
    parent : UInt64
    length : UInt64
    name : UInt8[256]
  end
end

# the mount table, path walking with symlinks, and dispatch to the filesystem behind a mount
module Vfs
  RAM    = 1_u64
  DEV    = 2_u64
  MOUNTS = 8_u64
  @@mounts = uninitialized FS::Mount[8]
  @@count = 0_u64

  def self.prefix(entry : FS::Mount*) : UInt8*
    entry.as(UInt8*) + 16_i64
  end

  def self.name(where : FS::Where*) : UInt8*
    where.as(UInt8*) + 32_i64
  end

  def self.mount(index : UInt64) : FS::Mount*
    pointerof(@@mounts).as(FS::Mount*) + (index &- 1).to_i64!
  end

  def self.attach(path : String, kind : UInt64, root : UInt64)
    @@count = @@count &+ 1
    entry = mount(@@count)
    entry.value.kind = kind
    entry.value.root = root
    entry.value.length = path.bytesize == 1 ? 0_u64 : path.bytesize.to_u64!
    memcpy(prefix(entry), path.to_unsafe, entry.value.length)
  end

  def self.kind(index : UInt64) : UInt64
    mount(index).value.kind
  end

  def self.root(index : UInt64) : UInt64
    mount(index).value.root
  end

  # the longest mount prefix that ends at a component boundary wins
  def self.find(path : UInt8*) : UInt64
    best = 0_u64
    best_length = 0_u64
    index = 1_u64
    while index <= @@count
      entry = mount(index)
      length = entry.value.length
      prefix = prefix(entry)
      if (best == 0 || length > best_length) && memcmp(path, prefix, length) == 0 && (path[length] == 0 || path[length] == 47)
        best = index
        best_length = length
      end
      index = index &+ 1
    end
    best
  end

  def self.normalize(source : UInt8*, target : UInt8*) : Bool
    length = 0_u64
    i = 0_u64
    while source[i] != 0
      while source[i] == 47
        i = i &+ 1
      end
      start = i
      while source[i] != 0 && source[i] != 47
        i = i &+ 1
      end
      size = i &- start
      next if size == 0 || (size == 1 && source[start] == 46)
      if size == 2 && source[start] == 46 && source[start &+ 1] == 46
        while length > 0 && target[length &- 1] != 47
          length = length &- 1
        end
        length = length &- 1 if length > 0
        next
      end
      return false if length &+ size &+ 2 > 512
      target[length] = 47_u8
      memcpy(target + (length &+ 1).to_i64!, source + start.to_i64!, size)
      length = length &+ 1 &+ size
    end
    target[length] = 0_u8
    true
  end

  def self.resolve(path : UInt8*, follow : Bool, where : FS::Where*) : Int64
    scratch = uninitialized UInt8[512]
    other = uninitialized UInt8[512]
    buffer = pointerof(scratch).as(UInt8*)
    spare = pointerof(other).as(UInt8*)
    return 0_i64 &- Errno::ENAMETOOLONG unless normalize(path, buffer)
    loops = 0
    while true
      index = find(buffer)
      return 0_i64 &- Errno::ENOENT if index == 0
      inode = root(index)
      parent = inode
      cursor = mount(index).value.length
      where.value.length = 0_u64
      restart = false
      while buffer[cursor] != 0
        start = cursor &+ 1
        finish = start
        while buffer[finish] != 0 && buffer[finish] != 47
          finish = finish &+ 1
        end
        length = finish &- start
        last = buffer[finish] == 0
        return 0_i64 &- Errno::ENOTDIR unless directory?(index, inode)
        return 0_i64 &- Errno::ENAMETOOLONG if length > 255
        child = lookup(index, inode, buffer + start.to_i64!, length)
        if child == 0
          return 0_i64 &- Errno::ENOENT unless last
          parent = inode
          inode = 0_u64
        elsif link?(index, child) && (!last || follow)
          loops = loops &+ 1
          return 0_i64 &- Errno::ELOOP if loops > 8
          target = uninitialized UInt8[256]
          size = readlink(index, child, pointerof(target).as(UInt8*), 255_u64)
          return size if size < 0
          text = pointerof(target).as(UInt8*)
          text[size] = 0_u8
          # relative targets continue from the directory the link sits in
          used = 0_u64
          if text[0] != 47
            memcpy(spare, buffer, start)
            used = start
          end
          return 0_i64 &- Errno::ENAMETOOLONG if used &+ size.to_u64! &+ Text.length(buffer + finish.to_i64!) &+ 2 > 512
          memcpy(spare + used.to_i64!, text, size.to_u64!)
          used = used &+ size.to_u64!
          Text.copy(spare + used.to_i64!, buffer + finish.to_i64!)
          return 0_i64 &- Errno::ENAMETOOLONG unless normalize(spare, buffer)
          restart = true
          break
        else
          parent = inode
          inode = child
        end
        if last
          memcpy(name(where), buffer + start.to_i64!, length)
          where.value.length = length
        end
        cursor = finish
      end
      next if restart
      where.value.mount = index
      where.value.inode = inode
      where.value.parent = parent
      name(where)[where.value.length] = 0_u8
      return 0_i64
    end
  end

  def self.lookup(index : UInt64, directory : UInt64, name : UInt8*, length : UInt64) : UInt64
    kind = kind(index)
    return Ram.lookup(directory, name, length) if kind == RAM
    return Dev.lookup(name, length) if kind == DEV && directory == Dev::ROOT
    0_u64
  end

  def self.stat(index : UInt64, inode : UInt64, target : UInt8*)
    memset(target, 0, sizeof(ABI::Stat).to_u64!)
    info = target.as(ABI::Stat*)
    kind = kind(index)
    if kind == RAM
      Ram.stat(inode, info)
    elsif kind == DEV
      Dev.stat(inode, info)
    end
    info.value.dev = index
  end

  def self.mode(index : UInt64, inode : UInt64) : UInt32
    info = uninitialized ABI::Stat
    stat(index, inode, pointerof(info).as(UInt8*))
    info.mode
  end

  def self.directory?(index : UInt64, inode : UInt64) : Bool
    mode(index, inode) & Mode::TYPE == Mode::DIRECTORY
  end

  def self.link?(index : UInt64, inode : UInt64) : Bool
    mode(index, inode) & Mode::TYPE == Mode::LINK
  end

  def self.read(index : UInt64, inode : UInt64, offset : UInt64, target : UInt8*, count : UInt64) : Int64
    kind = kind(index)
    return Ram.read(inode, offset, target, count) if kind == RAM
    return Dev.read(inode, target, count) if kind == DEV
    0_i64 &- Errno::EINVAL
  end

  def self.write(index : UInt64, inode : UInt64, offset : UInt64, source : UInt8*, count : UInt64) : Int64
    kind = kind(index)
    return Ram.write(inode, offset, source, count) if kind == RAM
    return count.to_i64! if kind == DEV
    0_i64 &- Errno::EROFS
  end

  def self.truncate(index : UInt64, inode : UInt64, size : UInt64) : Int64
    return 0_i64 &- Errno::EISDIR if directory?(index, inode)
    kind = kind(index)
    return Ram.truncate(inode, size) if kind == RAM
    return 0_i64 if kind == DEV
    0_i64 &- Errno::EROFS
  end

  def self.create(index : UInt64, directory : UInt64, name : UInt8*, length : UInt64, mode : UInt32) : Int64
    return Ram.create(directory, name, length, mode) if kind(index) == RAM
    0_i64 &- Errno::EROFS
  end

  def self.unlink(index : UInt64, directory : UInt64, name : UInt8*, length : UInt64, folder : Bool) : Int64
    return Ram.unlink(directory, name, length, folder, index) if kind(index) == RAM
    0_i64 &- Errno::EROFS
  end

  def self.rename(index : UInt64, directory : UInt64, name : UInt8*, length : UInt64, target : UInt64, other : UInt8*, size : UInt64) : Int64
    return Ram.rename(directory, name, length, target, other, size, index) if kind(index) == RAM
    0_i64 &- Errno::EROFS
  end

  def self.readdir(index : UInt64, directory : UInt64, position : UInt64, inode : UInt64*) : UInt8*
    kind = kind(index)
    return Ram.readdir(directory, position, inode) if kind == RAM
    return Dev.readdir(position, inode) if kind == DEV
    Pointer(UInt8).new(0_u64)
  end

  def self.symlink(index : UInt64, directory : UInt64, name : UInt8*, length : UInt64, target : UInt8*, size : UInt64) : Int64
    return Ram.symlink(directory, name, length, target, size) if kind(index) == RAM
    0_i64 &- Errno::EROFS
  end

  def self.readlink(index : UInt64, inode : UInt64, target : UInt8*, capacity : UInt64) : Int64
    return Ram.readlink(inode, target, capacity) if kind(index) == RAM
    0_i64 &- Errno::EINVAL
  end

  def self.chmod(index : UInt64, inode : UInt64, mode : UInt32) : Int64
    if kind(index) == RAM
      Ram.chmod(inode, mode)
      return 0_i64
    end
    0_i64 &- Errno::EROFS
  end

  # fills a linux struct statfs
  def self.statfs(index : UInt64, target : UInt8*)
    memset(target, 0, 120_u64)
    info = target.as(UInt64*)
    kind = kind(index)
    if kind == RAM
      Ram.statfs(info)
    else
      info[0] = 0x1373_u64
      info[1] = 4096_u64
    end
    info[8] = 255_u64
    info[9] = info[1]
  end

  def self.closed(index : UInt64, inode : UInt64)
    Ram.closed(inode) if kind(index) == RAM && !Files.busy?(index, inode)
  end
end
