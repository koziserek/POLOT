//! Just enough MAVLink to talk to PX4 and ArduPilot: frames of either
//! version read, version 2 frames written, and what a firmware says of
//! itself in its `HEARTBEAT` (armed, flight mode) and `STATUSTEXT` (why it
//! will not arm).

use std::io;
use std::net::{SocketAddr, UdpSocket};
use std::time::{Duration, Instant};

use polot_core::FcStatus;

pub const HEARTBEAT: u32 = 0;
pub const STATUSTEXT: u32 = 253;
pub const COMMAND_LONG: u32 = 76;
pub const MISSION_COUNT: u32 = 44;
pub const MISSION_REQUEST: u32 = 40;
pub const MISSION_REQUEST_INT: u32 = 51;
pub const MISSION_ITEM_INT: u32 = 73;
pub const MISSION_ACK: u32 = 47;

/// Each message's checksum seed ("CRC extra"), from its definition.
pub fn crc_extra(id: u32) -> u8 {
    match id {
        HEARTBEAT => 50,
        STATUSTEXT => 83,
        COMMAND_LONG => 152,
        MISSION_COUNT => 221,
        MISSION_REQUEST => 230,
        MISSION_REQUEST_INT => 196,
        MISSION_ITEM_INT => 38,
        MISSION_ACK => 153,
        _ => 0,
    }
}

/// `MAV_MODE_FLAG_SAFETY_ARMED` in a heartbeat's base mode.
pub const MODE_FLAG_ARMED: u8 = 128;
/// `MAV_AUTOPILOT_INVALID`: a heartbeat from something that is no autopilot.
const AUTOPILOT_INVALID: u8 = 8;
/// `MAV_SEVERITY_WARNING`: this and anything graver is kept as a warning.
const SEVERITY_WARNING: u8 = 4;

/// MAVLink's checksum (CRC-16/MCRF4XX), carried on from `crc`.
pub fn checksum(data: &[u8], mut crc: u16) -> u16 {
    for &byte in data {
        let mut tmp = byte ^ (crc & 0xFF) as u8;
        tmp ^= tmp << 4;
        crc = (crc >> 8) ^ ((tmp as u16) << 8) ^ ((tmp as u16) << 3) ^ ((tmp as u16) >> 4);
    }
    crc
}

/// One MAVLink 2 frame from `system`, `component`.
pub fn frame(system: u8, component: u8, sequence: u8, id: u32, extra: u8, payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(12 + payload.len());
    out.extend_from_slice(&[0xFD, payload.len() as u8, 0, 0, sequence, system, component]);
    out.extend_from_slice(&id.to_le_bytes()[..3]);
    out.extend_from_slice(payload);
    let crc = checksum(&[extra], checksum(&out[1..], 0xFFFF));
    out.extend_from_slice(&crc.to_le_bytes());
    out
}

/// A whole frame as read: who sent it, which message, its payload.
#[derive(Clone, Copy, Debug)]
pub struct Frame<'a> {
    pub system: u8,
    pub component: u8,
    pub id: u32,
    pub payload: &'a [u8],
}

/// The next whole MAVLink frame (of either version) in `data` from `at`,
/// and where the one after it starts. `None` when what is left is not a
/// whole frame yet.
pub fn next_frame(data: &[u8], mut at: usize) -> Option<(Frame<'_>, usize)> {
    // Anything that is not the start of a frame is skipped.
    while at < data.len() && data[at] != 0xFD && data[at] != 0xFE {
        at += 1;
    }
    let rest = &data[at..];
    if rest.len() < 8 {
        return None;
    }
    let length = rest[1] as usize;
    let (header, id, signed, system, component) = if rest[0] == 0xFD {
        if rest.len() < 10 {
            return None;
        }
        let id = u32::from_le_bytes([rest[7], rest[8], rest[9], 0]);
        (10, id, rest[2] & 1 != 0, rest[5], rest[6])
    } else {
        (6, rest[5] as u32, false, rest[3], rest[4])
    };
    let whole = header + length + 2 + if signed { 13 } else { 0 };
    if rest.len() < whole {
        return None;
    }
    let frame = Frame { system, component, id, payload: &rest[header..header + length] };
    Some((frame, at + whole))
}

/// Byte `i` of a payload; MAVLink 2 cuts the zeros off the end.
fn byte(payload: &[u8], i: usize) -> u8 {
    payload.get(i).copied().unwrap_or(0)
}

/// A heartbeat's say: (armed, custom mode), if it is an autopilot's.
pub fn heartbeat(f: &Frame) -> Option<(bool, u32)> {
    if f.id != HEARTBEAT || byte(f.payload, 5) == AUTOPILOT_INVALID {
        return None;
    }
    let p = |i| byte(f.payload, i);
    let custom = u32::from_le_bytes([p(0), p(1), p(2), p(3)]);
    Some((p(6) & MODE_FLAG_ARMED != 0, custom))
}

/// One status text, or one piece of a longer one.
#[derive(Clone, Debug, PartialEq)]
pub struct Text {
    pub severity: u8,
    pub words: String,
    /// The same for every piece of one text longer than 50 bytes, 0 for a
    /// text in one piece; and which piece this is.
    pub id: u16,
    pub piece: u8,
}

pub fn statustext(f: &Frame) -> Option<Text> {
    if f.id != STATUSTEXT {
        return None;
    }
    let text = f.payload.get(1..51.min(f.payload.len())).unwrap_or(&[]);
    let end = text.iter().position(|&b| b == 0).unwrap_or(text.len());
    Some(Text {
        severity: byte(f.payload, 0),
        words: String::from_utf8_lossy(&text[..end]).to_string(),
        id: u16::from_le_bytes([byte(f.payload, 51), byte(f.payload, 52)]),
        piece: byte(f.payload, 53),
    })
}

/// PX4's name for its mode: its main mode in the third byte of the custom
/// mode, the sub-mode of an automatic one in the fourth.
pub fn px4_mode(custom: u32) -> &'static str {
    let (main, sub) = ((custom >> 16) & 0xFF, (custom >> 24) & 0xFF);
    match (main, sub) {
        (1, _) => "MANUAL",
        (2, _) => "ALTITUDE",
        (3, 1) => "ORBIT",
        (3, _) => "POSITION",
        (4, 1) => "READY",
        (4, 2) => "TAKEOFF",
        (4, 3) => "HOLD",
        (4, 4) => "MISSION",
        (4, 5) => "RETURN",
        (4, 6) => "LAND",
        (4, 8) => "FOLLOW",
        (4, 9) => "PRECISION LAND",
        (4, _) => "AUTO",
        (5, _) => "ACRO",
        (6, _) => "OFFBOARD",
        (7, _) => "STABILIZED",
        (8, _) => "RATTITUDE",
        _ => "",
    }
}

/// ArduCopter's or ArduPlane's name for its mode number.
pub fn ardupilot_mode(custom: u32, plane: bool) -> &'static str {
    if plane {
        return match custom {
            0 => "MANUAL",
            1 => "CIRCLE",
            2 => "STABILIZE",
            3 => "TRAINING",
            4 => "ACRO",
            5 => "FBWA",
            6 => "FBWB",
            7 => "CRUISE",
            8 => "AUTOTUNE",
            10 => "AUTO",
            11 => "RTL",
            12 => "LOITER",
            13 => "TAKEOFF",
            15 => "GUIDED",
            _ => "",
        };
    }
    match custom {
        0 => "STABILIZE",
        1 => "ACRO",
        2 => "ALT_HOLD",
        3 => "AUTO",
        4 => "GUIDED",
        5 => "LOITER",
        6 => "RTL",
        7 => "CIRCLE",
        9 => "LAND",
        11 => "DRIFT",
        13 => "SPORT",
        14 => "FLIP",
        15 => "AUTOTUNE",
        16 => "POSHOLD",
        17 => "BRAKE",
        18 => "THROW",
        20 => "GUIDED_NOGPS",
        21 => "SMART_RTL",
        23 => "FOLLOW",
        24 => "ZIGZAG",
        27 => "AUTO_RTL",
        28 => "TURTLE",
        _ => "",
    }
}

/// Which firmware a [`Watch`] listens to, for the names of its modes.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Autopilot {
    Px4,
    ArduPilot { plane: bool },
}

/// Listens on a UDP port of its own to what a firmware tells a ground
/// station of itself, and keeps the latest of it. Read it every so often
/// from the sim's thread: it never waits.
pub struct Watch {
    socket: UdpSocket,
    autopilot: Autopilot,
    status: FcStatus,
    /// Where the firmware sends from, and when we last told it we are
    /// here: PX4 and ArduPilot only send their warnings to a link a ground
    /// station has spoken on lately.
    firmware: Option<SocketAddr>,
    greeted: Option<Instant>,
    /// The long text whose pieces are being put together.
    kept_text: Option<u16>,
    sequence: u8,
    buf: Vec<u8>,
}

impl Watch {
    pub fn bind(port: u16, autopilot: Autopilot) -> io::Result<Self> {
        let socket = UdpSocket::bind(("127.0.0.1", port))?;
        socket.set_nonblocking(true)?;
        Ok(Self {
            socket,
            autopilot,
            status: FcStatus::default(),
            firmware: None,
            greeted: None,
            kept_text: None,
            sequence: 0,
            buf: vec![0; 2048],
        })
    }

    /// Take in everything that has arrived.
    pub fn poll(&mut self) {
        while let Ok((n, from)) = self.socket.recv_from(&mut self.buf) {
            self.firmware = Some(from);
            let data = std::mem::take(&mut self.buf);
            let mut at = 0;
            while let Some((f, next)) = next_frame(&data[..n], at) {
                self.take(&f);
                at = next;
            }
            self.buf = data;
        }
        self.greet();
    }

    fn take(&mut self, f: &Frame) {
        if let Some((armed, custom)) = heartbeat(f) {
            // The autopilot itself, not a camera or gimbal it speaks for.
            if f.component != 1 {
                return;
            }
            if armed && self.status.armed != Some(true) {
                // Armed now: whatever kept it from arming is past.
                self.status.message.clear();
            }
            self.status.armed = Some(armed);
            self.status.mode = match self.autopilot {
                Autopilot::Px4 => px4_mode(custom),
                Autopilot::ArduPilot { plane } => ardupilot_mode(custom, plane),
            }
            .to_string();
        } else if let Some(text) = statustext(f) {
            // PX4 ends a text that also goes out as an event with a tab.
            let words = text.words.trim_end_matches('\t');
            if text.piece > 0 {
                // The rest of a long one, if its start was kept.
                if self.kept_text == Some(text.id) {
                    self.status.message.push_str(words);
                }
            } else if text.severity <= SEVERITY_WARNING && !words.trim().is_empty() {
                self.status.message = words.to_string();
                self.kept_text = Some(text.id);
            } else {
                self.kept_text = None;
            }
        }
    }

    /// A heartbeat of our own twice a second, as a ground station's (PX4
    /// counts one gone after 1.5 s).
    fn greet(&mut self) {
        let Some(to) = self.firmware else { return };
        if self.greeted.is_some_and(|t| t.elapsed() < Duration::from_millis(500)) {
            return;
        }
        self.greeted = Some(Instant::now());
        // custom mode, type GCS (6), autopilot invalid (8), base mode,
        // system status, MAVLink version 3.
        let payload = [0, 0, 0, 0, 6, AUTOPILOT_INVALID, 0, 0, 3];
        let frame = frame(245, 190, self.sequence, HEARTBEAT, crc_extra(HEARTBEAT), &payload);
        self.sequence = self.sequence.wrapping_add(1);
        let _ = self.socket.send_to(&frame, to);
    }

    /// Forget the latest warning: it is past, or it was our own doing.
    pub fn clear_message(&mut self) {
        self.status.message.clear();
        self.kept_text = None;
    }

    pub fn status(&self) -> &FcStatus {
        &self.status
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_frame_reads_back() {
        let payload = [7u8; 81];
        let sent = frame(1, 51, 3, 93, 47, &payload);
        let mut stream = vec![0x00, 0x11];
        stream.extend_from_slice(&sent);
        let (f, next) = next_frame(&stream, 0).expect("a whole frame");
        assert_eq!((f.id, f.system, f.component), (93, 1, 51));
        assert_eq!(f.payload, &payload);
        assert_eq!(next, stream.len());
        // Half a frame is left for later.
        assert!(next_frame(&stream[..stream.len() - 3], 0).is_none());
    }

    #[test]
    fn the_checksum_is_mavlinks() {
        // A heartbeat (MAVLink 1, sequence 0, system 1, component 1) and
        // its checksum with the message's seed of 50, as worked out by the
        // reference routine that also gives the published seeds of the
        // messages used here.
        let body = [9u8, 0, 1, 1, 0, 0, 0, 0, 0, 2, 3, 81, 4, 3];
        let crc = checksum(&[50], checksum(&body, 0xFFFF));
        assert_eq!(crc.to_le_bytes(), [0x7D, 0xDD]);
    }

    fn px4_heartbeat(armed: bool, main: u8, sub: u8) -> Vec<u8> {
        // PX4's custom mode, quadrotor, PX4, base mode, active.
        let base = 1 | if armed { MODE_FLAG_ARMED } else { 0 };
        frame(1, 1, 0, HEARTBEAT, 50, &[0, 0, main, sub, 2, 12, base, 4, 3])
    }

    /// A status text, in pieces of 50 bytes as PX4 sends a long one.
    fn text(severity: u8, words: &str) -> Vec<u8> {
        let pieces: Vec<&[u8]> = words.as_bytes().chunks(50).collect();
        let id = if pieces.len() > 1 { 7u16 } else { 0 };
        let mut out = Vec::new();
        for (i, piece) in pieces.iter().enumerate() {
            let mut p = vec![severity];
            p.extend_from_slice(piece);
            p.resize(51, 0);
            p.extend_from_slice(&id.to_le_bytes());
            p.push(i as u8);
            out.extend(frame(1, 1, 0, STATUSTEXT, 83, &p));
        }
        out
    }

    #[test]
    fn a_watch_keeps_what_the_firmware_says() {
        let mut watch = Watch::bind(0, Autopilot::Px4).unwrap();
        let to = watch.socket.local_addr().unwrap();
        let px4 = UdpSocket::bind("127.0.0.1:0").unwrap();
        let send = |bytes: &[u8]| {
            px4.send_to(bytes, to).unwrap();
            std::thread::sleep(Duration::from_millis(20));
        };
        assert_eq!(watch.status().armed, None);

        send(&px4_heartbeat(false, 5, 0));
        // Information is not kept, a refusal is.
        send(&text(6, "Takeoff detected"));
        send(&text(2, "Arming denied: Resolve system health failures first\t"));
        watch.poll();
        // It answers as a ground station, without which PX4 keeps its words.
        px4.set_read_timeout(Some(Duration::from_millis(200))).unwrap();
        let mut got = [0u8; 64];
        let n = px4.recv(&mut got).expect("a heartbeat back");
        let (f, _) = next_frame(&got[..n], 0).unwrap();
        assert_eq!((f.id, byte(f.payload, 4)), (HEARTBEAT, 6));
        assert_eq!(watch.status().armed, Some(false));
        assert_eq!(watch.status().mode, "ACRO");
        assert_eq!(watch.status().message, "Arming denied: Resolve system health failures first");

        // Armed from a ground station, flying a mission: the refusal is past.
        let mut both = px4_heartbeat(true, 4, 4);
        both.extend(text(6, "Armed by external command"));
        send(&both);
        watch.poll();
        assert_eq!(
            watch.status(),
            &FcStatus { armed: Some(true), mode: "MISSION".into(), message: String::new() }
        );

        // A camera's heartbeat says nothing of the autopilot.
        send(&frame(1, 100, 0, HEARTBEAT, 50, &[0, 0, 0, 0, 30, 12, 0, 4, 3]));
        watch.poll();
        assert_eq!(watch.status().armed, Some(true));
    }

    #[test]
    fn modes_have_names() {
        assert_eq!(px4_mode(4 << 16 | 3 << 24), "HOLD");
        assert_eq!(px4_mode(7 << 16), "STABILIZED");
        assert_eq!(ardupilot_mode(5, false), "LOITER");
        assert_eq!(ardupilot_mode(4, true), "ACRO");
    }
}
