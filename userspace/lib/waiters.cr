# servers remember who polled an object that was not ready yet and notify them once it is
module Waiters
  COUNT = 32
  @@pids = uninitialized UInt64[32]
  @@ids = uninitialized UInt64[32]
  @@events = uninitialized UInt64[32]
  @@handles = uninitialized UInt64[32]

  def self.handles : UInt64*
    pointerof(@@handles).as(UInt64*)
  end

  def self.remove(slot : Int32)
    System.close(handles[slot])
    handles[slot] = 0_u64
  end

  def self.arm(pid : UInt64, id : UInt64, events : UInt64, handle : UInt64)
    pids = pointerof(@@pids).as(UInt64*)
    ids = pointerof(@@ids).as(UInt64*)
    free = -1
    slot = 0
    while slot < COUNT
      if handles[slot] != 0 && pids[slot] == pid && ids[slot] == id
        remove(slot)
      end
      free = slot if handles[slot] == 0 && free < 0
      slot = slot &+ 1
    end
    if free < 0
      # the oldest registration gives way, its client only sees a late wakeup
      free = 0
      remove(0)
    end
    pids[free] = pid
    ids[free] = id
    pointerof(@@events).as(UInt64*)[free] = events
    handles[free] = handle
  end

  def self.wake(&)
    slot = 0
    while slot < COUNT
      if handles[slot] != 0
        ready = yield pointerof(@@ids).as(UInt64*)[slot], pointerof(@@events).as(UInt64*)[slot]
        if ready != 0
          System.notify(handles[slot], 1_u64)
          remove(slot)
        end
      end
      slot = slot &+ 1
    end
  end

  # answers a poll request, keeping the caller's notification cap only when it has to wait
  def self.poll(pid : UInt64, message : ABI::Message*, ready : UInt64)
    handle = message.value.cap
    message.value.cap = 0_u64
    message.value.tag = ready
    return if handle == 0
    if ready != 0
      System.close(handle)
    else
      arm(pid, message.value.a, message.value.b, handle)
    end
  end
end
