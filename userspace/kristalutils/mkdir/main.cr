require "../../lib/prelude"

def main(argc : UInt64, argv : UInt8**) : Int32
  status = 0
  i = 1_u64
  while i < argc
    if Posix.mkdir(argv[i]) < 0
      Out.print("mkdir: cannot create ", 2_u64)
      Out.print(argv[i], 2_u64)
      Out.print("\n", 2_u64)
      status = 1
    end
    i = i &+ 1
  end
  status
end
