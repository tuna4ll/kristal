# /dev: the terminal is passed on to the console service, the rest is answered here
module Dev
  ROOT    = 1_u64
  CONSOLE = 2_u64
  TTY     = 3_u64
  NULL    = 4_u64
  ZERO    = 5_u64
  RANDOM  = 6_u64
  LAST    = 7_u64
  @@state = 0x9e3779b97f4a7c15_u64

  def self.name(inode : UInt64) : UInt8*
    return "console".to_unsafe if inode == CONSOLE
    return "tty".to_unsafe if inode == TTY
    return "null".to_unsafe if inode == NULL
    return "zero".to_unsafe if inode == ZERO
    return "random".to_unsafe if inode == RANDOM
    "urandom".to_unsafe
  end

  def self.terminal?(inode : UInt64) : Bool
    inode == CONSOLE || inode == TTY
  end

  def self.lookup(name : UInt8*, length : UInt64) : UInt64
    inode = CONSOLE
    while inode <= LAST
      text = self.name(inode)
      return inode if Text.length(text) == length && memcmp(text, name, length) == 0
      inode = inode &+ 1
    end
    0_u64
  end

  def self.stat(inode : UInt64, info : ABI::Stat*)
    info.value.ino = inode
    info.value.nlink = 1_u64
    if inode == ROOT
      info.value.mode = Mode::DIRECTORY | 0o755_u32
    else
      info.value.mode = Mode::CHARACTER | (inode == CONSOLE ? 0o620_u32 : 0o666_u32)
      info.value.rdev = inode == CONSOLE ? 0x0501_u64 : (inode == TTY ? 0x0500_u64 : 0x0100_u64 | (inode &+ 1))
    end
  end

  def self.read(inode : UInt64, target : UInt8*, count : UInt64) : Int64
    return 0_i64 if inode == NULL
    if inode == ZERO
      memset(target, 0, count)
    else
      i = 0_u64
      while i < count
        @@state = @@state ^ (@@state << 13)
        @@state = @@state ^ (@@state >> 7)
        @@state = @@state ^ (@@state << 17) ^ System.invoke(Sys::CLOCK).to_u64!
        target[i] = @@state.to_u8!
        i = i &+ 1
      end
    end
    count.to_i64!
  end

  def self.readdir(position : UInt64, inode : UInt64*) : UInt8*
    return Pointer(UInt8).new(0_u64) if position &+ CONSOLE > LAST
    inode.value = position &+ CONSOLE
    name(inode.value)
  end
end
