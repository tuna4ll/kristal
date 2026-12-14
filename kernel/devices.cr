module Devices
  DISK_PORTS = 64_u64
  @@disk_port = 0_u64
  @@irqs = uninitialized UInt64[16]
  @@initrd = 0_u64
  @@initrd_size = 0_u64

  def self.initrd(file : UInt64*)
    @@initrd = file[1]
    @@initrd_size = file[2]
  end

  def self.irqs : UInt64*
    pointerof(@@irqs).as(UInt64*)
  end

  def self.allowed?(kind : UInt64) : Bool
    Processes.current.value.devices & kind != 0
  end

  def self.request(frame : UInt64*, kind : UInt64, address : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::EPERM) unless allowed?(kind)
    if kind == Device::DISPLAY
      frame[Frame::RAX] = Display.info(address).to_u64!
      return frame
    elsif kind == Device::INITRD
      return map_initrd(frame, address)
    elsif kind == Device::DISK
      return Syscalls.fail(frame, Errno::ENODEV) if @@disk_port == 0
      region = uninitialized ABI::Region
      region.address = @@disk_port
      region.length = DISK_PORTS
      return Syscalls.fail(frame, Errno::EFAULT) unless Memory.copy_user(Processes.root, address, pointerof(region).as(UInt8*), 16_u64, true)
      frame[Frame::RAX] = 0_u64
      return frame
    end
    Syscalls.fail(frame, Errno::EINVAL)
  end

  def self.disk_port : UInt64
    @@disk_port
  end

  def self.config(device : UInt64, offset : UInt64) : UInt32
    Arch.port_out32(0xcf8_u16, (0x80000000_u64 | (device << 8) | (offset & 0xfc)).to_u32!)
    Arch.port_in32(0xcfc_u16)
  end

  def self.configure(device : UInt64, offset : UInt64, value : UInt32)
    Arch.port_out32(0xcf8_u16, (0x80000000_u64 | (device << 8) | (offset & 0xfc)).to_u32!)
    Arch.port_out32(0xcfc_u16, value)
  end

  # finds a legacy virtio block device on bus 0 and turns on its io ports and bus mastering
  def self.scan
    device = 0_u64
    while device < 256
      id = config(device, 0_u64)
      if id == 0x10011af4_u32
        bar = config(device, 0x10_u64)
        if bar & 1 != 0
          @@disk_port = (bar & 0xfffc_u32).to_u64!
          configure(device, 4_u64, config(device, 4_u64) | 5_u32)
          Console.write("[Kristal] virtio block device at port ")
          Console.hex(@@disk_port)
          Console.write("\n")
          return
        end
      end
      device = device &+ 1
    end
  end

  # physically contiguous memory a driver can hand to a device
  def self.dma(frame : UInt64*, length : UInt64, address : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::EPERM) unless allowed?(Device::DISK)
    pages = (length &+ 4095) >> 12
    return Syscalls.fail(frame, Errno::EINVAL) if pages == 0 || pages > 64
    return Syscalls.fail(frame, Errno::ENOMEM) unless Memory.reserve(pages &+ 4)
    root = Processes.root
    base = Layout::DMA
    while Memory.lookup(root, base) != 0
      base = base &+ (64_u64 << 12)
    end
    block = Memory.alloc_pages(pages)
    physical = Memory.physical(block.address)
    i = 0_u64
    while i < pages
      Memory.map(root, base &+ (i << 12), physical &+ (i << 12), Memory::NX | Memory::WRITE)
      i = i &+ 1
    end
    region = uninitialized ABI::Region
    region.address = base
    region.length = physical
    return Syscalls.fail(frame, Errno::EFAULT) unless Memory.copy_user(root, address, pointerof(region).as(UInt8*), 16_u64, true)
    frame[Frame::RAX] = 0_u64
    frame
  end

  def self.map_initrd(frame : UInt64*, address : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::ENODEV) if @@initrd == 0
    root = Processes.root
    start = @@initrd & ~4095_u64
    length = ((@@initrd & 4095) &+ @@initrd_size &+ 4095) & ~4095_u64
    if Memory.lookup(root, Layout::INITRD) == 0
      return Syscalls.fail(frame, Errno::ENOMEM) unless Memory.reserve((length >> 21) &+ 4)
      offset = 0_u64
      while offset < length
        Memory.map(root, Layout::INITRD &+ offset, Memory.physical(start &+ offset), Memory::NX | Memory::BORROWED)
        offset = offset &+ Memory::PAGE
      end
    end
    region = uninitialized ABI::Region
    region.address = Layout::INITRD &+ (@@initrd & 4095)
    region.length = @@initrd_size
    return Syscalls.fail(frame, Errno::EFAULT) unless Memory.copy_user(root, address, pointerof(region).as(UInt8*), 16_u64, true)
    frame[Frame::RAX] = 0_u64
    frame
  end

  def self.drop(frame : UInt64*, mask : UInt64) : UInt64*
    task = Processes.current
    task.value.devices = task.value.devices & ~mask
    CPU.set_io(task.value.devices)
    frame[Frame::RAX] = 0_u64
    frame
  end

  def self.line(kind : UInt64) : UInt64
    return 1_u64 if kind == Device::KEYBOARD
    return 4_u64 if kind == Device::SERIAL
    0_u64
  end

  def self.bind(frame : UInt64*, handle : UInt64, kind : UInt64) : UInt64*
    line = line(kind)
    return Syscalls.fail(frame, Errno::EINVAL) if line == 0
    return Syscalls.fail(frame, Errno::EPERM) unless allowed?(kind)
    id = IPC.resolve(Processes.current, handle, IPC::RECEIVE)
    return Syscalls.fail(frame, 0_i64 &- id) if id < 0
    irqs[line] = id.to_u64!
    Timer.unmask(line)
    frame[Frame::RAX] = 0_u64
    frame
  end

  def self.unbind(id : UInt64)
    line = 0_u64
    while line < 16
      if irqs[line] == id
        irqs[line] = 0_u64
        Timer.mask(line)
      end
      line = line &+ 1
    end
  end

  # the handler only wakes the driver, reading the device is its job
  def self.interrupt(line : UInt64)
    IPC.notify(irqs[line], 1_u64 << line) if irqs[line] != 0
  end
end
