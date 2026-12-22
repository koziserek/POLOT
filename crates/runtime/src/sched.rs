//! Getting a thread onto a CPU promptly when it wakes.
//!
//! The sim loop sleeps most of each millisecond and must wake on time. On a
//! busy machine an ordinary thread can be left waiting several milliseconds
//! behind whatever is already running. Two remedies, best first:
//!
//! 1. Real-time priority (`SCHED_FIFO`): always preempts ordinary threads.
//!    Needs privilege (an `rtprio` limit or `CAP_SYS_NICE`), which desktop
//!    users often lack.
//! 2. A short scheduler slice: on Linux 6.12+ a normal thread may ask for
//!    brief turns, and in exchange the scheduler runs it sooner after it
//!    wakes. No privilege needed.

/// What [`make_responsive`] managed to get for the calling thread.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Scheduling {
    RealTime,
    ShortSlice,
    Default,
}

impl Scheduling {
    pub fn label(self) -> &'static str {
        match self {
            Scheduling::RealTime => "real-time",
            Scheduling::ShortSlice => "short-slice",
            Scheduling::Default => "default",
        }
    }
}

/// Tune the calling thread to wake up promptly. Best effort; never fails.
/// Set `POLOT_SCHED=default` to skip it (for comparing timings).
pub fn make_responsive() -> Scheduling {
    if std::env::var_os("POLOT_SCHED").is_some_and(|v| v == "default") {
        return Scheduling::Default;
    }
    imp::make_responsive()
}

/// Give every thread of another process (a flight controller's firmware
/// running beside the sim) real-time priority, one step under the sim loop's
/// own. True if that was granted.
///
/// The sim loop does not wait for the firmware: a step uses whatever motor
/// outputs have arrived. With the loop real-time and the firmware an
/// ordinary process, a busy machine now and then leaves the firmware waiting
/// for a CPU through several steps, and the craft flies those on stale
/// outputs: a twitch. Best effort; `POLOT_SCHED=default` skips it, and so
/// does `POLOT_SCHED=loop` (the sim's own threads tuned, the firmware left
/// ordinary: for comparing).
pub fn make_process_responsive(pid: u32) -> bool {
    if std::env::var_os("POLOT_SCHED").is_some_and(|v| v == "default" || v == "loop") {
        return false;
    }
    imp::make_process_responsive(pid)
}

#[cfg(target_os = "linux")]
mod imp {
    use super::Scheduling;

    pub fn make_process_responsive(pid: u32) -> bool {
        let Ok(tasks) = std::fs::read_dir(format!("/proc/{pid}/task")) else {
            return false;
        };
        let mut granted = false;
        for task in tasks.flatten() {
            let Some(tid) = task.file_name().to_str().and_then(|t| t.parse::<i32>().ok()) else {
                continue;
            };
            let param = libc::sched_param { sched_priority: 9 };
            // SAFETY: a plain syscall with valid arguments; failure is a return value.
            granted |= unsafe { libc::sched_setscheduler(tid, libc::SCHED_FIFO, &param) } == 0;
        }
        granted
    }

    /// `struct sched_attr` from the kernel's uapi (libc doesn't export it everywhere).
    #[repr(C)]
    #[derive(Default)]
    struct SchedAttr {
        size: u32,
        sched_policy: u32,
        sched_flags: u64,
        sched_nice: i32,
        sched_priority: u32,
        sched_runtime: u64,
        sched_deadline: u64,
        sched_period: u64,
        sched_util_min: u32,
        sched_util_max: u32,
    }

    /// The shortest slice the kernel accepts, ns.
    const SHORTEST_SLICE_NS: u64 = 100_000;

    pub fn make_responsive() -> Scheduling {
        // SAFETY: plain syscalls on the calling thread with valid, fully
        // initialised arguments; every failure is handled by falling through.
        unsafe {
            // Timers for this thread fire within 1 µs instead of the default 50.
            libc::prctl(libc::PR_SET_TIMERSLACK, 1000 as libc::c_ulong);

            let param = libc::sched_param { sched_priority: 10 };
            if libc::sched_setscheduler(0, libc::SCHED_FIFO | libc::SCHED_RESET_ON_FORK, &param)
                == 0
            {
                return Scheduling::RealTime;
            }

            let attr = SchedAttr {
                size: std::mem::size_of::<SchedAttr>() as u32,
                sched_policy: libc::SCHED_OTHER as u32,
                sched_runtime: SHORTEST_SLICE_NS,
                ..SchedAttr::default()
            };
            if libc::syscall(libc::SYS_sched_setattr, 0, &attr as *const SchedAttr, 0) == 0 {
                return Scheduling::ShortSlice;
            }
        }
        Scheduling::Default
    }
}

#[cfg(windows)]
mod imp {
    use windows_sys::Win32::Media::timeBeginPeriod;
    use windows_sys::Win32::System::Threading::{
        AvSetMmThreadCharacteristicsW, GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_TIME_CRITICAL,
    };

    pub fn make_process_responsive(_pid: u32) -> bool {
        false
    }

    /// The system timer at its finest (1 ms, for the whole process: the
    /// sleeps of the loop end on time), the thread registered with the
    /// multimedia class scheduler as a game's, and at time-critical
    /// priority. No privilege needed.
    pub fn make_responsive() -> super::Scheduling {
        let task: Vec<u16> = "Games".encode_utf16().chain(Some(0)).collect();
        let mut index = 0u32;
        // SAFETY: plain Win32 calls with valid arguments; failures fall
        // through to the default.
        unsafe {
            timeBeginPeriod(1);
            AvSetMmThreadCharacteristicsW(task.as_ptr(), &mut index);
            if SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL) != 0 {
                return super::Scheduling::RealTime;
            }
        }
        super::Scheduling::Default
    }
}

#[cfg(target_os = "macos")]
mod imp {
    /// `mach/thread_policy.h`: times in the units of `mach_absolute_time`.
    #[repr(C)]
    struct TimeConstraint {
        period: u32,
        computation: u32,
        constraint: u32,
        preemptible: i32,
    }

    #[repr(C)]
    #[derive(Default)]
    struct Timebase {
        numer: u32,
        denom: u32,
    }

    const THREAD_TIME_CONSTRAINT_POLICY: u32 = 2;

    extern "C" {
        fn pthread_mach_thread_np(thread: libc::pthread_t) -> u32;
        fn mach_timebase_info(info: *mut Timebase) -> i32;
        fn thread_policy_set(thread: u32, flavor: u32, policy: *mut i32, count: u32) -> i32;
    }

    pub fn make_process_responsive(_pid: u32) -> bool {
        false
    }

    /// The thread told to the kernel as one that has work every millisecond
    /// and must be done with it within that (as audio threads are): it runs
    /// ahead of the ordinary ones, and its sleeps are not stretched to save
    /// power. No privilege needed.
    pub fn make_responsive() -> super::Scheduling {
        let mut base = Timebase::default();
        // SAFETY: plain calls with valid arguments; the policy is four
        // 32-bit words, as its count says.
        unsafe {
            if mach_timebase_info(&mut base) != 0 || base.numer == 0 {
                return super::Scheduling::Default;
            }
            let ticks = |ns: u64| (ns * base.denom as u64 / base.numer as u64) as u32;
            let mut policy = TimeConstraint {
                period: ticks(1_000_000),
                computation: ticks(500_000),
                constraint: ticks(900_000),
                preemptible: 1,
            };
            let thread = pthread_mach_thread_np(libc::pthread_self());
            if thread_policy_set(thread, THREAD_TIME_CONSTRAINT_POLICY, (&mut policy as *mut TimeConstraint).cast(), 4) == 0 {
                return super::Scheduling::RealTime;
            }
        }
        super::Scheduling::Default
    }
}

#[cfg(not(any(target_os = "linux", target_os = "macos", windows)))]
mod imp {
    pub fn make_process_responsive(_pid: u32) -> bool {
        false
    }

    pub fn make_responsive() -> super::Scheduling {
        super::Scheduling::Default
    }
}
