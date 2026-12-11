require "../lib/prelude"
require "../lib/tar"
require "./heap"
require "./files"
require "./ram"
require "./dev"
require "./vfs"
require "./pipe"

def fail(message : ABI::Message*, error : Int64)
  message.value.tag = (0_i64 &- error).to_u64!
end

def answer(message : ABI::Message*, result : Int64) : Bool
  message.value.tag = result.to_u64!
  true
end

# requests that name paths; the path comes first in the buffer, a second one follows its nul
def by_path(op : UInt64, message : ABI::Message*, data : UInt8*, request : UInt64, capacity : UInt64) : Bool
  return answer(message, 0_i64 &- Errno::ENAMETOOLONG) if request == 0 || request >= capacity
  data[request] = 0_u8
  first = message.value.a
  where = uninitialized FS::Where
  if op == Op::RENAME || op == Op::SYMLINK
    return answer(message, 0_i64 &- Errno::EINVAL) if first >= request
    second = data + (first &+ 1).to_i64!
    target = uninitialized FS::Where
    result = Vfs.resolve(second, false, pointerof(target))
    return answer(message, result) if result < 0
    return answer(message, 0_i64 &- Errno::EEXIST) if op == Op::SYMLINK && target.inode != 0
    name = Vfs.name(pointerof(target))
    return answer(message, 0_i64 &- Errno::EEXIST) if target.length == 0
    if op == Op::SYMLINK
      return answer(message, Vfs.symlink(target.mount, target.parent, name, target.length, data, first))
    end
    data[first] = 0_u8
    result = Vfs.resolve(data, false, pointerof(where))
    return answer(message, result) if result < 0
    return answer(message, 0_i64 &- Errno::ENOENT) if where.inode == 0
    return answer(message, 0_i64 &- Errno::EXDEV) if where.mount != target.mount
    return answer(message, Vfs.rename(where.mount, where.parent, Vfs.name(pointerof(where)), where.length, target.parent, name, target.length))
  end
  follow = !(op == Op::READLINK || (op == Op::STAT && message.value.b & 0x100 != 0) || (op == Op::UNLINK) || (op == Op::OPEN && message.value.a & Flag::NOFOLLOW != 0))
  result = Vfs.resolve(data, follow, pointerof(where))
  return answer(message, result) if result < 0
  name = Vfs.name(pointerof(where))
  if op == Op::MKDIR
    return answer(message, 0_i64 &- Errno::EEXIST) if where.inode != 0 || where.length == 0
    result = Vfs.create(where.mount, where.parent, name, where.length, Mode::DIRECTORY | (message.value.a.to_u32! & 0o7777_u32))
    return answer(message, result < 0 ? result : 0_i64)
  elsif op == Op::UNLINK
    return answer(message, 0_i64 &- Errno::ENOENT) if where.inode == 0
    return answer(message, 0_i64 &- Errno::EBUSY) if where.length == 0
    return answer(message, Vfs.unlink(where.mount, where.parent, name, where.length, message.value.a & 0x200 != 0))
  elsif op == Op::OPEN
    return open(pointerof(where), message)
  end
  return answer(message, 0_i64 &- Errno::ENOENT) if where.inode == 0
  if op == Op::STAT
    Vfs.stat(where.mount, where.inode, data)
    message.value.length = sizeof(ABI::Stat).to_u64!
    return answer(message, 0_i64)
  elsif op == Op::READLINK
    result = Vfs.readlink(where.mount, where.inode, data, capacity)
    message.value.length = result > 0 ? result.to_u64! : 0_u64
    return answer(message, result)
  elsif op == Op::CHMOD
    return answer(message, Vfs.chmod(where.mount, where.inode, message.value.b.to_u32!))
  elsif op == Op::TRUNCATE
    return answer(message, Vfs.truncate(where.mount, where.inode, message.value.b))
  elsif op == Op::STATFS
    Vfs.statfs(where.mount, data)
    message.value.length = 120_u64
    return answer(message, 0_i64)
  end
  answer(message, 0_i64 &- Errno::ENOSYS)
end

def open(where : FS::Where*, message : ABI::Message*) : Bool
  flags = message.value.a
  inode = where.value.inode
  if inode == 0
    return answer(message, 0_i64 &- Errno::ENOENT) if flags & Flag::CREATE == 0
    mode = message.value.b == 0 ? 0o644_u32 : message.value.b.to_u32! & 0o7777_u32
    created = Vfs.create(where.value.mount, where.value.parent, Vfs.name(where), where.value.length, Mode::REGULAR | mode)
    return answer(message, created) if created < 0
    inode = created.to_u64!
  elsif flags & Flag::CREATE != 0 && flags & Flag::EXCLUSIVE != 0
    return answer(message, 0_i64 &- Errno::EEXIST)
  end
  folder = Vfs.directory?(where.value.mount, inode)
  return answer(message, 0_i64 &- Errno::ENOTDIR) if flags & Flag::DIRECTORY != 0 && !folder
  return answer(message, 0_i64 &- Errno::EISDIR) if flags & Flag::ACCESS != 0 && folder
  if Vfs.kind(where.value.mount) == Vfs::DEV && Dev.terminal?(inode)
    # the caller talks to the console service directly from now on
    message.value.cap = Posix.handles[1]
    message.value.b = 1_u64
    return answer(message, 0_i64)
  end
  if flags & Flag::TRUNCATE != 0 && flags & Flag::ACCESS != 0
    result = Vfs.truncate(where.value.mount, inode, 0_u64)
    return answer(message, result) if result < 0
  end
  id = Files.open(where.value.mount, inode)
  return answer(message, 0_i64 &- Errno::ENFILE) if id == 0
  (Files.all + id.to_i64!).value.append = 1_u64 if flags & Flag::APPEND != 0
  answer(message, id.to_i64!)
end

def entries(file : FS::File*, target : UInt8*, capacity : UInt64) : UInt64
  used = 0_u64
  while true
    position = file.value.position
    inode = 0_u64
    name = Pointer(UInt8).new(0_u64)
    kind = 4_u8
    if position == 0
      name = ".".to_unsafe
      inode = file.value.inode
    elsif position == 1
      name = "..".to_unsafe
      inode = file.value.inode
    else
      name = Vfs.readdir(file.value.mount, file.value.inode, position &- 2, pointerof(inode))
      break if name.address == 0
      type = Vfs.mode(file.value.mount, inode) & Mode::TYPE
      kind = type == Mode::DIRECTORY ? 4_u8 : (type == Mode::CHARACTER ? 2_u8 : (type == Mode::LINK ? 10_u8 : 8_u8))
    end
    length = Text.length(name)
    size = (19_u64 &+ length &+ 1 &+ 7) & ~7_u64
    break if used &+ size > capacity
    record = target + used.to_i64!
    memset(record, 0, size)
    record.as(UInt64*).value = inode
    (record + 8_i64).as(UInt64*).value = position &+ 1
    (record + 16_i64).as(UInt16*).value = size.to_u16!
    record[18] = kind
    memcpy(record + 19_i64, name, length)
    used = used &+ size
    file.value.position = position &+ 1
  end
  used
end

# returns false when the answer has to wait for a pipe
def serve(sender : UInt64, message : ABI::Message*, data : UInt8*, capacity : UInt64) : Bool
  op = message.value.tag
  request = message.value.length
  transfer = message.value.cap
  message.value.length = 0_u64
  message.value.cap = 0_u64
  message.value.tag = 0_u64
  if op == Op::PIPE
    Pipes.create(message)
    return true
  end
  if op == Op::OPEN || op == Op::STAT || op == Op::UNLINK || op == Op::MKDIR || op == Op::RENAME || op == Op::SYMLINK ||
     op == Op::READLINK || op == Op::CHMOD || op == Op::TRUNCATE || op == Op::STATFS
    return by_path(op, message, data, request, capacity)
  end
  id = message.value.a
  file = Files.file(id)
  return answer(message, 0_i64 &- Errno::EBADF) if file.address == 0
  if op == Op::POLL
    message.value.cap = transfer
    Waiters.poll(sender, message, Pipes.ready(file, message.value.b))
    return true
  end
  if file.value.pipe != 0
    if op == Op::READ
      return Pipes.read(sender, file, id, message, data, capacity)
    elsif op == Op::WRITE
      return Pipes.write(sender, file, id, message, data, request)
    elsif op == Op::CLOSE
      file.value.refs = file.value.refs &- 1
      Pipes.release(file)
    elsif op == Op::DUP
      file.value.refs = file.value.refs &+ 1
    elsif op == Op::FSTAT
      memset(data, 0, sizeof(ABI::Stat).to_u64!)
      data.as(ABI::Stat*).value.mode = Mode::FIFO | 0o600_u32
      data.as(ABI::Stat*).value.nlink = 1_u64
      message.value.length = sizeof(ABI::Stat).to_u64!
    elsif op == Op::SEEK
      fail(message, Errno::ESPIPE)
    else
      fail(message, Errno::ENOTTY)
    end
    return true
  end
  mount = file.value.mount
  inode = file.value.inode
  if op == Op::READ
    return answer(message, 0_i64 &- Errno::EISDIR) if Vfs.directory?(mount, inode)
    count = message.value.b < capacity ? message.value.b : capacity
    result = Vfs.read(mount, inode, file.value.offset, data, count)
    return answer(message, result) if result < 0
    file.value.offset = file.value.offset &+ result.to_u64!
    message.value.length = result.to_u64!
    answer(message, result)
  elsif op == Op::WRITE
    return answer(message, 0_i64 &- Errno::EISDIR) if Vfs.directory?(mount, inode)
    if file.value.append != 0
      info = uninitialized ABI::Stat
      Vfs.stat(mount, inode, pointerof(info).as(UInt8*))
      file.value.offset = info.size.to_u64!
    end
    result = Vfs.write(mount, inode, file.value.offset, data, request)
    file.value.offset = file.value.offset &+ result.to_u64! if result > 0
    answer(message, result)
  elsif op == Op::CLOSE
    file.value.refs = file.value.refs &- 1
    Vfs.closed(mount, inode) if file.value.refs == 0
    answer(message, 0_i64)
  elsif op == Op::DUP
    file.value.refs = file.value.refs &+ 1
    answer(message, 0_i64)
  elsif op == Op::FSTAT
    Vfs.stat(mount, inode, data)
    message.value.length = sizeof(ABI::Stat).to_u64!
    answer(message, 0_i64)
  elsif op == Op::FSTATFS
    Vfs.statfs(mount, data)
    message.value.length = 120_u64
    answer(message, 0_i64)
  elsif op == Op::FTRUNCATE
    answer(message, Vfs.truncate(mount, inode, message.value.b))
  elsif op == Op::GETDENTS
    return answer(message, 0_i64 &- Errno::ENOTDIR) unless Vfs.directory?(mount, inode)
    count = message.value.b < capacity ? message.value.b : capacity
    message.value.length = entries(file, data, count)
    answer(message, message.value.length.to_i64!)
  elsif op == Op::SEEK
    if Vfs.directory?(mount, inode)
      file.value.position = 0_u64 if message.value.b == 0 && message.value.c == 0
      return answer(message, 0_i64)
    end
    info = uninitialized ABI::Stat
    Vfs.stat(mount, inode, pointerof(info).as(UInt8*))
    return answer(message, 0_i64 &- Errno::EINVAL) if message.value.c > 2
    base = message.value.c == 0 ? 0_i64 : (message.value.c == 1 ? file.value.offset.to_i64! : info.size)
    position = base &+ message.value.b.to_i64!
    return answer(message, 0_i64 &- Errno::EINVAL) if position < 0
    file.value.offset = position.to_u64!
    answer(message, position)
  else
    answer(message, 0_i64 &- Errno::ENOTTY)
  end
end

def main(argc : UInt64, argv : UInt8**) : Int32
  service = Posix.service
  return 1 if service == 0
  region = uninitialized ABI::Region
  return 1 if System.device(Device::INITRD, pointerof(region).as(UInt8*)) != 0
  System.drop(Device::INITRD)
  root = Ram.mount
  Ram.seed(root, Pointer(UInt8).new(region.address), region.length)
  Ram.path(root, "tmp/".to_unsafe, false)
  Ram.path(root, "dev/".to_unsafe, false)
  Vfs.attach("/", Vfs::RAM, root)
  Vfs.attach("/tmp", Vfs::RAM, Ram.mount)
  Vfs.attach("/dev", Vfs::DEV, Dev::ROOT)
  message = uninitialized ABI::Message
  buffer = uninitialized UInt8[4096]
  data = pointerof(buffer).as(UInt8*)
  while true
    sender = System.receive(service, pointerof(message), data, 4096_u64)
    next if sender <= 0
    if serve(sender.to_u64!, pointerof(message), data, 4096_u64)
      System.reply(service, sender.to_u64!, pointerof(message), data)
    end
    Pipes.flush(service, pointerof(message), data)
    Waiters.wake do |id, events|
      file = Files.file(id)
      file.address == 0 ? events | Event::INVALID : Pipes.ready(file, events)
    end
  end
end
