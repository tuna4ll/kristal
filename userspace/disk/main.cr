require "../lib/prelude"

module Port
  def self.port_out8(port : UInt16, value : UInt8)
    asm("outb %al, %dx" :: "{dx}"(port), "{al}"(value) :: "volatile")
  end

  def self.port_in8(port : UInt16) : UInt8
    value = 0_u8
    asm("inb %dx, %al" : "={al}"(value) : "{dx}"(port) :: "volatile")
    value
  end

  def self.port_out16(port : UInt16, value : UInt16)
    asm("outw %ax, %dx" :: "{dx}"(port), "{ax}"(value) :: "volatile")
  end

  def self.port_in16(port : UInt16) : UInt16
    value = 0_u16
    asm("inw %dx, %ax" : "={ax}"(value) : "{dx}"(port) :: "volatile")
    value
  end

  def self.port_out32(port : UInt16, value : UInt32)
    asm("outl %eax, %dx" :: "{dx}"(port), "{eax}"(value) :: "volatile")
  end

  def self.port_in32(port : UInt16) : UInt32
    value = 0_u32
    asm("inl %dx, %eax" : "={eax}"(value) : "{dx}"(port) :: "volatile")
    value
  end
end

# a legacy virtio block device with one request queue
module Virtio
  FEATURES =     0x00
  GUEST    =     0x04
  ADDRESS  =     0x08
  SIZE     =     0x0c
  SELECT   =     0x0e
  NOTIFY   =     0x10
  STATUS   =     0x12
  CAPACITY =     0x14
  FLUSH    =        9
  DATA     = 8192_u64
  @@port = 0_u16
  @@size = 0_u64
  @@ring = 0_u64
  @@ring_physical = 0_u64
  @@used_offset = 0_u64
  @@request = 0_u64
  @@request_physical = 0_u64
  @@last = 0_u16
  @@flush = false

  def self.register(offset : Int32) : UInt16
    @@port &+ offset.to_u16!
  end

  def self.dma(length : UInt64, region : ABI::Region*) : Bool
    System.invoke(Sys::DMA, length, region.address) == 0
  end

  def self.init(port : UInt64) : Bool
    @@port = port.to_u16!
    Port.port_out8(register(STATUS), 0_u8)
    Port.port_out8(register(STATUS), 3_u8)
    offered = Port.port_in32(register(FEATURES))
    @@flush = offered & (1_u32 << FLUSH) != 0
    Port.port_out32(register(GUEST), offered & (1_u32 << FLUSH))
    Port.port_out16(register(SELECT), 0_u16)
    @@size = Port.port_in16(register(SIZE)).to_u64!
    return false if @@size == 0
    @@used_offset = (16_u64 &* @@size &+ 6 &+ 2 &* @@size &+ 4095) & ~4095_u64
    total = @@used_offset &+ ((6_u64 &+ 8 &* @@size &+ 4095) & ~4095_u64)
    region = uninitialized ABI::Region
    return false unless dma(total, pointerof(region))
    @@ring = region.address
    @@ring_physical = region.length
    return false unless dma(4096_u64 &+ DATA, pointerof(region))
    @@request = region.address
    @@request_physical = region.length
    Port.port_out32(register(ADDRESS), (@@ring_physical >> 12).to_u32!)
    Port.port_out8(register(STATUS), 7_u8)
    true
  end

  def self.capacity : UInt64
    low = Port.port_in32(register(CAPACITY)).to_u64!
    high = Port.port_in32(register(CAPACITY &+ 4)).to_u64!
    low | (high << 32)
  end

  def self.data : UInt8*
    Pointer(UInt8).new(@@request &+ 4096)
  end

  def self.descriptor(index : UInt64, address : UInt64, length : UInt64, flags : UInt16, following : UInt16)
    entry = Pointer(UInt8).new(@@ring &+ (index << 4))
    entry.as(UInt64*).value = address
    (entry + 8_i64).as(UInt32*).value = length.to_u32!
    (entry + 12_i64).as(UInt16*).value = flags
    (entry + 14_i64).as(UInt16*).value = following
  end

  # kind 0 reads, 1 writes and 4 flushes; returns the device status, 0 being success
  def self.transfer(kind : UInt32, sector : UInt64, count : UInt64) : UInt8
    header = Pointer(UInt8).new(@@request)
    header.as(UInt32*).value = kind
    (header + 4_i64).as(UInt32*).value = 0_u32
    (header + 8_i64).as(UInt64*).value = sector
    header[16] = 0xff_u8
    length = count << 9
    descriptor(0_u64, @@request_physical, 16_u64, 1_u16, 1_u16)
    if length == 0
      descriptor(1_u64, @@request_physical &+ 16, 1_u64, 2_u16, 0_u16)
    else
      descriptor(1_u64, @@request_physical &+ 4096, length, kind == 0 ? 3_u16 : 1_u16, 2_u16)
      descriptor(2_u64, @@request_physical &+ 16, 1_u64, 2_u16, 0_u16)
    end
    available = Pointer(UInt16).new(@@ring &+ 16 &* @@size)
    index = available[1]
    available[2_u64 &+ (index.to_u64! & (@@size &- 1))] = 0_u16
    asm("" ::: "memory" : "volatile")
    available[1] = index &+ 1
    asm("mfence" ::: "memory" : "volatile")
    Port.port_out16(register(NOTIFY), 0_u16)
    used = Pointer(UInt16).new(@@ring &+ @@used_offset)
    while true
      asm("" ::: "memory" : "volatile")
      break if used[1] != @@last
      System.sleep(0_u64)
    end
    @@last = @@last &+ 1
    asm("" ::: "memory" : "volatile")
    header[16]
  end

  def self.flush : UInt8
    @@flush ? transfer(4_u32, 0_u64, 0_u64) : 0_u8
  end
end

def main(argc : UInt64, argv : UInt8**) : Int32
  service = Posix.service
  return 1 if service == 0
  region = uninitialized ABI::Region
  return 1 if System.device(Device::DISK, pointerof(region).as(UInt8*)) != 0
  return 1 unless Virtio.init(region.address)
  sectors = Virtio.capacity
  message = uninitialized ABI::Message
  buffer = uninitialized UInt8[8192]
  data = pointerof(buffer).as(UInt8*)
  while true
    sender = System.receive(service, pointerof(message), data, Virtio::DATA)
    next if sender <= 0
    op = message.tag
    sector = message.a
    count = message.b
    length = message.length
    message.length = 0_u64
    message.cap = 0_u64
    if op == Op::CAPACITY
      message.tag = sectors
    elsif (op == Op::SECTOR_READ || op == Op::SECTOR_WRITE) && (count == 0 || count > 16 || sector &+ count > sectors)
      message.tag = (0_i64 &- Errno::EINVAL).to_u64!
    elsif op == Op::SECTOR_READ
      status = Virtio.transfer(0_u32, sector, count)
      memcpy(data, Virtio.data, count << 9)
      message.length = status == 0 ? count << 9 : 0_u64
      message.tag = status == 0 ? count : (0_i64 &- Errno::EIO).to_u64!
    elsif op == Op::SECTOR_WRITE
      return 1 if length < count << 9
      memcpy(Virtio.data, data, count << 9)
      message.tag = Virtio.transfer(1_u32, sector, count) == 0 ? count : (0_i64 &- Errno::EIO).to_u64!
    elsif op == Op::SYNC
      message.tag = Virtio.flush == 0 ? 0_u64 : (0_i64 &- Errno::EIO).to_u64!
    else
      message.tag = (0_i64 &- Errno::ENOSYS).to_u64!
    end
    System.reply(service, sender.to_u64!, pointerof(message), data)
  end
end
