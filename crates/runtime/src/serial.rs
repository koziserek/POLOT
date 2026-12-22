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
        Some(n as usize)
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
