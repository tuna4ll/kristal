module Arch
  def self.port_out(port : UInt16, value : UInt8)
    asm("outb %al, %dx" :: "{dx}"(port), "{al}"(value) :: "volatile")
  end

  def self.port_in(port : UInt16) : UInt8
    value = 0_u8
    asm("inb %dx, %al" : "={al}"(value) : "{dx}"(port) :: "volatile")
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

  def self.debug_exit(value : UInt32)
    asm("outl %eax, %dx" :: "{dx}"(0xf4_u16), "{eax}"(value) :: "volatile")
  end

  def self.stop : NoReturn
    while true
      asm("cli; hlt" :::: "volatile")
    end
  end

  def self.resume(frame : UInt64*) : NoReturn
    asm("mov $0, %rsp; mov $$0x1b, %ax; mov %ax, %ds; mov %ax, %es; jmp interrupt_return" :: "r"(frame) : "rax" : "volatile")
    stop
  end

  def self.idle : NoReturn
    asm("lea stack_top(%rip), %rsp; xor %ebp, %ebp; call idle_main" :::: "volatile")
    stop
  end

  def self.wait_interrupt
    asm("sti; hlt; cli" ::: "memory" : "volatile")
  end

  def self.invalidate(address : UInt64)
    asm("invlpg ($0)" :: "r"(address) : "memory" : "volatile")
  end

  def self.read_cr3 : UInt64
    value = 0_u64
    asm("mov %cr3, $0" : "=r"(value) ::: "volatile")
    value
  end

  def self.write_cr3(root : UInt64)
    asm("mov $0, %cr3" :: "r"(root) : "memory" : "volatile")
  end

  def self.read_cr2 : UInt64
    value = 0_u64
    asm("mov %cr2, $0" : "=r"(value) ::: "volatile")
    value
  end

  def self.stack_address : UInt64
    value = 0_u64
    asm("lea stack_top(%rip), $0" : "=r"(value))
    value
  end

  def self.fault_stack_address : UInt64
    value = 0_u64
    asm("lea fault_stack_top(%rip), $0" : "=r"(value))
    value
  end

  def self.tss_address : UInt8*
    value = 0_u64
    asm("lea tss(%rip), $0" : "=r"(value))
    Pointer(UInt8).new(value)
  end

  def self.write_fs_base(value : UInt64)
    asm("wrmsr" :: "{ecx}"(0xc0000100_u32), "{eax}"(value.to_u32!), "{edx}"((value >> 32).to_u32!) :: "volatile")
  end

  def self.fpu_save(area : UInt8*)
    asm("fxsave64 ($0)" :: "r"(area) : "memory" : "volatile")
  end

  def self.fpu_load(area : UInt8*)
    asm("fxrstor64 ($0)" :: "r"(area) : "memory" : "volatile")
  end

  # every stub in entry.cr is padded to 16 bytes
  def self.interrupt_address(index : UInt64) : UInt64
    value = 0_u64
    asm("lea interrupt_stubs(%rip), $0" : "=r"(value))
    value &+ (index << 4)
  end

  def self.cpu_load(gdt : UInt64*, idt : UInt64*)
    asm("
      sub $$16, %rsp
      movw $$55, (%rsp)
      mov $0, 2(%rsp)
      lgdt (%rsp)
      movw $$4095, (%rsp)
      mov $1, 2(%rsp)
      lidt (%rsp)
      add $$16, %rsp
      pushq $$8
      lea 1f(%rip), %rax
      push %rax
      lretq
    1:
      mov $$16, %ax
      mov %ax, %ds
      mov %ax, %es
      mov %ax, %ss
      xor %eax, %eax
      mov %ax, %fs
      mov %ax, %gs
      mov $$40, %ax
      ltr %ax
      mov $$0xc0000080, %ecx
      rdmsr
      or $$(1 << 11), %eax
      # keep syscall disabled so linux binaries trap into the kernel with #ud
      and $$~1, %eax
      wrmsr
      mov %cr0, %rax
      and $$~((1 << 3) | (1 << 2)), %rax
      or $$((1 << 16) | (1 << 1)), %rax
      mov %rax, %cr0
      mov %cr4, %rax
      or $$((1 << 10) | (1 << 9)), %rax
      mov %rax, %cr4
      fninit
    " :: "r"(gdt), "r"(idt) : "rax", "rcx", "rdx", "memory" : "volatile")
  end
end

module CPU
  @@tss = Pointer(UInt8).new(0_u64)

  def self.set_stack(top : UInt64)
    store64(@@tss, 4, top)
  end

  def self.set_io(devices : UInt64)
    @@tss[104 &+ (0x3f8 >> 3)] = devices & Device::SERIAL != 0 ? 0_u8 : 0xff_u8
    @@tss[104 &+ (0x60 >> 3)] = devices & Device::KEYBOARD != 0 ? 0xee_u8 : 0xff_u8
    allow(Devices.disk_port, Devices::DISK_PORTS, devices & Device::DISK != 0) if Devices.disk_port != 0
  end

  def self.allow(first : UInt64, count : UInt64, open : Bool)
    port = first
    while port < first &+ count
      index = 104 &+ (port >> 3)
      bit = 1_u8 << (port & 7)
      @@tss[index] = open ? @@tss[index] & ~bit : @@tss[index] | bit
      port = port &+ 1
    end
  end

  def self.init
    gdt = Memory.alloc
    tss = Arch.tss_address
    idt = Memory.alloc
    gdt[1] = 0x00af9a000000ffff_u64
    gdt[2] = 0x00cf92000000ffff_u64
    gdt[3] = 0x00cff2000000ffff_u64
    gdt[4] = 0x00affa000000ffff_u64
    base = tss.address
    gdt[5] = 8296_u64 | ((base & 0xffffff) << 16) | (0x89_u64 << 40) | (((base >> 24) & 255) << 56)
    gdt[6] = base >> 32
    bytes = tss.as(UInt8*)
    @@tss = bytes
    store64(bytes, 4, Arch.stack_address)
    store64(bytes, 36, Arch.fault_stack_address)
    bytes[102] = 104_u8
    i = 104
    while i <= 8296
      bytes[i] = 0xff_u8
      i = i &+ 1
    end
    i = 0_u64
    while i < 256
      address = Arch.interrupt_address(i)
      ist = i == 8 ? 1_u64 : 0_u64
      gate = i == 128 ? 0xee_u64 : 0x8e_u64
      idt[i &* 2] = (address & 0xffff) | (8_u64 << 16) | (ist << 32) | (gate << 40) | (((address >> 16) & 0xffff) << 48)
      idt[(i &* 2) &+ 1] = address >> 32
      i = i &+ 1
    end
    Arch.cpu_load(gdt, idt)
  end
end

def signal(vector : UInt64) : UInt64
  return 8_u64 if vector == 0 || vector == 16 || vector == 19
  return 5_u64 if vector == 1 || vector == 3
  return 4_u64 if vector == 6 || vector == 7
  11_u64
end

def exception(frame : UInt64*) : UInt64*
  if frame[Frame::VECTOR] == 14 && frame[Frame::CS] == 0x23 && frame[Frame::ERROR] & 1 == 0
    return frame if Processes.grow(Arch.read_cr2)
  end
  return frame if frame[Frame::VECTOR] == 6 && frame[Frame::CS] == 0x23 && Processes.bounce(frame)
  Console.write("[Kristal] Exception vector=")
  Console.hex(frame[Frame::VECTOR])
  Console.write(" error=")
  Console.hex(frame[Frame::ERROR])
  Console.write(" rip=")
  Console.hex(frame[Frame::RIP])
  Console.write(" cs=")
  Console.hex(frame[Frame::CS])
  Console.write(" cr2=")
  Console.hex(Arch.read_cr2)
  Console.write("\n")
  vector = frame[Frame::VECTOR]
  if frame[Frame::CS] == 0x23 && vector != 2 && vector != 8 && vector != 18
    return Signals.fault(frame, signal(vector))
  end
  Arch.debug_exit(0x11_u32)
  Arch.stop
end
