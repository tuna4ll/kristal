lib FS
  struct File
    mount : UInt64
    inode : UInt64
    offset : UInt64
    refs : UInt64
    pipe : UInt64
    side : UInt64
    append : UInt64
    position : UInt64
  end
end

# open file descriptions, shared by every descriptor that was duplicated from the same open
module Files
  COUNT = 256_u64
  @@files = uninitialized FS::File[256]

  def self.all : FS::File*
    pointerof(@@files).as(FS::File*)
  end

  def self.open(mount : UInt64, inode : UInt64) : UInt64
    i = 1_u64
    while i < COUNT
      file = all + i.to_i64!
      if file.value.refs == 0
        memset(file.as(UInt8*), 0, sizeof(FS::File).to_u64!)
        file.value.mount = mount
        file.value.inode = inode
        file.value.refs = 1_u64
        return i
      end
      i = i &+ 1
    end
    0_u64
  end

  def self.file(id : UInt64) : FS::File*
    return Pointer(FS::File).new(0_u64) if id == 0 || id >= COUNT || all[id].refs == 0
    all + id.to_i64!
  end

  def self.busy?(mount : UInt64, inode : UInt64) : Bool
    i = 1_u64
    while i < COUNT
      file = all + i.to_i64!
      return true if file.value.refs != 0 && file.value.pipe == 0 && file.value.mount == mount && file.value.inode == inode
      i = i &+ 1
    end
    false
  end
end
