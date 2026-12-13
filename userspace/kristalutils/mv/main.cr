require "../../lib/prelude"

def main(argc : UInt64, argv : UInt8**) : Int32
  if argc != 3
    Out.print("usage: mv from to\n", 2_u64)
    return 1
  end
  result = Posix.rename(argv[1], argv[2])
  return 0 if result == 0
  Out.print("mv: cannot move ", 2_u64)
  Out.print(argv[1], 2_u64)
  Out.print("\n", 2_u64)
  1
end
