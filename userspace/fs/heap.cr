# names and small buffers live in mapped chunks that are never given back
module Heap
  CHUNK = 65536_u64
  @@next = 0_u64
  @@left = 0_u64

  def self.alloc(size : UInt64) : UInt8*
    size = (size &+ 7) & ~7_u64
    if size > @@left
      length = size > CHUNK ? (size &+ 4095) & ~4095_u64 : CHUNK
      block = Posix.mmap(0_u64, length, 3_u64, 0x22_u64, -1_i64)
      return Pointer(UInt8).new(0_u64) if block < 0
      @@next = block.to_u64!
      @@left = length
    end
    result = Pointer(UInt8).new(@@next)
    @@next = @@next &+ size
    @@left = @@left &- size
    result
  end

  def self.string(text : UInt8*, length : UInt64) : UInt8*
    copy = alloc(length &+ 1)
    return copy if copy.address == 0
    memcpy(copy, text, length)
    copy[length] = 0_u8
    copy
  end
end
