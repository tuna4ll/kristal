module Syscall
  def self.invoke(number : UInt64, a : UInt64, b : UInt64, c : UInt64, d : UInt64, e : UInt64, f : UInt64) : Int64
    result = 0_i64
    asm("int $$0x80" : "={rax}"(result) : "{rax}"(number), "{rdi}"(a), "{rsi}"(b), "{rdx}"(c), "{r10}"(d), "{r8}"(e), "{r9}"(f) : "memory" : "volatile")
    result
  end

  def self.restorer_address : UInt64
    value = 0_u64
    asm("lea signal_restore(%rip), $0" : "=r"(value))
    value
  end

  def self.noop_address : UInt64
    value = 0_u64
    asm("lea signal_noop(%rip), $0" : "=r"(value))
    value
  end
end

fun signal_code
  asm("
    .pushsection .text
    # a handler returns here, the stack then points at the saved context
    signal_restore:
      mov %rsp, %rdi
      mov $$26, %eax
      int $$0x80
    signal_noop:
      ret
    .popsection
  " :::: "volatile")
end

module System
  def self.invoke(number : UInt64, a : UInt64 = 0_u64, b : UInt64 = 0_u64, c : UInt64 = 0_u64, d : UInt64 = 0_u64, e : UInt64 = 0_u64, f : UInt64 = 0_u64) : Int64
    Syscall.invoke(number, a, b, c, d, e, f)
  end

  def self.call(handle : UInt64, message : ABI::Message*, buffer : UInt8*, capacity : UInt64) : Int64
    invoke(Sys::CALL, handle, message.address, buffer.address, capacity)
  end

  def self.receive(handle : UInt64, message : ABI::Message*, buffer : UInt8*, capacity : UInt64, timeout : UInt64 = 0_u64) : Int64
    invoke(Sys::RECEIVE, handle, message.address, buffer.address, capacity, timeout)
  end

  def self.notify(handle : UInt64, bits : UInt64) : Int64
    invoke(Sys::NOTIFY, handle, bits)
  end

  def self.reply(handle : UInt64, pid : UInt64, message : ABI::Message*, buffer : UInt8*) : Int64
    invoke(Sys::REPLY, handle, pid, message.address, buffer.address)
  end

  def self.endpoint : Int64
    invoke(Sys::ENDPOINT)
  end

  def self.copy(handle : UInt64, rights : UInt64) : Int64
    invoke(Sys::COPY, handle, rights)
  end

  def self.close(handle : UInt64) : Int64
    invoke(Sys::CLOSE, handle)
  end

  def self.fork : Int64
    invoke(Sys::FORK)
  end

  def self.exec(image : UInt8*, length : UInt64, argv : UInt8**, envp : UInt8**, data : UInt8*, size : UInt64) : Int64
    invoke(Sys::EXEC, image.address, length, argv.address, envp.address, data.address, size)
  end

  def self.wait(pid : UInt64, status : UInt64*, options : UInt64 = 0_u64) : Int64
    invoke(Sys::WAIT, pid, status.address, options)
  end

  def self.pid(parent : Bool = false) : Int64
    invoke(Sys::PID, parent ? 1_u64 : 0_u64)
  end

  def self.map(address : UInt64, length : UInt64, flags : UInt64) : Int64
    invoke(Sys::MAP, address, length, flags)
  end

  def self.unmap(address : UInt64, length : UInt64) : Int64
    invoke(Sys::UNMAP, address, length)
  end

  def self.device(kind : UInt64, info : UInt8*) : Int64
    invoke(Sys::DEVICE, kind, info.address)
  end

  def self.drop(mask : UInt64) : Int64
    invoke(Sys::DROP, mask)
  end

  def self.sleep(ticks : UInt64) : Int64
    invoke(Sys::SLEEP, ticks)
  end

  # installs a handler with the restorer every crystal program links in
  def self.signal(number : UInt64, handler : UInt64) : Int64
    action = uninitialized UInt64[4]
    words = pointerof(action).as(UInt64*)
    words[0] = handler
    words[1] = 0x04000000_u64
    words[2] = Syscall.restorer_address
    words[3] = 0_u64
    invoke(Sys::SIGACTION, number, words.address, 0_u64)
  end

  def self.exit(status : UInt64) : NoReturn
    invoke(Sys::EXIT, status)
    while true
      asm("ud2" ::: "memory" : "volatile")
    end
  end
end
