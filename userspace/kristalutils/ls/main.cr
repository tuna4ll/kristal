require "../../lib/prelude"

module Options
  @@long = false
  @@all = false

  def self.long? : Bool
    @@long
  end

  def self.all? : Bool
    @@all
  end

  def self.parse(flag : UInt8*)
    i = 1_u64
    while flag[i] != 0
      @@long = true if flag[i] == 108
      @@all = true if flag[i] == 97
      i = i &+ 1
    end
  end
end

def mode(value : UInt32)
  kind = value & Mode::TYPE
  text = uninitialized UInt8[11]
  bits = pointerof(text).as(UInt8*)
  bits[0] = 45_u8
  bits[0] = 100_u8 if kind == Mode::DIRECTORY
  bits[0] = 99_u8 if kind == Mode::CHARACTER
  bits[0] = 108_u8 if kind == Mode::LINK
  bits[0] = 112_u8 if kind == Mode::FIFO
  letters = "rwxrwxrwx".to_unsafe
  i = 0
  while i < 9
    bits[i &+ 1] = value & (0o400_u32 >> i) != 0 ? letters[i] : 45_u8
    i = i &+ 1
  end
  bits[10] = 32_u8
  Out.write(1_u64, bits, 11_u64)
end

def show(directory : UInt8*, name : UInt8*)
  if Options.long?
    scratch = uninitialized UInt8[512]
    path = pointerof(scratch).as(UInt8*)
    cursor = Text.copy(path, directory)
    if directory[0] != 0
      cursor.value = 47_u8
      cursor += 1_i64
    end
    Text.copy(cursor, name)
    info = uninitialized ABI::Stat
    if Posix.stat(path, pointerof(info).as(UInt8*), 0x100_u64) == 0
      mode(info.mode)
      Out.number(info.size.to_u64!)
      Out.print(" ")
      Out.print(name)
      if info.mode & Mode::TYPE == Mode::LINK
        target = uninitialized UInt8[256]
        count = Posix.readlink(path, pointerof(target).as(UInt8*), 255_u64)
        if count >= 0
          pointerof(target).as(UInt8*)[count] = 0_u8
          Out.print(" -> ")
          Out.print(pointerof(target).as(UInt8*))
        end
      end
      Out.print("\n")
      return
    end
  end
  Out.print(name)
  Out.print("\n")
end

def list(path : UInt8*) : Bool
  info = uninitialized ABI::Stat
  if Posix.stat(path, pointerof(info).as(UInt8*), 0x100_u64) == 0 && info.mode & Mode::TYPE != Mode::DIRECTORY
    if Options.long?
      show("".to_unsafe, path)
    else
      Out.print(path)
      Out.print("\n")
    end
    return true
  end
  fd = Posix.open(path, Flag::DIRECTORY)
  if fd < 0
    Out.print("ls: ", 2_u64)
    Out.print(path, 2_u64)
    Out.print(": cannot open\n", 2_u64)
    return false
  end
  buffer = uninitialized UInt8[2048]
  entries = pointerof(buffer).as(UInt8*)
  while true
    size = Posix.getdents(fd.to_u64!, entries, 2048_u64)
    break if size <= 0
    offset = 0_i64
    while offset < size
      record = entries + offset
      name = record + 19_i64
      show(path, name) if Options.all? || name[0] != 46
      offset = offset &+ (record + 16_i64).as(UInt16*).value.to_i64!
    end
  end
  Posix.close(fd.to_u64!)
  true
end

def main(argc : UInt64, argv : UInt8**) : Int32
  first = 1_u64
  while first < argc && argv[first][0] == 45
    Options.parse(argv[first])
    first = first &+ 1
  end
  return list(".".to_unsafe) ? 0 : 1 if first >= argc
  status = 0
  i = first
  while i < argc
    status = 1 unless list(argv[i])
    i = i &+ 1
  end
  status
end
