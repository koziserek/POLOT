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
//! That is for ordinary Betaflight, on Linux. A board with the sim's
//! hardware-in-the-loop build is read through that instead, on every system
//! (`betaflight_hitl::pass_sticks`): it answers each of the sim's frames
//! with its receiver's channels, whatever kind of receiver it has, and needs
//! no unplugging to go over to flying the craft itself.
//!
//! No board is touched unasked: one that is only plugged in is never
//! opened. The pilot chooses the receiver as the device to fly with on the
//! start screen, and there which board if there are several (remembered by
//! the board's serial number, not by its port); only then is that board
//! bridged. `POLOT_RECEIVER` names a port outright (a path), or is `off`.
//!
//! A receiver that has never met the radio has to be bound to it once. With
//! `POLOT_RECEIVER_BIND=1` the receiver is told to go into its bind mode
//! as soon as the bridge is up (an ExpressLRS receiver then blinks twice,
//! pauses, and so on); then choose Bind in the radio's ExpressLRS script.
//! The receiver remembers the radio from then on.

use std::path::PathBuf;
use std::sync::{Arc, Mutex, Weak};
use std::thread;
use std::time::{Duration, Instant};

use crate::input::{InputHub, InputMap, ReceiverSwitches, RECEIVER, RECEIVER_FLYING};
use crate::serial::Port;
use crate::usb_ports::Board;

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
                // A port named outright is used as asked; otherwise only
                // what the system says is a Betaflight board is looked at.
                let named = !(choice.is_empty() || choice == "auto");
                let found = if named {
                    vec![Board { path: PathBuf::from(&choice), id: String::new(), label: choice.clone() }]
                } else {
                    crate::serial::boards()
                };
                for board in found {
                    let path = board.path.clone();
                    note_board(&board);
                    // Only opened, and only then written to, if the pilot
                    // has chosen to fly with it: a board that is merely
                    // plugged in (to charge, to be set up) is left alone.
                    let wanted = hub.upgrade().is_some_and(|h| wanted(&h.map(), &path));
                    let asked_for = named && cfg!(target_os = "linux") && !crate::betaflight_hitl::is_known(&path);
                    if !wanted && !asked_for {
                        continue;
                    }
                    // Held while the port is open: hardware in the loop waits
                    // for it before taking the board over.
                    let lock = crate::serial::board_lock(&path);
                    let _held = lock.lock().unwrap();
                    // Not a board the sim is flying (hardware in the loop).
                    if !crate::betaflight_hitl::is_taken(&path) {
                        if let Some(port) = Port::open(&path, Duration::from_millis(200)) {
                            read(port, &path, &hub);
                        }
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
        Ok("") | Ok("auto") | Err(_) => !crate::serial::betaflight_boards().is_empty(),
        Ok(path) => std::path::Path::new(path).exists(),
    }
}

/// The boards plugged in whose receiver could be flown with, for the pilot
/// to choose among: none with the receiver switched off or a port named
/// outright (`POLOT_RECEIVER`).
pub fn boards() -> Vec<Board> {
    match std::env::var("POLOT_RECEIVER").as_deref() {
        Ok("") | Ok("auto") | Err(_) => crate::serial::boards(),
        _ => Vec::new(),
    }
}

/// What each port looked at is known by (`Board::id`): empty for one the
/// pilot named outright.
static IDS: Mutex<Vec<(PathBuf, String)>> = Mutex::new(Vec::new());

fn note_board(board: &Board) {
    let mut ids = IDS.lock().unwrap();
    ids.retain(|(path, _)| path != &board.path);
    ids.push((board.path.clone(), board.id.clone()));
}

/// Whether the receiver of the board on `path` may be flown with: only if
/// the pilot has chosen the receiver as the device, and this board if one
/// is named (`InputMap::receiver_board`), or the board is one the pilot has
/// flown the craft with (a hardware-in-the-loop build, found to be one when
/// it was started) and no other device is chosen. Until then nothing is
/// sent to it, on any system: a board that is only plugged in is not ours.
pub(crate) fn wanted(map: &InputMap, path: &std::path::Path) -> bool {
    let ids = IDS.lock().unwrap();
    let id = ids.iter().find(|(p, _)| p == path).map_or("", |(_, id)| id.as_str());
    may_fly_with(map, crate::betaflight_hitl::is_known(path), id)
}

/// `flown`: whether the board has flown the craft for this pilot. `id`:
/// what the board is known by, empty if the pilot named its port outright.
fn may_fly_with(map: &InputMap, flown: bool, id: &str) -> bool {
    let this_one = map.receiver_board.is_empty() || id.is_empty() || map.receiver_board == id;
    this_one && (map.device == RECEIVER || (flown && map.takes_receiver()))
}

/// How a board's receiver is to be read.
#[derive(Debug, PartialEq)]
enum Way {
    /// Joined to the USB port: its own stream.
    Bridge,
    /// Through the hardware-in-the-loop build's answers.
    HardwareInTheLoop,
    /// Likewise, once it has restarted: it is a build that can fly a real
    /// craft, and is set up to, its motors live.
    AfterRestart,
}

/// Put the board into passthrough to its receiver, unless it already is.
/// A hardware-in-the-loop build is left as it is. `None` if it did not
/// answer as either does.
fn bridge(port: &Port, path: &std::path::Path) -> Option<Way> {
    // A hardware-in-the-loop build answers this (and nothing changes on it);
    // any other Betaflight answers with an error.
    port.write(&crate::betaflight_hitl::probe());
    let answer = port.gather(Duration::from_millis(200));
    if contains_frame(&answer) {
        // Still in passthrough from an earlier run.
        return Some(Way::Bridge);
    }
    if let Some(flying) = crate::betaflight_hitl::answers_as_hitl(&answer) {
        crate::betaflight_hitl::mark_known(path);
        return Some(if flying { Way::AfterRestart } else { Way::HardwareInTheLoop });
    }
    // Nothing is typed at a board known to be one that was slow to answer,
    // nor, where the system does not name Betaflight boards as such, at
    // what may be no flight controller at all.
    if crate::betaflight_hitl::is_known(path) || !cfg!(target_os = "linux") {
        return None;
    }
    port.write(b"#");
    let hello = port.gather(Duration::from_millis(500));
    if contains_frame(&hello) {
        // Still in passthrough from an earlier run.
        return Some(Way::Bridge);
    }
    if !String::from_utf8_lossy(&hello).contains("CLI") {
        // Perhaps already in its command line, where "#" only starts a
        // comment: finish the line and look for the prompt.
        port.write(b"\r\n");
        let prompt = port.gather(Duration::from_millis(400));
        if !String::from_utf8_lossy(&prompt).contains("# ") {
            return None;
        }
    }
    port.write(b"serial\r\n");
    let ports = String::from_utf8_lossy(&port.gather(Duration::from_millis(500))).into_owned();
    let uart = receiver_uart(&ports).unwrap_or_else(|| "0".to_string());
    port.write(format!("serialpassthrough {uart} {BAUD}\r\n").as_bytes());
    // Its answer ("Forwarding, power cycle to exit") comes first.
    port.gather(Duration::from_millis(200));
    Some(Way::Bridge)
}

/// From the output of Betaflight's `serial` command, the receiver's port as
/// `serialpassthrough` takes it: up to 4.5, the identifier of the port whose
/// function includes the serial receiver (64), from lines such as
/// `serial 0 64 115200 57600 0 115200`; in newer ones (2026.12) its name, from
/// the line `set rx_uart = UART1` (ports are assigned by setting there).
fn receiver_uart(listing: &str) -> Option<String> {
    listing.lines().find_map(|line| {
        let mut words = line.split_whitespace();
        match words.next()? {
            "serial" => {
                let id: u32 = words.next()?.parse().ok()?;
                let function: u32 = words.next()?.parse().ok()?;
                (function & 64 != 0).then(|| id.to_string())
            }
            "set" => {
                (words.next()? == "rx_uart" && words.next()? == "=").then_some(())?;
                let name = words.next()?;
                (name != "NONE").then(|| name.to_string())
            }
            _ => None,
        }
    })
}

fn read(port: Port, path: &std::path::Path, hub: &Weak<InputHub>) {
    match bridge(&port, path) {
        Some(Way::Bridge) => {}
        Some(Way::HardwareInTheLoop) => return crate::betaflight_hitl::pass_sticks(&port, path, hub),
        Some(Way::AfterRestart) => {
            // Only for a pilot who may fly with it. Its port goes and comes
            // back, and is then found again.
            if hub.upgrade().is_some_and(|h| wanted(&h.map(), path)) {
                crate::betaflight_hitl::restart(&port);
            }
            return;
        }
        None => return,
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
    let mut switches = ReceiverSwitches::default();
    let mut quality = 0u8;
    let mut named_quality = None;
    loop {
        if crate::readers_stopping() || crate::betaflight_hitl::is_taken(path) {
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
                        switches = ReceiverSwitches::default();
                    }
                } else if let Some(ch) = channels(payload) {
                    last_sticks = Some(Instant::now());
                    let sticks = ch.map(|t| ((t as f32 - TICKS_MID) / TICKS_HALF).clamp(-1.0, 1.0));
                    switches.fly(&hub, &map, &sticks);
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
                switches = ReceiverSwitches::default();
            }
            Some(_) if named_quality != Some(quality / 10) => {
                named_quality = Some(quality / 10);
                hub.set_device(Some(format!("{RECEIVER_FLYING} (link {quality}%)")));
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

    /// The reading loop against a board played by the test on a
    /// pseudoterminal.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_board_pulled_out_ends_the_reading_so_that_it_is_looked_for_again() {
        use std::io::Write;
        let (board, ports_end, path) = crate::serial::test_pty();
        let port = Port::open(&path, Duration::from_millis(200)).unwrap();
        drop(ports_end);
        let hub = Arc::new(InputHub::default());
        let reader = thread::spawn({
            let (hub, path) = (Arc::downgrade(&hub), path.clone());
            move || read(port, &path, &hub)
        });
        // In passthrough already: the receiver's frames, the sticks centred.
        let mut board = std::fs::File::from(board);
        let sticks = frame(RC_CHANNELS, &pack([992; 16]));
        let until = Instant::now() + Duration::from_secs(3);
        while hub.device().is_none() {
            assert!(Instant::now() < until, "the sticks never came");
            board.write_all(&sticks).unwrap();
            thread::sleep(Duration::from_millis(4));
        }
        // Pulled out while the reader is busy with bytes: from then on the
        // port reads as nothing, at once.
        board.write_all(&sticks.repeat(60)).unwrap();
        drop(board);
        let until = Instant::now() + Duration::from_secs(1);
        while !reader.is_finished() {
            assert!(Instant::now() < until, "the reader goes on reading a port that is gone");
            thread::sleep(Duration::from_millis(10));
        }
        reader.join().unwrap();
        // Failsafe, and the device free for another.
        assert_eq!(hub.device(), None);
    }

    #[test]
    fn a_board_is_left_alone_until_the_pilot_chooses_it() {
        let named = |device: &str, board: &str| InputMap {
            device: device.into(),
            receiver_board: board.into(),
            ..InputMap::default()
        };
        // Whichever device is found: no board that is merely plugged in,
        // only one the pilot has flown the craft with.
        assert!(!may_fly_with(&named("", ""), false, "usb-Betaflight_A"));
        assert!(may_fly_with(&named("", ""), true, "usb-Betaflight_A"));
        // The receiver chosen: the board named, and no other, even one
        // that has flown; with none named, whichever is found.
        assert!(may_fly_with(&named(RECEIVER, "usb-Betaflight_A"), false, "usb-Betaflight_A"));
        assert!(!may_fly_with(&named(RECEIVER, "usb-Betaflight_A"), false, "usb-Betaflight_B"));
        assert!(!may_fly_with(&named(RECEIVER, "usb-Betaflight_A"), true, "usb-Betaflight_B"));
        assert!(may_fly_with(&named(RECEIVER, ""), false, "usb-Betaflight_B"));
        // A port the pilot named outright is the one asked for.
        assert!(may_fly_with(&named(RECEIVER, "usb-Betaflight_A"), false, ""));
        // Another device chosen: no board at all.
        assert!(!may_fly_with(&named("Some Radio", ""), true, "usb-Betaflight_A"));
    }

    #[test]
    fn a_board_noted_is_wanted_by_what_it_is_known_by() {
        let board = |path: &str, id: &str| Board { path: path.into(), id: id.into(), label: String::new() };
        note_board(&board("/dev/polot-test-a", "A"));
        note_board(&board("/dev/polot-test-b", "B"));
        let map = InputMap { device: RECEIVER.into(), receiver_board: "B".into(), ..InputMap::default() };
        assert!(!wanted(&map, std::path::Path::new("/dev/polot-test-a")));
        assert!(wanted(&map, std::path::Path::new("/dev/polot-test-b")));
        // Plugged in elsewhere, the same board is still the one.
        note_board(&board("/dev/polot-test-a", "B"));
        assert!(wanted(&map, std::path::Path::new("/dev/polot-test-a")));
        assert!(!wanted(&InputMap::default(), std::path::Path::new("/dev/polot-test-a")), "unasked");
    }

    #[test]
    fn the_receiver_port_is_read_from_the_serial_listing() {
        let listing = "serial\r\nserial 20 1 115200 57600 0 115200\r\nserial 0 64 115200 57600 0 115200\r\nserial 1 0 115200 57600 0 115200\r\n# ";
        assert_eq!(receiver_uart(listing).as_deref(), Some("0"));
        assert_eq!(receiver_uart("serial 20 1 115200 57600 0 115200\r\n"), None);
        // 2026.12.
        let listing = "serial\r\nset msp_1_uart = VCP\r\nset rx_uart = UART1\r\n# ";
        assert_eq!(receiver_uart(listing).as_deref(), Some("UART1"));
        assert_eq!(receiver_uart("set rx_uart = NONE\r\n"), None);
    }
}
