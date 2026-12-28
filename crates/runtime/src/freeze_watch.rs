//! Evidence for a fault that has never left any: now and then, in flight,
//! the picture stops for good and the window cannot be closed, while the
//! simulation flies on. The one time it was looked at from outside, the
//! main thread used no processor and slept in `poll()`; nothing was in any
//! log, and a debugger may not attach to a running game without root.
//!
//! This does not cure it. A thread watches the game's main loop from the
//! side: the loop tells it each time it goes round ([`Watch::beat`]) and,
//! now and then, how its window stands ([`Watch::seen`]). When the loop has
//! not gone round for some seconds, or goes round but has made no picture
//! for as long though its window can be drawn to, the watch writes down
//! what the process itself can know, in one file and one line on stderr:
//! the time, the window as last seen, the last times round the loop, and
//! what every thread of the process is doing at that moment, read from
//! `/proc/self/task` (the system call each waits in, on which file, and
//! the words on the main thread's stack that point into code: a rough
//! chain of the libraries it waits through). When the loop goes on, the
//! file says after how long.
//!
//! It only reads: nothing is signalled, ended or woken, so a healthy game
//! is not touched by it. A window that is hidden (minimised, on another
//! desktop) makes no pictures by design, and its loop still goes round:
//! that is told through [`Watch::seen`] and is no report. Nothing is
//! expected either before the loop has gone round a few times, or after
//! [`Watch::rest`] (the flight was left; a map is loading).

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU32, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

/// How long is too long, and where to say so.
#[derive(Clone, Debug)]
pub struct Plan {
    /// A loop that has stood, or made no picture, for this long is written down.
    pub after: Duration,
    /// Between one look and the next.
    pub every: Duration,
    /// Times round the loop before anything is expected of it.
    pub warm: u32,
    /// Where the reports go (`freeze-<time>.txt`); `None` for stderr alone.
    pub folder: Option<PathBuf>,
    /// The most reports of one run of the game.
    pub most: u32,
    /// Whether stderr is told too.
    pub say: bool,
}

impl Plan {
    /// For the game. Five seconds is longer than any hitch of a flight
    /// (the worst seen, a first pass over a new map's shaders, is under
    /// two), and short enough that the threads are still where they stuck.
    pub fn game(folder: Option<PathBuf>) -> Self {
        Self {
            after: Duration::from_secs(5),
            every: Duration::from_millis(250),
            warm: 30,
            folder,
            most: 5,
            say: true,
        }
    }
}

/// How many of the last times round the loop are kept.
const KEPT: usize = 32;

/// The watch being kept; [`Watch::stand_down`] ends it.
pub struct Watch {
    shared: Arc<Shared>,
    thread: JoinHandle<()>,
}

struct Shared {
    began: Instant,
    over: Mutex<bool>,
    changed: Condvar,
    /// When the loop last went round and when it last made a picture, µs
    /// since `began`.
    beat: AtomicU64,
    frame: AtomicU64,
    /// Times round since the last rest, counted up to the plan's `warm`.
    beats: AtomicU32,
    resting: AtomicBool,
    visible: AtomicBool,
    /// When the window was last looked at, µs since `began`.
    seen: AtomicU64,
    /// The thread that goes round the loop, by the kernel's id (0: unknown).
    main: AtomicI32,
    /// The last times round, µs each, and how many were ever put there.
    gaps: [AtomicU32; KEPT],
    put: AtomicUsize,
    about: Mutex<String>,
    reports: AtomicU32,
    latest: Mutex<Option<PathBuf>>,
}

impl Shared {
    fn now(&self) -> u64 {
        self.began.elapsed().as_micros() as u64
    }
}

impl Watch {
    /// Start watching. Nothing is expected until the loop has told of
    /// itself `plan.warm` times. `None` if no thread could be started.
    pub fn start(plan: Plan) -> Option<Self> {
        let shared = Arc::new(Shared {
            began: Instant::now(),
            over: Mutex::new(false),
            changed: Condvar::new(),
            beat: AtomicU64::new(0),
            frame: AtomicU64::new(0),
            beats: AtomicU32::new(0),
            resting: AtomicBool::new(true),
            visible: AtomicBool::new(true),
            seen: AtomicU64::new(0),
            main: AtomicI32::new(0),
            gaps: std::array::from_fn(|_| AtomicU32::new(0)),
            put: AtomicUsize::new(0),
            about: Mutex::new(String::new()),
            reports: AtomicU32::new(0),
            latest: Mutex::new(None),
        });
        let theirs = shared.clone();
        let thread = std::thread::Builder::new().name("polot-freeze".into()).spawn(move || keep(&plan, &theirs)).ok()?;
        Some(Self { shared, thread })
    }

    /// The main loop has gone round once more; `drew`: and has made a
    /// picture since the last time. For the loop's own thread to call, every
    /// time round: a few atomic stores.
    pub fn beat(&self, drew: bool) {
        let shared = &*self.shared;
        let now = shared.now();
        let before = shared.beat.swap(now, Ordering::Relaxed);
        if shared.resting.swap(false, Ordering::Relaxed) {
            // The first time round after a rest: what went before does not count.
            shared.beats.store(0, Ordering::Relaxed);
            shared.frame.store(now, Ordering::Relaxed);
            shared.main.store(this_thread(), Ordering::Relaxed);
        } else {
            let at = shared.put.fetch_add(1, Ordering::Relaxed);
            shared.gaps[at % KEPT].store((now - before).min(u32::MAX as u64) as u32, Ordering::Relaxed);
        }
        if drew {
            shared.frame.store(now, Ordering::Relaxed);
        }
        if shared.beats.load(Ordering::Relaxed) < u32::MAX {
            shared.beats.fetch_add(1, Ordering::Relaxed);
        }
    }

    /// How the window stands, as the loop's thread sees it: whether it can
    /// be drawn to at all (a hidden window cannot, and none of its missing
    /// pictures is a fault), and a line about it for the report (display
    /// driver, window mode, vsync). To be told now and then, not every
    /// time round.
    pub fn seen(&self, visible: bool, about: &str) {
        let shared = &*self.shared;
        let now = shared.now();
        if shared.visible.swap(visible, Ordering::Relaxed) != visible {
            // Shown again, the window is given the whole time for its next picture.
            shared.frame.store(now, Ordering::Relaxed);
        }
        shared.seen.store(now, Ordering::Relaxed);
        let mut line = shared.about.lock().unwrap();
        if *line != about {
            *line = about.to_string();
        }
    }

    /// Nothing is expected of the loop until it next tells of itself: the
    /// flight was left, or something long is about to be done on purpose.
    pub fn rest(&self) {
        self.shared.resting.store(true, Ordering::Relaxed);
    }

    /// How many reports have been written.
    pub fn reports(&self) -> u32 {
        self.shared.reports.load(Ordering::Relaxed)
    }

    /// The latest report's file, if one was written to a file.
    pub fn latest(&self) -> Option<PathBuf> {
        self.shared.latest.lock().unwrap().clone()
    }

    /// End the watch and wait for its thread.
    pub fn stand_down(self) {
        *self.shared.over.lock().unwrap() = true;
        self.shared.changed.notify_all();
        let _ = self.thread.join();
    }
}

/// What is wrong, if anything: the loop stands, or it goes round without
/// a picture though its window can be drawn to.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Fault {
    Stands,
    Blank,
}

fn fault(plan: &Plan, shared: &Shared, now: u64) -> Option<Fault> {
    let after = plan.after.as_micros() as u64;
    if now.saturating_sub(shared.beat.load(Ordering::Relaxed)) >= after {
        Some(Fault::Stands)
    } else if shared.visible.load(Ordering::Relaxed) && now.saturating_sub(shared.frame.load(Ordering::Relaxed)) >= after {
        Some(Fault::Blank)
    } else {
        None
    }
}

fn keep(plan: &Plan, shared: &Shared) {
    // The fault being written about: when it was first seen, and its file.
    let mut open: Option<(u64, Option<PathBuf>)> = None;
    loop {
        let over = shared.over.lock().unwrap();
        let (over, _) = shared.changed.wait_timeout_while(over, plan.every, |over| !*over).unwrap();
        if *over {
            break;
        }
        drop(over);
        if shared.resting.load(Ordering::Relaxed) {
            open = None;
            continue;
        }
        let now = shared.now();
        let found = fault(plan, shared, now);
        match (&open, found) {
            (None, Some(kind)) => {
                if shared.beats.load(Ordering::Relaxed) < plan.warm || shared.reports.load(Ordering::Relaxed) >= plan.most {
                    continue;
                }
                let text = report(shared, kind, now);
                let file = plan.folder.as_ref().and_then(|folder| write(folder, &text));
                shared.reports.fetch_add(1, Ordering::Relaxed);
                if plan.say {
                    let first = text.lines().nth(2).unwrap_or_default();
                    let main = text.lines().find(|line| line.starts_with("main thread")).unwrap_or_default();
                    match &file {
                        Some(file) => eprintln!(
                            "POLOT: {first}; {main}. What is known was written to {} (POLOT_FREEZE_WATCH=off turns this watch off).",
                            file.display()
                        ),
                        None => eprintln!("POLOT: {first} (POLOT_FREEZE_WATCH=off turns this watch off).\n{text}"),
                    }
                }
                *shared.latest.lock().unwrap() = file.clone();
                open = Some((now, file));
            }
            (Some((since, file)), None) => {
                let took = (now - since) as f64 / 1e6 + plan.after.as_secs_f64();
                let line = format!(
                    "\nit went on: about {took:.1} s after it had stopped the loop goes round again{}\n",
                    if shared.visible.load(Ordering::Relaxed) {
                        " and pictures are made"
                    } else {
                        "; its window cannot be drawn to at this moment (hidden, or not yet shown again)"
                    }
                );
                if let Some(file) = file {
                    use std::io::Write;
                    if let Ok(mut file) = std::fs::OpenOptions::new().append(true).open(file) {
                        let _ = file.write_all(line.as_bytes());
                    }
                }
                if plan.say {
                    eprintln!("POLOT: the picture goes on, about {took:.1} s after it had stopped.");
                }
                open = None;
            }
            _ => {}
        }
    }
}

fn write(folder: &std::path::Path, text: &str) -> Option<PathBuf> {
    std::fs::create_dir_all(folder).ok()?;
    let unix = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).ok()?.as_secs();
    let stamp: String = utc(unix).chars().filter(|c| c.is_ascii_digit()).collect();
    let file = folder.join(format!("freeze-{}-{}.txt", &stamp[..8], &stamp[8..14]));
    std::fs::write(&file, text).ok()?;
    Some(file)
}

/// The report: a heading, the time, what is wrong in one line (the third),
/// and all that is known.
fn report(shared: &Shared, kind: Fault, now: u64) -> String {
    let unix = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    let since = |then: u64| now.saturating_sub(then) as f64 / 1e6;
    let (beat, frame) = (shared.beat.load(Ordering::Relaxed), shared.frame.load(Ordering::Relaxed));
    let mut text = format!("POLOT freeze report\nwhen: {} (unix {unix})\n", utc(unix));
    text += &match kind {
        Fault::Stands => format!(
            "the main loop has not gone round for {:.1} s (its last picture: {:.1} s ago)\n",
            since(beat),
            since(frame)
        ),
        Fault::Blank => format!(
            "the main loop goes round (last {:.0} ms ago) but has made no picture for {:.1} s, though its window can be drawn to\n",
            since(beat) * 1e3,
            since(frame)
        ),
    };
    text += &format!(
        "window, as seen {:.1} s before the loop last went round: {}\n",
        beat.saturating_sub(shared.seen.load(Ordering::Relaxed)) as f64 / 1e6,
        shared.about.lock().unwrap()
    );
    let put = shared.put.load(Ordering::Relaxed);
    let gaps: Vec<String> = (put.saturating_sub(KEPT)..put)
        .map(|at| format!("{:.1}", shared.gaps[at % KEPT].load(Ordering::Relaxed) as f64 / 1e3))
        .collect();
    text += &format!("the last times round the loop, ms, the newest last: {}\n", gaps.join(" "));
    text += &threads(shared.main.load(Ordering::Relaxed));
    text
}

/// `2026-12-28 14:03:22 UTC` for seconds since 1970.
fn utc(unix: u64) -> String {
    let (days, rest) = (unix / 86_400, unix % 86_400);
    // Days to a date, by the usual count from 1 March of year 0.
    let z = days as i64 + 719_468;
    let era = z.div_euclid(146_097);
    let day_of_era = z.rem_euclid(146_097);
    let year_of_era = (day_of_era - day_of_era / 1_460 + day_of_era / 36_524 - day_of_era / 146_096) / 365;
    let day_of_year = day_of_era - (365 * year_of_era + year_of_era / 4 - year_of_era / 100);
    let m = (5 * day_of_year + 2) / 153;
    let day = day_of_year - (153 * m + 2) / 5 + 1;
    let month = if m < 10 { m + 3 } else { m - 9 };
    let year = year_of_era + era * 400 + i64::from(month <= 2);
    format!("{year:04}-{month:02}-{day:02} {:02}:{:02}:{:02} UTC", rest / 3600, rest / 60 % 60, rest % 60)
}

#[cfg(target_os = "linux")]
fn this_thread() -> i32 {
    // SAFETY: asks only for the calling thread's id.
    unsafe { libc::gettid() }
}

#[cfg(not(target_os = "linux"))]
fn this_thread() -> i32 {
    0
}

#[cfg(not(target_os = "linux"))]
fn threads(_main: i32) -> String {
    "what the threads are doing cannot be read on this system\n".into()
}

/// What every thread of this process is doing, the loop's first.
#[cfg(target_os = "linux")]
fn threads(main: i32) -> String {
    let mut text = String::new();
    if main != 0 {
        let (state, call, stack) = linux::thread(main);
        text += &format!("main thread {main}: {state}, {call}\n");
        let chain = stack.map(linux::code_on_stack).unwrap_or_default();
        if !chain.is_empty() {
            text += "words on its stack that point into code, the innermost first (a rough chain of calls as file+offset; old ones may be among them):\n";
            for place in chain {
                text += &format!("  {place}\n");
            }
        }
    }
    text += "all threads (id, name, state, what it is in):\n";
    let mut ids: Vec<i32> = std::fs::read_dir("/proc/self/task")
        .map(|tasks| tasks.flatten().filter_map(|task| task.file_name().to_str()?.parse().ok()).collect())
        .unwrap_or_default();
    ids.sort_unstable();
    for id in ids {
        let name = std::fs::read_to_string(format!("/proc/self/task/{id}/comm")).unwrap_or_default();
        let (state, call, _) = linux::thread(id);
        text += &format!("  {id} {:<15} {state}, {call}\n", name.trim_end());
    }
    text
}

#[cfg(target_os = "linux")]
mod linux {
    /// A thread of this process: its state, the system call it is in, in
    /// words, and its stack pointer if the kernel gave one.
    pub(super) fn thread(id: i32) -> (String, String, Option<u64>) {
        let read = |what: &str| std::fs::read_to_string(format!("/proc/self/task/{id}/{what}")).unwrap_or_default();
        // "pid (name) S ...": the name may hold spaces and brackets.
        let stat = read("stat");
        let state = match stat.rsplit(')').next().and_then(|rest| rest.trim_start().chars().next()) {
            Some('R') => "running".to_string(),
            Some('S') => "sleeping".to_string(),
            Some('D') => "waiting, not to be woken".to_string(),
            Some(other) => format!("state {other}"),
            None => "gone".to_string(),
        };
        let wait = read("wchan");
        let wait = wait.trim();
        let line = read("syscall");
        let (mut call, stack) = call(line.trim());
        if !wait.is_empty() && wait != "0" {
            call += &format!(" [kernel: {wait}]");
        }
        (state, call, stack)
    }

    fn file(fd: u64) -> String {
        match std::fs::read_link(format!("/proc/self/fd/{fd}")) {
            Ok(to) => format!("{fd} ({})", to.display()),
            Err(_) => format!("{fd}"),
        }
    }

    /// Bytes of this process's own memory, read as another's would be: a
    /// bad address is an error, not a crash.
    fn memory(at: u64, into: &mut [u8]) -> bool {
        let here = libc::iovec { iov_base: into.as_mut_ptr().cast(), iov_len: into.len() };
        let there = libc::iovec { iov_base: at as *mut libc::c_void, iov_len: into.len() };
        // SAFETY: copies into `into`, whose length is given; the kernel
        // checks the address it copies from.
        unsafe { libc::process_vm_readv(libc::getpid(), &here, 1, &there, 1, 0) == into.len() as isize }
    }

    fn polled(fds: u64, count: u64) -> String {
        let mut names = Vec::new();
        for i in 0..count.min(8) {
            let mut one = [0u8; 8];
            if !memory(fds + 8 * i, &mut one) {
                break;
            }
            names.push(file(i32::from_ne_bytes([one[0], one[1], one[2], one[3]]).max(0) as u64));
        }
        if count > 8 {
            names.push(format!("and {} more", count - 8));
        }
        names.join(", ")
    }

    /// The kernel's line for a thread's system call (`/proc/.../syscall`:
    /// its number, six arguments, stack pointer and program counter; or
    /// `running`; or `-1` and the two pointers for a thread held outside
    /// any call), in words, and the stack pointer.
    pub(super) fn call(line: &str) -> (String, Option<u64>) {
        let words: Vec<&str> = line.split_whitespace().collect();
        let hex = |at: usize| words.get(at).and_then(|word| u64::from_str_radix(word.trim_start_matches("0x"), 16).ok());
        let Some(number) = words.first().and_then(|word| word.parse::<i64>().ok()) else {
            return (if line.is_empty() { "unknown".into() } else { format!("{line} (not in a system call)") }, None);
        };
        if number < 0 {
            return ("stopped outside any system call".into(), hex(1));
        }
        let stack = hex(7);
        let a = |at: usize| hex(at + 1).unwrap_or(0);
        let text = match number {
            n if n == libc::SYS_poll => format!(
                "in poll() on {} {}",
                polled(a(0), a(1)),
                if a(2) as u32 == u32::MAX { "for ever".to_string() } else { format!("for at most {} ms", a(2) as u32) }
            ),
            n if n == libc::SYS_ppoll => {
                format!("in ppoll() on {} {}", polled(a(0), a(1)), if a(2) == 0 { "for ever" } else { "for a set time" })
            }
            n if n == libc::SYS_ioctl => {
                let request = a(1) as u32;
                let what = match request & 0xffff {
                    0x64c3 | 0x64ca => " (DRM: waits for a sync object, a picture's turn on the screen)",
                    r if r >> 8 == 0x64 => " (DRM)",
                    r if r >> 8 == 0x46 => " (NVIDIA)",
                    _ => "",
                };
                format!("in ioctl() on {}, request 0x{request:x}{what}", file(a(0)))
            }
            n if n == libc::SYS_futex => {
                format!("in futex() (waits for another thread: a lock, a condition or a thread's end), word at 0x{:x}", a(0))
            }
            n if n == libc::SYS_nanosleep || n == libc::SYS_clock_nanosleep => "in nanosleep() (sleeps for a set time)".into(),
            n if n == libc::SYS_epoll_wait || n == libc::SYS_epoll_pwait => {
                format!("in epoll_wait() on {} {}", file(a(0)), if a(3) as u32 == u32::MAX { "for ever" } else { "for a set time" })
            }
            n if n == libc::SYS_read => format!("in read() of {}", file(a(0))),
            n if n == libc::SYS_recvmsg || n == libc::SYS_recvfrom => format!("in recv() from {}", file(a(0))),
            n if n == libc::SYS_select || n == libc::SYS_pselect6 => "in select()".into(),
            n if n == libc::SYS_wait4 || n == libc::SYS_waitid => "in wait() for a child process".into(),
            n if n == libc::SYS_rt_sigtimedwait => "in sigtimedwait()".into(),
            n if n == libc::SYS_accept || n == libc::SYS_accept4 => format!("in accept() on {}", file(a(0))),
            n => format!("in system call {n}"),
        };
        (text, stack)
    }

    /// The words on a stack, from its top, that point into code of a file
    /// mapped into this process, as `file+0xoffset` (the offset in the
    /// file, which `addr2line` or `gdb`'s `info symbol` can name). Return
    /// addresses of the calls in progress are among them, innermost first;
    /// so may be older ones the stack still holds. At most 48, and 32 KiB
    /// of stack.
    pub(super) fn code_on_stack(top: u64) -> Vec<String> {
        // (from, to, offset of `from` in the file, the file's name)
        let mut code: Vec<(u64, u64, u64, String)> = Vec::new();
        for line in std::fs::read_to_string("/proc/self/maps").unwrap_or_default().lines() {
            let mut words = line.split_whitespace();
            let (Some(range), Some(rights), Some(offset), _, _, Some(path)) =
                (words.next(), words.next(), words.next(), words.next(), words.next(), words.next())
            else {
                continue;
            };
            if !rights.contains('x') || !path.starts_with('/') {
                continue;
            }
            let Some((from, to)) = range.split_once('-') else { continue };
            let number = |text: &str| u64::from_str_radix(text, 16).ok();
            if let (Some(from), Some(to), Some(offset)) = (number(from), number(to), number(offset)) {
                code.push((from, to, offset, path.rsplit('/').next().unwrap_or(path).to_string()));
            }
        }
        let mut found: Vec<String> = Vec::new();
        let mut page = [0u8; 4096];
        'stack: for i in 0..8 {
            if !memory((top & !7) + 4096 * i, &mut page) {
                break;
            }
            for word in page.as_chunks::<8>().0 {
                let word = u64::from_ne_bytes(*word);
                if let Some((from, _, offset, name)) = code.iter().find(|(from, to, ..)| (*from..*to).contains(&word)) {
                    let place = format!("{name}+0x{:x}", word - from + offset);
                    if found.last() != Some(&place) {
                        found.push(place);
                        if found.len() == 48 {
                            break 'stack;
                        }
                    }
                }
            }
        }
        found
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plan(folder: Option<PathBuf>) -> Plan {
        Plan {
            after: Duration::from_millis(300),
            every: Duration::from_millis(20),
            warm: 5,
            folder,
            most: 2,
            say: false,
        }
    }

    fn folder(name: &str) -> PathBuf {
        let folder = std::env::temp_dir().join(format!("polot-freeze-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&folder);
        folder
    }

    /// Go round the loop for `time`, a picture every time round or none.
    fn go_round(watch: &Watch, time: Duration, drew: bool) {
        let began = Instant::now();
        while began.elapsed() < time {
            watch.beat(drew);
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    fn within(limit: Duration, what: &str, mut done: impl FnMut() -> bool) {
        let began = Instant::now();
        while !done() {
            assert!(began.elapsed() < limit, "{what}");
            std::thread::sleep(Duration::from_millis(5));
        }
    }

    #[test]
    fn a_loop_that_goes_round_with_pictures_is_left_alone() {
        let folder = folder("healthy");
        let watch = Watch::start(plan(Some(folder.clone()))).unwrap();
        watch.seen(true, "a window");
        go_round(&watch, Duration::from_millis(900), true);
        assert_eq!(watch.reports(), 0);
        assert!(!folder.exists(), "nothing is written, not even the folder");
        watch.stand_down();
    }

    #[test]
    fn a_loop_that_stops_is_written_down_and_so_is_its_going_on() {
        let folder = folder("stands");
        let watch = Watch::start(plan(Some(folder.clone()))).unwrap();
        watch.seen(true, "driver X11, window 640x360 windowed, vsync off");
        go_round(&watch, Duration::from_millis(100), true);
        // The loop's thread now waits on a socket nobody writes to, as the
        // game's has been seen to.
        let mut pair = [0; 2];
        #[cfg(target_os = "linux")]
        {
            assert_eq!(unsafe { libc::socketpair(libc::AF_UNIX, libc::SOCK_STREAM, 0, pair.as_mut_ptr()) }, 0);
            let mut fd = libc::pollfd { fd: pair[0], events: libc::POLLIN, revents: 0 };
            unsafe { libc::poll(&mut fd, 1, 800) };
        }
        #[cfg(not(target_os = "linux"))]
        std::thread::sleep(Duration::from_millis(800));
        assert_eq!(watch.reports(), 1);
        let file = watch.latest().expect("a file");
        let text = std::fs::read_to_string(&file).unwrap();
        assert!(text.starts_with("POLOT freeze report\nwhen: 20"), "{text}");
        assert!(text.contains("the main loop has not gone round for 0."), "{text}");
        assert!(text.contains("driver X11, window 640x360 windowed, vsync off"), "{text}");
        assert!(text.contains("the last times round the loop, ms, the newest last: "), "{text}");
        #[cfg(target_os = "linux")]
        {
            let main = text.lines().find(|line| line.starts_with("main thread")).expect("the main thread's line");
            assert!(main.contains("sleeping, in poll() on") && main.contains("socket:") && main.contains("for at most 800 ms"), "{text}");
            assert!(text.contains("polot-freeze"), "the watch's own thread is among the threads: {text}");
            // The test program's own code is on the stack of its waiting thread.
            let program = std::env::current_exe().unwrap().file_name().unwrap().to_string_lossy().into_owned();
            assert!(text.contains(&format!("  {program}+0x")), "{text}");
            unsafe {
                libc::close(pair[0]);
                libc::close(pair[1]);
            }
        }
        // One stop, one report, however long it lasts; and its end is told.
        go_round(&watch, Duration::from_millis(200), true);
        within(Duration::from_secs(5), "its going on was not written", || {
            std::fs::read_to_string(&file).unwrap().contains("it went on: about 0.")
        });
        assert_eq!(watch.reports(), 1);
        watch.stand_down();
        let _ = std::fs::remove_dir_all(&folder);
    }

    #[test]
    fn a_hidden_window_without_pictures_is_no_fault_and_a_shown_one_is() {
        let watch = Watch::start(plan(None)).unwrap();
        watch.seen(true, "shown");
        go_round(&watch, Duration::from_millis(100), true);
        // Hidden: the loop goes round and nothing is drawn, as Godot does it.
        watch.seen(false, "minimised");
        go_round(&watch, Duration::from_millis(700), false);
        assert_eq!(watch.reports(), 0);
        // Shown again, it has the whole time for its first picture...
        watch.seen(true, "shown");
        go_round(&watch, Duration::from_millis(150), false);
        assert_eq!(watch.reports(), 0);
        go_round(&watch, Duration::from_millis(100), true);
        // ...and a shown window that gets none is the fault.
        go_round(&watch, Duration::from_millis(600), false);
        assert_eq!(watch.reports(), 1);
        watch.stand_down();
    }

    #[test]
    fn nothing_is_expected_of_a_loop_at_rest_or_one_that_has_hardly_begun() {
        let watch = Watch::start(plan(None)).unwrap();
        // Never told of: at rest from the start.
        std::thread::sleep(Duration::from_millis(500));
        assert_eq!(watch.reports(), 0);
        // Three times round and then a long wait: a map being loaded.
        for _ in 0..3 {
            watch.beat(true);
        }
        std::thread::sleep(Duration::from_millis(500));
        assert_eq!(watch.reports(), 0);
        // In flight, then left: the loop's silence afterwards is not a fault.
        go_round(&watch, Duration::from_millis(100), true);
        watch.rest();
        std::thread::sleep(Duration::from_millis(500));
        assert_eq!(watch.reports(), 0);
        // The next flight is watched again, from its first time round.
        go_round(&watch, Duration::from_millis(100), true);
        std::thread::sleep(Duration::from_millis(500));
        assert_eq!(watch.reports(), 1);
        watch.stand_down();
    }

    #[test]
    fn a_run_writes_only_so_many_reports() {
        let watch = Watch::start(plan(None)).unwrap();
        for _ in 0..4 {
            go_round(&watch, Duration::from_millis(100), true);
            std::thread::sleep(Duration::from_millis(450));
        }
        assert_eq!(watch.reports(), 2);
        watch.stand_down();
    }

    #[test]
    fn the_time_is_written_as_a_date() {
        assert_eq!(utc(0), "1970-01-01 00:00:00 UTC");
        assert_eq!(utc(951_782_400), "2000-02-29 00:00:00 UTC");
        assert_eq!(utc(1_798_466_602), "2026-12-28 14:03:22 UTC");
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn the_kernels_line_for_a_call_is_put_in_words() {
        let (text, stack) = linux::call("7 0x7ffc00000000 0x1 0xffffffff 0x0 0x0 0x0 0x7ffc12345678 0x7f0000001234");
        assert!(text.starts_with("in poll() on ") && text.ends_with("for ever"), "{text}");
        assert_eq!(stack, Some(0x7ffc_1234_5678));
        let (text, _) = linux::call("16 0x7fffffff 0xc02864ca 0x0 0x0 0x0 0x0 0x7ffc12345678 0x7f0000001234");
        assert!(text.contains("request 0xc02864ca (DRM: waits for a sync object"), "{text}");
        let (text, _) = linux::call("230 0x1 0x0 0x0 0x0 0x0 0x0 0x7ffc12345678 0x7f0000001234");
        assert_eq!(text, "in nanosleep() (sleeps for a set time)");
        assert_eq!(linux::call("running"), ("running (not in a system call)".to_string(), None));
        assert_eq!(linux::call("-1 0x7ffc12345678 0x7f0000001234"), ("stopped outside any system call".to_string(), Some(0x7ffc_1234_5678)));
        assert_eq!(linux::call("").0, "unknown");
    }
}
