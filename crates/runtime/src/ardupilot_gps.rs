//! The realistic GPS for ArduPilot.
//!
//! ArduPilot's SITL makes its GPS itself, from the position it is sent
//! (`libraries/SITL/SIM_GPS.cpp`): its JSON interface has no field for a
//! fix, a satellite count or an accuracy. What it does have are its
//! `SIM_GPS1_*` parameters, read afresh on every fix, so the receiver
//! modelled in `polot_core::gps` reaches it by two roads:
//! - the error across is added to the position it is sent (only across:
//!   its barometer reads the height of that same position);
//! - the rest are parameters set while it flies, over a MAVLink link of
//!   our own (its SERIAL2, a UDP client to us): `SIM_GPS1_ENABLE` 0 when
//!   there is no 3D fix (its simulated u-blox then says "no fix", as a real
//!   one does), `SIM_GPS1_NUMSATS` the satellites in use, `SIM_GPS1_ACC`
//!   the accuracy; and, once, its own velocity noise (`SIM_GPS1_VERR`) and
//!   slow height error (`SIM_GPS1_NOISE`, a sine wave).
//!
//! ArduPilot keeps a parameter it is sent, so a flight with the realistic
//! GPS leaves a mark (`gps-realistic` in its folder) and the next one with
//! the ideal GPS sets them back to ArduPilot's own values, as a switch
//! back to the ideal one in flight (F7) does at once.
//!
//! The optical flow sensor goes over the same link, as `OPTICAL_FLOW`
//! messages (its `FLOW_TYPE 5`, a MAVLink flow sensor): the JSON interface
//! has no field for one, and ArduPilot's own simulated sensor (`SIM_FLOW_*`)
//! knows nothing of the map, taking its height from its idea of flat ground.

use std::fs;
use std::net::{SocketAddr, UdpSocket};
use std::path::PathBuf;

use polot_core::{FlowReading, GpsFix, GpsReading};

use crate::mavlink::{checksum, next_frame};

/// Where ArduPilot's SERIAL2 sends to (`--serial2`).
pub const PORT: u16 = 14562;
const PARAM_VALUE: u32 = 22;
const PARAM_SET: u32 = 23;
/// MAVLink's checksum seed for `PARAM_SET`.
const PARAM_SET_EXTRA: u8 = 168;
const OPTICAL_FLOW: u32 = 100;
const OPTICAL_FLOW_EXTRA: u8 = 175;
/// A parameter not yet confirmed is sent again after this long, s.
const RESEND: f64 = 0.5;
/// The accuracy is passed on no more often than this, s, and only when it
/// has changed by a quarter.
const ACCURACY_EVERY: f64 = 1.0;

/// ArduPilot's own values, the ideal GPS's.
const STOCK: [(&str, f32); 7] = [
    ("SIM_GPS1_ENABLE", 1.0),
    ("SIM_GPS1_NUMSATS", 10.0),
    ("SIM_GPS1_ACC", 0.3),
    ("SIM_GPS1_VERR_X", 0.0),
    ("SIM_GPS1_VERR_Y", 0.0),
    ("SIM_GPS1_VERR_Z", 0.0),
    ("SIM_GPS1_NOISE", 0.0),
];
const ENABLE: usize = 0;
const NUMSATS: usize = 1;
const ACC: usize = 2;
/// Velocity noise and height error for the realistic receiver: its
/// 0.05 m/s across and 0.08 up as a standard deviation (ArduPilot draws
/// uniformly from minus to plus the value: sqrt(3) times as much), and its
/// 2 m up as near as a sine wave of 2 m comes (1.4 m RMS).
const REALISTIC_NOISE: [(usize, f32); 4] = [(3, 0.087), (4, 0.087), (5, 0.14), (6, 2.0)];

pub struct GpsLink {
    socket: UdpSocket,
    firmware: Option<SocketAddr>,
    /// Values wanted, the last confirmed, and when each was last sent.
    wanted: [f32; STOCK.len()],
    confirmed: [Option<f32>; STOCK.len()],
    last: [Option<f32>; STOCK.len()],
    sent_at: [f64; STOCK.len()],
    /// The realistic GPS is in use, and when the accuracy was last passed on.
    realistic: bool,
    accuracy_at: f64,
    mark: PathBuf,
    sequence: u8,
    pending: Vec<u8>,
}

impl GpsLink {
    /// The link, for the firmware running in `workdir`. `None` if the port
    /// is taken: ArduPilot then flies with whatever GPS it had.
    pub fn open(workdir: &std::path::Path) -> Option<Self> {
        let socket = UdpSocket::bind(("127.0.0.1", PORT)).ok()?;
        socket.set_nonblocking(true).ok()?;
        Some(Self {
            socket,
            firmware: None,
            wanted: STOCK.map(|(_, v)| v),
            confirmed: [None; STOCK.len()],
            last: [None; STOCK.len()],
            sent_at: [f64::NEG_INFINITY; STOCK.len()],
            realistic: false,
            accuracy_at: f64::NEG_INFINITY,
            mark: workdir.join("gps-realistic"),
            sequence: 0,
            pending: Vec::new(),
        })
    }

    /// What to give ArduPilot's `--serial2`.
    pub fn serial() -> String {
        format!("udpclient:127.0.0.1:{PORT}")
    }

    /// Follow the receiver's report `gps` at sim time `time`.
    pub fn step(&mut self, gps: &GpsReading, time: f64) {
        self.receive();
        if gps.realistic {
            if !self.realistic {
                self.realistic = true;
                let _ = fs::write(&self.mark, "SIM_GPS1_* set by POLOT's realistic GPS\n");
                for (i, v) in REALISTIC_NOISE {
                    self.wanted[i] = v;
                }
            }
            // Its simulated receiver has a fix or none: a 2D one, of no use to
            // it for flying, counts as none.
            self.wanted[ENABLE] = if gps.fix == GpsFix::Fix3d { 1.0 } else { 0.0 };
            if gps.fix != GpsFix::None {
                self.wanted[NUMSATS] = gps.satellites as f32;
                let said = self.wanted[ACC];
                let now = (gps.eph * 10.0).round() / 10.0;
                if time - self.accuracy_at >= ACCURACY_EVERY && (now - said).abs() > 0.25 * said {
                    self.wanted[ACC] = now;
                    self.accuracy_at = time;
                }
            }
        } else if self.realistic {
            // Back to the ideal one in flight (F7): ArduPilot's own values,
            // and a fix whatever the realistic one last said.
            self.realistic = false;
            self.wanted = STOCK.map(|(_, v)| v);
        } else if !self.mark.exists() {
            // Ideal, and nothing of ours left over: leave it be.
            return;
        }
        let Some(firmware) = self.firmware else { return };
        let mut all = true;
        for i in 0..STOCK.len() {
            if self.confirmed[i] == Some(self.wanted[i]) {
                continue;
            }
            all = false;
            // A change goes at once; one not confirmed, again after a while.
            if self.last[i] != Some(self.wanted[i]) || time - self.sent_at[i] >= RESEND {
                let frame = self.param_set(STOCK[i].0, self.wanted[i]);
                let _ = self.socket.send_to(&frame, firmware);
                self.sent_at[i] = time;
                self.last[i] = Some(self.wanted[i]);
            }
        }
        if all && !self.realistic {
            // Set back to ArduPilot's own: the mark goes.
            let _ = fs::remove_file(&self.mark);
        }
    }

    /// Take what ArduPilot has sent: where it is, and the parameters it
    /// says it now has.
    fn receive(&mut self) {
        let mut buf = [0u8; 2048];
        while let Ok((n, from)) = self.socket.recv_from(&mut buf) {
            self.firmware = Some(from);
            self.pending.extend_from_slice(&buf[..n]);
        }
        let mut at = 0;
        while let Some((f, next)) = next_frame(&self.pending, at) {
            let (id, payload) = (f.id, f.payload);
            if id == PARAM_VALUE && payload.len() >= 9 {
                // Its value, count and index, then its name (MAVLink 2
                // leaves trailing zeros off).
                let mut whole = [0u8; 25];
                let n = payload.len().min(25);
                whole[..n].copy_from_slice(&payload[..n]);
                let value = f32::from_le_bytes([whole[0], whole[1], whole[2], whole[3]]);
                let name = &whole[8..24];
                let name = &name[..name.iter().position(|&b| b == 0).unwrap_or(16)];
                if let Some(i) = STOCK.iter().position(|(n, _)| n.as_bytes() == name) {
                    let have = (value - self.wanted[i]).abs() < 1e-4;
                    self.confirmed[i] = have.then_some(self.wanted[i]);
                }
            }
            at = next;
        }
        self.pending.drain(..at);
        if self.pending.len() > 8192 {
            self.pending.clear();
        }
    }

    /// Pass on a reading of the optical flow sensor taken at `time`.
    pub fn send_flow(&mut self, flow: &FlowReading, time: f64) {
        self.receive();
        let Some(firmware) = self.firmware else { return };
        self.sequence = self.sequence.wrapping_add(1);
        let frame = optical_flow(self.sequence, flow, time);
        let _ = self.socket.send_to(&frame, firmware);
    }

    fn param_set(&mut self, name: &str, value: f32) -> Vec<u8> {
        self.sequence = self.sequence.wrapping_add(1);
        param_set(self.sequence, name, value)
    }
}

/// A `PARAM_SET` for ArduPilot (system 1, its autopilot), from a ground
/// station's system id so that it is taken.
fn param_set(sequence: u8, name: &str, value: f32) -> Vec<u8> {
    let mut payload = Vec::with_capacity(23);
    payload.extend_from_slice(&value.to_le_bytes());
    payload.extend_from_slice(&[1, 1]);
    let mut id = [0u8; 16];
    let n = name.len().min(16);
    id[..n].copy_from_slice(&name.as_bytes()[..n]);
    payload.extend_from_slice(&id);
    // MAV_PARAM_TYPE_REAL32; ArduPilot goes by the parameter's own type.
    payload.push(9);
    let mut out = vec![0xFD, payload.len() as u8, 0, 0, sequence, 255, 190];
    out.extend_from_slice(&PARAM_SET.to_le_bytes()[..3]);
    out.extend_from_slice(&payload);
    let crc = checksum(&[PARAM_SET_EXTRA], checksum(&out[1..], 0xFFFF));
    out.extend_from_slice(&crc.to_le_bytes());
    out
}

/// An `OPTICAL_FLOW` for ArduPilot: the flow as rates (rad/s, its
/// `flow_rate_x`/`_y`, which it prefers to the old whole-number fields), in
/// the sensor's own signs, which are ArduPilot's as they are PX4's (see
/// `AP_OpticalFlow_SITL`). ArduPilot takes the body's rates from its own
/// gyro, so the sensor's are not sent.
fn optical_flow(sequence: u8, flow: &FlowReading, time: f64) -> Vec<u8> {
    let rate = flow.rate();
    let mut payload = Vec::with_capacity(34);
    payload.extend_from_slice(&((time * 1e6) as u64).to_le_bytes());
    // Compensated flow in m/s: not given.
    payload.extend_from_slice(&0f32.to_le_bytes());
    payload.extend_from_slice(&0f32.to_le_bytes());
    payload.extend_from_slice(&flow.distance.unwrap_or(-1.0).to_le_bytes());
    payload.extend_from_slice(&0i16.to_le_bytes());
    payload.extend_from_slice(&0i16.to_le_bytes());
    payload.extend_from_slice(&[0, flow.quality]);
    payload.extend_from_slice(&rate.x.to_le_bytes());
    payload.extend_from_slice(&rate.y.to_le_bytes());
    let mut out = vec![0xFD, payload.len() as u8, 0, 0, sequence, 255, 190];
    out.extend_from_slice(&OPTICAL_FLOW.to_le_bytes()[..3]);
    out.extend_from_slice(&payload);
    let crc = checksum(&[OPTICAL_FLOW_EXTRA], checksum(&out[1..], 0xFFFF));
    out.extend_from_slice(&crc.to_le_bytes());
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_flow_goes_as_rates() {
        let flow = FlowReading {
            flow: polot_core::glam::Vec2::new(0.01, -0.004),
            interval: 0.02,
            distance: Some(2.5),
            quality: 180,
            ..FlowReading::default()
        };
        let frame = optical_flow(3, &flow, 12.5);
        let (f, next) = next_frame(&frame, 0).expect("a whole frame");
        let p = f.payload;
        assert_eq!((f.id, next, p.len()), (OPTICAL_FLOW, frame.len(), 34));
        let at = |i: usize| f32::from_le_bytes(p[i..i + 4].try_into().unwrap());
        assert_eq!(u64::from_le_bytes(p[..8].try_into().unwrap()), 12_500_000);
        assert_eq!((at(16), p[25]), (2.5, 180));
        assert!((at(26) - 0.5).abs() < 1e-6 && (at(30) + 0.2).abs() < 1e-6);
    }

    #[test]
    fn a_param_set_reads_back() {
        let frame = param_set(7, "SIM_GPS1_ENABLE", 0.0);
        let (f, next) = next_frame(&frame, 0).expect("a whole frame");
        let (id, payload) = (f.id, f.payload);
        assert_eq!((id, next, payload.len()), (PARAM_SET, frame.len(), 23));
        assert_eq!(&payload[..4], &0f32.to_le_bytes());
        assert_eq!(&payload[4..6], &[1, 1]);
        assert_eq!(&payload[6..21], b"SIM_GPS1_ENABLE");
    }
}
