//! Sticks over the air: a radio receiver wired to a flight controller that
//! is plugged into this computer by USB, so that the radio itself needs no
//! cable.
//!
//! The flight controller is only a bridge. Betaflight's command line has
//! `serialpassthrough`, which joins the USB port straight to one of the
//! board's UARTs until the board is next powered up; nothing is saved on it.
//! This asks for the UART the receiver is on and then reads the receiver's
//! own stream: CRSF, the protocol of ExpressLRS and Crossfire receivers.
//! That gives every channel at the receiver's full 11 bits and at the rate
//! the radio link runs at, which the flight controller's USB joystick mode
//! (8 bits) and its MSP reply (100 a second at best) do not.
//!
//! A board in passthrough is in its command line mode and will not arm, so
//! an aircraft it is fitted to stays still.
//!
//! `POLOT_RECEIVER` chooses the port: a path, `off`, or (the default)
//! the first Betaflight board found under `/dev/serial/by-id`.
//!
//! A receiver that has never met the radio has to be bound to it once. With
//! `POLOT_RECEIVER_BIND=1` the receiver is told to go into its bind mode
//! as soon as the bridge is up (an ExpressLRS receiver then blinks twice,
//! pauses, and so on); then choose Bind in the radio's ExpressLRS script.
//! The receiver remembers the radio from then on.

use std::ffi::CString;
use std::os::fd::RawFd;
use std::path::PathBuf;
use std::sync::{Arc, Weak};
use std::thread;
use std::time::{Duration, Instant};

use crate::input::InputHub;

/// Baud rate of a CRSF receiver's UART.
const BAUD: u32 = 420_000;
/// A link that has sent no sticks for this long has failed.
const LINK_TIMEOUT: Duration = Duration::from_millis(300);
/// Frame types.
const RC_CHANNELS: u8 = 0x16;
const LINK_STATISTICS: u8 = 0x14;
/// "Go into bind mode", addressed to the receiver from the flight
/// controller: the frame Betaflight's own `bind_rx` sends. A command frame
/// carries a second checksum of its own (polynomial 0xBA) before the usual.
const BIND: [u8; 9] = [0xC8, 0x07, 0x32, 0xEC, 0xC8, 0x10, 0x01, 0x9E, 0xE8];
/// CRSF channel values at 988, 1500 and 2012 microseconds.
const TICKS_MID: f32 = 992.0;
const TICKS_HALF: f32 = 819.5;

pub fn spawn(hub: &Arc<InputHub>) {
    let choice = std::env::var("POLOT_RECEIVER").unwrap_or_default();
    if choice == "off" {
        return;
    }
    let hub = Arc::downgrade(hub);
    let thread = thread::Builder::new()
        .name("polot-receiver".into())
        .spawn(move || {
            crate::sched::make_responsive();
            while hub.strong_count() > 0 && !crate::readers_stopping() {
                let found = if choice.is_empty() || choice == "auto" {
                    find_board()
                } else {
                    Some(PathBuf::from(&choice))
                };
                if let Some(path) = found {
                    if let Some(port) = Port::open(&path) {
                        read(port, &hub);
                    }
                }
                crate::reader_nap(Duration::from_secs(1));
            }
        })
        .expect("spawn receiver thread");
    crate::keep_reader(thread);
}

/// Whether a board that could have a receiver on it is plugged in and the
/// receiver is not switched off (`POLOT_RECEIVER=off`).
pub fn board_present() -> bool {
    match std::env::var("POLOT_RECEIVER").as_deref() {
        Ok("off") => false,
        Ok("") | Ok("auto") | Err(_) => find_board().is_some(),
        Ok(path) => std::path::Path::new(path).exists(),
    }
}

/// The first flight controller running Betaflight that is plugged in.
fn find_board() -> Option<PathBuf> {
    let mut found: Vec<PathBuf> = std::fs::read_dir("/dev/serial/by-id")
        .ok()?
        .filter_map(|e| e.ok())
        .map(|e| e.path())
        .filter(|p| {
            p.file_name()
                .and_then(|n| n.to_str())
                .is_some_and(|n| n.to_lowercase().contains("betaflight"))
        })
        .collect();
    found.sort();
    found.into_iter().next()
}

/// A serial port opened raw. Reads give up after a fifth of a second.
struct Port {
    fd: RawFd,
}

impl Port {
    fn open(path: &std::path::Path) -> Option<Port> {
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
            tio.c_cc[libc::VTIME] = 2;
            libc::tcsetattr(fd, libc::TCSANOW, &tio);
            libc::tcflush(fd, libc::TCIOFLUSH);
            Some(Port { fd })
        }
    }

    /// Bytes read into `buf`: none if nothing came in time, `None` if the
    /// port is gone.
    fn read(&self, buf: &mut [u8]) -> Option<usize> {
        // SAFETY: `buf` is valid for `buf.len()` bytes.
        let n = unsafe { libc::read(self.fd, buf.as_mut_ptr().cast(), buf.len()) };
        if n < 0 {
            let again = std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted;
            return again.then_some(0);
        }
        Some(n as usize)
    }

    fn write(&self, bytes: &[u8]) {
        // SAFETY: `bytes` is valid for `bytes.len()` bytes.
        unsafe {
            libc::write(self.fd, bytes.as_ptr().cast(), bytes.len());
        }
    }

    /// Everything that arrives within `wait`.
    fn gather(&self, wait: Duration) -> Vec<u8> {
        let until = Instant::now() + wait;
        let mut out = Vec::new();
        let mut buf = [0u8; 512];
        while Instant::now() < until {
            match self.read(&mut buf) {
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

/// Put the board into passthrough to its receiver, unless it already is.
/// False if it did not answer as a Betaflight command line does.
fn bridge(port: &Port) -> bool {
    port.write(b"#");
    let hello = port.gather(Duration::from_millis(500));
    if contains_frame(&hello) {
        // Still in passthrough from an earlier run.
        return true;
    }
    if !String::from_utf8_lossy(&hello).contains("CLI") {
        // Perhaps already in its command line, where "#" only starts a
        // comment: finish the line and look for the prompt.
        port.write(b"\r\n");
        let prompt = port.gather(Duration::from_millis(400));
        if !String::from_utf8_lossy(&prompt).contains("# ") {
            return false;
        }
    }
    port.write(b"serial\r\n");
    let ports = String::from_utf8_lossy(&port.gather(Duration::from_millis(500))).into_owned();
    let uart = receiver_uart(&ports).unwrap_or(0);
    port.write(format!("serialpassthrough {uart} {BAUD}\r\n").as_bytes());
    // Its answer ("Forwarding, power cycle to exit") comes first.
    port.gather(Duration::from_millis(200));
    true
}

/// From the output of Betaflight's `serial` command, the identifier of the
/// port whose function includes the serial receiver (64).
fn receiver_uart(listing: &str) -> Option<u32> {
    listing.lines().find_map(|line| {
        let mut words = line.split_whitespace();
        if words.next()? != "serial" {
            return None;
        }
        let id: u32 = words.next()?.parse().ok()?;
        let function: u32 = words.next()?.parse().ok()?;
        (function & 64 != 0).then_some(id)
    })
}

fn read(port: Port, hub: &Weak<InputHub>) {
    if !bridge(&port) {
        return;
    }
    if std::env::var_os("POLOT_RECEIVER_BIND").is_some_and(|v| v != "0") {
        // More than once: a single frame has been seen to go unheeded.
        for _ in 0..3 {
            port.write(&BIND);
            thread::sleep(Duration::from_millis(150));
        }
        eprintln!("polot: receiver told to go into bind mode; now choose Bind on the radio");
    }
    let mut parser = Parser::default();
    let mut buf = [0u8; 256];
    let mut last_sticks: Option<Instant> = None;
    let mut arm_channel = None;
    let mut hold_channel = None;
    let mut quality = 0u8;
    let mut named_quality = None;
    loop {
        if crate::readers_stopping() {
            return;
        }
        let Some(hub) = hub.upgrade() else { return };
        let Some(n) = port.read(&mut buf) else {
            if last_sticks.is_some() {
                hub.set_device(None);
            }
            return;
        };
        parser.feed(&buf[..n], |kind, payload| match kind {
            RC_CHANNELS => {
                let map = hub.map();
                if !map.takes_receiver() {
                    // A gamepad or a radio's USB joystick has been chosen:
                    // the receiver is heard but not flown with.
                    if last_sticks.take().is_some() {
                        hub.set_device(None);
                        named_quality = None;
                        arm_channel = None;
                        hold_channel = None;
                    }
                } else if let Some(ch) = channels(payload) {
                    last_sticks = Some(Instant::now());
                    let stick = |i: usize| {
                        ch.get(i)
                            .map_or(0.0, |&t| ((t as f32 - TICKS_MID) / TICKS_HALF).clamp(-1.0, 1.0))
                    };
                    hub.set_raw((0..ch.len()).map(stick), 0);
                    let on = if map.custom {
                        // The pilot's own mapping, the channels as its axes.
                        let [throttle, roll, pitch, yaw] = map.sticks(stick);
                        hub.set_sticks(throttle, roll, pitch, yaw);
                        map.arm_axis(stick).unwrap_or(false)
                    } else {
                        // AETR, as a radio's USB joystick has them.
                        hub.set_sticks((stick(2) + 1.0) * 0.5, stick(0), stick(1), stick(3));
                        stick(4) > 0.0
                    };
                    if arm_channel != Some(on) {
                        arm_channel = Some(on);
                        hub.set_arm_switch(on);
                    }
                    let hold = if map.custom { map.hold_axis(stick) } else { None };
                    if let Some(on) = hold.filter(|&on| hold_channel != Some(on)) {
                        hold_channel = Some(on);
                        hub.set_throttle_hold(on);
                    }
                }
            }
            LINK_STATISTICS => {
                if let Some(&lq) = payload.get(2) {
                    quality = lq;
                }
            }
            _ => {}
        });
        match last_sticks {
            Some(at) if at.elapsed() > LINK_TIMEOUT => {
                // The radio is off or out of range: failsafe.
                hub.set_device(None);
                last_sticks = None;
                named_quality = None;
                arm_channel = None;
                hold_channel = None;
            }
            Some(_) if named_quality != Some(quality / 10) => {
                named_quality = Some(quality / 10);
                hub.set_device(Some(format!("radio receiver over USB bridge (link {quality}%)")));
            }
            _ => {}
        }
    }
}

/// Is there a whole valid CRSF frame somewhere in `bytes`?
fn contains_frame(bytes: &[u8]) -> bool {
    let mut seen = false;
    Parser::default().feed(bytes, |_, _| seen = true);
    seen
}

/// Sixteen 11-bit channels, packed low bits first.
fn channels(payload: &[u8]) -> Option<[u16; 16]> {
    if payload.len() < 22 {
        return None;
    }
    let mut out = [0u16; 16];
    let mut bits = 0u32;
    let mut held = 0u32;
    let mut next = 0;
    for &byte in &payload[..22] {
        held |= (byte as u32) << bits;
        bits += 8;
        while bits >= 11 && next < 16 {
            out[next] = (held & 0x7FF) as u16;
            held >>= 11;
            bits -= 11;
            next += 1;
        }
    }
    Some(out)
}

/// CRC-8 with polynomial 0xD5, as CRSF uses.
fn crc8(bytes: &[u8]) -> u8 {
    let mut crc = 0u8;
    for &b in bytes {
        crc ^= b;
        for _ in 0..8 {
            crc = if crc & 0x80 != 0 { (crc << 1) ^ 0xD5 } else { crc << 1 };
        }
    }
    crc
}

/// Finds frames in a stream that may start anywhere and may hold rubbish:
/// `[address] [length] [type] [payload ...] [crc]`, where the length counts
/// from the type to the crc and the crc covers the type and payload.
#[derive(Default)]
struct Parser {
    pending: Vec<u8>,
}

impl Parser {
    fn feed(&mut self, bytes: &[u8], mut frame: impl FnMut(u8, &[u8])) {
        self.pending.extend_from_slice(bytes);
        let mut at = 0;
        while self.pending.len() - at >= 4 {
            let length = self.pending[at + 1] as usize;
            let known = matches!(self.pending[at], 0xC8 | 0xEA | 0xEE | 0xEC);
            if !known || !(2..=62).contains(&length) {
                at += 1;
                continue;
            }
            if self.pending.len() - at < length + 2 {
                break;
            }
            let body = &self.pending[at + 2..at + 1 + length];
            if crc8(body) == self.pending[at + 1 + length] {
                frame(body[0], &body[1..]);
                at += length + 2;
            } else {
                at += 1;
            }
        }
        self.pending.drain(..at);
        if self.pending.len() > 512 {
            self.pending.clear();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pack(ch: [u16; 16]) -> Vec<u8> {
        let mut out = Vec::new();
        let (mut held, mut bits) = (0u32, 0u32);
        for v in ch {
            held |= (v as u32) << bits;
            bits += 11;
            while bits >= 8 {
                out.push(held as u8);
                held >>= 8;
                bits -= 8;
            }
        }
        out
    }

    fn frame(kind: u8, payload: &[u8]) -> Vec<u8> {
        let mut body = vec![kind];
        body.extend_from_slice(payload);
        let mut out = vec![0xC8, body.len() as u8 + 1];
        out.extend_from_slice(&body);
        out.push(crc8(&body));
        out
    }

    #[test]
    fn the_bind_command_carries_both_its_checksums() {
        let mut inner = 0u8;
        for &b in &BIND[2..7] {
            inner ^= b;
            for _ in 0..8 {
                inner = if inner & 0x80 != 0 { (inner << 1) ^ 0xBA } else { inner << 1 };
            }
        }
        assert_eq!(inner, BIND[7]);
        assert_eq!(crc8(&BIND[2..8]), BIND[8]);
        assert_eq!(BIND[1] as usize, BIND.len() - 2);
    }

    #[test]
    fn crc_is_the_dvb_s2_one() {
        assert_eq!(crc8(b"123456789"), 0xBC);
    }

    #[test]
    fn channels_come_back_as_packed() {
        let mut sent = [992u16; 16];
        sent[0] = 172;
        sent[2] = 1811;
        sent[4] = 1792;
        sent[15] = 5;
        assert_eq!(channels(&pack(sent)), Some(sent));
        assert_eq!(pack([992; 16]).len(), 22);
    }

    #[test]
    fn frames_are_found_among_rubbish_and_across_reads() {
        let mut stream = vec![0x00, 0xC8, 0xFF, 0x12];
        stream.extend(frame(RC_CHANNELS, &pack([992; 16])));
        stream.extend([0xC8, 0x05, 0x01, 0x02, 0x03, 0x04, 0x99]); // bad crc
        stream.extend(frame(LINK_STATISTICS, &[40, 41, 100, 9, 0, 3, 1, 50, 100, 8]));
        let mut seen = Vec::new();
        let mut parser = Parser::default();
        // A few bytes at a time, as a serial port delivers them.
        for piece in stream.chunks(5) {
            parser.feed(piece, |kind, payload| seen.push((kind, payload.len())));
        }
        assert_eq!(seen, vec![(RC_CHANNELS, 22), (LINK_STATISTICS, 10)]);
    }

    #[test]
    fn the_receiver_port_is_read_from_the_serial_listing() {
        let listing = "serial\r\nserial 20 1 115200 57600 0 115200\r\nserial 0 64 115200 57600 0 115200\r\nserial 1 0 115200 57600 0 115200\r\n# ";
        assert_eq!(receiver_uart(listing), Some(0));
        assert_eq!(receiver_uart("serial 20 1 115200 57600 0 115200\r\n"), None);
    }
}
