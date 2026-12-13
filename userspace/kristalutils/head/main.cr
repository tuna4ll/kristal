require "../../lib/prelude"

def main(argc : UInt64, argv : UInt8**) : Int32
  lines = 10_u64
  first = 1_u64
  if argc > 2 && Text.equal?(argv[1], "-n")
    lines = 0_u64
    digits = argv[2]
    while digits.value >= 48 && digits.value <= 57
      lines = lines &* 10 &+ (digits.value &- 48).to_u64!
      digits += 1_i64
    end
    first = 3_u64
  end
  fd = 0_u64
  if first < argc
    opened = Posix.open(argv[first], 0_u64)
    if opened < 0
      Out.print("head: cannot open\n", 2_u64)
      return 1
    end
    fd = opened.to_u64!
  end
  buffer = uninitialized UInt8[4096]
  data = pointerof(buffer).as(UInt8*)
  while lines > 0
    count = Posix.read(fd, data, 4096_u64)
    break if count <= 0
    used = 0_u64
    while used < count.to_u64! && lines > 0
      lines = lines &- 1 if data[used] == 10
      used = used &+ 1
    end
    Out.write(1_u64, data, used)
  end
  0
end
