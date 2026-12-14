module Frame
  R11    =  4
  R10    =  5
  R9     =  6
  R8     =  7
  RSI    =  8
  RDI    =  9
  RDX    = 11
  RCX    = 12
  RAX    = 14
  VECTOR = 15
  ERROR  = 16
  RIP    = 17
  CS     = 18
  FLAGS  = 19
  RSP    = 20
  SS     = 21
  WORDS  = 22
end

module Timer
  @@ticks = 0_u64
  @@epoch = 0_u64

  def self.cmos(register : UInt8) : UInt64
    Arch.port_out(0x70_u16, register)
    Arch.port_in(0x71_u16).to_u64!
  end

  def self.decode(value : UInt64, binary : Bool) : UInt64
    binary ? value : (value & 15) &+ (value >> 4) &* 10
  end

  # reads the cmos clock once; after that the tick count carries the time forward
  def self.read_clock
    while cmos(0x0a_u8) & 0x80 != 0
    end
    format = cmos(0x0b_u8)
    binary = format & 4 != 0
    second = decode(cmos(0_u8), binary)
    minute = decode(cmos(2_u8), binary)
    raw = cmos(4_u8)
    hour = decode(raw & 0x7f, binary)
    hour = (hour &+ 12).unsafe_mod(24_u64) if format & 2 == 0 && raw & 0x80 != 0
    day = decode(cmos(7_u8), binary)
    month = decode(cmos(8_u8), binary)
    year = decode(cmos(9_u8), binary) &+ 2000
    # days from civil, shifted so the year starts in march
    year = year &- 1 if month <= 2
    era = year.unsafe_div(400_u64)
    of_era = year &- era &* 400
    shifted = month > 2 ? month &- 3 : month &+ 9
    of_year = (153_u64 &* shifted &+ 2).unsafe_div(5_u64) &+ day &- 1
    of_cycle = of_era &* 365 &+ of_era.unsafe_div(4_u64) &- of_era.unsafe_div(100_u64) &+ of_year
    days = era &* 146097 &+ of_cycle &- 719468
    @@epoch = days &* 86400 &+ hour &* 3600 &+ minute &* 60 &+ second
  end

  def self.time : UInt64
    @@epoch &+ @@ticks.unsafe_div(100_u64)
  end

  def self.pic(port : UInt16, value : UInt8)
    Arch.port_out(port, value)
    Arch.port_out(0x80_u16, 0_u8)
  end

  def self.init
    pic(0x21_u16, 0xff_u8)
    pic(0xa1_u16, 0xff_u8)
    pic(0x20_u16, 0x11_u8)
    pic(0xa0_u16, 0x11_u8)
    pic(0x21_u16, 0x20_u8)
    pic(0xa1_u16, 0x28_u8)
    pic(0x21_u16, 4_u8)
    pic(0xa1_u16, 2_u8)
    pic(0x21_u16, 1_u8)
    pic(0xa1_u16, 1_u8)
    pic(0x21_u16, 0xfe_u8)
    pic(0xa1_u16, 0xff_u8)
    # PIT channel 0, mode 2; 1193182 / 11932 is approximately 100 Hz.
    Arch.port_out(0x43_u16, 0x34_u8)
    Arch.port_out(0x40_u16, 0x9c_u8)
    Arch.port_out(0x40_u16, 0x2e_u8)
  end

  def self.mask(line : UInt64)
    port = line < 8 ? 0x21_u16 : 0xa1_u16
    Arch.port_out(port, Arch.port_in(port) | (1_u8 << (line & 7)))
  end

  def self.unmask(line : UInt64)
    port = line < 8 ? 0x21_u16 : 0xa1_u16
    Arch.port_out(port, Arch.port_in(port) & ~(1_u8 << (line & 7)))
  end

  def self.interrupt(vector : UInt64) : Bool
    if vector == 39
      Arch.port_out(0x20_u16, 0x0b_u8)
      return false if Arch.port_in(0x20_u16) & 0x80 == 0
    elsif vector == 47
      Arch.port_out(0xa0_u16, 0x0b_u8)
      if Arch.port_in(0xa0_u16) & 0x80 == 0
        Arch.port_out(0x20_u16, 0x20_u8)
        return false
      end
    end
    @@ticks = @@ticks &+ 1 if vector == 32
    Arch.port_out(0xa0_u16, 0x20_u8) if vector >= 40
    Arch.port_out(0x20_u16, 0x20_u8)
    true
  end

  def self.ticks : UInt64
    @@ticks
  end
end

fun interrupt_dispatch(frame : UInt64*) : UInt64*
  Processes.reap
  Signals.deliver(handle(frame))
end

def handle(frame : UInt64*) : UInt64*
  vector = frame[Frame::VECTOR]
  if vector == 128
    return Syscalls.dispatch(frame)
  elsif vector >= 32 && vector < 48
    return frame unless Timer.interrupt(vector)
    if vector == 32
      Processes.wake_sleepers
      return Processes.tick(frame)
    end
    Devices.interrupt(vector &- 32)
  else
    return exception(frame)
  end
  frame
end
