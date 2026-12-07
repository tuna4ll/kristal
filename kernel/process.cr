lib Kernel
  struct Process
    root : UInt64
    stack : UInt64
    frame : UInt64*
    pid : UInt64
    slot : UInt64
    state : UInt64
    quanta : UInt64
    wake_tick : UInt64
    ipc_endpoint : UInt64
    ipc_message : UInt64
    ipc_buffer : UInt64
    ipc_length : UInt64
    ipc_capacity : UInt64
    ipc_next : UInt64
    ipc_served : UInt64
    ipc_cap : UInt64
    ipc_rights : UInt64
    devices : UInt64
    parent : UInt64
    exit_status : UInt64
    collected : UInt64
    wait_pid : UInt64
    wait_buffer : UInt64
    fs_base : UInt64
    linux : UInt64
    group : UInt64
    signals : UInt64
    mask : UInt64
    saved_mask : UInt64
    suspended : UInt64
    sender : UInt64
    deadline : UInt64
  end
end

module Processes
  FREE       =                  0_u64
  READY      =                  1_u64
  RUNNING    =                  2_u64
  ZOMBIE     =                  3_u64
  SLEEPING   =                  4_u64
  CALLING    =                  5_u64
  RECEIVING  =                  6_u64
  DEAD       =                  7_u64
  WAITING    =                  8_u64
  MAX        =                 64_u64
  STACK_BASE = 0xfffffe0000000000_u64
  STACK_SIZE =              16384_u64
  @@table = Pointer(Kernel::Process).new(0_u64)
  @@fpu = Pointer(UInt8).new(0_u64)
  @@fpu_owner = Pointer(Kernel::Process).new(0_u64)
  @@current = Pointer(Kernel::Process).new(0_u64)
  @@last_pid = 0_u64
  @@slice = 0_u64
  @@cursor = 0_u64

  def self.init
    size = MAX &* sizeof(Kernel::Process).to_u64!
    @@table = Memory.alloc_pages((size &+ 4095) >> 12).as(Kernel::Process*)
    @@fpu = Memory.alloc_pages(MAX &* 512 >> 12).as(UInt8*)
  end

  def self.fpu(task : Kernel::Process*) : UInt8*
    @@fpu + (task.value.slot << 9).to_i64!
  end

  # the registers only change hands when another process actually runs
  def self.fpu_switch(task : Kernel::Process*)
    return if @@fpu_owner.address == task.address
    Arch.fpu_save(fpu(@@fpu_owner)) if @@fpu_owner.address != 0
    Arch.fpu_load(fpu(task))
    @@fpu_owner = task
  end

  def self.fpu_flush(task : Kernel::Process*)
    Arch.fpu_save(fpu(task)) if @@fpu_owner.address == task.address
  end

  def self.fpu_reload(task : Kernel::Process*)
    Arch.fpu_load(fpu(task))
    @@fpu_owner = task
  end

  def self.fpu_reset(task : Kernel::Process*)
    @@fpu_owner = Pointer(Kernel::Process).new(0_u64) if @@fpu_owner.address == task.address
    area = fpu(task)
    memset(area, 0, 512_u64)
    area.as(UInt16*).value = 0x37f_u16
    (area + 24_i64).as(UInt32*).value = 0x1f80_u32
  end

  def self.slot(index : UInt64) : Kernel::Process*
    @@table + index.to_i64!
  end

  def self.find(pid : UInt64) : Kernel::Process*
    i = 0_u64
    while i < MAX
      task = slot(i)
      return task if task.value.state != FREE && task.value.pid == pid
      i = i &+ 1
    end
    Pointer(Kernel::Process).new(0_u64)
  end

  def self.task(pid : UInt64) : Kernel::Process*
    task = find(pid)
    panic("invalid process id") if task.address == 0
    task
  end

  # takes a free slot and gives it a kernel stack, the caller fills in the rest
  def self.allocate : Kernel::Process*
    i = 0_u64
    while i < MAX
      task = slot(i)
      if task.value.state == FREE
        memset(task.as(UInt8*), 0, sizeof(Kernel::Process).to_u64!)
        bottom = STACK_BASE &+ (i << 16) &+ Memory::PAGE
        offset = 0_u64
        while offset < STACK_SIZE
          Memory.map(Memory.kernel_root, bottom &+ offset, Memory.page, Memory::NX | Memory::WRITE, false)
          offset = offset &+ Memory::PAGE
        end
        @@last_pid = @@last_pid &+ 1
        task.value.pid = @@last_pid
        task.value.slot = i
        task.value.stack = bottom &+ STACK_SIZE
        task.value.state = SLEEPING
        task.value.wake_tick = 0xffffffffffffffff_u64
        fpu_reset(task)
        Signals.reset(task, false)
        return task
      end
      i = i &+ 1
    end
    Pointer(Kernel::Process).new(0_u64)
  end

  def self.create(file : UInt64*, name : String, devices : UInt64 = 0_u64) : Kernel::Process*
    task = allocate
    panic("process limit") if task.address == 0
    root = Memory.create_space
    entry = ELF.load(root, 0_u64, file[1], file[2])
    panic("boot module is not a valid executable") if entry < 0
    args = uninitialized UInt64[2]
    argv = pointerof(args).as(UInt64*)
    argv[0] = name.to_unsafe.address
    argv[1] = 0_u64
    sp = ELF.stack(root, 0_u64, argv.address, 0_u64, 0_u64, 0_u64)
    panic("boot module stack") if sp < 0
    frame = Pointer(UInt64).new(task.value.stack &- (Frame::WORDS.to_u64! &* 8))
    frame[Frame::RIP] = entry.to_u64!
    frame[Frame::CS] = 0x23_u64
    frame[Frame::FLAGS] = 0x202_u64
    frame[Frame::RSP] = sp.to_u64!
    frame[Frame::SS] = 0x1b_u64
    task.value.devices = devices
    task.value.root = root
    task.value.frame = frame
    task.value.parent = task.value.pid == 1 ? 0_u64 : 1_u64
    task.value.group = task.value.pid
    task.value.state = READY
    Console.write("[Kristal] Process pid=")
    Console.hex(task.value.pid)
    Console.write(" cr3=")
    Console.hex(root)
    Console.write("\n")
    task
  end

  def self.fork(frame : UInt64*) : UInt64*
    parent = @@current
    return Syscalls.fail(frame, Errno::ENOMEM) unless Memory.reserve(Memory.count(parent.value.root) &+ 8)
    child = allocate
    return Syscalls.fail(frame, Errno::EAGAIN) if child.address == 0
    copy = Pointer(UInt64).new(child.value.stack &- (Frame::WORDS.to_u64! &* 8))
    memcpy(copy.as(UInt8*), frame.as(UInt8*), Frame::WORDS.to_u64! &* 8)
    copy[Frame::RAX] = 0_u64
    child.value.frame = copy
    child.value.root = Memory.clone_space(parent.value.root)
    child.value.devices = parent.value.devices
    child.value.fs_base = parent.value.fs_base
    child.value.linux = parent.value.linux
    child.value.group = parent.value.group
    Arch.fpu_save(fpu(parent)) if @@fpu_owner.address == parent.address
    memcpy(fpu(child), fpu(parent), 512_u64)
    child.value.parent = parent.value.pid
    IPC.fork(parent, child)
    Signals.fork(parent, child)
    child.value.state = READY
    frame[Frame::RAX] = child.value.pid
    frame
  end

  # the old image stays intact until the new one has fully loaded
  def self.exec(frame : UInt64*, image : UInt64, length : UInt64, argv : UInt64, envp : UInt64, data : UInt64, size : UInt64) : UInt64*
    task = @@current
    root = Memory.create_space
    entry = ELF.load(root, task.value.root, image, length)
    sp = entry < 0 ? entry : ELF.stack(root, task.value.root, argv, envp, data, size)
    if sp < 0
      Memory.destroy_space(root)
      return Syscalls.fail(frame, 0_i64 &- sp)
    end
    old = task.value.root
    task.value.root = root
    Arch.write_cr3(root)
    Memory.destroy_space(old)
    task.value.fs_base = 0_u64
    task.value.linux = 0_u64
    Arch.write_fs_base(0_u64)
    fpu_reset(task)
    Signals.reset(task, true)
    memset(frame.as(UInt8*), 0, Frame::WORDS.to_u64! &* 8)
    frame[Frame::RIP] = entry.to_u64!
    frame[Frame::CS] = 0x23_u64
    frame[Frame::FLAGS] = 0x202_u64
    frame[Frame::RSP] = sp.to_u64!
    frame[Frame::SS] = 0x1b_u64
    frame
  end

  def self.map(frame : UInt64*, address : UInt64, length : UInt64, flags : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::EINVAL) if address & 4095 != 0 || length == 0 || flags & ~3_u64 != 0 || flags == 3
    length = (length &+ 4095) & ~4095_u64
    return Syscalls.fail(frame, Errno::EINVAL) if address < Layout::IMAGE || address >= Layout::DEVICE || length > Layout::DEVICE &- address
    return Syscalls.fail(frame, Errno::ENOMEM) unless Memory.reserve((length >> 12) &+ (length >> 20) &+ 4)
    page = address
    while page < address &+ length
      entry = Memory.walk(root, page, false)
      return Syscalls.fail(frame, Errno::EEXIST) if entry.address != 0 && entry.value & 1 != 0
      page = page &+ Memory::PAGE
    end
    permission = flags & 1 != 0 ? Memory::WRITE : 0_u64
    permission = permission | Memory::NX if flags & 2 == 0
    page = address
    while page < address &+ length
      Memory.map(root, page, Memory.page, permission)
      page = page &+ Memory::PAGE
    end
    frame[Frame::RAX] = 0_u64
    frame
  end

  def self.unmap(frame : UInt64*, address : UInt64, length : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::EINVAL) if address & 4095 != 0 || address < Layout::IMAGE || length > Layout::END &- address
    page = address
    while page < address &+ length
      Memory.unmap(root, page)
      page = page &+ Memory::PAGE
    end
    frame[Frame::RAX] = 0_u64
    frame
  end

  def self.grow(address : UInt64) : Bool
    return false if address >= Layout::STACK || address < Layout::STACK &- Layout::STACK_MAX
    return false unless Memory.reserve(4_u64)
    entry = Memory.walk(root, address & ~4095_u64, true)
    return false if entry.value & 1 != 0
    entry.value = Memory.page | Memory::NX | Memory::WRITE | 5_u64
    true
  end

  def self.root : UInt64
    @@current.value.root
  end

  def self.activate(task : Kernel::Process*) : UInt64*
    @@current = task
    @@cursor = task.value.slot &+ 1
    task.value.state = RUNNING
    @@slice = 0_u64
    CPU.set_stack(task.value.stack)
    CPU.set_io(task.value.devices)
    Arch.write_cr3(task.value.root)
    Arch.write_fs_base(task.value.fs_base)
    fpu_switch(task)
    task.value.frame
  end

  def self.next_ready : Kernel::Process*
    index = @@cursor
    scanned = 0_u64
    while scanned < MAX
      index = 0_u64 if index >= MAX
      task = slot(index)
      return task if task.value.state == READY
      index = index &+ 1
      scanned = scanned &+ 1
    end
    Pointer(Kernel::Process).new(0_u64)
  end

  def self.current : Kernel::Process*
    @@current
  end

  def self.schedule : UInt64*
    chosen = next_ready
    return activate(chosen) if chosen.address != 0
    @@current = Pointer(Kernel::Process).new(0_u64)
    Arch.write_cr3(Memory.kernel_root)
    Arch.idle
  end

  def self.block(frame : UInt64*, state : UInt64) : UInt64*
    @@current.value.frame = frame
    @@current.value.state = state
    schedule
  end

  def self.sleep(frame : UInt64*, ticks : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::EINVAL) if ticks > 6000
    frame[Frame::RAX] = 0_u64
    @@current.value.wake_tick = Timer.ticks &+ ticks
    block(frame, ticks == 0 ? READY : SLEEPING)
  end

  def self.exited?(task : Kernel::Process*) : Bool
    task.value.state == ZOMBIE || task.value.state == DEAD
  end

  def self.matches?(task : Kernel::Process*, parent : UInt64, pid : UInt64) : Bool
    task.value.state != FREE && task.value.collected == 0 && task.value.parent == parent && (pid == Wait::ANY || task.value.pid == pid)
  end

  def self.collect(task : Kernel::Process*)
    task.value.collected = 1_u64
    task.value.state = FREE if task.value.state == DEAD
  end

  # the thread pointer a libc keeps its tls block behind
  def self.thread(frame : UInt64*, base : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::EINVAL) if base >= Layout::END
    @@current.value.fs_base = base
    Arch.write_fs_base(base)
    frame[Frame::RAX] = 0_u64
    frame
  end

  # a process may move itself or one of its children into a group
  def self.set_group(frame : UInt64*, pid : UInt64, group : UInt64) : UInt64*
    task = pid == 0 ? @@current : find(pid)
    return Syscalls.fail(frame, Errno::ESRCH) if task.address == 0 || exited?(task)
    return Syscalls.fail(frame, Errno::ESRCH) if task.address != @@current.address && task.value.parent != @@current.value.pid
    task.value.group = group == 0 ? task.value.pid : group
    frame[Frame::RAX] = 0_u64
    frame
  end

  def self.get_group(frame : UInt64*, pid : UInt64) : UInt64*
    task = pid == 0 ? @@current : find(pid)
    return Syscalls.fail(frame, Errno::ESRCH) if task.address == 0
    frame[Frame::RAX] = task.value.group
    frame
  end

  def self.linux(frame : UInt64*, entry : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::EINVAL) if entry >= Layout::END
    @@current.value.linux = entry
    frame[Frame::RAX] = 0_u64
    frame
  end

  # a syscall instruction continues at the registered entry, rcx and r11 set the way the cpu would
  def self.bounce(frame : UInt64*) : Bool
    task = @@current
    return false if task.value.linux == 0
    code = 0_u16
    return false unless Memory.copy_user(task.value.root, frame[Frame::RIP], pointerof(code).as(UInt8*), 2_u64, false)
    return false if code != 0x050f
    frame[Frame::RCX] = frame[Frame::RIP] &+ 2
    frame[Frame::R11] = frame[Frame::FLAGS]
    frame[Frame::RIP] = task.value.linux
    true
  end

  def self.wait(frame : UInt64*, pid : UInt64, address : UInt64, options : UInt64) : UInt64*
    return Syscalls.fail(frame, Errno::EFAULT) unless address == 0 || Memory.access(root, address, 8_u64, true)
    parent = @@current.value.pid
    found = false
    i = 0_u64
    while i < MAX
      child = slot(i)
      if matches?(child, parent, pid)
        found = true
        if exited?(child)
          status = child.value.exit_status
          Memory.copy_user(root, address, pointerof(status).as(UInt8*), 8_u64, true) if address != 0
          frame[Frame::RAX] = child.value.pid
          collect(child)
          return frame
        end
      end
      i = i &+ 1
    end
    return Syscalls.fail(frame, Errno::ECHILD) unless found
    if options & Wait::NOHANG != 0
      frame[Frame::RAX] = 0_u64
      return frame
    end
    @@current.value.wait_pid = pid
    @@current.value.wait_buffer = address
    block(frame, WAITING)
  end

  # a signal cuts a blocking call short with EINTR
  def self.interrupt(task : Kernel::Process*)
    state = task.value.state
    return unless state == SLEEPING || state == WAITING || state == CALLING || state == RECEIVING
    IPC.cancel(task) if state == CALLING || state == RECEIVING
    task.value.wait_pid = 0_u64
    task.value.frame[Frame::RAX] = (0_i64 &- Errno::EINTR).to_u64!
    task.value.state = READY
  end

  def self.wake_sleepers
    i = 0_u64
    while i < MAX
      process = slot(i)
      if process.value.state == SLEEPING && (Timer.ticks &- process.value.wake_tick).to_i64! >= 0
        process.value.state = READY
      elsif process.value.state == RECEIVING && process.value.deadline != 0 && (Timer.ticks &- process.value.deadline).to_i64! >= 0
        IPC.cancel(process)
        process.value.frame[Frame::RAX] = (0_i64 &- Errno::ETIMEDOUT).to_u64!
        process.value.state = READY
      end
      i = i &+ 1
    end
  end

  def self.start : NoReturn
    Arch.resume(activate(@@table))
  end

  def self.tick(frame : UInt64*) : UInt64*
    return frame if frame[Frame::CS] != 0x23
    @@current.value.frame = frame
    @@slice = @@slice &+ 1
    return frame if @@slice < 5
    @@current.value.quanta = @@current.value.quanta &+ 1
    @@current.value.state = READY
    activate(next_ready)
  end

  def self.reap
    i = 0_u64
    while i < MAX
      task = slot(i)
      if task.value.state == ZOMBIE && task.address != @@current.address
        before = Memory.used
        Memory.destroy_space(task.value.root)
        address = task.value.stack &- STACK_SIZE
        while address < task.value.stack
          Memory.unmap_stack(address)
          address = address &+ Memory::PAGE
        end
        task.value.state = task.value.collected != 0 ? FREE : DEAD
        task.value.root = 0_u64
        task.value.frame = Pointer(UInt64).new(0_u64)
        Console.write("[Kristal] Reaped pid=")
        Console.hex(task.value.pid)
        Console.write(" pages=")
        Console.hex(before &- Memory.used)
        Console.write("\n")
      end
      i = i &+ 1
    end
  end

  def self.shutdown(status : UInt64) : NoReturn
    Console.write("[Kristal] init exited, powering off\n")
    Arch.debug_exit(status == 0 ? 0x10_u32 : 0x12_u32)
    Arch.stop
  end

  # status uses the unix wait layout: exit code in bits 8-15, signal in 0-6
  def self.exit(status : UInt64) : UInt64*
    task = @@current
    Console.write("[Kristal] Exit pid=")
    Console.hex(task.value.pid)
    Console.write(" status=")
    Console.hex(status)
    Console.write(" ticks=")
    Console.hex(Timer.ticks)
    Console.write(" quanta=")
    Console.hex(task.value.quanta)
    Console.write("\n")
    shutdown(status) if task.value.pid == 1
    task.value.exit_status = status
    parent = find(task.value.parent)
    if parent.address != 0 && parent.value.state == WAITING && (parent.value.wait_pid == Wait::ANY || parent.value.wait_pid == task.value.pid)
      Memory.copy_user(parent.value.root, parent.value.wait_buffer, pointerof(status).as(UInt8*), 8_u64, true) if parent.value.wait_buffer != 0
      parent.value.frame[Frame::RAX] = task.value.pid
      parent.value.state = READY
      task.value.collected = 1_u64
    end
    Signals.post(parent, Signals::CHLD, task.value.pid) if parent.address != 0
    i = 0_u64
    while i < MAX
      child = slot(i)
      if child.value.state != FREE && child.value.parent == task.value.pid
        child.value.parent = 1_u64
      end
      i = i &+ 1
    end
    IPC.detach(task)
    @@fpu_owner = Pointer(Kernel::Process).new(0_u64) if @@fpu_owner.address == task.address
    task.value.state = ZOMBIE
    orphan_wake
    schedule
  end

  # a reparented zombie may satisfy a wait(-1) init is already blocked in
  def self.orphan_wake
    init = find(1_u64)
    return if init.address == 0 || init.value.state != WAITING || init.value.wait_pid != Wait::ANY
    i = 0_u64
    while i < MAX
      child = slot(i)
      if matches?(child, 1_u64, Wait::ANY) && exited?(child) && child.address != @@current.address
        status = child.value.exit_status
        Memory.copy_user(init.value.root, init.value.wait_buffer, pointerof(status).as(UInt8*), 8_u64, true) if init.value.wait_buffer != 0
        init.value.frame[Frame::RAX] = child.value.pid
        init.value.state = READY
        collect(child)
        return
      end
      i = i &+ 1
    end
  end
end

fun idle_main : NoReturn
  Processes.reap
  CPU.set_stack(Arch.stack_address)
  CPU.set_io(0_u64)
  while true
    chosen = Processes.next_ready
    Arch.resume(Processes.activate(chosen)) if chosen.address != 0
    Arch.wait_interrupt
  end
end
