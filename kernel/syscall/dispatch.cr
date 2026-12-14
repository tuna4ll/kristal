module Syscalls
  @@seen = false

  def self.fail(frame : UInt64*, error : Int64) : UInt64*
    frame[Frame::RAX] = (0_i64 &- error).to_u64!
    frame
  end

  def self.dispatch(frame : UInt64*) : UInt64*
    panic("syscall privilege") if frame[Frame::CS] != 0x23 || frame[Frame::SS] != 0x1b || frame[Frame::FLAGS] & 0x3000 != 0
    unless @@seen
      Console.write("[Kristal] Syscall from CPL 3\n")
      @@seen = true
    end
    number = frame[Frame::RAX]
    a = frame[Frame::RDI]
    b = frame[Frame::RSI]
    c = frame[Frame::RDX]
    d = frame[Frame::R10]
    e = frame[Frame::R8]
    f = frame[Frame::R9]
    if number == Sys::EXIT
      return Processes.exit((a & 255) << 8)
    elsif number == Sys::SLEEP
      return Processes.sleep(frame, a)
    elsif number == Sys::WAIT
      return Processes.wait(frame, a, b, c)
    elsif number == Sys::CALL
      return IPC.call(frame, a, b, c, d)
    elsif number == Sys::RECEIVE
      return IPC.receive(frame, a, b, c, d, e)
    elsif number == Sys::REPLY
      return IPC.reply(frame, a, b, c, d)
    elsif number == Sys::ENDPOINT
      return IPC.create(frame)
    elsif number == Sys::CLOSE
      return IPC.close(frame, a)
    elsif number == Sys::FORK
      return Processes.fork(frame)
    elsif number == Sys::EXEC
      return Processes.exec(frame, a, b, c, d, e, f)
    elsif number == Sys::MAP
      return Processes.map(frame, a, b, c)
    elsif number == Sys::UNMAP
      return Processes.unmap(frame, a, b)
    elsif number == Sys::PID
      task = Processes.current
      frame[Frame::RAX] = a == 0 ? task.value.pid : task.value.parent
    elsif number == Sys::DEVICE
      return Devices.request(frame, a, b)
    elsif number == Sys::DROP
      return Devices.drop(frame, a)
    elsif number == Sys::THREAD
      return Processes.thread(frame, a)
    elsif number == Sys::LINUX
      return Processes.linux(frame, a)
    elsif number == Sys::CLOCK
      frame[Frame::RAX] = Timer.ticks
    elsif number == Sys::TIME
      frame[Frame::RAX] = Timer.time
    elsif number == Sys::SETPGID
      return Processes.set_group(frame, a, b)
    elsif number == Sys::GETPGID
      return Processes.get_group(frame, a)
    elsif number == Sys::SIGACTION
      return Signals.sigaction(frame, a, b, c)
    elsif number == Sys::SIGMASK
      return Signals.sigmask(frame, a, b, c)
    elsif number == Sys::KILL
      return Signals.kill(frame, a.to_i64!, b)
    elsif number == Sys::SIGRETURN
      return Signals.sigreturn(frame, a)
    elsif number == Sys::SIGSUSPEND
      return Signals.suspend(frame, a)
    elsif number == Sys::DMA
      return Devices.dma(frame, a, b)
    elsif number == Sys::NOTIFY
      return IPC.raise_bits(frame, a, b)
    elsif number == Sys::COPY
      return IPC.copy(frame, a, b)
    elsif number == Sys::IRQ
      return Devices.bind(frame, a, b)
    else
      return fail(frame, Errno::ENOSYS)
    end
    frame
  end
end
