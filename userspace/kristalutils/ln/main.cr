require "../../lib/prelude"

# only symbolic links, the filesystems have no hard links
def main(argc : UInt64, argv : UInt8**) : Int32
  if argc != 4 || !Text.equal?(argv[1], "-s")
    Out.print("usage: ln -s target name\n", 2_u64)
    return 1
  end
  return 0 if Posix.symlink(argv[2], argv[3]) == 0
  Out.print("ln: cannot create ", 2_u64)
  Out.print(argv[3], 2_u64)
  Out.print("\n", 2_u64)
  1
end
