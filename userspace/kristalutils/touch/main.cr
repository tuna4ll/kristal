require "../../lib/prelude"

def main(argc : UInt64, argv : UInt8**) : Int32
  status = 0
  i = 1_u64
  while i < argc
    fd = Posix.open(argv[i], Flag::WRITE | Flag::CREATE)
    if fd < 0
      Out.print("touch: cannot touch ", 2_u64)
      Out.print(argv[i], 2_u64)
      Out.print("\n", 2_u64)
      status = 1
    else
      Posix.close(fd.to_u64!)
    end
    i = i &+ 1
  end
  status
end
