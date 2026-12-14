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
      Posix.open(path(a), b, c)
    elsif number == 3
      Posix.close(a)
    elsif number == 4
      Posix.stat(path(a), path(b))
    elsif number == 6
      Posix.stat(path(a), path(b), 0x100_u64)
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
      Posix.poll(Pointer(UInt8).new(a), b, c.to_i64! < 0 ? -1_i64 : ticks(c, 1000_u64))
    elsif number == 21
      access(path(a), b)
    elsif number == 23
      choose(a, b, c, d, e, 1000000_u64, 0_u64)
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
    elsif number == 76
      Posix.path_value(Op::TRUNCATE, path(a), b)
    elsif number == 77
      Posix.ftruncate(a, b)
    elsif number == 82
      Posix.rename(path(a), path(b))
    elsif number == 83
      Posix.mkdir(path(a), b)
    elsif number == 84
      Posix.unlink(path(a), 0x200_u64)
    elsif number == 87
      Posix.unlink(path(a), 0_u64)
    elsif number == 88
      Posix.symlink(path(a), path(b))
    elsif number == 89
      Posix.readlink(path(a), path(b), c)
    elsif number == 90
      Posix.path_value(Op::CHMOD, path(a), b)
    elsif number == 91 || (number >= 92 && number <= 94) || number == 260 || number == 280 || number == 132 || number == 235
      0_i64
    elsif number == 137
      Posix.statfs(path(a), path(b))
    elsif number == 138
      Posix.fstatfs(a, path(b))
    elsif number == 95
      Posix.umask(a)
    elsif number == 97
      limit(b, 0_u64, a)
    elsif number == 96
      clock(Pointer(Int64).new(a), 1000000_u64, true)
    elsif number == 201
      seconds = System.invoke(Sys::TIME)
      Pointer(Int64).new(a).value = seconds if a != 0
      seconds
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
      clock(Pointer(Int64).new(b), 1000000000_u64, a == 0 || a == 5 || a == 8)
    elsif number == 258 || number == 263 || number == 266 || number == 267 || number == 268 || number == 262
      at(number, a, b, c, d)
    elsif number == 264 || number == 316
      return Posix.error(Errno::EINVAL) if (a.to_i64! != -100 && path(b)[0] != 47) || (c.to_i64! != -100 && path(d)[0] != 47)
      Posix.rename(path(b), path(d))
    elsif number == 269 || number == 439
      return Posix.error(Errno::EINVAL) if a.to_i64! != -100 && path(b)[0] != 47
      access(path(b), c)
    elsif number == 270
      choose(a, b, c, d, e, 1000000000_u64, f == 0 ? 0_u64 : Pointer(UInt64).new(f).value)
    elsif number == 271
      masked(d) { Posix.poll(path(a), b, c == 0 ? -1_i64 : interval(c, 1000000000_u64)) }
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

  # rounds up to whole 10ms ticks, units is what one second holds in the second word
  def self.interval(address : UInt64, units : UInt64) : Int64
    time = Pointer(Int64).new(address)
    (time[0] &* 100 &+ (time[1] &+ units.unsafe_div(100_u64).to_i64! &- 1).unsafe_div(units.unsafe_div(100_u64).to_i64!))
  end

  def self.ticks(milliseconds : UInt64, units : UInt64) : Int64
    ((milliseconds &+ 9).unsafe_div(10_u64)).to_i64!
  end

  def self.masked(set : UInt64, &)
    return yield if set == 0
    old = 0_u64
    Posix.sigprocmask(2_u64, Pointer(UInt8).new(set), pointerof(old).as(UInt8*))
    result = yield
    Posix.sigprocmask(2_u64, pointerof(old).as(UInt8*), Pointer(UInt8).new(0_u64))
    result
  end

  # select and pselect6 become one poll over the descriptors named in the three sets
  def self.choose(count : UInt64, reads : UInt64, writes : UInt64, errors : UInt64, time : UInt64, units : UInt64, mask : UInt64) : Int64
    return Posix.error(Errno::EINVAL) if count > Posix::FDS
    entries = uninitialized UInt64[64]
    list = pointerof(entries).as(UInt8*)
    used = 0_u64
    fd = 0_u64
    while fd < count
      wanted = 0_u16
      wanted = wanted | 1_u16 if member?(reads, fd)
      wanted = wanted | 4_u16 if member?(writes, fd)
      wanted = wanted | 2_u16 if member?(errors, fd)
      if wanted != 0
        entry = list + (used << 3).to_i64!
        entry.as(Int32*).value = fd.to_i32!
        (entry + 4_i64).as(UInt16*).value = wanted
        used = used &+ 1
      end
      fd = fd &+ 1
    end
    timeout = time == 0 ? -1_i64 : interval(time, units)
    result = masked(mask) { Posix.poll(list, used, timeout) }
    return result if result < 0
    clear(reads, count)
    clear(writes, count)
    clear(errors, count)
    total = 0_i64
    i = 0_u64
    while i < used
      entry = list + (i << 3).to_i64!
      fd = entry.as(Int32*).value.to_u64!
      wanted = (entry + 4_i64).as(UInt16*).value
      got = (entry + 6_i64).as(UInt16*).value
      if got & (1_u16 | 16_u16 | 8_u16 | 32_u16) != 0 && wanted & 1 != 0
        mark(reads, fd)
        total = total &+ 1
      end
      if got & (4_u16 | 8_u16 | 32_u16) != 0 && wanted & 4 != 0
        mark(writes, fd)
        total = total &+ 1
      end
      i = i &+ 1
    end
    total
  end

  def self.member?(set : UInt64, fd : UInt64) : Bool
    set != 0 && Pointer(UInt64).new(set)[fd >> 6] & (1_u64 << (fd & 63)) != 0
  end

  def self.mark(set : UInt64, fd : UInt64)
    words = Pointer(UInt64).new(set)
    words[fd >> 6] = words[fd >> 6] | (1_u64 << (fd & 63))
  end

  def self.clear(set : UInt64, count : UInt64)
    return if set == 0
    memset(Pointer(UInt8).new(set), 0, ((count &+ 63) >> 6) << 3)
  end

  # the *at calls, for paths that are absolute or relative to the working directory
  def self.at(number : UInt64, directory : UInt64, file : UInt64, c : UInt64, d : UInt64) : Int64
    name = path(file)
    if number == 262 && d & 0x1000 != 0 && name[0] == 0
      return Posix.fstat(directory, path(c))
    end
    return Posix.error(Errno::EINVAL) if number != 266 && directory.to_i64! != -100 && name[0] != 47
    if number == 258
      Posix.mkdir(name, c)
    elsif number == 263
      Posix.unlink(name, c)
    elsif number == 266
      Posix.symlink(path(directory), path(c))
    elsif number == 267
      Posix.readlink(name, path(c), d)
    elsif number == 268
      Posix.path_value(Op::CHMOD, name, c)
    else
      Posix.stat(name, path(c), d & 0x100)
    end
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

  # ticks are 10ms; wall clock seconds come from the cmos clock read at boot
  def self.clock(target : Int64*, units : UInt64, wall : Bool) : Int64
    ticks = System.invoke(Sys::CLOCK).to_u64!
    target[0] = wall ? System.invoke(Sys::TIME) : ticks.unsafe_div(100_u64).to_i64!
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
