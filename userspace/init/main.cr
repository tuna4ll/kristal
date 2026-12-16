require "../lib/prelude"
require "../lib/tar"

# what the console understands, in the form bash's own termcap library reads from the environment
TERMCAP = "TERMCAP=kristal|kristal console:am:xn:bs:co#80:li#25:le=^H:nd=\\E[C:up=\\E[A:do=^J:cr=^M:" \
          "ce=\\E[K:cd=\\E[J:cl=\\E[H\\E[2J:ho=\\E[H:cm=\\E[%i%d;%dH:ku=\\E[A:kd=\\E[B:kr=\\E[C:kl=\\E[D:kh=\\E[H:@7=\\E[F:"

module Init
  ALL = Device::DISPLAY | Device::SERIAL | Device::KEYBOARD | Device::INITRD | Device::DISK
  @@initrd = Pointer(UInt8).new(0_u64)
  @@length = 0_u64

  def self.load : Bool
    region = uninitialized ABI::Region
    return false if System.device(Device::INITRD, pointerof(region).as(UInt8*)) != 0
    @@initrd = Pointer(UInt8).new(region.address)
    @@length = region.length
    true
  end

  # the child keeps only the devices it is given and runs the image straight from the initrd
  def self.spawn(path : String, service : UInt64, devices : UInt64, argument : UInt8* = Pointer(UInt8).new(0_u64)) : Int64
    pid = System.fork
    return pid if pid != 0
    System.drop(ALL & ~devices)
    size = 0_u64
    image = Tar.find(@@initrd, @@length, path.to_unsafe, pointerof(size))
    System.exit(127_u64) if image.address == 0
    args = uninitialized UInt8*[3]
    argv = pointerof(args).as(UInt8**)
    argv[0] = path.to_unsafe
    argv[1] = argument
    argv[2] = Pointer(UInt8).new(0_u64)
    blob = uninitialized UInt8[2048]
    data = pointerof(blob).as(UInt8*)
    length = Posix.startup(data, service)
    System.exec(image, size, argv, argv + 2_i64, data, length)
    System.exit(126_u64)
  end
end

def main(argc : UInt64, argv : UInt8**) : Int32
  return 1 unless Init.load
  console = System.endpoint
  return 1 if console < 0
  return 1 if Init.spawn("sbin/console", console.to_u64!, Device::DISPLAY | Device::SERIAL | Device::KEYBOARD) < 0
  client = System.copy(console.to_u64!, Right::CALL | Right::GRANT)
  return 1 if client < 0
  System.close(console.to_u64!)
  fd = 0_u64
  while fd < 3
    Posix.install(fd, client.to_u64!, 0_u64)
    fd = fd &+ 1
  end
  # the disk service only runs when the kernel found a disk
  disk = uninitialized ABI::Region
  argument = uninitialized UInt8[24]
  text = pointerof(argument).as(UInt8*)
  text[0] = 0_u8
  client = 0_i64
  if System.device(Device::DISK, pointerof(disk).as(UInt8*)) == 0
    drive = System.endpoint
    return 1 if drive < 0
    return 1 if Init.spawn("sbin/disk", drive.to_u64!, Device::DISK) < 0
    client = System.copy(drive.to_u64!, Right::CALL)
    System.close(drive.to_u64!)
    Text.decimal(client.to_u64!, text) if client > 0
  end
  files = System.endpoint
  return 1 if files < 0
  return 1 if Init.spawn("sbin/fs", files.to_u64!, Device::INITRD, text[0] == 0 ? Pointer(UInt8).new(0_u64) : text) < 0
  System.close(client.to_u64!) if text[0] != 0
  root = System.copy(files.to_u64!, Right::CALL | Right::GRANT)
  return 1 if root < 0
  System.close(files.to_u64!)
  Posix.root = root.to_u64!
  Out.print("Kristal: userspace console online\n")
  shell = Posix.fork
  if shell == 0
    words = uninitialized UInt8*[7]
    list = pointerof(words).as(UInt8**)
    list[0] = "bash".to_unsafe
    list[1] = Pointer(UInt8).new(0_u64)
    list[2] = "PATH=/bin:/sbin".to_unsafe
    list[3] = "HOME=/root".to_unsafe
    list[4] = "TERM=kristal".to_unsafe
    list[5] = TERMCAP.to_unsafe
    list[6] = Pointer(UInt8).new(0_u64)
    # a session of its own that owns the terminal, the way login would leave it
    System.invoke(Sys::SETPGID)
    group = System.pid.to_u32!
    Posix.ioctl(0_u64, 0x5410_u64, pointerof(group).as(UInt8*))
    Posix.chdir("/root".to_unsafe)
    Posix.execve("/bin/bash".to_unsafe, list, list + 2_i64)
    return 127
  end
  return 1 if shell < 0
  status = 0_u64
  while true
    pid = System.wait(Wait::ANY, pointerof(status))
    return 1 if pid < 0
    break if pid == shell
  end
  Out.print("init: shell exited, shutting down\n")
  ((status >> 8) & 255).to_i32!
end
