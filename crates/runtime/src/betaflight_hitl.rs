//! Flies the craft with a real flight controller: Betaflight running on the
//! pilot's own board, plugged in by USB, in a hardware-in-the-loop build
//! (`patches/betaflight-hitl.patch`, `fc/hitl.h` in the Betaflight tree).
//!
//! Each sim step sends the board the craft's true body rates and forces,
//! how fast its motors turn, its battery, and how its sensors shake and
//! hiss (MSP2_POLOT_HITL); the board makes its gyro and accelerometer
//! readings from these at its own sample rates (the motors' vibration
//! through it, so that its RPM filter and notches see what they would on a
//! craft), puts them and the motor speeds and battery in place of its own,
//! and answers with its motor outputs (it has no real ones). Its own gyro
//! still paces its loop: the firmware runs on its own clock, on its own
//! processor, as in a real craft. The sticks go from the radio to the
//! receiver on the board and never through the sim; so does the arm
//! switch.
//!
//! The board answers each frame in about 0.9 ms (USB full speed moves data
//! in millisecond frames). A step flies on the answer to the step before's
//! frame, waiting for it if it has not come, up to half a step
//! (`WAIT_FOR_ANSWER`): the motors then always lag the sensors by one step,
//! as with the Betaflight SITL, rather than by one or two by turns. Every
//! answer also
//! says whether the board has armed, why not, its flight mode and its
//! receiver's channels: the sticks go to the sim's input as the radio's, to
//! be shown, and whether the board is armed as the arm switch. The board
//! echoes each frame's time, so the link statistics say how old the sensor
//! readings were whose motor outputs were flown.
//!
//! While the sim is paused it keeps sending, saying it holds: the board
//! stays armed but sees a craft standing still and keeps its PID's I-term
//! at nothing, so that the flight goes on when the sim does; it cannot be
//! armed meanwhile. It disarms when the sim falls silent for 100 ms.
//!
//! The board is the first Betaflight board under `/dev/serial/by-id`, or
//! the port `POLOT_HITL_PORT` names, opened for this alone. While the sim
//! flies it, the receiver reader (`crsf_input`) leaves it alone.
//!
//! With any other flight controller chosen, such a board can still be the
//! radio's receiver (`pass_sticks`): the sim then sends it nothing but
//! frames that hold, so that it cannot arm, and flies with the channels in
//! its answers. The same board and firmware does either, by turns.
//!
//! A build that can also fly a real craft (`USE_HITL_FLIGHT`) is powered up
//! as ordinary Betaflight, its motors live. The sim never uses it like that,
//! not even for its sticks: it first has the board restart into hardware in
//! the loop (`restart`), where its motors are not set up at all.

use std::io::{self, ErrorKind};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, Weak};
use std::time::{Duration, Instant};

use polot_core::glam::Vec3;
use polot_core::{
    FcInput, FcLinkStats, FcStatus, FlightController, GpsFix, GpsReading, Outputs, PerRotor, SensorNoise, ACCEL_SHAKE_COS,
    ACCEL_SHAKE_SIN, GYRO_SHAKE_COS, GYRO_SHAKE_SIN, MAX_ROTORS,
};

use crate::betaflight::{arming_disabled_message, NavFeed};
use crate::input::{InputHub, InputMap, ReceiverSwitches, RECEIVER_FLYING};
use crate::serial::{betaflight_boards, board_lock, Port};

/// MSP2_POLOT_HITL and the version of its frames.
const CMD_HITL: u16 = 0x30F0;
const VERSION: u8 = 2;
/// The request's flags: the sim holds (paused).
const HOLD: u8 = 1;
/// The answer's flags.
const ARMED: u8 = 1;
const REFUSED: u8 = 4;
const REVERSED: u8 = 8;
/// The sim's input device while the sticks come from the board.
pub const DEVICE: &str = "Radio, through the flight controller (hardware in the loop)";
/// With no answer for this long the board is taken to have gone quiet, and
/// the motors stop.
const QUIET: Duration = Duration::from_millis(100);
/// DShot's range of motor commands: below its bottom the motor is stopped.
const DSHOT_MIN: f32 = 48.0;
const DSHOT_MAX: f32 = 2047.0;
const STANDARD_GRAVITY: f32 = 9.80665;
/// A rate of change of the body rates beyond this (rad/s/s; some 57,000
/// deg/s/s) is a knock, a reset or a landing, not flight: the board is told
/// none, rather than carry a jump on for a millisecond.
const MAX_RATE_CHANGE: f32 = 1000.0;
/// The most delay made up for by sending the craft's turning ahead, s.
const MAX_LEAD: f32 = 0.004;
/// The board's own share of the delay, s: it answers a frame at once, with
/// what its last loop before it made of the frame before, carried on.
const BOARD_LAG: f32 = 0.0005;
/// How quickly the delay made up for follows the one measured, s.
const LEAD_SETTLES: f32 = 0.1;
/// How long a step waits for the answer to the step before's frame when it
/// has not come. Half a step: the rest is left for the step's own work.
const WAIT_FOR_ANSWER: Duration = Duration::from_micros(500);
/// Bytes waiting to go out beyond which the board is taken to be stuck and
/// they are dropped (its MSP finds its feet again at the next frame).
const MAX_PENDING: usize = 1024;
/// The longest payload a reply is taken to have (the board's fit a USB
/// packet of 64 bytes). A longer one is no frame's start but rubbish that
/// looks like one, and is not waited for.
const MAX_REPLY: usize = 512;

/// Boards the sim is flying now, which the receiver reader leaves alone, and
/// boards found to be hardware-in-the-loop builds, which it never bridges.
static TAKEN: Mutex<Vec<PathBuf>> = Mutex::new(Vec::new());
static KNOWN: Mutex<Vec<PathBuf>> = Mutex::new(Vec::new());

/// The serial ports a flight controller may be on: those of USB devices
/// the system says are Betaflight boards, by name on Linux, by their USB
/// vendor and product numbers on a Mac and Windows (`usb_ports`). No other
/// port is ever opened or written to, unless the pilot names it
/// (`POLOT_HITL_PORT`).
pub fn board_ports() -> Vec<String> {
    // (The one the pilot names is one, whatever the system says of it.)
    let named = std::env::var("POLOT_HITL_PORT").ok().filter(|p| !p.is_empty());
    named.into_iter().chain(betaflight_boards().iter().map(|p| p.display().to_string())).collect()
}

/// Whether the sim is flying this board, or about to.
pub(crate) fn is_taken(path: &Path) -> bool {
    TAKEN.lock().unwrap().iter().any(|p| p == path)
}

/// Whether this board has been found to be a hardware-in-the-loop build.
pub(crate) fn is_known(path: &Path) -> bool {
    KNOWN.lock().unwrap().iter().any(|p| p == path)
}

/// Remember that this board is a hardware-in-the-loop build.
pub(crate) fn mark_known(path: &Path) {
    let mut known = KNOWN.lock().unwrap();
    if !known.iter().any(|p| p == path) {
        known.push(path.to_owned());
    }
}

/// How the board is set up, as it says when asked (`fc/hitl.h`, version 0).
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Setup {
    pub dshot: bool,
    pub motors: u8,
    pub dshot_telemetry: bool,
    pub gyro_hz: u16,
    pub pid_hz: u16,
    pub poles: u8,
    pub reversed: bool,
    /// It is a build that can fly a real craft, and is set up to now, its
    /// motors live: to be restarted before anything else.
    pub flying: bool,
}

pub(crate) fn parse_setup(p: &[u8]) -> Option<Setup> {
    if *p.first()? != VERSION || p.len() < 10 {
        return None;
    }
    Some(Setup {
        dshot: p[1] != 0,
        motors: p[2],
        dshot_telemetry: p[3] != 0,
        gyro_hz: u16::from_le_bytes([p[4], p[5]]),
        pid_hz: u16::from_le_bytes([p[6], p[7]]),
        poles: p[8],
        reversed: p[9] != 0,
        // (Builds for the sim only say 0, or nothing.)
        flying: p.get(10) == Some(&1),
    })
}

/// Whether the board can fly this craft: an error to show if not, and a
/// warning to keep showing if it can but something is missing.
pub(crate) fn check_setup(setup: &Setup, rotors: usize) -> Result<Option<String>, String> {
    if !setup.dshot {
        return Err("set the flight controller's motor protocol to DShot (DSHOT300 or DSHOT600): the sim reads its outputs as DShot".into());
    }
    if setup.motors as usize != rotors {
        return Err(format!(
            "the flight controller mixes for {} motors and this craft has {rotors}: pick a quad, or set its mixer to match",
            setup.motors
        ));
    }
    if setup.reversed {
        return Err("the flight controller has yaw_motors_reversed on, and the sim's propellers turn the usual way: flash it with the newest firmware from github.com/koziserek/POLOT-HITLfirmwares, which sees to that (or, on a board that flies no real craft, set it OFF)".into());
    }
    if !setup.dshot_telemetry {
        return Ok(Some("bidirectional DShot is off: the RPM filter has no motor speeds (set dshot_bidir = ON)".into()));
    }
    Ok(None)
}

pub struct BetaflightHitl {
    port: Port,
    path: PathBuf,
    incoming: Vec<u8>,
    /// Bytes the port has not taken yet: a frame is never left half-sent.
    outgoing: Vec<u8>,
    rotors: usize,
    /// Last motor signals received, 0..1.
    motors: PerRotor,
    /// Our clock for the frames (the board echoes it, and keeps its own
    /// offset from it), us.
    time_us: u64,
    /// The body rates of the step before, for their rate of change; none
    /// after a reset.
    last_rates: Option<Vec3>,
    last_request: Vec<u8>,
    /// The time of the frame whose answer has not come yet.
    awaiting: Option<u32>,
    /// The time of the frame the motors flown now answer.
    answered: Option<u32>,
    /// How far ahead the craft's turning is sent, s: as far as the readings
    /// are old by the time their answer is flown. On a real craft they are
    /// not, and a high tune, steady there, shakes with two or three
    /// milliseconds more (the Kayoumini's owner's did, at 33 Hz in roll,
    /// harder with more throttle). Further ahead than need be does no harm.
    lead: f32,
    last_answer: Instant,
    armed: bool,
    disabled: u32,
    mode: String,
    refused: bool,
    /// When the sim last held (paused).
    held_at: Option<Instant>,
    /// The board's flip over after crash (turtle mode) is on: its motors
    /// turn backwards.
    reversed: bool,
    gone: bool,
    warning: Option<String>,
    link: FcLinkStats,
    /// The barometer's unsteadiness.
    nav: NavFeed,
    /// Time since the GPS was last sent, s.
    since_gps: f32,
    /// Where the sticks the board reports go.
    hub: Option<Arc<InputHub>>,
}

impl BetaflightHitl {
    /// Whether the GPS's report goes with this step's frame: 20 times a
    /// second, twice what Betaflight's virtual GPS reads.
    fn gps_due(&mut self, dt: f32) -> bool {
        self.since_gps += dt;
        if self.since_gps >= GPS_EVERY_S {
            self.since_gps = 0.0;
            return true;
        }
        false
    }

    /// The board on `port`, or found, to fly a craft of `rotors` motors;
    /// the sticks it reports go to `hub`.
    pub fn launch(port: Option<PathBuf>, hub: Option<Arc<InputHub>>, rotors: usize) -> io::Result<Self> {
        let named = port.or_else(|| std::env::var_os("POLOT_HITL_PORT").map(PathBuf::from));
        // Named, and then used as asked; or the first of the ports that may
        // be a Betaflight board's that answers as a hardware-in-the-loop
        // build (on Windows the system gives a port's USB numbers alone,
        // which a few other things share).
        let candidates = named.map_or_else(betaflight_boards, |p| vec![p]);
        let mut last = io::Error::new(ErrorKind::NotFound, "no Betaflight flight controller is plugged in");
        for path in candidates {
            // The receiver bridge keeps off it from now, and lets go of it
            // if it has it: then the lock is free.
            TAKEN.lock().unwrap().push(path.clone());
            match Self::open(&path, rotors) {
                Ok(mut fc) => {
                    fc.hub = hub;
                    return Ok(fc);
                }
                Err(e) => {
                    TAKEN.lock().unwrap().retain(|p| p != &path);
                    // A board's own complaint outranks a port that is not one.
                    if e.kind() != ErrorKind::TimedOut || last.kind() == ErrorKind::NotFound {
                        last = e;
                    }
                }
            }
        }
        Err(last)
    }

    fn open(path: &Path, rotors: usize) -> io::Result<Self> {
        let connect = || {
            let lock = board_lock(path);
            let _held = lock.lock().unwrap();
            let port = Port::open_exclusive(path).ok_or_else(|| {
                io::Error::new(ErrorKind::PermissionDenied, format!("cannot open {} (in use?)", path.display()))
            })?;
            identify(&port).map(|setup| (port, setup))
        };
        let (mut port, mut setup) = connect()?;
        if setup.flying {
            restart(&port);
            drop(port);
            // Its port goes, and comes back.
            let until = Instant::now() + RESTART;
            (port, setup) = loop {
                std::thread::sleep(Duration::from_millis(300));
                match connect() {
                    Ok((port, setup)) if !setup.flying => break (port, setup),
                    _ if Instant::now() < until => {}
                    _ => {
                        return Err(io::Error::new(
                            ErrorKind::Other,
                            "the flight controller did not restart into hardware in the loop: unplug it, plug it in again and try once more",
                        ))
                    }
                }
            };
        }
        mark_known(path);
        let warning = check_setup(&setup, rotors).map_err(|why| io::Error::new(ErrorKind::Unsupported, why))?;
        Ok(Self::on(port, path, rotors, warning))
    }

    /// The board on `port`, found fit to fly the craft.
    fn on(port: Port, path: &Path, rotors: usize, warning: Option<String>) -> Self {
        Self {
            port,
            path: path.to_owned(),
            incoming: Vec::new(),
            outgoing: Vec::new(),
            rotors,
            motors: [0.0; MAX_ROTORS],
            time_us: 0,
            last_rates: None,
            last_request: Vec::new(),
            awaiting: None,
            answered: None,
            lead: 0.0,
            last_answer: Instant::now(),
            armed: false,
            disabled: 0,
            mode: String::new(),
            refused: false,
            held_at: None,
            reversed: false,
            gone: false,
            warning,
            link: FcLinkStats::default(),
            nav: NavFeed::default(),
            since_gps: f32::INFINITY,
            hub: None,
        }
    }

    /// Take in what the board has sent; true if a fresh answer came.
    fn receive(&mut self) -> bool {
        let mut buf = [0u8; 1024];
        loop {
            match self.port.read(&mut buf) {
                Some(0) => break,
                Some(n) => self.incoming.extend_from_slice(&buf[..n]),
                None => {
                    self.lose();
                    break;
                }
            }
        }
        if self.gone {
            // What it said last is not flown on.
            self.incoming.clear();
            return false;
        }
        let mut fresh = false;
        let mut at = 0;
        while let Some((reply, end)) = next_reply(&self.incoming[at..]) {
            at += end;
            if let Reply { v2: true, ok: true, cmd: CMD_HITL, payload } = reply {
                if let Some(answer) = parse_answer(payload) {
                    for (m, &v) in self.motors.iter_mut().zip(&answer.motors) {
                        *m = motor_signal(v);
                    }
                    self.armed = answer.armed;
                    self.reversed = answer.reversed;
                    self.disabled = answer.disabled;
                    self.refused = answer.refused;
                    if let Some(mode) = answer.mode {
                        self.mode = mode.into();
                    }
                    if let Some(sticks) = answer.sticks {
                        self.take_sticks(sticks, &answer.channels);
                    }
                    if self.awaiting == Some(answer.time_us) {
                        self.awaiting = None;
                    }
                    self.answered = Some(answer.time_us);
                    // How old the readings these outputs were made from are.
                    let age = (self.time_us as u32).wrapping_sub(answer.time_us);
                    if age < 1_000_000 {
                        self.link.answers += 1;
                        self.link.answer_age_total_us += age as u64;
                        self.link.answer_age_max_us = self.link.answer_age_max_us.max(age);
                    }
                    fresh = true;
                }
            }
        }
        self.incoming.drain(..at);
        // Whatever never made a frame is not kept for ever.
        if self.incoming.len() > 4096 {
            self.incoming.clear();
        }
        fresh
    }

    /// Send a frame whole, after whatever of the last ones the port has not
    /// taken yet; never waiting.
    fn send(&mut self, frame: &[u8]) {
        if self.outgoing.len() > MAX_PENDING {
            self.outgoing.clear();
        }
        self.outgoing.extend_from_slice(frame);
        match self.port.write_some(&self.outgoing) {
            Some(n) => {
                self.outgoing.drain(..n);
            }
            None => self.lose(),
        }
    }

    /// The board is gone (unplugged): its sticks and its arming go with it,
    /// so that the craft is not left armed on the last of them and another
    /// device can fly.
    fn lose(&mut self) {
        if std::mem::replace(&mut self.gone, true) {
            return;
        }
        self.armed = false;
        self.motors = [0.0; MAX_ROTORS];
        if let Some(hub) = &self.hub {
            if hub.device().as_deref() == Some(DEVICE) {
                hub.set_device(None);
            }
        }
    }

    /// The board's sticks (throttle, roll, pitch, yaw) as the sim's input,
    /// and all its channels (us) as the radio's own, for what the game does
    /// with the switches and knobs.
    fn take_sticks(&self, [throttle, roll, pitch, yaw]: [f32; 4], channels: &[u16]) {
        let Some(hub) = &self.hub else { return };
        if hub.device().as_deref() != Some(DEVICE) {
            hub.set_device(Some(DEVICE.to_owned()));
        }
        hub.set_sticks(throttle, roll, pitch, yaw);
        hub.set_arm_switch(self.armed);
        hub.set_raw(radio_order(channels).into_iter(), 0);
    }
}

/// How far ahead the craft's turning is to be sent on the next step, s, from
/// how far it was and how old the readings are whose answer is flown now
/// (us; none before the first). It follows slowly, so that a single late
/// answer does not jerk the gyro.
fn next_lead(lead: f32, age_us: Option<u32>, dt: f32) -> f32 {
    let wanted = age_us.map_or(0.0, |us| (us as f32 * 1e-6 + BOARD_LAG).min(MAX_LEAD));
    lead + (wanted - lead) * (dt / LEAD_SETTLES).min(1.0)
}

/// How fast the body rates change, rad/s/s, from those of the step before
/// (none after a reset): first as the board is told, none at all beyond
/// `MAX_RATE_CHANGE`; then as the rates are sent ahead by, held to that in
/// length. Dropped to nothing there as well, the rates sent would lose their
/// whole lead for a step whenever hard flying crossed the limit: a jump of
/// some hundred degrees a second, which the board's D-term takes for real.
fn rate_change(last: Option<Vec3>, rates: Vec3, dt: f32) -> (Vec3, Vec3) {
    let Some(last) = last.filter(|_| dt > 0.0) else { return (Vec3::ZERO, Vec3::ZERO) };
    let change = (rates - last) / dt;
    let told = if change.length() > MAX_RATE_CHANGE { Vec3::ZERO } else { change };
    (told, change.clamp_length_max(MAX_RATE_CHANGE))
}

/// A board's channels (us) in the radio's order (roll, pitch, throttle, yaw:
/// AETR) as a receiver gives them, each -1..1.
fn radio_order(channels: &[u16]) -> Vec<f32> {
    let mut raw: Vec<f32> = channels.iter().map(|&us| ((us as f32 - 1500.0) / 500.0).clamp(-1.0, 1.0)).collect();
    if raw.len() >= 4 {
        // Betaflight's order is roll, pitch, yaw, throttle.
        raw.swap(2, 3);
    }
    raw
}

/// The bit of the board's arming flags that says its receiver hears no radio.
/// Its channels say nothing of it: the switches stay where they last stood.
const RX_LOST: u32 = 1 << 2;
/// How often a board that only passes its sticks is asked for them, how long
/// its answer is waited for, and after how long without one it is let go.
/// As often as it can answer (in 0.9 ms). It is never asked again before it
/// has answered or `PASS_WAIT` is up, so a slow board is not piled upon.
const PASS_EVERY: Duration = Duration::from_millis(1);
const PASS_WAIT: Duration = Duration::from_millis(20);
const PASS_QUIET: Duration = Duration::from_millis(300);
/// The sim's input device meanwhile (what it starts with says a receiver
/// flies: `InputHub::flies_by_receiver`).
fn passing_device() -> String {
    format!("{RECEIVER_FLYING} (hardware-in-the-loop board)")
}

/// The sticks of a board that only passes them, from its answers.
#[derive(Default)]
struct Passing {
    incoming: Vec<u8>,
    switches: ReceiverSwitches,
    flying: bool,
}

impl Passing {
    /// Take in what the board has sent; true if an answer was among it.
    fn take(&mut self, bytes: &[u8], hub: &InputHub, map: &InputMap) -> bool {
        self.incoming.extend_from_slice(bytes);
        let mut last = None;
        let mut at = 0;
        while let Some((reply, end)) = next_reply(&self.incoming[at..]) {
            at += end;
            if let Reply { v2: true, ok: true, cmd: CMD_HITL, payload } = reply {
                last = parse_answer(payload).or(last);
            }
        }
        self.incoming.drain(..at);
        if self.incoming.len() > 4096 {
            self.incoming.clear();
        }
        let Some(answer) = last else { return false };
        if answer.disabled & RX_LOST != 0 || answer.channels.len() < 4 {
            self.stop(hub);
        } else {
            if !self.flying {
                self.flying = true;
                hub.set_device(Some(passing_device()));
            }
            self.switches.fly(hub, map, &radio_order(&answer.channels));
        }
        true
    }

    /// No sticks any more: failsafe.
    fn stop(&mut self, hub: &InputHub) {
        if std::mem::take(&mut self.flying) {
            hub.set_device(None);
        }
        self.switches = ReceiverSwitches::default();
    }
}

/// Fly with the receiver of a hardware-in-the-loop board without the board
/// flying anything: until it is unplugged or falls silent, the sim takes it
/// to fly the craft, or another device is chosen.
pub(crate) fn pass_sticks(port: &Port, path: &Path, hub: &Weak<InputHub>) {
    let start = Instant::now();
    let mut passing = Passing::default();
    let mut answered = start;
    let mut buf = [0u8; 1024];
    while let Some(hub) = hub.upgrade() {
        let map = hub.map();
        let asked = Instant::now();
        let mut going = !crate::readers_stopping() && !is_taken(path) && crate::crsf_input::wanted(&map, path);
        if going {
            // A craft at rest, held: the board stays on the simulated
            // sensors and will not arm.
            let still = request(&Request {
                time_us: start.elapsed().as_micros() as u32,
                hold: true,
                gyro: Vec3::ZERO,
                change: Vec3::ZERO,
                accel: Vec3::new(0.0, STANDARD_GRAVITY, 0.0),
                rpm: &[],
                battery: None,
                shaking: None,
                pressure: None,
                gps: None,
            });
            going = port.write(&msp2_frame(CMD_HITL, &still));
        }
        while going {
            let left = PASS_WAIT.saturating_sub(asked.elapsed());
            if left.is_zero() || !port.wait_readable(left) {
                break;
            }
            match port.read(&mut buf) {
                Some(n) if passing.take(&buf[..n], &hub, &map) => {
                    answered = Instant::now();
                    break;
                }
                Some(_) => {}
                None => going = false,
            }
        }
        if !going || answered.elapsed() > PASS_QUIET {
            passing.stop(&hub);
            return;
        }
        drop(hub);
        std::thread::sleep(PASS_EVERY.saturating_sub(asked.elapsed()));
    }
}

impl FlightController for BetaflightHitl {
    fn step(&mut self, input: &FcInput) -> Outputs {
        self.time_us += (input.dt as f64 * 1e6).round() as u64;
        self.link.steps += 1;
        let mut fresh = self.receive();
        // The answer to the step before's frame, if it is on its way.
        let until = Instant::now() + WAIT_FOR_ANSWER;
        while self.awaiting.is_some() && !self.gone {
            let left = until.saturating_duration_since(Instant::now());
            if left.is_zero() || !self.port.wait_readable(left) {
                break;
            }
            fresh |= self.receive();
        }
        if fresh {
            self.last_answer = Instant::now();
        } else {
            self.link.missed += 1;
        }
        if self.last_answer.elapsed() > QUIET {
            self.motors = [0.0; MAX_ROTORS];
        }

        // The true rates and forces: the board shakes them itself.
        let rates = input.state.angular_velocity;
        let (change, ahead) = rate_change(self.last_rates, rates, input.dt);
        self.last_rates = Some(rates);
        self.lead = next_lead(self.lead, self.answered.map(|t| (self.time_us as u32).wrapping_sub(t)), input.dt);
        let rpm: Vec<f32> = input.state.rotor_speed[..self.rotors.min(MAX_ROTORS)]
            .iter()
            .map(|w| w * 60.0 / std::f32::consts::TAU)
            .collect();
        let request = request(&Request {
            time_us: self.time_us as u32,
            hold: false,
            gyro: rates + ahead * self.lead,
            change,
            accel: input.state.accel_body,
            rpm: &rpm,
            battery: Some((input.state.battery_voltage, input.state.battery_current)),
            shaking: Some((input.noise, input.vibration_reference, input.dt)),
            pressure: Some(crate::frames::pressure_at(self.nav.barometer(input)) as f32),
            gps: self.gps_due(input.dt).then(|| GpsReport::from_reading(&input.gps)),
        });
        self.send(&msp2_frame(CMD_HITL, &request));
        self.last_request = request;
        self.awaiting = Some(self.time_us as u32);

        self.motors.into()
    }

    /// Paused: the same frame again, saying so; the board holds.
    fn hold(&mut self) {
        if self.last_request.len() < 2 {
            return;
        }
        self.held_at = Some(Instant::now());
        let mut held = self.last_request.clone();
        held[1] |= HOLD;
        self.send(&msp2_frame(CMD_HITL, &held));
        if self.receive() {
            self.last_answer = Instant::now();
        }
    }

    fn reset(&mut self) {
        // The board's state survives a respawn, as it would if you carried
        // the craft back to the start (it is disarmed from the radio); the
        // jump in the rates is not passed on as a rate of change.
        self.last_rates = None;
    }

    /// Flown from the radio, through the board: the sim never sees the
    /// sticks, so it must not try to help.
    fn takes_orders_from_elsewhere(&self) -> bool {
        true
    }

    fn motors_reversed(&self) -> bool {
        self.reversed && self.armed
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
        } else if self.refused {
            "the flight controller refuses the sim's frames (another version?)".to_owned()
        } else if self.armed {
            String::new()
        } else if self.held_at.is_some_and(|t| t.elapsed() < Duration::from_millis(200)) {
            "paused: the flight controller will not arm until the sim goes on".to_owned()
        } else {
            let why = arming_disabled_message(self.disabled);
            match &self.warning {
                Some(w) if why.is_empty() => w.clone(),
                Some(w) => format!("{why}; {w}"),
                None => why,
            }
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

/// Whether the board answers as a hardware-in-the-loop build of this
/// version, and how it is set up. A request of version 0 changes nothing.
fn identify(port: &Port) -> io::Result<Setup> {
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
                        "the flight controller runs Betaflight without hardware in the loop: flash it with betaflight_hitl_<your board>.hex from github.com/koziserek/POLOT-HITLfirmwares (or one built from patches/betaflight-hitl.patch)",
                    ));
                }
                return parse_setup(reply.payload).ok_or_else(|| {
                    io::Error::new(
                        ErrorKind::Unsupported,
                        "the flight controller's hardware-in-the-loop firmware is older than the sim's: flash it with the newest betaflight_hitl_<your board>.hex from github.com/koziserek/POLOT-HITLfirmwares",
                    )
                });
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

/// How long a board may take to restart and be back on its port.
const RESTART: Duration = Duration::from_secs(10);

/// Have a board that flies restart into hardware in the loop, for that one
/// run. It does so only if it is disarmed; no other build minds.
pub(crate) fn restart(port: &Port) {
    port.write(&msp2_frame(CMD_HITL, b"\0HITL"));
    // Its answer first: closed at once, the port might drop the request.
    port.gather(Duration::from_millis(100));
}

/// How often the GPS's report is sent, s.
const GPS_EVERY_S: f32 = 0.05;

/// A request that a hardware-in-the-loop build answers with its version and
/// setup, changing nothing; any other Betaflight with an error.
pub(crate) fn probe() -> Vec<u8> {
    msp2_frame(CMD_HITL, &[0])
}

/// A hardware-in-the-loop build's answer to [`probe`] in `data`: whether the
/// board is flying (`Setup::flying`). `None` if there is no such answer.
pub(crate) fn answers_as_hitl(data: &[u8]) -> Option<bool> {
    let mut at = 0;
    while let Some((reply, end)) = next_reply(&data[at..]) {
        at += end;
        if reply.v2 && reply.ok && reply.cmd == CMD_HITL {
            return Some(parse_setup(reply.payload).is_some_and(|s| s.flying));
        }
    }
    None
}

/// What a frame to the board carries, in the sim's terms.
pub(crate) struct Request<'a> {
    pub time_us: u32,
    pub hold: bool,
    /// True body rates, rad/s, their rate of change, rad/s/s, and specific
    /// force, m/s², in the sim's body axes.
    pub gyro: Vec3,
    pub change: Vec3,
    pub accel: Vec3,
    pub rpm: &'a [f32],
    /// Battery voltage, V, and current, A.
    pub battery: Option<(f32, f32)>,
    /// How the sensors shake and hiss, the rotor speed (rad/s) at which a
    /// rotor shakes them by the nominal amount, and the step at which the
    /// noise is given per sample, s.
    pub shaking: Option<(SensorNoise, f32, f32)>,
    /// Air pressure, Pa: the barometer.
    pub pressure: Option<f32>,
    /// The GPS's report, now and then.
    pub gps: Option<GpsReport>,
}

/// One GPS report as the board takes it (see `fc/hitl.h`).
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) struct GpsReport {
    /// Degrees * 1e7.
    pub latitude: i32,
    pub longitude: i32,
    /// Above sea level, cm.
    pub altitude_cm: i32,
    /// North, east, down, cm/s.
    pub velocity: [i16; 3],
    pub ground_speed: u16,
    /// Degrees * 10, clockwise from north.
    pub course: u16,
    /// 0 none, 2 2D, 3 3D.
    pub fix: u8,
    pub satellites: u8,
    /// Accuracy across and up, cm.
    pub accuracy: [u16; 2],
}

impl GpsReport {
    pub fn from_reading(gps: &GpsReading) -> Self {
        let (latitude, longitude, altitude) = crate::frames::geodetic(gps.position);
        let [n, e, d] = crate::frames::ned(gps.velocity);
        let cm = |v: f32| (v * 100.0).round().clamp(i16::MIN as f32, i16::MAX as f32) as i16;
        let mut course = e.atan2(n).to_degrees();
        if course < 0.0 {
            course += 360.0;
        }
        Self {
            latitude: (latitude * 1e7).round() as i32,
            longitude: (longitude * 1e7).round() as i32,
            altitude_cm: (altitude * 100.0).round() as i32,
            velocity: [cm(n), cm(e), cm(d)],
            ground_speed: (n.hypot(e) * 100.0).round().min(u16::MAX as f32) as u16,
            course: (course * 10.0).round() as u16 % 3600,
            fix: match gps.fix {
                GpsFix::None => 0,
                GpsFix::Fix2d => 2,
                GpsFix::Fix3d => 3,
            },
            satellites: gps.satellites,
            accuracy: [(gps.eph * 100.0).round().min(u16::MAX as f32) as u16, (gps.epv * 100.0).round().min(u16::MAX as f32) as u16],
        }
    }
}

/// The request's payload (see `fc/hitl.h`), in Betaflight's body axes (X
/// forward, Y left, Z up; roll right, pitch nose down and yaw nose left
/// positive), deg/s and g.
pub(crate) fn request(r: &Request) -> Vec<u8> {
    let mut p = Vec::with_capacity(160);
    let put = |p: &mut Vec<u8>, v: f32| p.extend_from_slice(&v.to_le_bytes());
    p.push(VERSION);
    p.push(if r.hold { HOLD } else { 0 });
    p.extend_from_slice(&r.time_us.to_le_bytes());
    for v in [rates_to_betaflight(r.gyro), rates_to_betaflight(r.change)] {
        for c in v.to_array() {
            put(&mut p, c.to_degrees());
        }
    }
    for c in axes_to_betaflight(r.accel).to_array() {
        put(&mut p, c / STANDARD_GRAVITY);
    }
    p.push(r.rpm.len() as u8);
    for &rpm in r.rpm {
        put(&mut p, rpm);
    }
    let (voltage, current) = r.battery.unwrap_or((0.0, 0.0));
    put(&mut p, voltage);
    put(&mut p, current);
    if let Some((noise, reference, dt)) = r.shaking {
        put(&mut p, reference * 60.0 / std::f32::consts::TAU);
        // Coefficients of the cosine and sine sums, per Betaflight axis.
        let coefficients = |cos: Vec3, sin: Vec3, scale: f32, p: &mut Vec<u8>| {
            let (cos, sin) = (axes_to_betaflight(cos) * scale, axes_to_betaflight(sin) * scale);
            for axis in 0..3 {
                p.extend_from_slice(&cos[axis].to_le_bytes());
                p.extend_from_slice(&sin[axis].to_le_bytes());
            }
        };
        coefficients(GYRO_SHAKE_COS, GYRO_SHAKE_SIN, noise.gyro_vibration.to_degrees(), &mut p);
        coefficients(ACCEL_SHAKE_COS, ACCEL_SHAKE_SIN, noise.accel_vibration / STANDARD_GRAVITY, &mut p);
        // Per sample at the sim's rate, as a density: the same hiss per
        // hertz at the board's rates.
        let per_root_hz = (2.0 * dt).sqrt();
        put(&mut p, noise.gyro_noise.to_degrees() * per_root_hz);
        put(&mut p, noise.accel_noise / STANDARD_GRAVITY * per_root_hz);
    } else if r.pressure.is_some() || r.gps.is_some() {
        // A reference speed of 0, so that the fields after are reached:
        // the sim shakes the sensors itself.
        p.extend_from_slice(&[0; 15 * 4]);
    }
    if r.pressure.is_some() || r.gps.is_some() {
        put(&mut p, r.pressure.unwrap_or(0.0));
    }
    if let Some(g) = r.gps {
        p.extend_from_slice(&g.latitude.to_le_bytes());
        p.extend_from_slice(&g.longitude.to_le_bytes());
        p.extend_from_slice(&g.altitude_cm.to_le_bytes());
        for v in g.velocity {
            p.extend_from_slice(&v.to_le_bytes());
        }
        p.extend_from_slice(&g.ground_speed.to_le_bytes());
        p.extend_from_slice(&g.course.to_le_bytes());
        p.push(g.fix);
        p.push(g.satellites);
        p.extend_from_slice(&g.accuracy[0].to_le_bytes());
        p.extend_from_slice(&g.accuracy[1].to_le_bytes());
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
    /// It refused the request it answers (short, or not finite).
    pub refused: bool,
    /// Its flip over after crash is on: the motors turn backwards.
    pub reversed: bool,
    /// The time of the request it answers, us.
    pub time_us: u32,
    pub disabled: u32,
    /// The mixer's outputs as the motor protocol takes them.
    pub motors: Vec<f32>,
    /// Its flight mode.
    pub mode: Option<&'static str>,
    /// Its receiver's sticks (throttle, roll, pitch, yaw).
    pub sticks: Option<[f32; 4]>,
    /// Its receiver's channels, us, in Betaflight's order (roll, pitch, yaw,
    /// throttle, then the AUX channels).
    pub channels: Vec<u16>,
}

pub(crate) fn parse_answer(p: &[u8]) -> Option<Answer> {
    if *p.first()? != VERSION {
        return None;
    }
    let flags = *p.get(1)?;
    let time_us = u32::from_le_bytes(p.get(2..6)?.try_into().ok()?);
    let disabled = u32::from_le_bytes(p.get(10..14)?.try_into().ok()?);
    let count = *p.get(14)? as usize;
    // Motors as whole numbers, 16 bits each.
    let motors = (0..count)
        .map(|i| p.get(15 + 2 * i..17 + 2 * i).map(|b| u16::from_le_bytes([b[0], b[1]]) as f32))
        .collect::<Option<Vec<f32>>>()?;
    let after = 15 + 2 * count;
    let mode = p.get(after).map(|&m| match m {
        m if m & 1 != 0 => "ANGLE",
        m if m & 2 != 0 => "HORIZON",
        _ => "ACRO",
    });
    // The sticks at 16 bits, the rest a byte each, (us - 1000) / 4.
    let channels: Vec<u16> = p
        .get(after + 1)
        .map(|&c| {
            let mut at = after + 2;
            (0..c as usize)
                .map_while(|i| {
                    if i < 4 {
                        let b = p.get(at..at + 2)?;
                        at += 2;
                        Some(u16::from_le_bytes([b[0], b[1]]))
                    } else {
                        let b = *p.get(at)?;
                        at += 1;
                        Some(1000 + 4 * b as u16)
                    }
                })
                .collect()
        })
        .unwrap_or_default();
    let sticks = (channels.len() >= 4).then(|| {
        let bytes: Vec<u8> = channels[..4].iter().flat_map(|c| c.to_le_bytes()).collect();
        sticks(&bytes)
    }).flatten();
    Some(Answer {
        armed: flags & ARMED != 0,
        refused: flags & REFUSED != 0,
        reversed: flags & REVERSED != 0,
        time_us,
        disabled,
        motors,
        mode,
        sticks,
        channels,
    })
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
                if size > MAX_REPLY {
                    // Waited for, it would hold up every answer behind it.
                    at = start + 1;
                    continue;
                }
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

    fn level_request() -> Request<'static> {
        Request {
            time_us: 1234,
            hold: false,
            gyro: Vec3::new(0.0, 0.0, -1.0),
            change: Vec3::ZERO,
            accel: Vec3::new(0.0, STANDARD_GRAVITY, 0.0),
            rpm: &[100.0; 4],
            battery: Some((16.8, 2.5)),
            shaking: None,
            pressure: None,
            gps: None,
        }
    }

    fn level(hold: bool, shaking: Option<(SensorNoise, f32, f32)>) -> Vec<u8> {
        request(&Request {
            time_us: 1234,
            hold,
            gyro: Vec3::new(0.0, 0.0, -1.0),
            change: Vec3::ZERO,
            accel: Vec3::new(0.0, STANDARD_GRAVITY, 0.0),
            rpm: &[100.0; 4],
            battery: Some((16.8, 2.5)),
            shaking,
            pressure: None,
            gps: None,
        })
    }

    #[test]
    fn the_barometer_and_gps_follow_the_rest() {
        let gps = GpsReport { latitude: 473_977_420, fix: 3, satellites: 9, accuracy: [150, 300], ..GpsReport::default() };
        let base = level(false, None).len();
        let p = request(&Request { pressure: Some(95_000.5), gps: Some(gps), ..level_request() });
        // The shaking's place held with zeros (a reference speed of 0).
        assert_eq!(p.len(), base + 15 * 4 + 4 + 28);
        assert!(p[base..base + 60].iter().all(|&b| b == 0));
        assert_eq!(f32::from_le_bytes(p[base + 60..base + 64].try_into().unwrap()), 95_000.5);
        let g = &p[base + 64..];
        assert_eq!(i32::from_le_bytes(g[0..4].try_into().unwrap()), 473_977_420);
        assert_eq!((g[22], g[23]), (3, 9));
        assert_eq!(u16::from_le_bytes(g[26..28].try_into().unwrap()), 300);
    }

    #[test]
    fn a_gps_report_heads_as_a_compass_does() {
        let east = GpsReading { velocity: Vec3::new(5.0, 0.0, 0.0), fix: GpsFix::Fix3d, ..GpsReading::default() };
        let r = GpsReport::from_reading(&east);
        assert_eq!((r.course, r.ground_speed, r.velocity), (900, 500, [0, 500, 0]));
        let north_and_down = GpsReading { velocity: Vec3::new(0.0, -1.0, -2.0), ..GpsReading::default() };
        let r = GpsReport::from_reading(&north_and_down);
        assert_eq!((r.course, r.velocity, r.fix), (0, [200, 0, 100], 0));
        let home = GpsReport::from_reading(&GpsReading::default());
        assert_eq!(home.altitude_cm, (crate::frames::HOME_ALTITUDE * 100.0) as i32);
    }

    #[test]
    fn a_request_is_laid_out_as_the_board_reads_it() {
        let p = level(false, None);
        assert_eq!(p.len(), 2 + 4 + 9 * 4 + 1 + 4 * 4 + 2 * 4);
        assert_eq!(&p[..2], &[VERSION, 0]);
        assert_eq!(u32::from_le_bytes(p[2..6].try_into().unwrap()), 1234);
        let f = |i: usize| f32::from_le_bytes(p[6 + 4 * i..10 + 4 * i].try_into().unwrap());
        assert!((f(0) - 57.29578).abs() < 1e-3, "roll right in deg/s");
        assert_eq!(f(8), 1.0, "1 g up");
        assert_eq!(p[42], 4);
        // After the motor count (byte 42) and the four rpm.
        let at = |byte: usize| f32::from_le_bytes(p[byte..byte + 4].try_into().unwrap());
        assert_eq!((at(59), at(63)), (16.8, 2.5), "battery");
        assert_eq!(level(true, None)[1], HOLD);
    }

    #[test]
    fn the_shaking_goes_over_in_betaflights_axes() {
        let noise = SensorNoise::default();
        let p = level(false, Some((noise, 3400.0, 0.001)));
        assert_eq!(p.len(), 2 + 4 + 9 * 4 + 1 + 4 * 4 + 2 * 4 + 15 * 4);
        // After the battery.
        let f = |i: usize| f32::from_le_bytes(p[67 + 4 * i..71 + 4 * i].try_into().unwrap());
        assert!((f(0) - 3400.0 * 60.0 / std::f32::consts::TAU).abs() < 0.1, "reference in rpm");
        // The sim's gyro shakes along +Z (backwards) with the cosine sum:
        // Betaflight's X (forward) gets minus that.
        let gyro = |i: usize| f(1 + i);
        assert!((gyro(0) + noise.gyro_vibration.to_degrees()).abs() < 1e-4);
        // White noise: 0.3 deg/s a sample at 1 kHz is 0.3 * sqrt(2 ms) per
        // root hertz.
        assert!((f(13) - 0.3 * 0.002f32.sqrt()).abs() < 1e-6);
        // The same shaking as the sim's own sensors, for the same rotors.
        let mut d = polot_core::sensors::Disturbances::default();
        let mut state = polot_core::State::default();
        state.rotor_speed = [3400.0; MAX_ROTORS];
        let quiet = SensorNoise { gyro_noise: 0.0, accel_noise: 0.0, ..noise };
        let r = d.sample(&state, &quiet, 0.0);
        let strength = MAX_ROTORS as f32; // every rotor at angle 0: cosines 1
        let expected = axes_to_betaflight(r.gyro).x.to_degrees();
        assert!((expected - gyro(0) * strength).abs() < 1e-3, "{expected} vs {}", gyro(0) * strength);
    }

    #[test]
    fn answers_are_read_back_whatever_comes_round_them() {
        let mut payload = vec![VERSION, 0b11];
        payload.extend_from_slice(&7u32.to_le_bytes());
        payload.extend_from_slice(&8u32.to_le_bytes());
        payload.extend_from_slice(&(1u32 << 2).to_le_bytes());
        payload.push(4);
        for m in [0u16, 48, 1048, 2047] {
            payload.extend_from_slice(&m.to_le_bytes());
        }
        let mut stream = b"\xc8\x0c garbage $".to_vec();
        stream.extend(reply_v2(CMD_HITL, &payload));
        stream.extend(crate::rotorflight::msp_request(150, &[1, 2]).iter().map(|&b| if b == b'<' { b'>' } else { b }));
        let (reply, end) = next_reply(&stream).unwrap();
        assert!(reply.v2 && reply.ok && reply.cmd == CMD_HITL);
        let answer = parse_answer(reply.payload).unwrap();
        assert_eq!(
            answer,
            Answer {
                armed: true,
                refused: false,
                reversed: false,
                time_us: 7,
                disabled: 4,
                motors: vec![0.0, 48.0, 1048.0, 2047.0],
                mode: None,
                sticks: None,
                channels: vec![],
            }
        );
        let signals: Vec<f32> = answer.motors.iter().map(|&m| motor_signal(m)).collect();
        assert!((signals[2] - 0.5).abs() < 1e-3 && signals[3] == 1.0 && signals[1] == 0.0, "{signals:?}");
        let (reply, _) = next_reply(&stream[end..]).unwrap();
        assert_eq!((reply.v2, reply.cmd, reply.payload), (false, 150, &[1u8, 2][..]));
        // Half a frame: not yet.
        assert!(next_reply(&stream[..end - 3]).is_none() || next_reply(&stream[..end - 3]).unwrap().0.cmd != CMD_HITL);
    }

    #[test]
    fn a_full_answer_carries_the_mode_and_the_sticks() {
        let mut payload = vec![VERSION, 0];
        payload.extend_from_slice(&[0; 12]);
        payload.push(1);
        payload.extend_from_slice(&48u16.to_le_bytes());
        payload.push(0b10);
        // Six channels: the sticks at 16 bits, then two a byte each.
        payload.push(6);
        for v in [2000u16, 1250, 1500, 1000] {
            payload.extend_from_slice(&v.to_le_bytes());
        }
        payload.extend_from_slice(&[250, 125]);
        assert!(payload.len() + 9 <= 64, "one USB packet");
        let answer = parse_answer(&payload).unwrap();
        assert_eq!(answer.mode, Some("HORIZON"));
        assert_eq!(answer.sticks, Some([0.0, 1.0, -0.5, 0.0]));
        assert_eq!(answer.channels, vec![2000, 1250, 1500, 1000, 2000, 1500]);
        // Cut short: the motors still count, what is cut is not taken.
        let answer = parse_answer(&payload[..payload.len() - 7]).unwrap();
        assert_eq!((answer.motors.len(), answer.sticks), (1, None));
    }

    #[test]
    fn the_boards_channels_become_the_sims_sticks() {
        let p: Vec<u8> = [2000u16, 1250, 1500, 1000, 2000].iter().flat_map(|v| v.to_le_bytes()).collect();
        assert_eq!(sticks(&p), Some([0.0, 1.0, -0.5, 0.0]));
        assert_eq!(sticks(&p[..6]), None);
    }

    #[test]
    fn the_board_says_how_it_is_set_up_and_the_sim_checks_it() {
        let p = [VERSION, 1, 4, 1, 0x40, 0x1f, 0xd0, 0x07, 14, 0];
        let setup = parse_setup(&p).unwrap();
        assert_eq!((setup.gyro_hz, setup.pid_hz, setup.poles), (8000, 2000, 14));
        assert_eq!(check_setup(&setup, 4), Ok(None));
        assert!(check_setup(&setup, 6).is_err());
        assert!(check_setup(&Setup { dshot: false, ..setup }, 4).is_err());
        assert!(check_setup(&Setup { reversed: true, ..setup }, 4).is_err());
        assert!(check_setup(&Setup { dshot_telemetry: false, ..setup }, 4).unwrap().is_some());
        assert!(!setup.flying, "a build for the sim only that does not say");
        for (said, flying) in [(0, false), (1, true), (2, false)] {
            let p = [&p[..], &[said]].concat();
            assert_eq!(parse_setup(&p).unwrap().flying, flying);
            assert_eq!(answers_as_hitl(&reply_v2(CMD_HITL, &p)), Some(flying));
        }
        assert_eq!(answers_as_hitl(b"# "), None);
        // An older build answers with its version alone.
        assert_eq!(parse_setup(&[VERSION]), None);
    }

    /// A board's answer: these arming flags and channels (us, Betaflight's
    /// order).
    fn answer(disabled: u32, channels: &[u16]) -> Vec<u8> {
        let mut p = vec![VERSION, 2];
        p.extend_from_slice(&[0; 8]);
        p.extend_from_slice(&disabled.to_le_bytes());
        p.extend_from_slice(&[0, 0, channels.len() as u8]);
        for (i, us) in channels.iter().enumerate() {
            if i < 4 {
                p.extend_from_slice(&us.to_le_bytes());
            } else {
                p.push(((us - 1000) / 4) as u8);
            }
        }
        reply_v2(CMD_HITL, &p)
    }

    /// Roll right, pitch back, yaw left, throttle at a quarter, and channel
    /// 9 (the Boxer's arm switch) as given.
    fn held_sticks(arm: u16) -> [u16; 9] {
        [2000, 1250, 1000, 1250, 1000, 1000, 1000, 1000, arm]
    }

    #[test]
    fn the_delay_made_up_for_follows_the_answers_and_is_bounded() {
        let settle = |age: Option<u32>| (0..1000).fold(0.0, |lead, _| next_lead(lead, age, 0.001));
        assert_eq!(settle(None), 0.0);
        assert!((settle(Some(2000)) - 0.0025).abs() < 1e-5);
        assert_eq!((settle(Some(90_000)) * 1e3).round(), 4.0);
        // One late answer moves it by a hundredth.
        assert!(next_lead(0.0015, Some(3000), 0.001) < 0.00153);
    }

    #[test]
    fn a_board_that_only_passes_its_sticks_flies_like_a_receiver() {
        let hub = InputHub::default();
        let map = InputMap { usual_arm_channel: 8, ..InputMap::default() };
        let mut passing = Passing::default();
        // The board cannot arm (no gyro, held): the sim's craft does.
        let whole = answer(1, &held_sticks(2000));
        assert!(!passing.take(&whole[..20], &hub, &map));
        assert_eq!(hub.device(), None);
        assert!(passing.take(&whole[20..], &hub, &map));
        let (input, _) = hub.latest();
        assert_eq!((input.throttle, input.roll, input.pitch, input.yaw), (0.25, 1.0, -0.5, -1.0));
        assert!(input.arm_switch);
        assert!(hub.flies_by_receiver());

        // The radio gone: the switch stays up in the channels, the craft is
        // disarmed all the same.
        assert!(passing.take(&answer(1 | RX_LOST, &held_sticks(2000)), &hub, &map));
        assert_eq!(hub.device(), None);
        assert!(!hub.latest().0.arm_switch);
        assert_eq!(hub.latest().0.roll, 0.0);
        assert!(!hub.flies_by_receiver());
        // Back.
        assert!(passing.take(&answer(1, &held_sticks(1000)), &hub, &map));
        assert_eq!(hub.latest().0.roll, 1.0);
        assert!(!hub.latest().0.arm_switch);
    }

    /// The reading loop against a board played by the test on a
    /// pseudoterminal.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_board_is_only_ever_asked_to_hold_and_is_let_go_when_the_sim_takes_it() {
        use std::os::fd::{FromRawFd, OwnedFd};
        use std::sync::atomic::{AtomicBool, Ordering};
        let (mut ours, mut theirs) = (0, 0);
        let mut name = [0 as libc::c_char; 128];
        // SAFETY: valid places for both descriptors and the name.
        let path = unsafe {
            assert_eq!(libc::openpty(&mut ours, &mut theirs, name.as_mut_ptr(), std::ptr::null_mut(), std::ptr::null_mut()), 0);
            PathBuf::from(std::ffi::CStr::from_ptr(name.as_ptr()).to_str().unwrap())
        };
        // SAFETY: both are ours from now on.
        let (ours, _theirs) = unsafe { (OwnedFd::from_raw_fd(ours), OwnedFd::from_raw_fd(theirs)) };
        let port = Port::open(&path, Duration::from_millis(200)).unwrap();
        let hub = Arc::new(InputHub::default());
        hub.set_map(InputMap { usual_arm_channel: 8, ..InputMap::default() });
        // Found to be a hardware-in-the-loop build, as whoever passes its
        // sticks on has (a board that is only plugged in is not read).
        mark_known(&path);

        let ended = Arc::new(AtomicBool::new(false));
        let board = std::thread::spawn({
            let ended = ended.clone();
            move || {
                use std::io::{Read, Write};
                let mut end = std::fs::File::from(ours);
                let mut heard = Vec::new();
                let mut buf = [0u8; 1024];
                let mut frames = 0;
                while !ended.load(Ordering::Relaxed) {
                    let Ok(n) = end.read(&mut buf) else { break };
                    heard.extend_from_slice(&buf[..n]);
                    // `$X<`, flag, command, size, payload, checksum.
                    while heard.len() >= 9 {
                        assert_eq!(&heard[..3], b"$X<");
                        let size = u16::from_le_bytes([heard[6], heard[7]]) as usize;
                        if heard.len() < 9 + size {
                            break;
                        }
                        assert_eq!(&heard[8..10], &[VERSION, HOLD], "a frame that does not hold");
                        heard.drain(..9 + size);
                        frames += 1;
                        end.write_all(&answer(1, &held_sticks(2000))).unwrap();
                    }
                }
                frames
            }
        });
        let reader = std::thread::spawn({
            let (hub, path) = (Arc::downgrade(&hub), path.clone());
            move || pass_sticks(&port, &path, &hub)
        });
        let until = Instant::now() + Duration::from_secs(2);
        while !hub.latest().0.arm_switch {
            assert!(Instant::now() < until, "the sticks never came");
            std::thread::sleep(Duration::from_millis(5));
        }
        std::thread::sleep(Duration::from_millis(200));
        assert!(!reader.is_finished());
        // The sim takes the board to fly the craft with.
        TAKEN.lock().unwrap().push(path.clone());
        ended.store(true, Ordering::Relaxed);
        reader.join().unwrap();
        assert_eq!(hub.device(), None);
        assert!(!hub.latest().0.arm_switch);
        TAKEN.lock().unwrap().retain(|p| p != &path);
        drop(_theirs);
        assert!(board.join().unwrap() > 20);
    }

    #[test]
    fn rubbish_that_looks_like_the_start_of_a_long_reply_holds_nothing_up() {
        let whole = answer(1, &held_sticks(2000));
        // The start of a reply of 32767 bytes, which never comes.
        let mut stream = b"$X>\x00\xF0\x30\xFF\x7F".to_vec();
        stream.extend_from_slice(&whole);
        let (reply, end) = next_reply(&stream).expect("the answer behind the rubbish");
        assert!(reply.v2 && reply.ok && reply.cmd == CMD_HITL);
        assert_eq!(end, stream.len());
        // The same for an error reply; and the longest taken is still waited for.
        let mut stream = b"$X!\x00\xF0\x30\x01\x02".to_vec();
        stream.extend_from_slice(&whole);
        assert!(next_reply(&stream).is_some());
        let long = reply_v2(CMD_HITL, &[7; MAX_REPLY]);
        assert!(next_reply(&long[..long.len() - 1]).is_none());
        assert_eq!(next_reply(&long).unwrap().0.payload.len(), MAX_REPLY);
    }

    #[test]
    fn the_rates_sent_ahead_do_not_drop_back_when_they_change_fast() {
        let dt = 0.001;
        let last = Some(Vec3::new(1.0, 0.0, 0.0));
        // Just inside the limit and just beyond it, as in a hard reversal.
        let (told, ahead) = rate_change(last, Vec3::new(1.99, 0.0, 0.0), dt);
        assert!((told.x - 990.0).abs() < 0.1 && told == ahead, "{told} {ahead}");
        let (told, ahead_beyond) = rate_change(last, Vec3::new(2.01, 0.0, 0.0), dt);
        // The board is told of no knock, but the lead goes on as it was.
        assert_eq!(told, Vec3::ZERO);
        assert!((ahead_beyond - ahead).length() < 11.0, "{ahead_beyond} after {ahead}");
        // A knock: held to the limit, in its direction.
        let (told, ahead) = rate_change(last, Vec3::new(1.0, -30.0, 0.0), dt);
        assert_eq!(told, Vec3::ZERO);
        assert!((ahead - Vec3::new(0.0, -MAX_RATE_CHANGE, 0.0)).length() < 0.1, "{ahead}");
        // After a reset there is no step before.
        assert_eq!(rate_change(None, Vec3::ONE, dt), (Vec3::ZERO, Vec3::ZERO));
    }

    /// A board pulled out in flight, played by a pseudoterminal hung up.
    #[cfg(target_os = "linux")]
    #[test]
    fn a_board_that_vanishes_lets_go_of_the_sticks_and_the_arming() {
        let (board, ports_end, path) = crate::serial::test_pty();
        let port = Port::open_exclusive(&path).unwrap();
        drop(ports_end);
        let hub = Arc::new(InputHub::default());
        let mut fc = BetaflightHitl::on(port, &path, 4, None);
        fc.hub = Some(hub.clone());
        // Flying: armed from the radio, the throttle up.
        fc.armed = true;
        fc.motors = [0.5; MAX_ROTORS];
        fc.take_sticks([0.6, 0.2, 0.0, 0.0], &[1600, 1500, 1500, 1600]);
        assert_eq!(hub.device().as_deref(), Some(DEVICE));
        assert!(hub.latest().0.arm_switch);

        drop(board);
        let (controls, state) = (polot_core::Controls::default(), polot_core::State::default());
        fc.step(&FcInput {
            controls: &controls,
            imu: polot_core::Reading { gyro: Vec3::ZERO, accel: Vec3::new(0.0, STANDARD_GRAVITY, 0.0) },
            noise: SensorNoise::default(),
            vibration_reference: 3400.0,
            state: &state,
            on_ground: false,
            airspeed: 0.0,
            time: 0.0,
            dt: 0.001,
            level: false,
            range: None,
            flow: None,
            gps: GpsReading::default(),
        });
        assert!(fc.status().message.contains("gone"), "{}", fc.status().message);
        assert_eq!(fc.status().armed, Some(false));
        assert_eq!(fc.motors, [0.0; MAX_ROTORS]);
        // Failsafe, and the device free for a joystick to take.
        assert_eq!(hub.device(), None);
        assert_eq!(hub.latest().0, crate::input::PilotInput::default());
        assert!(!hub.flies_by_receiver());
        // No more comes of it, however often it is asked.
        assert!(!fc.receive());
        assert_eq!(hub.device(), None);
    }

    #[test]
    fn a_board_without_hardware_in_the_loop_says_so() {
        let mut error = msp2_frame(CMD_HITL, &[]);
        error[2] = b'!';
        let (reply, _) = next_reply(&error).unwrap();
        assert!(reply.v2 && !reply.ok);
    }
}
