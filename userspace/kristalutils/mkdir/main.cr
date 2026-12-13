require "../../lib/prelude"

# with -p every missing parent is made and existing directories are fine
def make(path : UInt8*, parents : Bool) : Bool
  return Posix.mkdir(path) == 0 unless parents
  scratch = uninitialized UInt8[256]
  partial = pointerof(scratch).as(UInt8*)
  i = 0_u64
  while true
    if (path[i] == 47 || path[i] == 0) && i > 0
      memcpy(partial, path, i)
      partial[i] = 0_u8
      result = Posix.mkdir(partial)
      return false if result < 0 && result != 0_i64 &- Errno::EEXIST
    end
    break if path[i] == 0 || i == 255
    i = i &+ 1
  end
  true
end

def main(argc : UInt64, argv : UInt8**) : Int32
  parents = argc > 1 && Text.equal?(argv[1], "-p")
  status = 0
  i = parents ? 2_u64 : 1_u64
  while i < argc
    unless make(argv[i], parents)
      Out.print("mkdir: cannot create ", 2_u64)
      Out.print(argv[i], 2_u64)
      Out.print("\n", 2_u64)
      status = 1
    end
    i = i &+ 1
  end
  status
end
