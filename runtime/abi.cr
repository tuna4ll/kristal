lib ABI
  # tag is the request on a call and the result on a reply
  struct Message
    tag : UInt64
    cap : UInt64
    length : UInt64
    a : UInt64
    b : UInt64
    c : UInt64
    d : UInt64
    e : UInt64
  end

  struct Startup
    magic : UInt64
    root : UInt64
    service : UInt64
    count : UInt64
    cwd : UInt64
    umask : UInt64
  end

  struct Descriptor
    fd : UInt64
    handle : UInt64
    id : UInt64
    flags : UInt64
  end

  # same layout as struct stat on linux x86_64
  struct Stat
    dev : UInt64
    ino : UInt64
    nlink : UInt64
    mode : UInt32
    uid : UInt32
    gid : UInt32
    pad : UInt32
    rdev : UInt64
    size : Int64
    blksize : Int64
    blocks : Int64
    atime : Int64
    atime_nsec : Int64
    mtime : Int64
    mtime_nsec : Int64
    ctime : Int64
    ctime_nsec : Int64
    reserved : Int64[3]
  end

  struct Region
    address : UInt64
    length : UInt64
  end

  struct Display
    address : UInt64
    width : UInt64
    height : UInt64
    pitch : UInt64
    red : UInt64
    green : UInt64
    blue : UInt64
    length : UInt64
  end
end

module Mode
  TYPE      = 0o170000_u32
  DIRECTORY = 0o040000_u32
  REGULAR   = 0o100000_u32
  CHARACTER = 0o020000_u32
  FIFO      = 0o010000_u32
  LINK      = 0o120000_u32
end

module Flag
  ACCESS    =       3_u64
  WRITE     =       1_u64
  CREATE    =    0x40_u64
  EXCLUSIVE =    0x80_u64
  APPEND    =   0x400_u64
  TRUNCATE  =   0x200_u64
  DIRECTORY = 0x10000_u64
  NOFOLLOW  = 0x20000_u64
  CLOEXEC   = 0x80000_u64
end

module Event
  IN      =  1_u64
  OUT     =  4_u64
  ERROR   =  8_u64
  HANGUP  = 16_u64
  INVALID = 32_u64
end

module Aux
  PHDR   =      3_u64
  PHENT  =      4_u64
  PHNUM  =      5_u64
  PAGESZ =      6_u64
  ENTRY  =      9_u64
  RANDOM =     25_u64
  DATA   = 0x4b00_u64
  SIZE   = 0x4b01_u64
end

module Wait
  ANY    = 0xffffffffffffffff_u64
  NOHANG =                  1_u64
end

module Sys
  EXIT       =  1_u64
  SLEEP      =  2_u64
  WAIT       =  3_u64
  CALL       =  4_u64
  RECEIVE    =  5_u64
  REPLY      =  6_u64
  DEVICE     =  7_u64
  ENDPOINT   =  8_u64
  CLOSE      =  9_u64
  FORK       = 10_u64
  EXEC       = 11_u64
  MAP        = 12_u64
  UNMAP      = 13_u64
  PID        = 14_u64
  DROP       = 15_u64
  IRQ        = 16_u64
  COPY       = 17_u64
  THREAD     = 18_u64
  LINUX      = 19_u64
  CLOCK      = 20_u64
  SETPGID    = 21_u64
  GETPGID    = 22_u64
  SIGACTION  = 23_u64
  SIGMASK    = 24_u64
  KILL       = 25_u64
  SIGRETURN  = 26_u64
  SIGSUSPEND = 27_u64
  NOTIFY     = 28_u64
  DMA        = 29_u64
  TIME       = 30_u64
end

module Right
  CALL    = 1_u64
  RECEIVE = 2_u64
  GRANT   = 4_u64
end

module Device
  DISPLAY  =  1_u64
  SERIAL   =  2_u64
  KEYBOARD =  4_u64
  INITRD   =  8_u64
  DISK     = 16_u64
end

module Op
  READ         =  1_u64
  WRITE        =  2_u64
  OPEN         =  3_u64
  CLOSE        =  4_u64
  DUP          =  5_u64
  STAT         =  6_u64
  FSTAT        =  7_u64
  GETDENTS     =  8_u64
  SEEK         =  9_u64
  IOCTL        = 10_u64
  PIPE         = 11_u64
  UNLINK       = 12_u64
  MKDIR        = 13_u64
  POLL         = 14_u64
  RENAME       = 15_u64
  SYMLINK      = 16_u64
  READLINK     = 17_u64
  CHMOD        = 18_u64
  TRUNCATE     = 19_u64
  STATFS       = 20_u64
  FTRUNCATE    = 21_u64
  FSTATFS      = 22_u64
  CAPACITY     = 23_u64
  SECTOR_READ  = 24_u64
  SECTOR_WRITE = 25_u64
  SYNC         = 26_u64
end

# linux numbering, so a future libc can pass these through unchanged
module Errno
  EPERM        =   1_i64
  ENOENT       =   2_i64
  ESRCH        =   3_i64
  EINTR        =   4_i64
  EIO          =   5_i64
  E2BIG        =   7_i64
  ENOEXEC      =   8_i64
  EBADF        =   9_i64
  ECHILD       =  10_i64
  EAGAIN       =  11_i64
  ENOMEM       =  12_i64
  EACCES       =  13_i64
  EFAULT       =  14_i64
  EBUSY        =  16_i64
  EEXIST       =  17_i64
  EXDEV        =  18_i64
  ENODEV       =  19_i64
  ENOTDIR      =  20_i64
  EISDIR       =  21_i64
  EINVAL       =  22_i64
  ENFILE       =  23_i64
  EMFILE       =  24_i64
  ENOTTY       =  25_i64
  ENOSPC       =  28_i64
  ESPIPE       =  29_i64
  EROFS        =  30_i64
  EPIPE        =  32_i64
  ERANGE       =  34_i64
  EDEADLK      =  35_i64
  ENAMETOOLONG =  36_i64
  ENOSYS       =  38_i64
  ENOTEMPTY    =  39_i64
  ELOOP        =  40_i64
  ETIMEDOUT    = 110_i64
end

module Layout
  IMAGE     =        0x10000_u64
  IMAGE_END =     0x40000000_u64
  MAP       =   0x1000000000_u64
  DEVICE    = 0x700000000000_u64
  INITRD    = 0x710000000000_u64
  DMA       = 0x720000000000_u64
  STACK     = 0x7fffffff0000_u64
  STACK_MAX =       0x800000_u64
  END       = 0x800000000000_u64
end
