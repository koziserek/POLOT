//! Flies the craft with a real flight controller: Betaflight running on the
//! pilot's own board, plugged in by USB, in a hardware-in-the-loop build
//! (`patches/betaflight-hitl.patch`, `fc/hitl.h` in the Betaflight tree).
//!
//! Each sim step sends the board what the craft's gyro and accelerometer
//! read and how fast its motors turn (MSP2_POLOT_HITL); the board puts these
//! in place of its own sensors and its motors' DShot telemetry and answers
//! with its motor outputs, which it never sends to its motor pins. Its own
//! gyro still paces its loop: the firmware runs on its own clock, on its
//! own processor, as in a real craft. The sticks go from the radio to the
//! receiver on the board and never through the sim; so does the arm switch.
//!
//! An answer comes back about 1.4 ms after its request (USB full speed
//! moves data once a millisecond each way); a step flies on the newest
//! answer that has arrived. Every answer also says whether the board has
//! armed, its flight mode and its receiver's channels: the sticks go to the
//! sim's input as the radio's, to be shown, and whether the board is armed
//! as the arm switch. (A board built before the mode and channels came with
//! the answer is asked for them over MSP, MSP_STATUS_EX ten times a second
//! and MSP_RC a hundred: requests between the frames, which delayed the
//! answers.)
//!
//! The board is the first Betaflight board under `/dev/serial/by-id`, or
//! the port `POLOT_HITL_PORT` names. While the sim flies it, the radio
//! receiver bridge (`crsf_input`) leaves it alone, and it never bridges a
//! board it has found to be a hardware-in-the-loop build.

use std::io::{self, ErrorKind};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{FcInput, FcLinkStats, FcStatus, FlightController, Outputs, PerRotor, MAX_ROTORS};

use crate::betaflight::{arming_disabled_message, parse_status_ex};
use crate::input::InputHub;
use crate::serial::{betaflight_boards, Port};

/// MSP2_POLOT_HITL and the version of its frames.
const CMD_HITL: u16 = 0x30F0;
const VERSION: u8 = 1;
const MSP_STATUS_EX: u8 = 150;
const MSP_RC: u8 = 105;
/// Steps between asks for the flight mode, and for the sticks.
const STATUS_EVERY: u64 = 100;
const STICKS_EVERY: u64 = 10;
/// The sim's input device while the sticks come from the board.
pub const DEVICE: &str = "Radio, through the flight controller (hardware in the loop)";
/// With no answer for this long the board is taken to have gone quiet, and
/// the motors stop.
const QUIET: Duration = Duration::from_millis(100);
/// DShot's range of motor commands: below its bottom the motor is stopped.
const DSHOT_MIN: f32 = 48.0;
const DSHOT_MAX: f32 = 2047.0;
const STANDARD_GRAVITY: f32 = 9.80665;

/// Boards the sim is flying now, and boards found to be hardware-in-the-loop
/// builds: the receiver bridge leaves both alone.
static TAKEN: Mutex<Vec<PathBuf>> = Mutex::new(Vec::new());
static KNOWN: Mutex<Vec<PathBuf>> = Mutex::new(Vec::new());

/// Whether the receiver bridge should leave this board alone.
pub(crate) fn is_taken(path: &Path) -> bool {
    let has = |list: &Mutex<Vec<PathBuf>>| list.lock().unwrap().iter().any(|p| p == path);
    has(&TAKEN) || has(&KNOWN)
}

/// Remember that this board is a hardware-in-the-loop build.
pub(crate) fn mark_known(path: &Path) {
    let mut known = KNOWN.lock().unwrap();
    if !known.iter().any(|p| p == path) {
        known.push(path.to_owned());
    }
}

pub struct BetaflightHitl {
    port: Port,
    path: PathBuf,
    incoming: Vec<u8>,
    /// Last motor signals received, 0..1.
    motors: PerRotor,
    /// Our clock for the frames (the board echoes it), us.
    time_us: f64,
    steps: u64,
    /// The body rates of the step before, for their rate of change.
    last_rates: Vec3,
    last_answer: Instant,
    armed: bool,
    disabled: u32,
    mode: String,
    /// Whether the answers carry the flight mode and the channels.
    full_answers: bool,
    gone: bool,
    link: FcLinkStats,
    /// Where the sticks the board reports go.
    hub: Option<Arc<InputHub>>,
}

impl BetaflightHitl {
    /// The board on `port`, or found; the sticks it reports go to `hub`.
    pub fn launch(port: Option<PathBuf>, hub: Option<Arc<InputHub>>) -> io::Result<Self> {
        let path = port
            .or_else(|| std::env::var_os("POLOT_HITL_PORT").map(PathBuf::from))
            .or_else(|| betaflight_boards().into_iter().next())
            .ok_or_else(|| {
                io::Error::new(ErrorKind::NotFound, "no Betaflight flight controller is plugged in")
            })?;
        // Before opening it: the receiver bridge lets go of it, and keeps off.
        TAKEN.lock().unwrap().push(path.clone());
        let fc = Self::open(&path).map(|mut fc| {
            fc.hub = hub;
            fc
        });
        if fc.is_err() {
            TAKEN.lock().unwrap().retain(|p| p != &path);
        }
        fc
    }

    fn open(path: &Path) -> io::Result<Self> {
        // Time for the receiver bridge to see the board is taken and close it.
        std::thread::sleep(Duration::from_millis(300));
        let port = Port::open(path, Duration::ZERO).ok_or_else(|| {
            io::Error::new(ErrorKind::PermissionDenied, format!("cannot open {}", path.display()))
        })?;
        identify(&port)?;
        mark_known(path);
        Ok(Self {
            port,
            path: path.to_owned(),
            incoming: Vec::new(),
            motors: [0.0; MAX_ROTORS],
            time_us: 0.0,
            steps: 0,
            last_rates: Vec3::ZERO,
            last_answer: Instant::now(),
            armed: false,
            disabled: 0,
            mode: String::new(),
            full_answers: false,
            gone: false,
            link: FcLinkStats::default(),
            hub: None,
        })
    }

    /// Take in what the board has sent; true if a fresh answer came.
    fn receive(&mut self) -> bool {
        let mut buf = [0u8; 1024];
        loop {
            match self.port.read(&mut buf) {
                Some(0) => break,
                Some(n) => self.incoming.extend_from_slice(&buf[..n]),
                None => {
                    self.gone = true;
                    break;
                }
            }
        }
        let mut fresh = false;
        let mut at = 0;
        while let Some((reply, end)) = next_reply(&self.incoming[at..]) {
            at += end;
            match reply {
                Reply { v2: true, ok: true, cmd: CMD_HITL, payload } => {
                    if let Some(answer) = parse_answer(payload) {
                        for (m, &v) in self.motors.iter_mut().zip(&answer.motors) {
                            *m = motor_signal(v);
                        }
                        self.armed = answer.armed;
                        self.disabled = answer.disabled;
                        fresh = true;
                        if let Some(mode) = answer.mode {
                            self.full_answers = true;
                            self.mode = mode.into();
                        }
                        if let Some(sticks) = answer.sticks {
                            self.take_sticks(sticks);
                        }
                    }
                }
                Reply { v2: false, ok: true, cmd, payload } if cmd == MSP_STATUS_EX as u16 => {
                    if let Some(s) = parse_status_ex(payload) {
                        self.mode = s.mode;
                    }
                }
                Reply { v2: false, ok: true, cmd, payload } if cmd == MSP_RC as u16 => {
                    if let Some(s) = sticks(payload) {
                        self.take_sticks(s);
                    }
                }
                _ => {}
            }
        }
        self.incoming.drain(..at);
        // Whatever never made a frame is not kept for ever.
        if self.incoming.len() > 4096 {
            self.incoming.clear();
        }
        fresh
    }
}

impl BetaflightHitl {
    /// The board's sticks (throttle, roll, pitch, yaw) as the sim's input.
    fn take_sticks(&self, [throttle, roll, pitch, yaw]: [f32; 4]) {
        let Some(hub) = &self.hub else { return };
        if hub.device().as_deref() != Some(DEVICE) {
            hub.set_device(Some(DEVICE.to_owned()));
        }
        hub.set_sticks(throttle, roll, pitch, yaw);
        hub.set_arm_switch(self.armed);
    }
}

impl FlightController for BetaflightHitl {
    fn step(&mut self, input: &FcInput) -> Outputs {
        self.steps += 1;
        self.time_us += input.dt as f64 * 1e6;
        self.link.steps += 1;
        if self.receive() {
            self.last_answer = Instant::now();
        } else {
            self.link.missed += 1;
        }
        if self.last_answer.elapsed() > QUIET {
            self.motors = [0.0; MAX_ROTORS];
        }

        let rates = input.state.angular_velocity;
        let change = if input.dt > 0.0 { (rates - self.last_rates) / input.dt } else { Vec3::ZERO };
        self.last_rates = rates;
        let rpm: Vec<f32> = input.state.rotor_speed[..4]
            .iter()
            .map(|w| w * 60.0 / std::f32::consts::TAU)
            .collect();
        let request = request(self.time_us as u32, input.imu.gyro, change, input.imu.accel, &rpm);
        let mut ok = self.port.write(&msp2_frame(CMD_HITL, &request));
        if self.full_answers {
            // Everything comes with the answers.
        } else if self.steps.is_multiple_of(STATUS_EVERY) {
            ok &= self.port.write(&crate::rotorflight::msp_request(MSP_STATUS_EX, &[]));
        } else if self.hub.is_some() && self.steps.is_multiple_of(STICKS_EVERY) {
            ok &= self.port.write(&crate::rotorflight::msp_request(MSP_RC, &[]));
        }
        self.gone |= !ok;

        self.motors.into()
    }

    fn reset(&mut self) {
        // The board's state survives a respawn, as it would if you carried
        // the craft back to the start. It is disarmed from the radio.
    }

    /// Flown from the radio, through the board: the sim never sees the
    /// sticks, so it must not try to help.
    fn takes_orders_from_elsewhere(&self) -> bool {
        true
    }

    fn name(&self) -> &str {
        "Betaflight on the flight controller"
    }

    fn take_link_stats(&mut self) -> Option<FcLinkStats> {
        Some(std::mem::take(&mut self.link))
    }

    fn status(&self) -> FcStatus {
        let message = if self.gone {
            "the flight controller is gone (unplugged?)".to_owned()
        } else if self.last_answer.elapsed() > QUIET {
            "the flight controller does not answer".to_owned()
        } else if self.armed {
            String::new()
        } else {
            arming_disabled_message(self.disabled)
        };
        FcStatus { armed: Some(self.armed && !self.gone), mode: self.mode.clone(), message, waypoint: None }
    }
}

impl Drop for BetaflightHitl {
    fn drop(&mut self) {
        if let Some(hub) = &self.hub {
            if hub.device().as_deref() == Some(DEVICE) {
                // Its sticks stop: failsafe, until another device is found.
                hub.set_device(None);
            }
        }
        TAKEN.lock().unwrap().retain(|p| p != &self.path);
    }
}

/// Whether the board answers as a hardware-in-the-loop build. A request of
/// version 0 is answered with the version alone and changes nothing.
fn identify(port: &Port) -> io::Result<()> {
    let mut heard = Vec::new();
    for _ in 0..3 {
        port.write(&probe());
        let got = port.gather(Duration::from_millis(250));
        let mut at = 0;
        while let Some((reply, end)) = next_reply(&got[at..]) {
            at += end;
            if reply.v2 && reply.cmd == CMD_HITL {
                if !reply.ok {
                    return Err(io::Error::new(
                        ErrorKind::Unsupported,
                        "the flight controller runs Betaflight without hardware in the loop: flash it with a build of patches/betaflight-hitl.patch",
                    ));
                }
                if reply.payload.first() == Some(&VERSION) {
                    return Ok(());
                }
                return Err(io::Error::new(
                    ErrorKind::Unsupported,
                    format!(
                        "the flight controller's hardware in the loop is version {:?}, the sim's {VERSION}: flash it with this version's build",
                        reply.payload.first()
                    ),
                ));
            }
        }
        heard.extend_from_slice(&got);
    }
    Err(io::Error::new(
        ErrorKind::TimedOut,
        if heard.is_empty() {
            "the flight controller does not answer".to_owned()
        } else {
            // Most likely the receiver's frames, bridged to the USB port by
            // an earlier run (`serialpassthrough`): only a power cycle ends it.
            "the flight controller is passing its receiver through: unplug it and plug it in again".to_owned()
        },
    ))
}

/// A request that a hardware-in-the-loop build answers with its version
/// alone, changing nothing; any other Betaflight with an error.
pub(crate) fn probe() -> Vec<u8> {
    msp2_frame(CMD_HITL, &[0])
}

/// Whether `data` holds a hardware-in-the-loop build's answer to [`probe`].
pub(crate) fn answers_as_hitl(data: &[u8]) -> bool {
    let mut at = 0;
    while let Some((reply, end)) = next_reply(&data[at..]) {
        at += end;
        if reply.v2 && reply.ok && reply.cmd == CMD_HITL {
            return true;
        }
    }
    false
}

/// The request's payload (see `fc/hitl.h`): the gyro and its rate of change
/// in Betaflight's body axes (X forward, Y left, Z up; roll right, pitch
/// nose down and yaw nose left positive), deg/s and deg/s/s, the
/// accelerometer along them in g (+1 on Z level), each motor's rpm.
pub(crate) fn request(time_us: u32, gyro: Vec3, change: Vec3, accel: Vec3, rpm: &[f32]) -> Vec<u8> {
    let mut p = Vec::with_capacity(48 + 4 * rpm.len());
    p.push(VERSION);
    p.push(0);
    p.extend_from_slice(&time_us.to_le_bytes());
    for v in [rates_to_betaflight(gyro), rates_to_betaflight(change)] {
        for c in v.to_array() {
            p.extend_from_slice(&c.to_degrees().to_le_bytes());
        }
    }
    for c in axes_to_betaflight(accel).to_array() {
        p.extend_from_slice(&(c / STANDARD_GRAVITY).to_le_bytes());
    }
    p.push(rpm.len() as u8);
    for r in rpm {
        p.extend_from_slice(&r.to_le_bytes());
    }
    p
}

/// A vector in the sim's body axes (X right, Y up, -Z forward) along
/// Betaflight's (X forward, Y left, Z up).
fn axes_to_betaflight(v: Vec3) -> Vec3 {
    Vec3::new(-v.z, -v.x, v.y)
}

/// Body rates likewise: about Betaflight's axes, right-handed, which the
/// same change of axes keeps.
fn rates_to_betaflight(w: Vec3) -> Vec3 {
    axes_to_betaflight(w)
}

/// What a board's answer says.
#[derive(Debug, PartialEq)]
pub(crate) struct Answer {
    pub armed: bool,
    pub disabled: u32,
    /// The mixer's outputs as the motor protocol takes them.
    pub motors: Vec<f32>,
    /// Its flight mode, from a build that sends it.
    pub mode: Option<&'static str>,
    /// Its receiver's sticks (throttle, roll, pitch, yaw), likewise.
    pub sticks: Option<[f32; 4]>,
}

pub(crate) fn parse_answer(p: &[u8]) -> Option<Answer> {
    if *p.first()? != VERSION {
        return None;
    }
    let flags = *p.get(1)?;
    let disabled = u32::from_le_bytes(p.get(10..14)?.try_into().ok()?);
    let count = *p.get(14)? as usize;
    let motors = (0..count)
        .map(|i| p.get(15 + 4 * i..19 + 4 * i).map(|b| f32::from_le_bytes(b.try_into().unwrap())))
        .collect::<Option<Vec<f32>>>()?;
    // Then, from builds that send them, the flight mode and the channels.
    let after = 15 + 4 * count;
    let mode = p.get(after).map(|&m| match m {
        m if m & 1 != 0 => "ANGLE",
        m if m & 2 != 0 => "HORIZON",
        _ => "ACRO",
    });
    let sticks = p.get(after + 1).and_then(|&c| sticks(p.get(after + 2..after + 2 + 2 * c as usize)?));
    Some(Answer { armed: flags & 1 != 0, disabled, motors, mode, sticks })
}

/// An MSP_RC reply's sticks as the sim takes them: throttle 0..1, roll,
/// pitch and yaw -1..1 (Betaflight's channels, in microseconds, come roll,
/// pitch, yaw, throttle, then the AUX channels).
pub(crate) fn sticks(p: &[u8]) -> Option<[f32; 4]> {
    let ch = |i: usize| p.get(2 * i..2 * i + 2).map(|b| u16::from_le_bytes([b[0], b[1]]) as f32);
    let stick = |v: f32| ((v - 1500.0) / 500.0).clamp(-1.0, 1.0);
    Some([((ch(3)? - 1000.0) / 1000.0).clamp(0.0, 1.0), stick(ch(0)?), stick(ch(1)?), stick(ch(2)?)])
}

/// A DShot command as the ESC signal the sim's motors take, 0..1.
fn motor_signal(command: f32) -> f32 {
    if command < DSHOT_MIN {
        0.0
    } else {
        ((command - DSHOT_MIN) / (DSHOT_MAX - DSHOT_MIN)).clamp(0.0, 1.0)
    }
}

/// An MSP v2 request.
pub(crate) fn msp2_frame(cmd: u16, payload: &[u8]) -> Vec<u8> {
    let mut frame = b"$X<".to_vec();
    frame.push(0);
    frame.extend_from_slice(&cmd.to_le_bytes());
    frame.extend_from_slice(&(payload.len() as u16).to_le_bytes());
    frame.extend_from_slice(payload);
    frame.push(crc8_dvb_s2(&frame[3..]));
    frame
}

fn crc8_dvb_s2(data: &[u8]) -> u8 {
    data.iter().fold(0u8, |mut crc, &b| {
        crc ^= b;
        for _ in 0..8 {
            crc = if crc & 0x80 != 0 { (crc << 1) ^ 0xD5 } else { crc << 1 };
        }
        crc
    })
}

/// A reply from the board, MSP v1 or v2.
#[derive(Debug, PartialEq)]
pub(crate) struct Reply<'a> {
    pub v2: bool,
    /// False for an error reply (`!`): an unknown command, say.
    pub ok: bool,
    pub cmd: u16,
    pub payload: &'a [u8],
}

/// The first whole reply in `data` and where it ends; anything before it,
/// or any frame that does not add up, is passed over. `None` until one has
/// come whole.
pub(crate) fn next_reply(data: &[u8]) -> Option<(Reply<'_>, usize)> {
    let mut at = 0;
    loop {
        let start = at + data[at..].iter().position(|&b| b == b'$')?;
        let head = data.get(start + 1..start + 3)?;
        let ok = head[1] == b'>';
        if head[1] != b'>' && head[1] != b'!' {
            at = start + 1;
            continue;
        }
        match head[0] {
            b'X' => {
                let h = data.get(start + 3..start + 8)?;
                let cmd = u16::from_le_bytes([h[1], h[2]]);
                let size = u16::from_le_bytes([h[3], h[4]]) as usize;
                let end = start + 9 + size;
                if data.len() < end {
                    return None;
                }
                if crc8_dvb_s2(&data[start + 3..end - 1]) == data[end - 1] {
                    let payload = &data[start + 8..end - 1];
                    return Some((Reply { v2: true, ok, cmd, payload }, end));
                }
            }
            b'M' => {
                let size = *data.get(start + 3)? as usize;
                let end = start + 6 + size;
                if data.len() < end {
                    return None;
                }
                let cmd = data[start + 4];
                let payload = &data[start + 5..end - 1];
                let sum = payload.iter().fold(size as u8 ^ cmd, |a, b| a ^ b);
                if sum == data[end - 1] {
                    return Some((Reply { v2: false, ok, cmd: cmd as u16, payload }, end));
                }
            }
            _ => {}
        }
        at = start + 1;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn reply_v2(cmd: u16, payload: &[u8]) -> Vec<u8> {
        let mut f = msp2_frame(cmd, payload);
        f[2] = b'>';
        f
    }

    #[test]
    fn the_sims_axes_go_over_as_betaflights() {
        // Level and still: +1 g up.
        let a = axes_to_betaflight(Vec3::new(0.0, STANDARD_GRAVITY, 0.0)) / STANDARD_GRAVITY;
        assert_eq!(a, Vec3::new(0.0, 0.0, 1.0));
        // Rolling right (the right side, +X, going down to -Y) is a positive
        // turn about the forward axis, -Z; Betaflight counts it positive.
        assert!(rates_to_betaflight(Vec3::new(0.0, 0.0, -1.0)).x > 0.0);
        // Nose down (the nose, -Z, going down to -Y) is a negative turn
        // about +X; Betaflight counts it positive.
        assert!(rates_to_betaflight(Vec3::new(-1.0, 0.0, 0.0)).y > 0.0);
        // Nose left: a positive turn about Y up in the sim, about Z up in
        // Betaflight.
        assert!(rates_to_betaflight(Vec3::new(0.0, 1.0, 0.0)).z > 0.0);
    }

    #[test]
    fn a_request_is_laid_out_as_the_board_reads_it() {
        let p = request(1234, Vec3::new(0.0, 0.0, -1.0), Vec3::ZERO, Vec3::new(0.0, STANDARD_GRAVITY, 0.0), &[100.0; 4]);
        assert_eq!(p.len(), 2 + 4 + 9 * 4 + 1 + 4 * 4);
        assert_eq!(&p[..2], &[VERSION, 0]);
        assert_eq!(u32::from_le_bytes(p[2..6].try_into().unwrap()), 1234);
        let f = |i: usize| f32::from_le_bytes(p[6 + 4 * i..10 + 4 * i].try_into().unwrap());
        assert!((f(0) - 57.29578).abs() < 1e-3, "roll right in deg/s");
        assert_eq!(f(8), 1.0, "1 g up");
        assert_eq!(p[42], 4);
    }

    #[test]
    fn answers_are_read_back_whatever_comes_round_them() {
        let mut payload = vec![VERSION, 0b11];
        payload.extend_from_slice(&7u32.to_le_bytes());
        payload.extend_from_slice(&8u32.to_le_bytes());
        payload.extend_from_slice(&(1u32 << 2).to_le_bytes());
        payload.push(4);
        for m in [0.0f32, 48.0, 1047.5, 2047.0] {
            payload.extend_from_slice(&m.to_le_bytes());
        }
        let mut stream = b"\xc8\x0c garbage $".to_vec();
        stream.extend(reply_v2(CMD_HITL, &payload));
        stream.extend(crate::rotorflight::msp_request(MSP_STATUS_EX, &[1, 2]).iter().map(|&b| if b == b'<' { b'>' } else { b }));
        let (reply, end) = next_reply(&stream).unwrap();
        assert!(reply.v2 && reply.ok && reply.cmd == CMD_HITL);
        let answer = parse_answer(reply.payload).unwrap();
        assert_eq!(
            answer,
            Answer { armed: true, disabled: 4, motors: vec![0.0, 48.0, 1047.5, 2047.0], mode: None, sticks: None }
        );
        let signals: Vec<f32> = answer.motors.iter().map(|&m| motor_signal(m)).collect();
        assert_eq!(signals, vec![0.0, 0.0, 0.5, 1.0]);
        let (reply, _) = next_reply(&stream[end..]).unwrap();
        assert_eq!((reply.v2, reply.cmd, reply.payload), (false, MSP_STATUS_EX as u16, &[1u8, 2][..]));
        // Half a frame: not yet.
        assert!(next_reply(&stream[..end - 3]).is_none() || next_reply(&stream[..end - 3]).unwrap().0.cmd != CMD_HITL);
    }

    #[test]
    fn a_full_answer_carries_the_mode_and_the_sticks() {
        let mut payload = vec![VERSION, 0];
        payload.extend_from_slice(&[0; 12]);
        payload.push(1);
        payload.extend_from_slice(&48.0f32.to_le_bytes());
        payload.push(0b10);
        payload.push(5);
        for v in [2000u16, 1250, 1500, 1000, 2000] {
            payload.extend_from_slice(&v.to_le_bytes());
        }
        let answer = parse_answer(&payload).unwrap();
        assert_eq!(answer.mode, Some("HORIZON"));
        assert_eq!(answer.sticks, Some([0.0, 1.0, -0.5, 0.0]));
        // Cut short: the motors still count, the rest does not.
        let answer = parse_answer(&payload[..payload.len() - 4]).unwrap();
        assert_eq!((answer.motors.len(), answer.sticks), (1, None));
    }

    #[test]
    fn the_boards_channels_become_the_sims_sticks() {
        let p: Vec<u8> = [2000u16, 1250, 1500, 1000, 2000].iter().flat_map(|v| v.to_le_bytes()).collect();
        assert_eq!(sticks(&p), Some([0.0, 1.0, -0.5, 0.0]));
        assert_eq!(sticks(&p[..6]), None);
    }

    #[test]
    fn a_board_without_hardware_in_the_loop_says_so() {
        let mut error = msp2_frame(CMD_HITL, &[]);
        error[2] = b'!';
        let (reply, _) = next_reply(&error).unwrap();
        assert!(reply.v2 && !reply.ok);
    }
}
