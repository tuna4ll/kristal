# linux x86_64 syscall numbers on top of the posix layer. a ported libc points
# its syscall stubs here instead of at the syscall instruction
module Linux
  def self.path(address : UInt64) : UInt8*
    Pointer(UInt8).new(address)
  end

  def self.dispatch(number : UInt64, a : UInt64, b : UInt64, c : UInt64, d : UInt64, e : UInt64, f : UInt64) : Int64
    if number == 0
      Posix.read(a, path(b), c)
    elsif number == 1
      Posix.write(a, path(b), c)
    elsif number == 2
      Posix.open(path(a), b)
    elsif number == 3
      Posix.close(a)
    elsif number == 4 || number == 6
      Posix.stat(path(a), path(b))
    elsif number == 5
      Posix.fstat(a, path(b))
    elsif number == 8
      Posix.lseek(a, b.to_i64!, c)
    elsif number == 9
      Posix.mmap(a, b, c, d, e.to_i64!)
    elsif number == 11
      Posix.munmap(a, b)
    elsif number == 12
      Posix.brk(a)
    elsif number == 16
      Posix.ioctl(a, b, path(c))
    elsif number == 22
      Posix.pipe(Pointer(Int32).new(a), 0_u64)
    elsif number == 10 || number == 28
      0_i64
    elsif number == 13
      Posix.sigaction(a, path(b), path(c))
    elsif number == 14
      Posix.sigprocmask(a, path(b), path(c))
    elsif number == 19
      vector(a, Pointer(UInt64).new(b), c, false)
    elsif number == 20
      vector(a, Pointer(UInt64).new(b), c, true)
    elsif number == 24
      System.sleep(0_u64)
    elsif number == 7
      poll(Pointer(UInt8).new(a), b, c.to_i64!)
    elsif number == 21
      access(path(a), b)
    elsif number == 23
      ready(a, Pointer(UInt64).new(b), Pointer(UInt64).new(c), Pointer(UInt64).new(d), e != 0 && Pointer(Int64).new(e)[0] == 0 && Pointer(Int64).new(e)[1] == 0)
    elsif number == 32
      Posix.dup(a)
    elsif number == 33
      Posix.dup2(a, b)
    elsif number == 35
      Posix.nanosleep(Pointer(Int64).new(a))
    elsif number == 34
      Posix.pause
    elsif number == 39
      System.pid
    elsif number == 57
      Posix.fork
    elsif number == 59
      Posix.execve(path(a), Pointer(UInt8*).new(b), Pointer(UInt8*).new(c))
    elsif number == 60 || number == 231
      Posix.exit(a & 255)
    elsif number == 62
      Posix.kill(a.to_i64!, b)
    elsif number == 61
      Posix.waitpid(a.to_i64!, Pointer(Int32).new(b), c)
    elsif number == 63
      Posix.uname(path(a))
    elsif number == 72
      fcntl(a, b, c)
    elsif number == 79
      Posix.getcwd(path(a), b)
    elsif number == 80
      Posix.chdir(path(a))
    elsif number == 83
      Posix.mkdir(path(a))
    elsif number == 84
      Posix.unlink(path(a), 0x200_u64)
    elsif number == 87
      Posix.unlink(path(a), 0_u64)
    elsif number == 89
      Posix.error(Errno::EINVAL)
    elsif number == 95
      0o022_i64
    elsif number == 97
      limit(b, 0_u64, a)
    elsif number == 96
      clock(Pointer(Int64).new(a), 1000000_u64)
    elsif number == 102 || number == 104 || number == 107 || number == 108
      0_i64
    elsif number == 109
      System.invoke(Sys::SETPGID, a, b)
    elsif number == 110
      System.pid(true)
    elsif number == 111
      System.invoke(Sys::GETPGID)
    elsif number == 112
      result = System.invoke(Sys::SETPGID)
      result < 0 ? result : System.pid
    elsif number == 121 || number == 124
      System.invoke(Sys::GETPGID, a)
    elsif number == 186 || number == 218
      System.pid
    elsif number == 130
      Posix.sigsuspend(path(a))
    elsif number == 131
      0_i64
    elsif number == 158 && a == 0x1002
      System.invoke(Sys::THREAD, b)
    elsif number == 217
      Posix.getdents(a, path(b), c)
    elsif number == 200
      Posix.kill(a.to_i64!, b)
    elsif number == 234
      Posix.kill(b.to_i64!, c)
    elsif number == 228
      clock(Pointer(Int64).new(b), 1000000000_u64)
    elsif number == 258 || number == 263
      return Posix.error(Errno::EINVAL) if a.to_i64! != -100 && path(b)[0] != 47
      number == 258 ? Posix.mkdir(path(b)) : Posix.unlink(path(b), c)
    elsif number == 269 || number == 439
      return Posix.error(Errno::EINVAL) if a.to_i64! != -100 && path(b)[0] != 47
      access(path(b), c)
    elsif number == 270
      ready(a, Pointer(UInt64).new(b), Pointer(UInt64).new(c), Pointer(UInt64).new(d), e != 0 && Pointer(Int64).new(e)[0] == 0 && Pointer(Int64).new(e)[1] == 0)
    elsif number == 302
      limit(d, c, b)
    elsif number == 293
      Posix.pipe(Pointer(Int32).new(a), b)
    elsif number == 257 && a.to_i64! == -100
      Posix.open(path(b), c)
    else
      Posix.error(Errno::ENOSYS)
    end
  end

  def self.access(file : UInt8*, mode : UInt64) : Int64
    info = uninitialized ABI::Stat
    result = Posix.stat(file, pointerof(info).as(UInt8*))
    return result if result < 0
    return Posix.error(Errno::EACCES) if mode & 1 != 0 && info.mode & 0o111_u32 == 0 && info.mode & Mode::TYPE != Mode::DIRECTORY
    return Posix.error(Errno::EROFS) if mode & 2 != 0 && info.mode & Mode::TYPE != Mode::CHARACTER && info.mode & Mode::TYPE != Mode::FIFO
    0_i64
  end

  # descriptors are only file handles, so there is no limit worth reporting except their count
  def self.limit(target : UInt64, update : UInt64, resource : UInt64) : Int64
    return 0_i64 if target == 0
    values = Pointer(UInt64).new(target)
    values[0] = 0xffffffffffffffff_u64
    values[1] = 0xffffffffffffffff_u64
    if resource == 7
      values[0] = Posix::FDS
      values[1] = Posix::FDS
    elsif resource == 3
      values[0] = Layout::STACK_MAX
    end
    0_i64
  end

  # there is no readiness tracking yet: a poll that may wait reports every descriptor ready
  # and the read that follows blocks in the server, a zero timeout reports nothing ready
  def self.ready(count : UInt64, reads : UInt64*, writes : UInt64*, errors : UInt64*, now : Bool) : Int64
    errors.value = 0_u64 if errors.address != 0 && count > 0
    total = 0_i64
    words = (count &+ 63) >> 6
    i = 0_u64
    while i < words
      if now
        reads[i] = 0_u64 if reads.address != 0
      else
        total = total &+ bits(reads, i) &+ bits(writes, i)
      end
      i = i &+ 1
    end
    if now && writes.address != 0
      i = 0_u64
      while i < words
        total = total &+ bits(writes, i)
        i = i &+ 1
      end
    end
    total
  end

  def self.bits(set : UInt64*, index : UInt64) : Int64
    return 0_i64 if set.address == 0
    value = set[index]
    total = 0_i64
    while value != 0
      total = total &+ 1
      value = value & (value &- 1)
    end
    total
  end

  def self.poll(entries : UInt8*, count : UInt64, timeout : Int64) : Int64
    ready = 0_i64
    i = 0_u64
    while i < count
      entry = entries + (i << 3).to_i64!
      wanted = (entry + 4_i64).as(UInt16*).value
      result = timeout == 0 ? wanted & 4_u16 : wanted & 5_u16
      (entry + 6_i64).as(UInt16*).value = result
      ready = ready &+ 1 if result != 0
      i = i &+ 1
    end
    ready
  end

  def self.vector(fd : UInt64, entries : UInt64*, count : UInt64, write : Bool) : Int64
    total = 0_i64
    i = 0_u64
    while i < count
      base = Pointer(UInt8).new(entries[i << 1])
      length = entries[(i << 1) &+ 1]
      if length != 0
        done = write ? Posix.write(fd, base, length) : Posix.read(fd, base, length)
        return total == 0 ? done : total if done < 0
        total = total &+ done
        break if done.to_u64! < length
      end
      i = i &+ 1
    end
    total
  end

  # the tick counter is all the time there is, units is what one second holds
  def self.clock(target : Int64*, units : UInt64) : Int64
    ticks = System.invoke(Sys::CLOCK).to_u64!
    target[0] = ticks.unsafe_div(100_u64).to_i64!
    target[1] = (ticks.unsafe_mod(100_u64) &* units.unsafe_div(100_u64)).to_i64!
    0_i64
  end

  def self.fcntl(fd : UInt64, command : UInt64, argument : UInt64) : Int64
    return Posix.error(Errno::EBADF) unless Posix.valid?(fd)
    if command == 0 || command == 1030
      result = Posix.dup(fd, argument)
      Posix.flags[result] = Posix.flags[result] | Posix::CLOEXEC if result >= 0 && command == 1030
      result
    elsif command == 1
      Posix.flags[fd] & Posix::CLOEXEC != 0 ? 1_i64 : 0_i64
    elsif command == 2
      Posix.flags[fd] = argument & 1 != 0 ? Posix.flags[fd] | Posix::CLOEXEC : Posix.flags[fd] & ~Posix::CLOEXEC
      0_i64
    elsif command == 3 || command == 4
      0_i64
    else
      Posix.error(Errno::EINVAL)
    end
  end
end

fun kristal_syscall(number : UInt64, a : UInt64, b : UInt64, c : UInt64, d : UInt64, e : UInt64, f : UInt64) : Int64
  Linux.dispatch(number, a, b, c, d, e, f)
end
