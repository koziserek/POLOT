//! A flight controller's USB serial port, opened raw: for the radio
//! receiver bridged through it (`crsf_input`) and for hardware in the loop
//! (`betaflight_hitl`). Linux only for now.

use std::ffi::CString;
use std::os::fd::RawFd;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

/// The flight controllers running Betaflight that are plugged in, in a
/// steady order.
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

/// A serial port opened raw.
pub(crate) struct Port {
    fd: RawFd,
}

impl Port {
    /// Opened with reads that give up after `wait` (to a tenth of a
    /// second; nothing: they never wait).
    pub(crate) fn open(path: &Path, wait: Duration) -> Option<Port> {
        let c_path = CString::new(path.to_str()?).ok()?;
        // SAFETY: plain syscalls with a valid path and a fully initialised
        // termios; every failure is checked.
        unsafe {
            let fd = libc::open(c_path.as_ptr(), libc::O_RDWR | libc::O_NOCTTY | libc::O_CLOEXEC);
            if fd < 0 {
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
            libc::tcsetattr(fd, libc::TCSANOW, &tio);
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
        // SAFETY: `bytes` is valid for `bytes.len()` bytes.
        unsafe { libc::write(self.fd, bytes.as_ptr().cast(), bytes.len()) >= 0 }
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
            libc::close(self.fd);
        }
    }
}
