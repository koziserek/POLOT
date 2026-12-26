//! A way round a fault in Godot's Wayland display driver, by which the game
//! is still running after it has quit and its window has gone.
//!
//! As the driver closes, its main thread sets a "done" flag for the thread
//! that reads the compositor's events ("Wayland Events") and asks the
//! compositor for one more answer (`wl_display_roundtrip`) to wake it. The
//! events thread, on its way back from an earlier event, may not be in
//! `poll()` yet. Then the main thread reads that answer itself, and the
//! events thread goes into `poll()` with no timeout for an event that never
//! comes (godotengine/godot#123059; `WaylandThread::destroy` and
//! `_poll_events_thread` in platform/linuxbsd/wayland/wayland_thread.cpp).
//! It has two forms:
//!
//! 1. The main thread also handles the answer, and waits for the events
//!    thread to finish, for ever.
//! 2. The events thread handles the answer the main thread had read. The
//!    main thread then never sees its roundtrip answered and waits in
//!    `ppoll()` inside libwayland, for ever, as does the events thread.
//!
//! The events thread looks at the flag as soon as its `poll()` returns for
//! any reason, and a signal that is caught makes `poll()` return. So, once
//! the game's own work is done, [`watch`] sends that thread a signal that
//! does nothing, again and again until the thread has gone: the missed
//! wake-up, given by hand. A signal that comes before the flag is set
//! costs the thread one empty look at its socket.
//!
//! That ends the first form. In the second the main thread is left, and
//! libwayland goes back into `ppoll()` after a signal. When the events
//! thread has gone and the main thread is seen twice running in the same
//! endless wait on the compositor's socket, the socket is closed for
//! reading: libwayland then gives the roundtrip up as failed and the
//! driver goes on closing, with nothing left that it had to hear.
//!
//! Should the process still be there long after, it is ended (`_exit`),
//! and stderr says so: that hides a fault rather than curing it, and is
//! only the last resort.

use std::time::Duration;

/// What to wake, how often, and when to give up.
#[derive(Clone, Debug)]
pub struct Plan {
    /// The events thread's name, as the kernel has it (at most 15 bytes).
    pub thread: &'static str,
    /// The thread that waits for it, by the kernel's id; `None` for the
    /// process's first thread.
    pub main: Option<i32>,
    /// Between one look and the next (and before the first).
    pub every: Duration,
    /// How long after [`watch`] a process that is still there is ended.
    pub give_up: Duration,
    /// What the process then ends with.
    pub code: i32,
}

impl Plan {
    /// For Godot's Wayland events thread. The largest map is taken down in
    /// a second or two, so ten are not a slow exit.
    pub fn wayland() -> Self {
        Self {
            thread: "Wayland Events",
            main: None,
            every: Duration::from_millis(50),
            give_up: Duration::from_secs(10),
            code: 0,
        }
    }
}

/// The watch being kept; [`Guard::stand_down`] ends it. Dropped or
/// forgotten, it goes on to the end of the process.
pub struct Guard {
    #[cfg(target_os = "linux")]
    inner: linux::Watch,
}

impl Guard {
    /// End the watch and wait for its thread.
    pub fn stand_down(self) {
        #[cfg(target_os = "linux")]
        self.inner.stand_down();
    }

    /// How many times the events thread has been woken so far.
    pub fn wakes(&self) -> u32 {
        #[cfg(target_os = "linux")]
        {
            self.inner.wakes()
        }
        #[cfg(not(target_os = "linux"))]
        {
            0
        }
    }

    /// Whether the socket was closed for reading under a main thread that
    /// waited on it for ever (the fault's second form).
    pub fn closed_the_socket(&self) -> bool {
        #[cfg(target_os = "linux")]
        {
            self.inner.closed_the_socket()
        }
        #[cfg(not(target_os = "linux"))]
        {
            false
        }
    }
}

/// Start watching over the threads `plan` names. For the host to call
/// once, when everything of its own is saved and its threads have
/// finished, and the engine is about to close its display. `None` where
/// there is nothing to do (not Linux) or no thread could be started.
///
/// The watch's own thread may still be asleep when the host unloads this
/// library, so the library is first pinned in memory to the end of the
/// process.
pub fn watch(plan: Plan) -> Option<Guard> {
    #[cfg(target_os = "linux")]
    {
        linux::Watch::start(plan).map(|inner| Guard { inner })
    }
    #[cfg(not(target_os = "linux"))]
    {
        let _ = plan;
        None
    }
}

#[cfg(target_os = "linux")]
mod linux {
    use super::Plan;
    use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
    use std::sync::{Arc, Condvar, Mutex};
    use std::thread::JoinHandle;
    use std::time::Instant;

    pub struct Watch {
        shared: Arc<Shared>,
        thread: JoinHandle<()>,
    }

    struct Shared {
        over: Mutex<bool>,
        changed: Condvar,
        wakes: AtomicU32,
        closed: AtomicBool,
    }

    impl Watch {
        pub fn start(plan: Plan) -> Option<Self> {
            pin_this_library();
            let shared = Arc::new(Shared {
                over: Mutex::new(false),
                changed: Condvar::new(),
                wakes: AtomicU32::new(0),
                closed: AtomicBool::new(false),
            });
            let theirs = shared.clone();
            let thread =
                std::thread::Builder::new().name("polot-quit".into()).spawn(move || keep(&plan, &theirs)).ok()?;
            Some(Self { shared, thread })
        }

        pub fn stand_down(self) {
            *self.shared.over.lock().unwrap() = true;
            self.shared.changed.notify_all();
            let _ = self.thread.join();
        }

        pub fn wakes(&self) -> u32 {
            self.shared.wakes.load(Ordering::Relaxed)
        }

        pub fn closed_the_socket(&self) -> bool {
            self.shared.closed.load(Ordering::Relaxed)
        }
    }

    fn keep(plan: &Plan, shared: &Shared) {
        let began = Instant::now();
        let signal = quiet_signal();
        // SAFETY: asks only for this process's id, which its first thread shares.
        let main = plan.main.unwrap_or_else(|| unsafe { libc::getpid() });
        // The socket the events thread waits on, once it has been seen
        // waiting; and the main thread's wait as it was a look ago.
        let mut socket = None;
        let mut waited: Option<String> = None;
        let mut seen = false;
        loop {
            let over = shared.over.lock().unwrap();
            let (over, _) = shared.changed.wait_timeout_while(over, plan.every, |over| !*over).unwrap();
            if *over {
                break;
            }
            drop(over);
            if began.elapsed() >= plan.give_up {
                eprintln!(
                    "POLOT: still running {:.1} s after the game had shut down, with its flights and settings \
                     saved (the thread \"{}\" was woken {} times: Godot's Wayland display driver can wait for \
                     ever as it closes, godotengine/godot#123059). Ending the program here.",
                    began.elapsed().as_secs_f32(),
                    plan.thread,
                    shared.wakes.load(Ordering::Relaxed)
                );
                // SAFETY: ends the process at once; nothing of the game's is left to do.
                unsafe { libc::_exit(plan.code) }
            }
            if let Some(thread) = thread_named(plan.thread) {
                seen = true;
                if socket.is_none() {
                    socket = endless_wait(thread).map(|(fd, _)| fd);
                }
                if let Some(signal) = signal {
                    // SAFETY: a signal to a thread of this process, with a
                    // handler that does nothing.
                    unsafe { libc::syscall(libc::SYS_tgkill, libc::getpid(), thread, signal) };
                    shared.wakes.fetch_add(1, Ordering::Relaxed);
                }
            } else if seen && !shared.closed.load(Ordering::Relaxed) {
                // The second form: the events thread has gone, and the
                // main thread still waits for the socket to speak. One
                // look could catch a roundtrip that is about to be
                // answered; the same wait a look later is the one that
                // never will be.
                let waits = endless_wait(main).filter(|(fd, _)| Some(*fd) == socket).map(|(_, how)| how);
                if let (Some(fd), true) = (socket, waits.is_some() && waits == waited) {
                    // SAFETY: closes one direction of a socket of this process.
                    unsafe { libc::shutdown(fd, libc::SHUT_RD) };
                    shared.closed.store(true, Ordering::Relaxed);
                }
                waited = waits;
            }
        }
        if let Some(signal) = signal {
            // Nothing of this library is called by a late signal.
            // SAFETY: only changes what this process does with the signal.
            unsafe { libc::signal(signal, libc::SIG_IGN) };
        }
    }

    extern "C" fn nothing(_signal: libc::c_int) {}

    /// A real-time signal nobody in the process has a use for, now caught
    /// by a handler that does nothing. System calls that can be started
    /// again are (`SA_RESTART`); `poll()` never is, which is the point.
    fn quiet_signal() -> Option<libc::c_int> {
        let highest = libc::SIGRTMAX();
        for signal in (libc::SIGRTMIN() + 2..highest).rev() {
            // SAFETY: zeroed sigaction structures are valid, and the
            // handler is async-signal-safe.
            unsafe {
                let mut now: libc::sigaction = std::mem::zeroed();
                if libc::sigaction(signal, std::ptr::null(), &mut now) != 0 || now.sa_sigaction != libc::SIG_DFL {
                    continue;
                }
                let mut ours: libc::sigaction = std::mem::zeroed();
                ours.sa_sigaction = nothing as extern "C" fn(libc::c_int) as usize;
                ours.sa_flags = libc::SA_RESTART;
                libc::sigemptyset(&mut ours.sa_mask);
                if libc::sigaction(signal, &ours, std::ptr::null_mut()) == 0 {
                    return Some(signal);
                }
            }
        }
        None
    }

    /// The kernel's id of this process's thread of that name, if there is one.
    pub(super) fn thread_named(name: &str) -> Option<libc::pid_t> {
        for task in std::fs::read_dir("/proc/self/task").ok()?.flatten() {
            let Ok(said) = std::fs::read_to_string(task.path().join("comm")) else { continue };
            if said.trim_end_matches('\n') == name {
                return task.file_name().to_str()?.parse().ok();
            }
        }
        None
    }

    /// If that thread of this process is, at this moment, in `poll()` or
    /// `ppoll()` on a single file descriptor with no timeout: the
    /// descriptor, and the kernel's line for the call (its number,
    /// arguments, stack and program counter), which stays the same for as
    /// long as it is the same wait.
    pub(super) fn endless_wait(thread: libc::pid_t) -> Option<(libc::c_int, String)> {
        let line = std::fs::read_to_string(format!("/proc/self/task/{thread}/syscall")).ok()?;
        let mut words = line.split_whitespace();
        let number: i64 = words.next()?.parse().ok()?;
        let mut argument = || u64::from_str_radix(words.next()?.trim_start_matches("0x"), 16).ok();
        let (fds, count, timeout) = (argument()?, argument()?, argument()?);
        let endless = match number {
            // poll(fds, count, milliseconds): an int, of which -1 is for ever.
            n if n == libc::SYS_poll => timeout as u32 == u32::MAX,
            // ppoll(fds, count, time, ...): no time given is for ever.
            n if n == libc::SYS_ppoll => timeout == 0,
            _ => false,
        };
        if !endless || count != 1 {
            return None;
        }
        // What it waits on is in the other thread's memory, which may be
        // gone by now: read as another process's would be, so that a bad
        // address is an error and not a crash.
        let mut polled = libc::pollfd { fd: -1, events: 0, revents: 0 };
        let size = std::mem::size_of::<libc::pollfd>();
        let here = libc::iovec { iov_base: (&mut polled as *mut libc::pollfd).cast(), iov_len: size };
        let there = libc::iovec { iov_base: fds as *mut libc::c_void, iov_len: size };
        // SAFETY: copies `size` bytes into `polled`; the kernel checks the
        // address it copies from.
        let read = unsafe { libc::process_vm_readv(libc::getpid(), &here, 1, &there, 1, 0) };
        (read == size as isize && polled.fd >= 0).then(|| (polled.fd, line.trim_end().to_string()))
    }

    /// Keep the library this code is in mapped until the process ends,
    /// whoever unloads it: the watch's thread outlives the host's use of it.
    fn pin_this_library() {
        // SAFETY: asks the loader where this function lives and opens that
        // file once more, never to be unloaded.
        unsafe {
            let mut found: libc::Dl_info = std::mem::zeroed();
            if libc::dladdr(pin_this_library as *const libc::c_void, &mut found) != 0 && !found.dli_fname.is_null()
            {
                libc::dlopen(found.dli_fname, libc::RTLD_NOW | libc::RTLD_NODELETE);
            }
        }
    }
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    use super::*;
    use std::process::Command;
    use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
    use std::sync::mpsc::channel;
    use std::sync::Arc;
    use std::time::Instant;

    /// A socket nobody writes to: [the end waited on, the other end].
    fn silent_socket() -> [libc::c_int; 2] {
        let mut pair = [0; 2];
        assert_eq!(unsafe { libc::socketpair(libc::AF_UNIX, libc::SOCK_STREAM, 0, pair.as_mut_ptr()) }, 0);
        pair
    }

    /// A thread as Godot's Wayland events thread is: in `poll()` with no
    /// timeout on something that never speaks, looking at its flag only
    /// when `poll()` returns.
    struct Sleeper {
        done: Arc<AtomicBool>,
        returns: Arc<AtomicU32>,
        thread: std::thread::JoinHandle<()>,
    }

    fn sleeper(name: &str, socket: libc::c_int) -> Sleeper {
        let done = Arc::new(AtomicBool::new(false));
        let returns = Arc::new(AtomicU32::new(0));
        let (their_done, their_returns) = (done.clone(), returns.clone());
        let thread = std::thread::Builder::new()
            .name(name.into())
            .spawn(move || loop {
                let mut fd = libc::pollfd { fd: socket, events: libc::POLLIN, revents: 0 };
                unsafe { libc::poll(&mut fd, 1, -1) };
                their_returns.fetch_add(1, Ordering::SeqCst);
                if their_done.load(Ordering::SeqCst) {
                    break;
                }
            })
            .unwrap();
        within(Duration::from_secs(5), "the thread is not seen waiting (is /proc/self/task/*/syscall there?)", || {
            linux::thread_named(name).and_then(linux::endless_wait).is_some()
        });
        Sleeper { done, returns, thread }
    }

    /// A thread as Godot's main thread is inside libwayland's roundtrip:
    /// in `ppoll()` on `socket` with no timeout, and back into it after a
    /// signal. Its id, and the thread; it ends when the socket has
    /// something to say or is closed.
    fn roundtripper(socket: libc::c_int) -> (i32, std::thread::JoinHandle<()>) {
        let (tell, told) = channel();
        let thread = std::thread::spawn(move || {
            tell.send(unsafe { libc::gettid() }).unwrap();
            loop {
                let mut fd = libc::pollfd { fd: socket, events: libc::POLLIN, revents: 0 };
                let got = unsafe { libc::ppoll(&mut fd, 1, std::ptr::null(), std::ptr::null()) };
                if got >= 0 {
                    break;
                }
            }
        });
        let id = told.recv().unwrap();
        within(Duration::from_secs(5), "the thread is not seen waiting", || linux::endless_wait(id).is_some());
        (id, thread)
    }

    fn plan(thread: &'static str, give_up: Duration) -> Plan {
        Plan { thread, main: Some(0), every: Duration::from_millis(10), give_up, code: 0 }
    }

    fn within(limit: Duration, what: &str, mut done: impl FnMut() -> bool) {
        let began = Instant::now();
        while !done() {
            assert!(began.elapsed() < limit, "{what}");
            std::thread::sleep(Duration::from_millis(1));
        }
    }

    #[test]
    fn a_thread_that_missed_its_wake_up_is_woken_and_ends() {
        let socket = silent_socket();
        let asleep = sleeper("quit-missed", socket[0]);
        // The flag is set while the thread is already in poll(), and
        // nothing wakes it: the fault.
        asleep.done.store(true, Ordering::SeqCst);
        std::thread::sleep(Duration::from_millis(100));
        assert!(!asleep.thread.is_finished(), "the thread waits for ever by itself");
        let guard = watch(plan("quit-missed", Duration::from_secs(30))).unwrap();
        within(Duration::from_secs(5), "the thread was not woken", || asleep.thread.is_finished());
        assert!(guard.wakes() >= 1);
        assert!(!guard.closed_the_socket());
        guard.stand_down();
    }

    #[test]
    fn a_wake_up_before_the_flag_is_set_only_makes_the_thread_look() {
        let socket = silent_socket();
        let asleep = sleeper("quit-early", socket[0]);
        let guard = watch(plan("quit-early", Duration::from_secs(30))).unwrap();
        within(Duration::from_secs(5), "the thread was not woken", || asleep.returns.load(Ordering::SeqCst) >= 3);
        assert!(!asleep.thread.is_finished());
        asleep.done.store(true, Ordering::SeqCst);
        asleep.thread.join().unwrap();
        // With the thread gone there is nobody to wake, and nothing breaks.
        let woken = guard.wakes();
        std::thread::sleep(Duration::from_millis(50));
        assert_eq!(guard.wakes(), woken);
        assert!(!guard.closed_the_socket());
        guard.stand_down();
    }

    #[test]
    fn a_main_thread_left_waiting_on_the_socket_is_let_go() {
        // The second form: both wait on the socket, the flag is set, and
        // nothing more will ever come.
        let socket = silent_socket();
        let asleep = sleeper("quit-both", socket[0]);
        let (main, waiting) = roundtripper(socket[0]);
        asleep.done.store(true, Ordering::SeqCst);
        let mut plan = plan("quit-both", Duration::from_secs(30));
        plan.main = Some(main);
        let guard = watch(plan).unwrap();
        within(Duration::from_secs(5), "the events thread was not woken", || asleep.thread.is_finished());
        within(Duration::from_secs(5), "the main thread was left waiting", || waiting.is_finished());
        assert!(guard.closed_the_socket());
        guard.stand_down();
    }

    #[test]
    fn a_main_thread_waiting_on_something_else_is_left_alone() {
        let socket = silent_socket();
        let other = silent_socket();
        let asleep = sleeper("quit-other", socket[0]);
        let (main, waiting) = roundtripper(other[0]);
        asleep.done.store(true, Ordering::SeqCst);
        let mut plan = plan("quit-other", Duration::from_secs(30));
        plan.main = Some(main);
        let guard = watch(plan).unwrap();
        within(Duration::from_secs(5), "the events thread was not woken", || asleep.thread.is_finished());
        std::thread::sleep(Duration::from_millis(200));
        assert!(!waiting.is_finished() && !guard.closed_the_socket());
        // What it waits for comes, and it goes on by itself.
        assert_eq!(unsafe { libc::write(other[1], [1u8].as_ptr().cast(), 1) }, 1);
        waiting.join().unwrap();
        guard.stand_down();
    }

    #[test]
    fn nothing_is_closed_while_the_events_thread_lives() {
        let socket = silent_socket();
        let asleep = sleeper("quit-alive", socket[0]);
        let (main, waiting) = roundtripper(socket[0]);
        let mut plan = plan("quit-alive", Duration::from_secs(30));
        plan.main = Some(main);
        let guard = watch(plan).unwrap();
        std::thread::sleep(Duration::from_millis(200));
        assert!(!waiting.is_finished() && !asleep.thread.is_finished() && !guard.closed_the_socket());
        assert_eq!(unsafe { libc::write(socket[1], [1u8].as_ptr().cast(), 1) }, 1);
        waiting.join().unwrap();
        asleep.done.store(true, Ordering::SeqCst);
        asleep.thread.join().unwrap();
        guard.stand_down();
    }

    /// Run by the two tests below in a process of its own (never by
    /// itself): a thread that no wake-up ends, a watch that gives up after
    /// `QUIT_GUARD_GIVE_UP_MS`, and a program that ends by itself with 3
    /// after `QUIT_GUARD_LIVES_MS`.
    #[test]
    #[ignore = "the child of the two tests below"]
    fn child_with_a_thread_that_never_ends() {
        let number = |name: &str| std::env::var(name).ok().and_then(|v| v.parse::<u64>().ok());
        let (Some(give_up), Some(lives)) = (number("QUIT_GUARD_GIVE_UP_MS"), number("QUIT_GUARD_LIVES_MS")) else {
            return;
        };
        let _asleep = sleeper("quit-never", silent_socket()[0]);
        let mut plan = plan("quit-never", Duration::from_millis(give_up));
        plan.code = 7;
        let _guard = watch(plan).unwrap();
        std::thread::sleep(Duration::from_millis(lives));
        std::process::exit(3);
    }

    fn child(give_up_ms: u64, lives_ms: u64) -> (Option<i32>, String, Duration) {
        let began = Instant::now();
        let out = Command::new(std::env::current_exe().unwrap())
            .args(["--ignored", "--exact", "quit_guard::tests::child_with_a_thread_that_never_ends", "--nocapture"])
            .env("QUIT_GUARD_GIVE_UP_MS", give_up_ms.to_string())
            .env("QUIT_GUARD_LIVES_MS", lives_ms.to_string())
            .output()
            .unwrap();
        (out.status.code(), String::from_utf8_lossy(&out.stderr).into_owned(), began.elapsed())
    }

    #[test]
    fn a_process_that_will_not_end_is_ended_and_says_so() {
        let (code, said, took) = child(300, 20_000);
        assert_eq!(code, Some(7), "{said}");
        assert!(said.contains("POLOT: still running") && said.contains("quit-never"), "{said}");
        assert!(took < Duration::from_secs(10), "{took:?}");
    }

    #[test]
    fn a_process_that_ends_in_time_ends_as_it_would_have() {
        let (code, said, _) = child(20_000, 200);
        assert_eq!(code, Some(3), "{said}");
        assert!(!said.contains("POLOT: still running"), "{said}");
    }
}
