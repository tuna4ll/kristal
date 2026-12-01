require "../../lib/prelude"

def main(argc : UInt64, argv : UInt8**) : Int32
  first = 1_u64
  force = false
  directories = false
  while first < argc && argv[first][0] == 45
    i = 1_u64
    while argv[first][i] != 0
      force = true if argv[first][i] == 102
      directories = true if argv[first][i] == 100
      i = i &+ 1
    end
    first = first &+ 1
  end
  status = 0
  while first < argc
    result = Posix.unlink(argv[first], 0_u64)
    result = Posix.unlink(argv[first], 0x200_u64) if directories && result == 0_i64 &- Errno::EISDIR
    if result < 0 && !(force && result == 0_i64 &- Errno::ENOENT)
      Out.print("rm: cannot remove ", 2_u64)
      Out.print(argv[first], 2_u64)
      Out.print("\n", 2_u64)
      status = 1
    end
    first = first &+ 1
  end
  status
end
