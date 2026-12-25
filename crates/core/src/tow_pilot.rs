//! The programs that fly the two craft of a tow by themselves, and
//! [`TowFlight`], which shares the craft out between them and the pilot.
//!
//! Each program reads its craft's state and gives the sticks a pilot would
//! give the built-in controller in angle mode: a bank and a nose attitude
//! (a plane), a tilt and a rate of climb (a multirotor), the throttle or
//! the airbrakes. Nothing here reaches past the sticks, so a pilot can take
//! any of it over at any moment and hand it back.
//!
//! The field is taken to be level: heights are counted from where the tug
//! stood at the start, and from the landing spot's own height.

use glam::{Vec2, Vec3};

use crate::control::{Controls, FlightMode};
use crate::fc::{PLANE_LEVEL_BANK, PLANE_LEVEL_PITCH};
use crate::params::DroneParams;
use crate::sim::Sim;
use crate::tow::{hook, Craft, Pair, Tow};

/// A point or a direction on the ground: X east, Y south (the world's Z).
fn flat(v: Vec3) -> Vec2 {
    Vec2::new(v.x, v.z)
}

/// The turn from one direction over the ground to another, rad: positive
/// to the right.
fn turn_to(from: Vec2, to: Vec2) -> f32 {
    (from.x * to.y - from.y * to.x).atan2(from.dot(to))
}

/// The direction to the right of `ahead`.
fn right_of(ahead: Vec2) -> Vec2 {
    Vec2::new(-ahead.y, ahead.x)
}

/// A bearing from north, clockwise, rad.
fn bearing(v: Vec2) -> f32 {
    v.x.atan2(-v.y)
}

/// The speed a plane stalls at in level flight, m/s, from its wing: each
/// piece's lift at its stalling angle, as the flight model has it. Within
/// a few per cent of what the airframes' tests measure in flight.
pub fn stall_speed(p: &DroneParams) -> f32 {
    let most: f32 = p
        .panels
        .iter()
        .filter(|w| w.normal.y > 0.7 && w.position.z < 0.4)
        .map(|w| w.area * std::f32::consts::TAU * w.aspect / (w.aspect + 2.0) * w.stall)
        .sum();
    if most <= 0.0 {
        return 0.0;
    }
    (2.0 * p.mass * p.gravity / (p.air_density * most)).sqrt()
}

/// The airspeed a glider is towed at, m/s: 1.55 times its stall, which is
/// above its best glide and below 1.6 times its stall, where it grows hard
/// to hold down behind the tug; and no slower than 1.3 times the stall of
/// a tug that flies on a wing. (For the glider and the towplane here: 12.2.)
pub fn tow_speed(tug: &DroneParams, glider: &DroneParams) -> f32 {
    let towed = 1.55 * stall_speed(glider);
    if tug.is_plane() {
        towed.max(1.3 * stall_speed(tug))
    } else {
        towed
    }
}

/// What a program reads off its craft.
struct Seen {
    at: Vec2,
    /// Above the field, m, as it stands on it.
    height: f32,
    airspeed: f32,
    /// Speed and direction over the ground; the way the nose points while
    /// it is too slow for its track to say.
    ground_speed: f32,
    course: Vec2,
    heading: Vec2,
    /// Banked to the right, rad, and the nose above the horizon.
    bank: f32,
    climb: f32,
}

fn seen(sim: &Sim, field: f32) -> Seen {
    let s = &sim.state;
    let ahead = s.rotation * Vec3::NEG_Z;
    let heading = flat(ahead).try_normalize().unwrap_or(Vec2::NEG_Y);
    let over = flat(s.velocity);
    let up = s.rotation.inverse() * Vec3::Y;
    Seen {
        at: flat(s.position),
        height: s.position.y - field - sim.params.stance(),
        airspeed: -(s.rotation.inverse() * (s.velocity - sim.wind_now)).z,
        ground_speed: over.length(),
        course: if over.length() > 3.0 { over.normalize() } else { heading },
        heading,
        bank: (-up.x).atan2(up.y),
        climb: s.velocity.y,
    }
}

/// The sticks that ask a plane's angle mode for a bank to the right and a
/// nose above the horizon, rad.
fn plane_sticks(p: &DroneParams, bank: f32, nose: f32) -> (f32, f32) {
    (
        (bank / PLANE_LEVEL_BANK.to_radians()).clamp(-1.0, 1.0),
        ((p.plane.level_nose - nose) / PLANE_LEVEL_PITCH.to_radians()).clamp(-1.0, 1.0),
    )
}

/// The bank that turns a plane on to a course it is `off` rad to the left
/// of, within about `QUICK` seconds.
fn bank_for(off: f32, speed: f32, gravity: f32, most: f32) -> f32 {
    const QUICK: f32 = 2.5;
    (speed.max(6.0) / (gravity * QUICK) * off).clamp(-most, most)
}

/// Which way to go to join and follow the line through `a` along `dir`,
/// from `p`: towards a point `ahead` m further along it.
fn along_line(p: Vec2, a: Vec2, dir: Vec2, ahead: f32) -> Vec2 {
    let off = p - a;
    let across = off - dir * off.dot(dir);
    (dir * ahead - across).try_normalize().unwrap_or(dir)
}

/// Which way to go to join and follow the circle round `centre`, clockwise
/// seen from above (a right turn) or not.
fn round_circle(p: Vec2, centre: Vec2, radius: f32, clockwise: bool, ahead: f32) -> Vec2 {
    let q = p - centre;
    let d = q.length().max(0.1);
    let radial = q / d;
    let tangent = if clockwise { right_of(radial) } else { -right_of(radial) };
    (tangent * ahead - radial * (d - radius)).try_normalize().unwrap_or(tangent)
}

/// How far round a circle there is still to go to the point at `to` from
/// the point at `from` (both as seen from its centre), rad, 0 to a whole turn.
fn round_to(from: Vec2, to: Vec2, clockwise: bool) -> f32 {
    let turn = bearing(to) - bearing(from);
    (if clockwise { turn } else { -turn }).rem_euclid(std::f32::consts::TAU)
}

/// Airspeed held with the nose: up when too fast, down when too slow, and
/// what that leaves over learnt slowly. (The gains are those the airframes'
/// own tests hold a climb's speed with.)
#[derive(Clone, Copy, Debug, Default)]
struct SpeedHold {
    held: f32,
}

impl SpeedHold {
    fn nose(&mut self, p: &DroneParams, airspeed: f32, wanted: f32, dt: f32, (low, high): (f32, f32)) -> f32 {
        let fast = airspeed - wanted;
        self.held = (self.held + 0.02 * fast * dt).clamp(-0.3, 0.5);
        (p.plane.level_nose + self.held + 0.06 * fast).clamp(low, high)
    }
}

/// The oval a towplane climbs round: out along the take-off heading, a
/// half turn to the left, back past the field, a half turn on to the
/// take-off heading again, which is also its final approach.
const OVAL_OUT: f32 = 250.0;
const OVAL_BACK: f32 = 330.0;
const OVAL_RADIUS: f32 = 60.0;
/// How far before where it started the towplane's approach meets the
/// ground, m, for the speed over the ground it comes in at: it floats for
/// some 2.2 s from where it raises its nose, and rolls 1.2 m for each
/// (m/s)² it touches at, on wheels without brakes. Measured here (25 m and
/// 138 m from 11.5 m/s in still air; 17 m and 46 m from 7.8 m/s against
/// 3.7 m/s of wind), not worked out.
fn tug_touchdown(speed: f32) -> f32 {
    (2.2 * speed + 1.2 * speed * speed).min(OVAL_BACK - 60.0)
}
/// Its approach, height for distance to go: a little steeper than it
/// glides with the motor stopped (10.4 to 1 at best), so that the throttle
/// has something to hold it with either way.
const TUG_SLOPE: f32 = 0.11;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum TugPhase {
    Waiting,
    Slack,
    Run,
    Climb,
    Level,
    Descend,
    Approach,
    Flare,
    RollOut,
    Landed,
}

/// The towplane's program: it takes up the slack, takes off, climbs round
/// the oval at the tow speed, levels off at the height asked, lets the
/// line go, comes down round the same oval and lands where it started.
pub struct TugPlane {
    phase: TugPhase,
    /// Where it stood at the start (on the ground), and the take-off heading.
    origin: Vec3,
    ahead: Vec2,
    tow_speed: f32,
    stall: f32,
    /// Above the field, m.
    pub release_height: f32,
    /// Where on the oval it is: 0 out, 1 the far turn, 2 back, 3 the near turn.
    leg: u8,
    speed: SpeedHold,
    /// Seconds in the present phase.
    clock: f32,
    /// On the way back: low enough to leave the oval for the approach.
    cleared: bool,
    /// How far before its start it means to touch down, m.
    touchdown: f32,
}

impl TugPlane {
    pub fn new(tug: &DroneParams, glider: &DroneParams, release_height: f32) -> Self {
        Self {
            phase: TugPhase::Waiting,
            origin: Vec3::ZERO,
            ahead: Vec2::NEG_Y,
            tow_speed: tow_speed(tug, glider),
            stall: stall_speed(tug),
            release_height,
            leg: 0,
            speed: SpeedHold::default(),
            clock: 0.0,
            cleared: false,
            touchdown: tug_touchdown(1.3 * stall_speed(tug)),
        }
    }

    /// Standing at the start of a tow: here is the field.
    pub fn begin(&mut self, sim: &Sim) {
        self.origin = sim.state.position - Vec3::Y * sim.params.stance();
        self.ahead = seen(sim, 0.0).heading;
        self.to(TugPhase::Waiting);
        self.leg = 0;
        self.speed = SpeedHold::default();
        self.cleared = false;
    }

    /// Given the craft after somebody else flew it: go on from what it is
    /// doing now.
    pub fn take_over(&mut self, sim: &Sim, attached: bool) {
        let v = seen(sim, self.origin.y);
        self.speed = SpeedHold::default();
        self.cleared = false;
        self.leg = if v.course.dot(self.ahead) > 0.0 { 0 } else { 2 };
        self.to(if sim.on_ground && v.ground_speed < 1.0 {
            if attached { TugPhase::Waiting } else { TugPhase::Landed }
        } else if sim.on_ground || v.height < 1.5 {
            if attached { TugPhase::Run } else { TugPhase::RollOut }
        } else if attached {
            TugPhase::Climb
        } else {
            TugPhase::Descend
        });
    }

    fn to(&mut self, phase: TugPhase) {
        if phase == TugPhase::Descend {
            // What the nose learnt in the climb is not for the way down:
            // kept, the tug slowed to within a twentieth of its stall
            // before the nose came down.
            self.speed = SpeedHold::default();
        }
        self.phase = phase;
        self.clock = 0.0;
    }

    pub fn phase(&self) -> &'static str {
        match self.phase {
            TugPhase::Waiting => "waiting",
            TugPhase::Slack => "taking up slack",
            TugPhase::Run => "ground run",
            TugPhase::Climb => "climbing on tow",
            TugPhase::Level => "levelling to release",
            TugPhase::Descend => "descending",
            TugPhase::Approach => "approach",
            TugPhase::Flare => "flare",
            TugPhase::RollOut => "rolling out",
            TugPhase::Landed => "landed",
        }
    }

    /// Where the oval sends it from here, and the bank its turns take
    /// besides; moves on to the next leg when this one is done.
    fn oval(&mut self, v: &Seen, gravity: f32) -> (Vec2, f32) {
        let o = flat(self.origin);
        let (ahead, left) = (self.ahead, -right_of(self.ahead));
        let along = (v.at - o).dot(ahead);
        let reach = 3.0 * v.ground_speed.max(8.0);
        let turning = -(v.ground_speed * v.ground_speed / (gravity * OVAL_RADIUS)).atan();
        match self.leg {
            0 => {
                if along > OVAL_OUT {
                    self.leg = 1;
                }
                (along_line(v.at, o, ahead, reach), 0.0)
            }
            1 => {
                let centre = o + ahead * OVAL_OUT + left * OVAL_RADIUS;
                if (v.at - centre).dot(ahead) < 0.0 && v.course.dot(ahead) < -0.5 {
                    self.leg = 2;
                }
                (round_circle(v.at, centre, OVAL_RADIUS, false, reach), turning)
            }
            2 => {
                if along < -OVAL_BACK {
                    self.leg = 3;
                }
                (along_line(v.at, o + left * 2.0 * OVAL_RADIUS, -ahead, reach), 0.0)
            }
            _ => {
                let centre = o - ahead * OVAL_BACK + left * OVAL_RADIUS;
                if (v.at - centre).dot(ahead) > 0.0 && v.course.dot(ahead) > 0.5 {
                    self.leg = 0;
                }
                (round_circle(v.at, centre, OVAL_RADIUS, false, reach), turning)
            }
        }
    }

    /// How far it still has to fly to its touchdown, from the near turn or
    /// the final approach, m.
    fn to_go(&self, v: &Seen) -> f32 {
        let o = flat(self.origin);
        let (ahead, left) = (self.ahead, -right_of(self.ahead));
        let straight = OVAL_BACK - self.touchdown;
        if self.leg == 3 {
            let centre = o - ahead * OVAL_BACK + left * OVAL_RADIUS;
            // (Just past the turn's end counts as none of it left.)
            let round = round_to(v.at - centre, -left, false);
            straight + OVAL_RADIUS * if round > 5.5 { 0.0 } else { round }
        } else {
            (o - ahead * self.touchdown - v.at).dot(ahead)
        }
    }

    /// One step: the sticks, and whether it lets the line go now. `go`: the
    /// pilot of the other craft, if there is one, is ready.
    pub fn step(&mut self, sim: &Sim, tow: &Tow, go: bool, dt: f32) -> (Controls, bool) {
        let p = &sim.params;
        let v = seen(sim, self.origin.y);
        let mut c = Controls { armed: true, ..Controls::default() };
        let mut release = false;
        self.clock += dt;
        // On the ground: straight down the field by the rudder.
        let steer = (2.0 * turn_to(v.heading, self.ahead)).clamp(-1.0, 1.0);
        // Where it will touch down, from the wind along the field.
        self.touchdown = tug_touchdown((1.3 * self.stall + flat(sim.wind).dot(self.ahead)).max(4.0));
        let circuit_height = TUG_SLOPE * (OVAL_BACK - self.touchdown + std::f32::consts::PI * OVAL_RADIUS);
        match self.phase {
            TugPhase::Waiting => {
                if go {
                    self.to(if tow.attached() { TugPhase::Slack } else { TugPhase::Run });
                }
            }
            TugPhase::Slack => {
                // Just enough to roll, until the line pulls.
                c.throttle = 0.22;
                c.yaw = steer;
                if tow.tension > 2.0 || !tow.attached() || self.clock > 4.0 {
                    self.to(TugPhase::Run);
                }
            }
            TugPhase::Run => {
                // The throttle opened over two seconds: all at once, the
                // jerk on a glider that still stands is half as much again.
                c.throttle = (0.22 + 0.4 * self.clock).min(1.0);
                c.yaw = steer;
                let nose = if v.airspeed > 1.15 * self.stall { 0.14 } else { 0.0 };
                (c.roll, c.pitch) = plane_sticks(p, 0.0, nose);
                if v.height > 1.5 && !sim.on_ground {
                    self.leg = 0;
                    self.to(TugPhase::Climb);
                }
            }
            TugPhase::Climb | TugPhase::Level => {
                let (want, turning) = self.oval(&v, p.gravity);
                let bank = (turning + bank_for(turn_to(v.course, want), v.ground_speed, p.gravity, 0.35)).clamp(-0.40, 0.40);
                if self.phase == TugPhase::Level {
                    // The nose's climbing attitude is let go of at once:
                    // left to unlearn it, the tug slowed to its stall
                    // (8.3 m/s) before the nose came down.
                    self.speed.held -= self.speed.held * dt / 0.5;
                }
                let nose = self.speed.nose(p, v.airspeed, self.tow_speed, dt, (-0.15, 0.40));
                (c.roll, c.pitch) = plane_sticks(p, bank, nose);
                if self.phase == TugPhase::Climb {
                    c.throttle = 1.0;
                    if !tow.attached() {
                        self.to(TugPhase::Descend);
                    } else if v.height >= self.release_height - 0.5 * v.climb.max(0.0) {
                        self.to(TugPhase::Level);
                    }
                } else {
                    // Level at the height, the throttle holding it, for long
                    // enough that the glider is not let go in a climb.
                    c.throttle = (0.55 + 0.08 * (self.release_height - v.height) - 0.12 * v.climb).clamp(0.4, 1.0);
                    if !tow.attached() {
                        self.to(TugPhase::Descend);
                    } else if self.clock > 2.0 {
                        release = true;
                        self.to(TugPhase::Descend);
                    }
                }
            }
            TugPhase::Descend | TugPhase::Approach => {
                let (want, turning) = self.oval(&v, p.gravity);
                let bank = (turning + bank_for(turn_to(v.course, want), v.ground_speed, p.gravity, 0.5)).clamp(-0.6, 0.6);
                let approach = self.phase == TugPhase::Approach;
                let to_go = self.to_go(&v);
                let height = if approach { (TUG_SLOPE * to_go).clamp(0.0, circuit_height) } else { circuit_height };
                // Coming down the motor idles and the nose holds a speed
                // well above the stall; on the approach, 1.3 times it.
                let speed = if approach { 1.3 } else { 1.6 } * self.stall;
                let nose = self.speed.nose(p, v.airspeed, speed, dt, (-0.3, 0.3));
                (c.roll, c.pitch) = plane_sticks(p, bank, nose);
                c.throttle = (0.35 + 0.06 * (height - v.height) - 0.10 * (v.climb + if approach { TUG_SLOPE * v.ground_speed } else { 0.0 })).clamp(0.0, 1.0);
                if !approach {
                    // Down to the circuit's height on the way back past the
                    // field: the near turn is then the turn on to final.
                    if self.leg == 2 {
                        self.cleared = (v.height - circuit_height).abs() < 8.0;
                    }
                    if self.leg == 3 && self.cleared {
                        self.to(TugPhase::Approach);
                    }
                } else if self.leg == 0 && v.height < 1.2 {
                    self.to(TugPhase::Flare);
                } else if self.leg == 0 && to_go < -60.0 {
                    // Long past the touchdown and still flying: round again.
                    self.cleared = false;
                    self.to(TugPhase::Descend);
                } else if self.leg == 1 {
                    self.cleared = false;
                    self.to(TugPhase::Descend);
                }
            }
            TugPhase::Flare => {
                let bank = bank_for(turn_to(v.course, along_line(v.at, flat(self.origin), self.ahead, 40.0)), v.ground_speed, p.gravity, 0.1);
                (c.roll, c.pitch) = plane_sticks(p, bank, 0.07);
                if sim.on_ground {
                    self.to(TugPhase::RollOut);
                }
            }
            TugPhase::RollOut => {
                c.yaw = steer;
                (c.roll, c.pitch) = plane_sticks(p, 0.0, 0.0);
                if v.ground_speed < 0.5 && sim.on_ground {
                    self.to(TugPhase::Landed);
                } else if v.height > 2.0 {
                    // Bounced back into the air: fly it.
                    self.to(TugPhase::Flare);
                }
            }
            TugPhase::Landed => c.armed = false,
        }
        (c, release)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum DronePhase {
    Waiting,
    LiftOff,
    Pull,
    Climb,
    Level,
    Return,
    Land,
    Landed,
}

/// A multirotor's tow program: it lifts off, pulls the glider along the
/// ground into the air on the take-off heading, climbs straight on at the
/// tow speed, levels at the height asked and lets go; then it flies back
/// to where it started and lands there. It never turns: it keeps the
/// heading it took off on and flies back tail first.
///
/// It flies in acro with the tutor's held height (the throttle stick a
/// rate of climb), which [`TowFlight`] turns on for it.
pub struct TugDrone {
    phase: DronePhase,
    origin: Vec3,
    ahead: Vec2,
    tow_speed: f32,
    glider_stall: f32,
    pub release_height: f32,
    /// The speed asked for along the heading, m/s: brought up steadily.
    asked: f32,
    /// What the tilt has learnt it takes to hold the speed, rad.
    held: Vec2,
    clock: f32,
}

impl TugDrone {
    /// Height it pulls the glider off the ground from, m.
    const PULL_HEIGHT: f32 = 3.0;
    /// How fast it gathers speed with the glider behind it, m/s².
    const GATHER: f32 = 1.2;
    /// The height it flies back at, m.
    const RETURN_HEIGHT: f32 = 30.0;
    /// The furthest it leans, rad.
    const MOST_TILT: f32 = 0.75;

    pub fn new(tug: &DroneParams, glider: &DroneParams, release_height: f32) -> Self {
        Self {
            phase: DronePhase::Waiting,
            origin: Vec3::ZERO,
            ahead: Vec2::NEG_Y,
            tow_speed: tow_speed(tug, glider),
            glider_stall: stall_speed(glider),
            release_height,
            asked: 0.0,
            held: Vec2::ZERO,
            clock: 0.0,
        }
    }

    pub fn begin(&mut self, sim: &Sim) {
        self.origin = sim.state.position - Vec3::Y * sim.params.stance();
        self.ahead = seen(sim, 0.0).heading;
        self.asked = 0.0;
        self.held = Vec2::ZERO;
        self.to(DronePhase::Waiting);
    }

    pub fn take_over(&mut self, sim: &Sim, attached: bool) {
        let v = seen(sim, self.origin.y);
        self.held = Vec2::ZERO;
        self.asked = flat(sim.state.velocity).dot(self.ahead).clamp(0.0, self.tow_speed);
        self.to(if sim.on_ground {
            if attached { DronePhase::Waiting } else { DronePhase::Landed }
        } else if !attached {
            DronePhase::Return
        } else if v.height < Self::PULL_HEIGHT - 1.0 {
            DronePhase::LiftOff
        } else {
            DronePhase::Pull
        });
    }

    fn to(&mut self, phase: DronePhase) {
        self.phase = phase;
        self.clock = 0.0;
    }

    pub fn phase(&self) -> &'static str {
        match self.phase {
            DronePhase::Waiting => "waiting",
            DronePhase::LiftOff => "lifting off",
            DronePhase::Pull => "pulling the glider off",
            DronePhase::Climb => "climbing on tow",
            DronePhase::Level => "levelling to release",
            DronePhase::Return => "flying back",
            DronePhase::Land => "landing",
            DronePhase::Landed => "landed",
        }
    }

    /// The sticks for a velocity over the ground and a rate of climb.
    ///
    /// In acro, the sticks asking for the rates that bring the craft to the
    /// tilt wanted: angle mode stops at 30 degrees, and at that the heavy
    /// quad with a glider behind it reached 9.5 m/s, short of the tow speed.
    fn fly(&mut self, sim: &Sim, v: &Seen, wanted: Vec2, climb: f32, dt: f32) -> Controls {
        let short = wanted - flat(sim.state.velocity);
        // A tilt of 0.1 rad is about 1 m/s² along the ground.
        self.held = (self.held + 0.03 * short * dt).clamp_length_max(0.5);
        let tilt = (self.held + 0.10 * short).clamp_length_max(Self::MOST_TILT);
        let up = sim.state.rotation.inverse() * Vec3::Y;
        let (banked, nosed) = ((-up.x).atan2(up.y), up.z.atan2(up.y));
        // The rate a little stick asks for, rad/s: the stick curves are the
        // racer's, slowed as the built-in controller slows them.
        let slower = sim.params.max_rate / DroneParams::default().max_rate;
        let rates = crate::control::Rates::default();
        let per_stick = |axis: crate::control::AxisRate| axis.center.to_radians() * slower;
        let quick = 5.0;
        // (The held height's stick has a dead band round its middle.)
        let stick = (climb / Sim::HOLD_CLIMB).clamp(-1.0, 1.0);
        let stick = if stick == 0.0 { 0.0 } else { stick.signum() * (0.15 + 0.85 * stick.abs()) };
        Controls {
            armed: true,
            pitch: (quick * (tilt.dot(v.heading) - nosed) / per_stick(rates.pitch)).clamp(-1.0, 1.0),
            roll: (quick * (tilt.dot(right_of(v.heading)) - banked) / per_stick(rates.roll)).clamp(-1.0, 1.0),
            yaw: (1.5 * turn_to(v.heading, self.ahead) / per_stick(rates.yaw)).clamp(-0.5, 0.5),
            throttle: 0.5 + 0.5 * stick,
            ..Controls::default()
        }
    }

    /// One step: the sticks, and whether it lets the line go now.
    /// `glider_airspeed` is the towed craft's, to know when it flies.
    pub fn step(&mut self, sim: &Sim, tow: &Tow, glider_airspeed: f32, go: bool, dt: f32) -> (Controls, bool) {
        let v = seen(sim, self.origin.y);
        let o = flat(self.origin);
        self.clock += dt;
        let mut release = false;
        // Along the take-off heading, and back on to its line from beside it.
        let beside = (v.at - o).dot(right_of(self.ahead));
        let on_line = -right_of(self.ahead) * (0.3 * beside).clamp(-3.0, 3.0);
        let c = match self.phase {
            DronePhase::Waiting => {
                if go {
                    self.to(DronePhase::LiftOff);
                }
                Controls { armed: true, ..Controls::default() }
            }
            DronePhase::LiftOff => {
                if v.height > Self::PULL_HEIGHT - 0.5 {
                    self.to(DronePhase::Pull);
                }
                self.fly(sim, &v, on_line, 1.5, dt)
            }
            DronePhase::Pull | DronePhase::Climb | DronePhase::Level => {
                self.asked = (self.asked + Self::GATHER * dt).min(self.tow_speed);
                let climb = match self.phase {
                    DronePhase::Pull => (0.8 * (Self::PULL_HEIGHT - v.height)).clamp(-1.0, 1.5),
                    DronePhase::Climb => Sim::HOLD_CLIMB,
                    _ => (0.6 * (self.release_height - v.height)).clamp(-1.5, 1.5),
                };
                if !tow.attached() {
                    self.to(DronePhase::Return);
                } else if self.phase == DronePhase::Pull && glider_airspeed > 1.25 * self.glider_stall {
                    self.to(DronePhase::Climb);
                } else if self.phase == DronePhase::Climb && v.height >= self.release_height - 0.5 * v.climb.max(0.0) {
                    self.to(DronePhase::Level);
                } else if self.phase == DronePhase::Level && self.clock > 2.0 {
                    release = true;
                    self.to(DronePhase::Return);
                }
                self.fly(sim, &v, self.ahead * self.asked + on_line, climb, dt)
            }
            DronePhase::Return => {
                let home = o - v.at;
                let far = home.length();
                if far < 2.0 && v.ground_speed < 1.5 {
                    self.to(DronePhase::Land);
                }
                let wanted = home.normalize_or_zero() * (0.4 * far).min(12.0);
                self.fly(sim, &v, wanted, (0.5 * (Self::RETURN_HEIGHT - v.height)).clamp(-Sim::HOLD_CLIMB, Sim::HOLD_CLIMB), dt)
            }
            DronePhase::Land => {
                if sim.on_ground {
                    self.to(DronePhase::Landed);
                }
                let sink = if v.height > 4.0 { -2.0 } else { -0.6 };
                self.fly(sim, &v, (o - v.at) * 0.5, sink, dt)
            }
            DronePhase::Landed => Controls::default(),
        };
        (c, release)
    }
}

/// The glider's program while it is towed: it keeps its place behind the
/// tug, a little above a towplane (clear of its wash) or below a
/// multirotor (clear of its rotors), banks with it round its turns, keeps
/// its airbrakes in, and lets go by itself if it is thrown far out of
/// place or overruns the line. On the ground it holds its wings level and
/// follows the tug with its rudder.
pub struct Towed {
    /// How far above the tug's hook it keeps its own, m.
    station: f32,
    stall: f32,
    /// What the nose has learnt it takes to stay there, rad.
    held: f32,
    /// For how long it has been out of place, s.
    out: f32,
}

impl Towed {
    pub fn new(tug: &DroneParams, glider: &DroneParams) -> Self {
        Self { station: if tug.is_plane() { 1.0 } else { -2.5 }, stall: stall_speed(glider), held: 0.0, out: 0.0 }
    }

    pub fn reset(&mut self) {
        (self.held, self.out) = (0.0, 0.0);
    }

    pub fn phase(&self) -> &'static str {
        "on tow"
    }

    /// One step: the sticks, and whether it lets the line go now.
    pub fn step(&mut self, glider: &Sim, tug: &Sim, tow: &Tow, field: f32, dt: f32) -> (Controls, bool) {
        let p = &glider.params;
        let v = seen(glider, field);
        let t = seen(tug, field);
        let (ahead, own) = (hook(tug).0, hook(glider).0);
        let to_tug = flat(ahead - own).try_normalize().unwrap_or(v.heading);
        let above = own.y - ahead.y;
        let flying = !glider.on_ground && v.height > 0.3;
        let mut c = Controls { armed: true, ..Controls::default() };

        // Sideways: point where the tug is, less what its turn puts it
        // inside of the glider's own way round, banked as the tug is.
        let tug_bank = if tug.params.is_plane() { t.bank.clamp(-0.6, 0.6) } else { 0.0 };
        let curve = p.gravity * tug_bank.tan() / (t.airspeed.max(8.0) * t.airspeed.max(8.0));
        let off = turn_to(v.course, to_tug) - 0.5 * curve * tow.length;
        let bank = if flying { (tug_bank + 1.5 * off).clamp(-0.7, 0.7) } else { 0.0 };
        if !flying {
            c.yaw = (2.0 * turn_to(v.heading, to_tug)).clamp(-1.0, 1.0);
        }

        // Up and down: the tug's own climb, and its height held from there.
        let nose = if v.airspeed < 1.1 * self.stall {
            // Not flying yet: the nose level, the skid on the ground.
            0.0
        } else {
            let climbing = if t.ground_speed > 4.0 { (t.climb / t.ground_speed).atan() } else { 0.0 };
            let low = self.station - above;
            self.held = (self.held + 0.02 * low * dt).clamp(-0.15, 0.15);
            (climbing - 0.02 + self.held + 0.05 * low + 0.04 * (t.climb - v.climb)).clamp(-0.25, 0.40)
        };
        (c.roll, c.pitch) = plane_sticks(p, bank, nose);
        // The brakes in; out a little when it gains on the tug and the
        // line hangs.
        c.throttle = 1.0 - ((tow.slack() - 0.5) / 3.0).clamp(0.0, 0.6);

        // Thrown out of place, in the air: let go before it upsets the tug.
        let wide = turn_to(t.heading, to_tug).abs() > 1.0;
        let high = (above - self.station).abs() > 0.4 * tow.length;
        let overrun = tow.slack() > 0.35 * tow.length;
        self.out = if flying && (wide || high || overrun) { self.out + dt } else { 0.0 };
        (c, self.out > 0.5)
    }
}

/// Where a glider is to land.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LandingSpot {
    /// Where it should come to rest, on the ground.
    pub position: Vec3,
    /// The heading of the strip there (as [`crate::State::yaw`] counts it),
    /// if it can only be landed on along one line: it is then landed on
    /// the way that has the wind against it. `None`: any way will do, and
    /// it lands straight into the wind, or with none, the way it came.
    pub runway: Option<f32>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum LandPhase {
    Idle,
    Transit,
    Circle,
    Final,
    Flare,
    Slide,
    Landed,
}

/// A glider's program from the release to the ground: it glides to the
/// landing spot, measuring its own glide on the way; comes down in a
/// circle beside the start of the final approach, with the airbrakes
/// holding a path that ends there at the right height; flies the final
/// approach into the wind with the brakes holding the glide path; raises
/// the nose just above the ground and slides to a stop by the spot.
///
/// The final approach is as long as it takes to come down from
/// `FINAL_HEIGHT` at twice the slope of its measured glide, over the
/// ground and against the wind: about half brakes, with as much to give
/// either way.
pub struct Landing {
    phase: LandPhase,
    pub spot: LandingSpot,
    /// The way it lands, and the side of that the circle is on (+1 right).
    dir: Vec2,
    side: f32,
    stall: f32,
    /// Its glide through still air, distance for height: measured on the
    /// way, a guess before.
    glide: f32,
    /// What it averages that from: airspeed and sink, smoothed, and for
    /// how long it has been measuring, s.
    measured: (f32, f32, f32),
    /// The final approach's slope over the ground, and its length, m.
    slope: f32,
    final_length: f32,
    /// How far before the spot the glide path meets the ground, m.
    stop: f32,
    speed: SpeedHold,
    brake: f32,
    clock: f32,
}

impl Landing {
    /// Height above the spot at the start of the final approach, m.
    const FINAL_HEIGHT: f32 = 12.0;
    /// Radius of the circle it comes down in, m: a bank of 19 degrees at
    /// the glider's 11 m/s.
    const CIRCLE: f32 = 35.0;
    /// Height at which it raises the nose, m.
    const FLARE: f32 = 0.9;
    /// How far before the spot it brings the nose up, for the speed over
    /// the ground it does it at: it floats on for some 1.2 s before the
    /// skid touches, and slides 0.2 m for each (m/s)² from there with the
    /// brakes out. Measured here in still air (12 m and 20 m from 10.3 m/s),
    /// not worked out; a skid on grass.
    fn float_and_slide(speed: f32) -> f32 {
        1.2 * speed + 0.2 * speed * speed
    }

    pub fn new(glider: &DroneParams, spot: LandingSpot) -> Self {
        Self {
            phase: LandPhase::Idle,
            spot,
            dir: Vec2::NEG_Y,
            side: -1.0,
            stall: stall_speed(glider),
            glide: 12.0,
            measured: (0.0, 0.0, 0.0),
            slope: 0.12,
            final_length: 100.0,
            stop: 30.0,
            speed: SpeedHold::default(),
            brake: 0.0,
            clock: 0.0,
        }
    }

    /// Start afresh from wherever the glider is now.
    pub fn restart(&mut self) {
        self.phase = LandPhase::Idle;
    }

    pub fn phase(&self) -> &'static str {
        match self.phase {
            LandPhase::Idle => "released",
            LandPhase::Transit => "gliding to the field",
            LandPhase::Circle => "circling down",
            LandPhase::Final => "final approach",
            LandPhase::Flare => "flare",
            LandPhase::Slide => "sliding out",
            LandPhase::Landed => "landed",
        }
    }

    /// The way it lands, as a heading, for whoever marks the spot.
    pub fn landing_heading(&self) -> f32 {
        (-self.dir.x).atan2(-self.dir.y)
    }

    /// Where it means to touch the ground.
    fn aim(&self) -> Vec2 {
        flat(self.spot.position) - self.dir * self.stop
    }

    fn gate(&self) -> Vec2 {
        self.aim() - self.dir * self.final_length
    }

    fn centre(&self) -> Vec2 {
        self.gate() + right_of(self.dir) * self.side * Self::CIRCLE
    }

    fn begin(&mut self, sim: &Sim, v: &Seen) {
        let wind = flat(sim.wind);
        let here = (flat(self.spot.position) - v.at).try_normalize().unwrap_or(v.heading);
        self.dir = match self.spot.runway {
            Some(yaw) => {
                let strip = Vec2::new(-yaw.sin(), -yaw.cos());
                let against = if wind.length() > 0.5 { -wind } else { here };
                if strip.dot(against) >= 0.0 { strip } else { -strip }
            }
            None if wind.length() > 1.0 => -wind.normalize(),
            None => here,
        };
        self.glide = 12.0;
        self.measured = (0.0, 0.0, 0.0);
        self.plan(wind);
        // The circle on the side it comes from.
        let beside = (v.at - self.gate()).dot(right_of(self.dir));
        self.side = if beside > 0.0 { 1.0 } else { -1.0 };
        self.speed = SpeedHold::default();
        self.brake = 0.0;
        self.to(LandPhase::Transit);
    }

    /// Size the final approach from the glide as it is known now.
    fn plan(&mut self, wind: Vec2) {
        let cruise = 1.4 * self.stall;
        let against = (-wind.dot(self.dir)).clamp(-0.5 * cruise, 0.6 * cruise);
        self.slope = (2.0 / self.glide * cruise / (cruise - against)).clamp(0.08, 0.20);
        self.final_length = Self::FINAL_HEIGHT / self.slope;
        let over_ground = 1.3 * self.stall + 0.5 * against.max(0.0) - against;
        self.stop = Self::float_and_slide(over_ground.max(3.0));
    }

    fn to(&mut self, phase: LandPhase) {
        self.phase = phase;
        self.clock = 0.0;
    }

    /// One step: the sticks.
    pub fn step(&mut self, sim: &Sim, dt: f32) -> Controls {
        let p = &sim.params;
        let v = seen(sim, self.spot.position.y);
        let wind = flat(sim.wind);
        let mut c = Controls { armed: true, ..Controls::default() };
        self.clock += dt;
        if self.phase == LandPhase::Idle {
            self.begin(sim, &v);
        }
        if sim.on_ground && v.height < 0.5 && !matches!(self.phase, LandPhase::Slide | LandPhase::Landed) {
            self.to(LandPhase::Slide);
        }
        // Faster into a wind, by half of it.
        let against = (-wind.dot(v.course)).max(0.0);
        let cruise = 1.4 * self.stall + 0.5 * against;
        let approach = 1.3 * self.stall + 0.5 * against;
        let reach = 3.0 * v.ground_speed.max(6.0);
        let sink = -v.climb;
        match self.phase {
            LandPhase::Idle | LandPhase::Transit => {
                let centre = self.centre();
                let far = v.at.distance(centre);
                let want = if far > 2.5 * Self::CIRCLE {
                    (centre - v.at).normalize()
                } else {
                    round_circle(v.at, centre, Self::CIRCLE, self.side > 0.0, reach)
                };
                let bank = bank_for(turn_to(v.course, want), v.ground_speed, p.gravity, 0.6);
                let nose = self.speed.nose(p, v.airspeed, cruise, dt, (-0.3, 0.15));
                (c.roll, c.pitch) = plane_sticks(p, bank, nose);
                c.throttle = 1.0;
                // Its glide, once it has settled from the release. (In a
                // turn the wing carries more and sinks faster, by the load
                // to the power of one and a half: taken out.)
                if self.clock > 4.0 && v.bank.abs() < 0.6 && sink > 0.1 {
                    let (speed, sinking, t) = &mut self.measured;
                    let blend = dt / (*t + dt).min(4.0);
                    *speed += blend * (v.airspeed - *speed);
                    *sinking += blend * (sink * v.bank.cos().powf(1.5) - *sinking);
                    *t += dt;
                    if *t > 3.0 {
                        self.glide = (*speed / *sinking).clamp(6.0, 30.0);
                    }
                }
                // On the circle, and its glide known (it goes round until
                // it is): the approach is sized, and the brakes come out.
                let known = self.measured.2 > 3.0 || v.height < 3.0 * Self::FINAL_HEIGHT;
                if ((far - Self::CIRCLE).abs() < 12.0 || far < Self::CIRCLE) && known {
                    self.plan(wind);
                    self.to(LandPhase::Circle);
                } else if v.height < Self::FINAL_HEIGHT {
                    // Too low for any of that: straight in.
                    self.to(LandPhase::Final);
                }
            }
            LandPhase::Circle => {
                let centre = self.centre();
                let clockwise = self.side > 0.0;
                let want = round_circle(v.at, centre, Self::CIRCLE, clockwise, reach);
                let turning = self.side * (v.ground_speed * v.ground_speed / (p.gravity * Self::CIRCLE)).atan();
                let bank = (turning + bank_for(turn_to(v.course, want), v.ground_speed, p.gravity, 0.5)).clamp(-0.75, 0.75);
                let nose = self.speed.nose(p, v.airspeed, cruise, dt, (-0.3, 0.15));
                (c.roll, c.pitch) = plane_sticks(p, bank, nose);
                // The glide path, taken back round the circle from the
                // final approach: the brakes hold the height it gives for
                // the way still to go, or that and whole turns more.
                let round = round_to(v.at - centre, self.gate() - centre, clockwise);
                let turn = std::f32::consts::TAU * Self::CIRCLE * self.slope;
                let high = v.height - Self::FINAL_HEIGHT - round * Self::CIRCLE * self.slope;
                let turns = ((high + 0.25 * turn) / turn).floor().max(0.0);
                let high = high - turns * turn;
                self.brake = (0.5 + 0.12 * high - 0.2 * (sink - self.slope * v.ground_speed)).clamp(0.0, 1.0);
                c.throttle = 1.0 - self.brake;
                let at_gate = round < 0.15;
                if (at_gate && turns == 0.0) || v.height < 0.6 * Self::FINAL_HEIGHT {
                    self.to(LandPhase::Final);
                }
            }
            LandPhase::Final => {
                let aim = self.aim();
                let want = along_line(v.at, aim, self.dir, reach);
                let most = if v.height > 4.0 { 0.5 } else { 0.2 };
                let bank = bank_for(turn_to(v.course, want), v.ground_speed, p.gravity, most);
                let nose = self.speed.nose(p, v.airspeed, approach, dt, (-0.3, 0.12));
                (c.roll, c.pitch) = plane_sticks(p, bank, nose);
                let to_go = (aim - v.at).dot(self.dir).max(0.0);
                let high = v.height - Self::FLARE - self.slope * to_go;
                self.brake = (0.5 + 0.2 * high - 0.2 * (sink - self.slope * v.ground_speed)).clamp(0.0, 1.0);
                c.throttle = 1.0 - self.brake;
                if v.height < Self::FLARE {
                    self.to(LandPhase::Flare);
                }
            }
            LandPhase::Flare => {
                let want = along_line(v.at, self.aim(), self.dir, 40.0);
                let bank = bank_for(turn_to(v.course, want), v.ground_speed, p.gravity, 0.08);
                // The nose up over half a second, the brakes left as they are.
                let nose = -0.03 + 0.07 * (self.clock / 0.5).min(1.0);
                (c.roll, c.pitch) = plane_sticks(p, bank, nose);
                c.throttle = 1.0 - self.brake;
            }
            LandPhase::Slide => {
                // Down: the brakes out, the wings held level while there
                // is air to do it with.
                (c.roll, c.pitch) = plane_sticks(p, 0.0, 0.0);
                c.throttle = 0.0;
                if v.ground_speed < 0.3 {
                    self.to(LandPhase::Landed);
                } else if v.height > 1.5 {
                    self.to(LandPhase::Flare);
                }
            }
            LandPhase::Landed => {
                c.throttle = 0.0;
                c.armed = false;
            }
        }
        c
    }
}

/// The tug's program, for whichever kind of tug it is.
pub enum TugProgram {
    Plane(TugPlane),
    Drone(TugDrone),
}

/// What a tow flight is asked to do.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TowPlan {
    /// The line's length, m.
    pub line: f32,
    /// Height above the field at which the tug lets the glider go, m.
    pub release_height: f32,
    /// Where the glider's program lands it.
    pub spot: LandingSpot,
}

/// A whole tow flight: the two craft, the line, the programs, and the
/// pilot, who flies one craft at a time or neither.
///
/// The pilot's sticks go to the active craft unless it is marked
/// autonomous; whatever the pilot does not fly, its program does. Both
/// craft are on the built-in controller: no firmware flies in a pair.
pub struct TowFlight {
    pub pair: Pair,
    pub plan: TowPlan,
    /// The craft the pilot is with: flies, or watches.
    pub active: Craft,
    /// Flown by its program even while it is the active one, tug then glider.
    pub autonomous: [bool; 2],
    /// The pilot's own flight mode and tutor, for the craft they fly.
    pub mode: FlightMode,
    pub tutor: u8,
    tug_program: TugProgram,
    towed: Towed,
    landing: Landing,
    /// Whether its program flew each craft on the last step.
    programmed: [bool; 2],
    /// The pilot has armed, or nobody is waited for.
    going: bool,
}

impl TowFlight {
    /// A line of the usual length for model aerotow, m (20 to 30 m, from
    /// memory of club practice).
    pub const LINE: f32 = 20.0;

    pub fn new(tug: DroneParams, glider: DroneParams, plan: TowPlan) -> Self {
        let tug_program = if tug.is_plane() {
            TugProgram::Plane(TugPlane::new(&tug, &glider, plan.release_height))
        } else {
            TugProgram::Drone(TugDrone::new(&tug, &glider, plan.release_height))
        };
        let towed = Towed::new(&tug, &glider);
        let landing = Landing::new(&glider, plan.spot);
        Self {
            pair: Pair::new(tug, glider, plan.line),
            plan,
            active: Craft::Tug,
            autonomous: [false; 2],
            mode: FlightMode::Acro,
            tutor: 0,
            tug_program,
            towed,
            landing,
            programmed: [true; 2],
            going: false,
        }
    }

    /// Both back on the field at `position` (the tug's), the line laid out.
    pub fn reset(&mut self, position: Vec3, yaw: f32) {
        self.pair.reset(position, yaw);
        match &mut self.tug_program {
            TugProgram::Plane(t) => t.begin(&self.pair.tug),
            TugProgram::Drone(t) => t.begin(&self.pair.tug),
        }
        self.towed.reset();
        self.landing.restart();
        self.programmed = [true; 2];
        self.going = false;
    }

    /// Change the landing spot (before the glider is on its way to it).
    pub fn set_spot(&mut self, spot: LandingSpot) {
        self.plan.spot = spot;
        self.landing.spot = spot;
        self.landing.restart();
    }

    /// The pilot goes over to the other craft. The program takes the one
    /// left, from what it is doing at that moment.
    pub fn switch(&mut self) {
        self.active = self.active.other();
    }

    /// Let the line go, from whichever end.
    pub fn release(&mut self) {
        self.pair.release();
    }

    /// Whether the pilot's sticks fly `craft`.
    pub fn piloted(&self, craft: Craft) -> bool {
        self.active == craft && !self.autonomous[craft.index()]
    }

    pub fn active_sim(&self) -> &Sim {
        self.pair.sim(self.active)
    }

    /// What `craft` is doing, in a few words.
    pub fn phase(&self, craft: Craft) -> &'static str {
        if self.piloted(craft) {
            return "pilot";
        }
        match craft {
            Craft::Tug => match &self.tug_program {
                TugProgram::Plane(t) => t.phase(),
                TugProgram::Drone(t) => t.phase(),
            },
            Craft::Glider if self.pair.tow.attached() => self.towed.phase(),
            Craft::Glider => self.landing.phase(),
        }
    }

    /// One fixed step of everything, with the pilot's sticks.
    pub fn step(&mut self, pilot: &Controls) {
        let dt = Sim::DT;
        let attached = self.pair.tow.attached();
        let flown = [!self.piloted(Craft::Tug), !self.piloted(Craft::Glider)];
        // With a pilot aboard, nothing moves off until they have armed.
        self.going |= pilot.armed || (flown[0] && flown[1]);
        let field = match &self.tug_program {
            TugProgram::Plane(t) => t.origin.y,
            TugProgram::Drone(t) => t.origin.y,
        };
        let mut release = false;

        let tug = if flown[0] {
            if !self.programmed[0] {
                match &mut self.tug_program {
                    TugProgram::Plane(t) => t.take_over(&self.pair.tug, attached),
                    TugProgram::Drone(t) => t.take_over(&self.pair.tug, attached),
                }
            }
            let (c, lets_go) = match &mut self.tug_program {
                TugProgram::Plane(t) => t.step(&self.pair.tug, &self.pair.tow, self.going, dt),
                TugProgram::Drone(t) => {
                    let g = &self.pair.glider;
                    let airspeed = -(g.state.rotation.inverse() * (g.state.velocity - g.wind_now)).z;
                    t.step(&self.pair.tug, &self.pair.tow, airspeed, self.going, dt)
                }
            };
            release |= lets_go;
            c
        } else {
            *pilot
        };

        let glider = if flown[1] {
            if !self.programmed[1] {
                self.towed.reset();
                self.landing.restart();
            }
            if attached {
                let (c, lets_go) = self.towed.step(&self.pair.glider, &self.pair.tug, &self.pair.tow, field, dt);
                release |= lets_go;
                c
            } else {
                self.landing.step(&self.pair.glider, dt)
            }
        } else {
            *pilot
        };
        self.programmed = flown;
        if release {
            self.pair.release();
        }

        // A program flies a plane in angle mode; a multirotor in acro with
        // its height held, the throttle stick a rate of climb.
        let program = if self.pair.tug.params.is_plane() { (FlightMode::Angle, 0) } else { (FlightMode::Acro, Sim::TUTOR_HOLD_HEIGHT) };
        (self.pair.tug.mode, self.pair.tug.tutor) = if flown[0] { program } else { (self.mode, self.tutor) };
        (self.pair.glider.mode, self.pair.glider.tutor) = if flown[1] { (FlightMode::Angle, 0) } else { (self.mode, self.tutor) };
        self.pair.step(&tug, &glider);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sensors::SensorNoise;
    use crate::tow::Line;
    use crate::Airframe;

    /// What a tow flight did, start to finish.
    #[derive(Debug, Default)]
    struct Flown {
        /// When the glider left the ground and when the line went, s, and
        /// how high the glider was then, m.
        glider_off: Option<f32>,
        released: Option<(f32, f32)>,
        line: Option<Line>,
        /// The most the line pulled, N, and the most on the ground run.
        peak: f32,
        /// The glider's touchdown: when, how fast it sank and flew, how
        /// far it was banked, degrees; and how far from the spot it stopped.
        glider_down: Option<(f32, f32, f32, f32)>,
        glider_stopped: Option<f32>,
        /// The tug's touchdown the same way, and how far from its start
        /// it stopped.
        tug_down: Option<(f32, f32, f32, f32)>,
        tug_stopped: Option<f32>,
        /// The furthest either was banked while on tow, degrees.
        worst_bank: f32,
        seconds: f32,
    }

    fn flight(tug: Airframe, release_height: f32, spot: Vec3, wind: Vec3) -> TowFlight {
        let plan = TowPlan { line: TowFlight::LINE, release_height, spot: LandingSpot { position: spot, runway: None } };
        let mut flight = TowFlight::new(tug.params(), Airframe::Glider.params(), plan);
        for sim in [&mut flight.pair.tug, &mut flight.pair.glider] {
            sim.sensor_noise = SensorNoise::none();
            sim.gusts = false;
            sim.wind = wind;
        }
        let stance = flight.pair.tug.params.stance();
        flight.reset(Vec3::new(0.0, stance, 0.0), 0.0);
        flight.autonomous = [true; 2];
        flight
    }

    fn bank_of(sim: &Sim) -> f32 {
        (-(sim.state.rotation * Vec3::X).y).clamp(-1.0, 1.0).asin().to_degrees()
    }

    /// Fly it for up to `seconds`, or until both have landed, with `each`
    /// called before every step; `loud` prints every change of phase.
    fn fly(flight: &mut TowFlight, seconds: f32, loud: bool, mut each: impl FnMut(&mut TowFlight, f32) -> Controls) -> Flown {
        let mut flown = Flown::default();
        let mut phases = ("", "");
        let start = flight.pair.tug.state.position;
        let spot = flight.plan.spot.position;
        for step in 0..(seconds * Sim::RATE_HZ) as u32 {
            let t = step as f32 * Sim::DT;
            let attached = flight.pair.tow.attached();
            let pilot = each(flight, t);
            let was = (flight.pair.tug.on_ground, flight.pair.glider.on_ground, flight.pair.tug.state.velocity, flight.pair.glider.state.velocity);
            flight.step(&pilot);
            let (tug, glider) = (&flight.pair.tug, &flight.pair.glider);
            if attached {
                flown.worst_bank = flown.worst_bank.max(bank_of(tug).abs()).max(bank_of(glider).abs());
                if !flight.pair.tow.attached() {
                    flown.released = Some((t, glider.state.position.y));
                    flown.line = Some(flight.pair.tow.line);
                }
            }
            flown.peak = flight.pair.tow.peak;
            if flown.glider_off.is_none() && glider.state.position.y > glider.params.stance() + 0.5 {
                flown.glider_off = Some(t);
            }
            if flown.released.is_some() {
                if glider.on_ground && !was.1 && flown.glider_down.is_none() {
                    flown.glider_down = Some((t, -was.3.y, was.3.length(), bank_of(glider)));
                }
                if tug.on_ground && !was.0 && flown.tug_down.is_none() {
                    flown.tug_down = Some((t, -was.2.y, was.2.length(), bank_of(tug)));
                }
            }
            let now = (flight.phase(Craft::Tug), flight.phase(Craft::Glider));
            let tick = std::env::var("TOW_TRACE").is_ok() && step % 3000 == 0;
            if now != phases || tick {
                phases = now;
                if loud || tick {
                    println!(
                        "{t:6.1} s  tug: {:22} {:5.1} m up {:4.1} m/s at ({:5.0},{:5.0})   glider: {:22} {:5.1} m up {:4.1} m/s at ({:5.0},{:5.0})  line {:4.1} N",
                        now.0, tug.state.position.y, tug.state.velocity.length(), tug.state.position.x, tug.state.position.z,
                        now.1, glider.state.position.y, glider.state.velocity.length(), glider.state.position.x, glider.state.position.z, flight.pair.tow.tension
                    );
                }
            }
            flown.seconds = t;
            if now == ("landed", "landed") {
                break;
            }
        }
        let (tug, glider) = (&flight.pair.tug, &flight.pair.glider);
        if flight.phase(Craft::Glider) == "landed" {
            flown.glider_stopped = Some(flat(glider.state.position - spot).length());
        }
        if flight.phase(Craft::Tug) == "landed" {
            flown.tug_stopped = Some(flat(tug.state.position - start).length());
        }
        flown
    }

    fn report(name: &str, release_height: f32, f: &Flown) {
        let (t, h) = f.released.unwrap_or((f32::NAN, f32::NAN));
        let off = f.glider_off.unwrap_or(f32::NAN);
        println!("{name}: the glider off the ground at {off:.1} s; the line {:?} at {t:.1} s, {h:.1} m up (asked {release_height}): {:.2} m/s on tow; {:.1} N at the most; banked {:.1} degrees at the most on tow", f.line, (h - 1.0) / (t - off), f.peak, f.worst_bank);
        if let (Some((t, sink, speed, bank)), stopped) = (f.glider_down, f.glider_stopped) {
            println!("   the glider touched at {t:.1} s sinking {sink:.2} m/s at {speed:.1} m/s, banked {bank:.1} degrees; stopped {stopped:.1?} m from its spot");
        }
        if let (Some((t, sink, speed, bank)), stopped) = (f.tug_down, f.tug_stopped) {
            println!("   the tug touched at {t:.1} s sinking {sink:.2} m/s at {speed:.1} m/s, banked {bank:.1} degrees; stopped {stopped:.1?} m from its start; all over at {:.1} s", f.seconds);
        }
    }

    const SPOT: Vec3 = Vec3::new(-260.0, 0.0, -300.0);

    /// What every whole mission has to have done.
    fn check(name: &str, flight: &TowFlight, release_height: f32, f: &Flown, within: f32) {
        check_touching(name, flight, release_height, f, within, 1.0)
    }

    /// The same, the glider touching down sinking no faster than `firm` m/s.
    fn check_touching(name: &str, flight: &TowFlight, release_height: f32, f: &Flown, within: f32, firm: f32) {
        report(name, release_height, f);
        let (_, height) = f.released.expect("the line never went");
        assert_eq!(f.line, Some(Line::Released), "{name}");
        assert!((height - release_height).abs() < 6.0, "{name}: let go {height} m up");
        // A normal tow leaves the weak link a third and more to spare.
        assert!(f.peak < 0.67 * flight.pair.tow.weak_link, "{name}: {} N on a link of {}", f.peak, flight.pair.tow.weak_link);
        let (_, sink, speed, bank) = f.glider_down.expect("the glider never came down");
        assert!(sink < firm && speed < 12.0 && bank.abs() < 5.0, "{name}: the glider touched sinking {sink} at {speed}, banked {bank}");
        let stopped = f.glider_stopped.expect("the glider never stopped");
        assert!(stopped < within, "{name}: the glider stopped {stopped} m from its spot");
        assert!((flight.pair.glider.state.rotation * Vec3::Y).y > 0.9, "{name}: the glider is not the right way up");
    }

    /// The whole mission, nobody at the sticks: the towplane takes the
    /// glider to 150 m and lets it go, the glider lands by its spot 400 m
    /// away, the tug lands where it started; the weak link holds throughout.
    #[test]
    fn the_towplane_takes_the_glider_up_and_both_land() {
        let mut flight = flight(Airframe::Tug, 150.0, SPOT, Vec3::ZERO);
        let f = fly(&mut flight, 600.0, true, |_, _| Controls::default());
        check("towplane, still air", &flight, 150.0, &f, 20.0);
        let (_, sink, _, bank) = f.tug_down.expect("the tug never came down");
        assert!(sink < 1.2 && bank.abs() < 5.0, "the tug touched sinking {sink}, banked {bank}");
        assert!(f.tug_stopped.expect("the tug never stopped") < 40.0);
    }

    /// The same in a wind of 4 m/s, mostly down the field with some of it
    /// across: the glider lands into it.
    #[test]
    fn the_mission_works_in_a_wind() {
        let wind = Vec3::new(1.5, 0.0, 3.7);
        let mut flight = flight(Airframe::Tug, 150.0, SPOT, wind);
        let f = fly(&mut flight, 600.0, true, |_, _| Controls::default());
        check("towplane, 4 m/s of wind", &flight, 150.0, &f, 25.0);
        // Landed against the wind: it stopped pointing into it.
        let nose = flat(flight.pair.glider.state.rotation * Vec3::NEG_Z).normalize();
        assert!(nose.dot(-flat(wind).normalize()) > 0.9, "the glider landed pointing {nose}");
        let (_, sink, _, bank) = f.tug_down.expect("the tug never came down");
        assert!(sink < 1.5 && bank.abs() < 8.0, "the tug touched sinking {sink}, banked {bank}");
        assert!(f.tug_stopped.expect("the tug never stopped") < 80.0);
    }

    /// And with the wind gusting round that, as it does in the game: by a
    /// third of its speed, over seconds.
    #[test]
    fn the_mission_works_in_gusts() {
        let wind = Vec3::new(-3.0, 0.0, 2.6);
        let mut flight = flight(Airframe::Tug, 120.0, SPOT, wind);
        flight.pair.tug.gusts = true;
        flight.pair.glider.gusts = true;
        let f = fly(&mut flight, 600.0, false, |_, _| Controls::default());
        // Both come down harder in the gusts than in a steady wind (the
        // glider sinking 1.0 m/s here, the tug 1.2), and the tug, which
        // holds its heading on the ground and not the strip's line, is
        // blown 26 m to the side as it rolls out.
        check_touching("towplane, 4 m/s of wind with gusts", &flight, 120.0, &f, 30.0, 1.6);
        let (_, sink, _, bank) = f.tug_down.expect("the tug never came down");
        assert!(sink < 1.8 && bank.abs() < 8.0, "the tug touched sinking {sink}, banked {bank}");
        assert!(f.tug_stopped.expect("the tug never stopped") < 80.0);
        assert!((flight.pair.tug.state.rotation * Vec3::Y).y > 0.95, "the tug is not on its wheels");
    }

    /// The line let go half way up: both fly on, the glider to its spot and
    /// the tug back to the field.
    #[test]
    fn a_release_in_the_middle_of_the_tow_leaves_both_flying() {
        let mut flight = flight(Airframe::Tug, 150.0, SPOT, Vec3::ZERO);
        let mut let_go = None;
        let mut slowest = (f32::MAX, f32::MAX);
        let f = fly(&mut flight, 600.0, false, |flight, t| {
            if let_go.is_none() && flight.pair.glider.state.position.y > 70.0 {
                flight.release();
                let_go = Some(t);
            }
            if let_go.is_some_and(|at| t - at < 10.0) {
                slowest.0 = slowest.0.min(flight.pair.tug.state.velocity.length());
                slowest.1 = slowest.1.min(flight.pair.glider.state.velocity.length());
            }
            Controls::default()
        });
        report("towplane, let go at 70 m", 70.0, &f);
        println!("   in the 10 s after: the tug never slower than {:.1} m/s, the glider than {:.1}", slowest.0, slowest.1);
        assert_eq!(f.line, Some(Line::Released));
        assert!(slowest.0 > 1.15 * stall_speed(&flight.pair.tug.params) && slowest.1 > 1.15 * stall_speed(&flight.pair.glider.params), "{slowest:?}");
        assert!(f.glider_stopped.expect("the glider never stopped") < 25.0);
        assert!(f.tug_stopped.expect("the tug never stopped") < 40.0);
    }

    /// A multirotor with a hook tows as well: it pulls the glider off the
    /// ground, climbs straight ahead, lets go at the height and flies home.
    #[test]
    fn a_multirotor_tows_the_glider_up() {
        // (Not the 7 inch quad, hook or no: at 0.95 kg it never got the
        // 2.4 kg glider off the ground here.)
        for tug in [Airframe::Heavy, Airframe::X8, Airframe::X12, Airframe::Hexa] {
            let mut flight = flight(tug, 100.0, SPOT, Vec3::ZERO);
            let f = fly(&mut flight, 600.0, false, |_, _| Controls::default());
            check(tug.key(), &flight, 100.0, &f, 25.0);
            assert!(f.tug_stopped.expect("the drone never landed") < 5.0);
        }
    }

    /// The pilot in the glider: nothing moves until they arm; they go over
    /// to the tug in the climb and fly it for a while, the program taking
    /// the glider, and back again, the program taking the tug on from where
    /// it is; the line holds through all of it and the mission ends as ever.
    #[test]
    fn the_pilot_changes_craft_in_the_middle_of_the_tow() {
        let mut flight = flight(Airframe::Tug, 150.0, SPOT, Vec3::ZERO);
        flight.autonomous = [false; 2];
        flight.active = Craft::Glider;
        flight.mode = FlightMode::Angle;
        let mut changes = 0;
        let f = fly(&mut flight, 600.0, false, |flight, t| {
            if t < 2.0 {
                assert!(flight.pair.tug.state.velocity.length() < 0.01, "the tug left without the pilot");
                assert_eq!(flight.phase(Craft::Tug), "waiting");
                return Controls::default();
            }
            let height = flight.pair.glider.state.position.y;
            if t < 20.0 {
                // The pilot in the glider, flying as its own program would:
                // (a hand on the sticks that follows the tug).
                let field = 0.0;
                let mut hand = Towed::new(&flight.pair.tug.params, &flight.pair.glider.params);
                return hand.step(&flight.pair.glider, &flight.pair.tug, &flight.pair.tow, field, Sim::DT).0;
            }
            if changes == 0 {
                flight.switch();
                changes = 1;
                assert_eq!((flight.phase(Craft::Tug), flight.phase(Craft::Glider)), ("pilot", "on tow"));
            }
            if changes == 1 && height > 100.0 {
                flight.switch();
                changes = 2;
                assert!(flight.pair.tow.attached());
            }
            if flight.active == Craft::Tug {
                // In the tug: a steady climb straight ahead, in angle mode.
                Controls { armed: true, throttle: 1.0, pitch: -0.5, ..Controls::default() }
            } else {
                // Back in the glider after the release: hands off, the
                // glider left to its program.
                flight.autonomous[Craft::Glider.index()] = true;
                Controls { armed: true, throttle: 1.0, ..Controls::default() }
            }
        });
        report("the pilot changing craft", 150.0, &f);
        assert_eq!(f.line, Some(Line::Released));
        assert!(f.released.is_some_and(|(_, h)| (h - 150.0).abs() < 6.0), "{:?}", f.released);
        assert!(f.peak < 0.8 * flight.pair.tow.weak_link, "{} N", f.peak);
        assert!(f.glider_stopped.is_some() && f.tug_stopped.is_some());
    }
}
