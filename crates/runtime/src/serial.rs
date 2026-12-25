//! A flight controller's USB serial port, opened raw: for the radio
//! receiver bridged through it (`crsf_input`) and for hardware in the loop
//! (`betaflight_hitl`, on a Mac too). `serial_windows.rs` is the Windows one.

use std::collections::HashMap;
use std::ffi::CString;
use std::os::fd::RawFd;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

/// One lock for each board, held by whoever has its port open (the
/// receiver bridge while it reads, hardware in the loop while it opens it),
/// so that a board changes hands only once the last holder has let go.
pub(crate) fn board_lock(path: &Path) -> Arc<Mutex<()>> {
    static LOCKS: Mutex<Option<HashMap<PathBuf, Arc<Mutex<()>>>>> = Mutex::new(None);
    LOCKS
        .lock()
        .unwrap()
        .get_or_insert_with(HashMap::new)
        .entry(path.to_owned())
        .or_default()
        .clone()
}

/// The flight controllers running Betaflight that are plugged in, in a
/// steady order.
#[cfg(target_os = "linux")]
pub(crate) fn betaflight_boards() -> Vec<PathBuf> {
    let mut found: Vec<PathBuf> = std::fs::read_dir("/dev/serial/by-id")
        .map(|dir| {
            dir.filter_map(|e| e.ok())
                .map(|e| e.path())
                .filter(|p| {
                    p.file_name()
                        .and_then(|n| n.to_str())
                        .is_some_and(|n| n.to_lowercase().contains("betaflight"))
                })
                .collect()
        })
        .unwrap_or_default();
    found.sort();
    found
}

/// The USB serial devices plugged in, in a steady order: a flight controller
/// is one of them, but macOS does not say which by name (whoever opens one
/// asks it). The `cu` devices, which open without waiting for a carrier.
#[cfg(target_os = "macos")]
pub(crate) fn betaflight_boards() -> Vec<PathBuf> {
    let mut found: Vec<PathBuf> = std::fs::read_dir("/dev")
        .map(|dir| {
            dir.filter_map(|e| e.ok())
                .map(|e| e.path())
                .filter(|p| p.file_name().and_then(|n| n.to_str()).is_some_and(|n| n.starts_with("cu.usbmodem")))
                .collect()
        })
        .unwrap_or_default();
    found.sort();
    found
}

/// A serial port opened raw.
pub(crate) struct Port {
    fd: RawFd,
}

impl Port {
    /// Opened with reads that give up after `wait` (to a tenth of a
    /// second; nothing: they never wait).
    pub(crate) fn open(path: &Path, wait: Duration) -> Option<Port> {
        Self::open_with(path, wait, false)
    }

    /// Opened for a loop that must never be held up: reads and writes
    /// never wait (a write the port cannot take yet takes what it can), and
    /// no one else can open it meanwhile.
    pub(crate) fn open_exclusive(path: &Path) -> Option<Port> {
        Self::open_with(path, Duration::ZERO, true)
    }

    fn open_with(path: &Path, wait: Duration, exclusive: bool) -> Option<Port> {
        let c_path = CString::new(path.to_str()?).ok()?;
        // SAFETY: plain syscalls with a valid path and a fully initialised
        // termios; every failure is checked.
        unsafe {
            let flags = libc::O_RDWR | libc::O_NOCTTY | libc::O_CLOEXEC | if exclusive { libc::O_NONBLOCK } else { 0 };
            let fd = libc::open(c_path.as_ptr(), flags);
            if fd < 0 {
                return None;
            }
            if exclusive && libc::ioctl(fd, libc::TIOCEXCL as _) != 0 {
                libc::close(fd);
                return None;
            }
            let mut tio: libc::termios = std::mem::zeroed();
            if libc::tcgetattr(fd, &mut tio) != 0 {
                libc::close(fd);
                return None;
            }
            libc::cfmakeraw(&mut tio);
            tio.c_cflag |= libc::CLOCAL | libc::CREAD;
            tio.c_cc[libc::VMIN] = 0;
            tio.c_cc[libc::VTIME] = (wait.as_millis() / 100).min(255) as u8;
            if libc::tcsetattr(fd, libc::TCSANOW, &tio) != 0 {
                libc::close(fd);
                return None;
            }
            libc::tcflush(fd, libc::TCIOFLUSH);
            Some(Port { fd })
        }
    }

    /// Bytes read into `buf`: none if nothing came in time, `None` if the
    /// port is gone.
    pub(crate) fn read(&self, buf: &mut [u8]) -> Option<usize> {
        // SAFETY: `buf` is valid for `buf.len()` bytes.
        let n = unsafe { libc::read(self.fd, buf.as_mut_ptr().cast(), buf.len()) };
        if n < 0 {
            let again = matches!(
                std::io::Error::last_os_error().kind(),
                std::io::ErrorKind::Interrupted | std::io::ErrorKind::WouldBlock
            );
            return again.then_some(0);
        }
        // An unplugged port reads as nothing, at once and for ever, on
        // Linux: told apart from one that is only silent.
        if n == 0 && self.hung_up() {
            return None;
        }
        Some(n as usize)
    }

    /// Whether the port has been hung up: its device is gone.
    #[cfg(target_os = "linux")]
    fn hung_up(&self) -> bool {
        let mut fd = libc::pollfd { fd: self.fd, events: 0, revents: 0 };
        // SAFETY: one valid pollfd; never waits.
        let known = unsafe { libc::poll(&mut fd, 1, 0) } > 0;
        known && fd.revents & (libc::POLLHUP | libc::POLLERR | libc::POLLNVAL) != 0
    }

    /// (A Mac fails the read of a port that is gone.)
    #[cfg(not(target_os = "linux"))]
    fn hung_up(&self) -> bool {
        false
    }

    /// False if the port is gone.
    pub(crate) fn write(&self, bytes: &[u8]) -> bool {
        self.write_some(bytes).is_some()
    }

    /// How many of `bytes` the port took (on a port that never waits,
    /// perhaps fewer than all, or none); `None` if it is gone.
    pub(crate) fn write_some(&self, bytes: &[u8]) -> Option<usize> {
        // SAFETY: `bytes` is valid for `bytes.len()` bytes.
        let n = unsafe { libc::write(self.fd, bytes.as_ptr().cast(), bytes.len()) };
        if n < 0 {
            let again = matches!(
                std::io::Error::last_os_error().kind(),
                std::io::ErrorKind::Interrupted | std::io::ErrorKind::WouldBlock
            );
            return again.then_some(0);
        }
        Some(n as usize)
    }

    /// Whether something comes to be read within `limit` (to the
    /// microsecond: `ppoll`, where a port's own read timeout is rounded to
    /// tenths of a second).
    #[cfg(target_os = "macos")]
    pub(crate) fn wait_readable(&self, limit: Duration) -> bool {
        // No `ppoll` there: `select` takes microseconds, for descriptors
        // that fit its set.
        if self.fd as usize >= libc::FD_SETSIZE {
            return false;
        }
        let mut timeout = libc::timeval { tv_sec: limit.as_secs() as _, tv_usec: limit.subsec_micros() as _ };
        // SAFETY: a set initialised here, with a descriptor that fits it,
        // and a valid timeout.
        unsafe {
            let mut set: libc::fd_set = std::mem::zeroed();
            libc::FD_ZERO(&mut set);
            libc::FD_SET(self.fd, &mut set);
            libc::select(self.fd + 1, &mut set, std::ptr::null_mut(), std::ptr::null_mut(), &mut timeout) > 0
        }
    }

    /// Whether something comes to be read within `limit` (to the
    /// microsecond: `ppoll`, where a port's own read timeout is rounded to
    /// tenths of a second).
    #[cfg(target_os = "linux")]
    pub(crate) fn wait_readable(&self, limit: Duration) -> bool {
        let mut fd = libc::pollfd { fd: self.fd, events: libc::POLLIN, revents: 0 };
        let timeout = libc::timespec { tv_sec: limit.as_secs() as _, tv_nsec: limit.subsec_nanos() as _ };
        // SAFETY: one valid pollfd and a valid timeout, no signal mask.
        unsafe { libc::ppoll(&mut fd, 1, &timeout, std::ptr::null()) > 0 }
    }

    /// Everything that arrives within `wait`.
    pub(crate) fn gather(&self, wait: Duration) -> Vec<u8> {
        let until = Instant::now() + wait;
        let mut out = Vec::new();
        let mut buf = [0u8; 512];
        while Instant::now() < until {
            match self.read(&mut buf) {
                // A port whose reads never wait: not a busy spin.
                Some(0) => std::thread::sleep(Duration::from_micros(500)),
                Some(n) => out.extend_from_slice(&buf[..n]),
                None => break,
            }
        }
        out
    }
}

impl Drop for Port {
    fn drop(&mut self) {
        // SAFETY: the descriptor is ours and is closed once.
        unsafe {
            // Others may open it again (a port that outlives its last
            // closing, as a pseudoterminal does, would stay shut to them).
            libc::ioctl(self.fd, libc::TIOCNXCL as _);
            libc::close(self.fd);
        }
    }
}

/// A pseudoterminal for a test to play the board on: its end, the port's
/// end (to keep open or not), and the port's path. Neither end is passed on
/// to a process another test starts meanwhile, which would keep the
/// pseudoterminal alive after the test has hung it up.
#[cfg(all(test, target_os = "linux"))]
pub(crate) fn test_pty() -> (std::os::fd::OwnedFd, std::os::fd::OwnedFd, PathBuf) {
    use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
    let mut name = [0 as libc::c_char; 128];
    // SAFETY: plain syscalls, each checked; the name has room; both
    // descriptors are the caller's from then on.
    unsafe {
        let ours = libc::posix_openpt(libc::O_RDWR | libc::O_NOCTTY | libc::O_CLOEXEC);
        assert!(ours >= 0);
        let ours = OwnedFd::from_raw_fd(ours);
        assert_eq!(libc::grantpt(ours.as_raw_fd()), 0);
        assert_eq!(libc::unlockpt(ours.as_raw_fd()), 0);
        assert_eq!(libc::ptsname_r(ours.as_raw_fd(), name.as_mut_ptr(), name.len()), 0);
        let theirs = libc::open(name.as_ptr(), libc::O_RDWR | libc::O_NOCTTY | libc::O_CLOEXEC);
        assert!(theirs >= 0);
        let path = PathBuf::from(std::ffi::CStr::from_ptr(name.as_ptr()).to_str().unwrap());
        (ours, OwnedFd::from_raw_fd(theirs), path)
    }
}

#[cfg(all(test, target_os = "linux"))]
mod tests {
    use super::*;

    #[test]
    fn a_port_that_is_unplugged_reads_as_gone_and_a_silent_one_does_not() {
        let (board, ports_end, path) = test_pty();
        let port = Port::open(&path, Duration::from_millis(100)).unwrap();
        let mut buf = [0u8; 64];
        // Silent: nothing, after its wait.
        let asked = Instant::now();
        assert_eq!(port.read(&mut buf), Some(0));
        assert!(asked.elapsed() > Duration::from_millis(50));
        // Hung up, as a USB port is when its cable is pulled.
        drop(board);
        drop(ports_end);
        assert_eq!(port.read(&mut buf), None);
        assert_eq!(port.read(&mut buf), None, "and stays gone");
        assert!(!port.write(b"x"));
        // Nor is one opened never to wait taken for gone while it is there.
        let (_board, _ports_end, path) = test_pty();
        let port = Port::open_exclusive(&path).unwrap();
        assert_eq!(port.read(&mut buf), Some(0));
    }
}
