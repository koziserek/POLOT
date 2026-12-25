use glam::{Quat, Vec3};

use crate::control::{Controls, FlightMode};
use crate::dynamics::{State, Surroundings};
use crate::fc::{BuiltinFc, FcInput, FlightController, Outputs};
use crate::rangefinder::Rangefinder;
use crate::gps::Gps;
use crate::optical_flow::OpticalFlow;
use crate::params::{DroneParams, PerRotor, Surfaces, MAX_ROTORS, MAX_SURFACES, RUDDER};
use crate::sensors::{Disturbances, Gusts, SensorNoise};
use crate::world::{Hit, World};
use std::sync::Arc;

/// The whole simulated aircraft: airframe plus a flight controller, advanced
/// in fixed steps. Feed it stick positions, read back [`State`].
pub struct Sim {
    pub params: DroneParams,
    pub fc: Box<dyn FlightController>,
    pub state: State,
    /// What there is to crash into. Level ground unless replaced.
    pub world: Arc<World>,
    /// The wind as it blows on the average, world frame, m/s.
    pub wind: Vec3,
    /// Whether the wind gusts round that (it does unless turned off): by
    /// about a third of its speed, mostly along it, over seconds.
    pub gusts: bool,
    /// The wind at the latest step, gusts and all, m/s.
    pub wind_now: Vec3,
    /// How the battery behaves: never sagging or running down, sagging
    /// under load only, or as a real pack.
    pub battery: crate::dynamics::BatteryMode,
    pub sensor_noise: SensorNoise,
    /// The GPS receiver, for flight controllers that navigate by it: ideal
    /// unless replaced.
    pub gps: Gps,
    /// ESC signals from the most recent step, 0..1.
    pub motor_commands: PerRotor,
    /// Control surface positions from the most recent step, -1..1.
    pub surface_commands: Surfaces,
    pub on_ground: bool,
    /// Fly through everything: nothing is solid, the ground included.
    pub noclip: bool,
    /// Turtle mode, for turning a multirotor that lies on its back the
    /// right way up without touching it: while armed the flight controller
    /// is left out, the motors on the side the roll and pitch stick points
    /// to turn backwards, as hard as the stick is pushed, and lift that
    /// side. Betaflight calls it "flip over after crash".
    pub turtle: bool,
    /// Help for a learner, a sum of the `TUTOR_...` bits: self-levelling,
    /// a held height, and sticks that are not yet in use held at centre.
    pub tutor: u8,
    /// How the sticks are taken: see `FlightMode`.
    pub mode: FlightMode,
    /// The downward lidar, whose readings go to the flight controller and
    /// to the pilot's readout.
    pub rangefinder: Rangefinder,
    /// The downward optical flow sensor beside it, whose readings go to
    /// the flight controller and to the pilot's readout.
    pub flow: OpticalFlow,
    /// What the held height has learnt about the thrust it takes, as a
    /// share of the hover's.
    hold_trim: f32,
    /// Simulated time since the last reset, s.
    pub time: f64,
    /// Steps that went wrong (a NaN in the state) and were undone, since
    /// the sim was made: see `recover`.
    pub recoveries: u32,
    dt: f32,
    hits: Vec<Hit>,
    disturbances: Disturbances,
    gust: Gusts,
    /// On the catapult: for how long so far, and the heading it points along.
    launching: Option<(f32, f32)>,
    /// A force on the craft from outside, for the steps it is left set: a
    /// tow line's ([`crate::tow::Pair`] sets it each step). `None`, as it
    /// is unless something sets it, nothing pulls.
    pub pull: Option<crate::dynamics::Pull>,
    /// The motors cut from outside (a race's countdown, a craft shot down):
    /// while set the flight controller is shown a disarmed craft, as in
    /// turtle mode, and the motors get nothing, whatever the pilot's arm
    /// switch says. Left as it is by a reset: whoever set it clears it.
    pub cut: bool,
    /// The share of its thrust each rotor makes, 0..1 (1 unless set): a
    /// damaged one makes less at the speed it turns. The flight controller
    /// is not told; it finds out as a real one does, from how the craft
    /// answers. Left as it is by a reset, like `cut`.
    pub rotor_health: PerRotor,
    /// The hardest blow of the latest step: the speed at which a part of
    /// the craft met what it hit, along the normal there, m/s; 0 if it
    /// touched nothing, or was resting on it.
    pub impact: f32,
}

impl Default for Sim {
    fn default() -> Self {
        Self::new(DroneParams::default())
    }
}

impl Sim {
    /// Tutor: the roll and pitch stick set an angle and centre means
    /// level (built-in controller only).
    pub const TUTOR_LEVEL: u8 = 1;
    /// Tutor: the roll stick is held at centre.
    pub const TUTOR_LOCK_ROLL: u8 = 2;
    /// Tutor: the pitch stick is held at centre.
    pub const TUTOR_LOCK_PITCH: u8 = 4;
    /// Tutor: the yaw stick is held at centre.
    pub const TUTOR_LOCK_YAW: u8 = 8;
    /// Tutor: the throttle stick sets a rate of climb, and its middle
    /// holds the height (multirotors).
    pub const TUTOR_HOLD_HEIGHT: u8 = 16;
    /// Fastest climb and descent with the height held, m/s.
    pub const HOLD_CLIMB: f32 = 2.5;

    /// The controls as the tutor, and the flight mode, pass them on.
    fn tutored(&mut self, controls: &Controls) -> Controls {
        let mut c = *controls;
        c.mode = self.mode;
        let mut tutor = self.tutor;
        if self.mode == FlightMode::ViewOnly {
            // The pilot only watches: nothing of the sticks goes through
            // but the arm switch, which stays theirs to stop the craft with.
            (c.roll, c.pitch, c.yaw, c.throttle) = (0.0, 0.0, 0.0, 0.5);
            if !self.fc.takes_orders_from_elsewhere() {
                // Nobody else flies it: it hovers where it is.
                tutor |= Self::TUTOR_HOLD_HEIGHT;
            }
        }
        let was = std::mem::replace(&mut self.tutor, tutor);
        let c = self.helped(c);
        self.tutor = was;
        c
    }

    fn helped(&mut self, mut c: Controls) -> Controls {
        if self.tutor & Self::TUTOR_LOCK_ROLL != 0 {
            c.roll = 0.0;
        }
        if self.tutor & Self::TUTOR_LOCK_PITCH != 0 {
            c.pitch = 0.0;
        }
        if self.tutor & Self::TUTOR_LOCK_YAW != 0 {
            c.yaw = 0.0;
        }
        if self.tutor & Self::TUTOR_HOLD_HEIGHT != 0 && c.armed && !self.params.is_plane() {
            if self.on_ground && c.throttle < 0.4 {
                // Sitting on the ground until the stick asks to climb.
                c.throttle = 0.0;
                self.hold_trim = 0.0;
            } else {
                let stick = c.throttle * 2.0 - 1.0;
                let asked = stick.signum() * ((stick.abs() - 0.15) / 0.85).max(0.0) * Self::HOLD_CLIMB;
                let error = asked - self.state.velocity.y;
                // Thrust as a multiple of the hover's, and the stick for it.
                self.hold_trim = (self.hold_trim + 0.3 * error * self.dt).clamp(-0.5, 0.5);
                // Banked, less of the thrust holds the craft up.
                let upright = (self.state.rotation * Vec3::Y).y.max(0.5);
                c.throttle = self.params.throttle_for_thrust((1.0 + 0.35 * error + self.hold_trim) / upright);
            }
        }
        c
    }

    /// Physics and control loop rate, Hz.
    pub const RATE_HZ: f32 = 1000.0;
    /// Length of one step, s.
    pub const DT: f32 = 1.0 / Self::RATE_HZ;

    /// A quad flown by the built-in rate controller.
    pub fn new(params: DroneParams) -> Self {
        let fc = Box::new(BuiltinFc::new(params.clone()));
        Self::with_fc(params, fc)
    }

    fn disturbances_for(params: &DroneParams) -> Disturbances {
        Disturbances::for_rotors_of(
            params.steady_rotor_speed(1.0, params.open_circuit_voltage(0.0)),
        )
    }

    pub fn with_fc(params: DroneParams, fc: Box<dyn FlightController>) -> Self {
        let disturbances = Self::disturbances_for(&params);
        // Halfway between the centre of mass and the ground the craft
        // stands on.
        let rangefinder = Rangefinder::lidar(0.5 * params.stance());
        Self {
            params,
            fc,
            state: State::default(),
            world: Arc::new(World::flat_ground()),
            wind: Vec3::ZERO,
            gusts: true,
            wind_now: Vec3::ZERO,
            battery: crate::dynamics::BatteryMode::default(),
            sensor_noise: SensorNoise::default(),
            gps: Gps::default(),
            motor_commands: [0.0; MAX_ROTORS],
            surface_commands: [0.0; MAX_SURFACES],
            on_ground: false,
            noclip: false,
            turtle: false,
            tutor: 0,
            mode: FlightMode::Acro,
            flow: OpticalFlow::pmw3901(rangefinder.below()),
            rangefinder,
            hold_trim: 0.0,
            time: 0.0,
            recoveries: 0,
            dt: Self::DT,
            hits: Vec::new(),
            disturbances,
            gust: Gusts::default(),
            launching: None,
            pull: None,
            cut: false,
            rotor_health: [1.0; MAX_ROTORS],
            impact: 0.0,
        }
    }

    /// Put the quad at rest at `position`, level, with the given heading and
    /// a fresh battery.
    pub fn reset(&mut self, position: Vec3, yaw: f32) {
        self.state = State {
            position,
            rotation: Quat::from_rotation_y(yaw),
            battery_voltage: self.params.open_circuit_voltage(0.0),
            ..State::default()
        };
        self.fc.reset();
        self.rangefinder.reset();
        self.flow.reset();
        self.disturbances = Self::disturbances_for(&self.params);
        self.gust = Gusts::default();
        self.wind_now = self.wind;
        self.gps.reset();
        self.launching = None;
        self.pull = None;
        self.motor_commands = [0.0; MAX_ROTORS];
        self.surface_commands = [0.0; MAX_SURFACES];
        self.on_ground = false;
        self.impact = 0.0;
        self.time = 0.0;
    }

    /// Send a plane that is standing on the ground into the air as a
    /// catapult would, for where there is no room to take off: up a short
    /// ramp along its heading, leaving it at flying speed; a glider is
    /// pulled on up a line besides, to the height a winch gives it
    /// ([`crate::params::Launch`]). Does nothing to a multirotor or to a
    /// plane already flying.
    pub fn launch(&mut self) {
        if self.params.is_plane() && self.on_ground && self.launching.is_none() {
            self.launching = Some((0.0, self.state.yaw()));
        }
    }

    /// One step of the catapult run. The plane is carried, not flown, but
    /// its sensors feel every bit of it, so a flight controller's idea of
    /// where it is stays true.
    fn ride_the_catapult(&mut self, elapsed: f32, yaw: f32, dt: f32) {
        // The nose comes up to the ramp's slope in the first tenth of a
        // second; the push lasts four tenths (the airframe's `launch`).
        let crate::params::Launch { push, seconds, slope, line, .. } = self.params.launch;
        if line > 0.0 {
            return self.ride_the_line(elapsed, yaw, dt);
        }
        let raise = (elapsed / 0.1).min(1.0);
        let pitch = slope * raise * raise * (3.0 - 2.0 * raise);
        let pitch_rate = if raise < 1.0 { slope * 6.0 * raise * (1.0 - raise) / 0.1 } else { 0.0 };
        let s = &mut self.state;
        s.rotation = Quat::from_rotation_y(yaw) * Quat::from_rotation_x(pitch);
        s.angular_velocity = Vec3::new(pitch_rate, 0.0, 0.0);
        let push = s.rotation * Vec3::NEG_Z * push;
        s.velocity += push * dt;
        s.position += s.velocity * dt;
        // What the accelerometer reads: the push, and the ramp holding
        // the plane up.
        s.accel_body = s.rotation.inverse() * (push + Vec3::Y * self.params.gravity);
        self.on_ground = false;
        self.launching = (elapsed + dt < seconds).then_some((elapsed + dt, yaw));
    }

    /// One step of a glider's launch on a line (a winch, a bungee): it runs
    /// a few metres along the ground gathering speed, the nose comes up to
    /// the line's slope, it is pulled up it at the speed it has, and over
    /// the last second and a half the nose comes down to a shallow climb,
    /// where the line falls away. Carried, as on the catapult, its sensors
    /// feeling all of it.
    fn ride_the_line(&mut self, elapsed: f32, yaw: f32, dt: f32) {
        /// How long the nose takes to come up, and to come down again, s,
        /// and the climb it is let go in, as a share of the slope.
        const RAISE: f32 = 0.8;
        const LOWER: f32 = 1.5;
        const LET_GO: f32 = 0.15;
        let crate::params::Launch { push, seconds, slope, line, .. } = self.params.launch;
        let whole = seconds + line;
        let ease = |x: f32| {
            let x = x.clamp(0.0, 1.0);
            x * x * (3.0 - 2.0 * x)
        };
        let slope_at = |t: f32| slope * ease(t / RAISE) * (1.0 - (1.0 - LET_GO) * ease((t - (whole - LOWER)) / LOWER));
        let speed_at = |t: f32| push * t.min(seconds);
        let (pitch, later) = (slope_at(elapsed), slope_at(elapsed + dt));
        let s = &mut self.state;
        let before = s.velocity;
        s.rotation = Quat::from_rotation_y(yaw) * Quat::from_rotation_x(pitch);
        s.angular_velocity = Vec3::new((later - pitch) / dt, 0.0, 0.0);
        s.velocity = Quat::from_rotation_y(yaw) * Quat::from_rotation_x(later) * Vec3::NEG_Z * speed_at(elapsed + dt);
        s.position += s.velocity * dt;
        // What the accelerometer reads: how its velocity changes, and the
        // line and the wing holding it up.
        s.accel_body = s.rotation.inverse() * ((s.velocity - before) / dt + Vec3::Y * self.params.gravity);
        self.on_ground = false;
        self.launching = (elapsed + dt < whole).then_some((elapsed + dt, yaw));
    }

    /// While paused: the flight controller is told so, in place of a step.
    pub fn hold_fc(&mut self) {
        self.fc.hold();
    }

    /// Run exactly one fixed step of flight controller + physics.
    pub fn step(&mut self, controls: &Controls) {
        let dt = self.dt;
        let tutored = self.tutored(controls);
        let controls = &tutored;
        let gust = self.gust.step(self.wind, dt);
        self.wind_now = if self.gusts { self.wind + gust } else { self.wind };
        let imu = self
            .disturbances
            .sample(&self.state, &self.sensor_noise, dt);
        let range = self.rangefinder.step(&self.world, self.state.position, self.state.rotation, dt);
        let flow = self.flow.step(&self.world, &self.state, imu.gyro, dt);
        let through_air = self.state.rotation.inverse() * (self.state.velocity - self.wind_now);
        let gps = self.gps.update(&self.state, &self.world, self.time);
        let turtle = self.turtle && !self.params.is_plane() && !self.params.is_heli();
        // In turtle mode the flight controller sees a disarmed craft and
        // keeps out of it.
        let held = Controls { armed: false, ..*controls };
        let Outputs { mut motors, surfaces } = self.fc.step(&FcInput {
            controls: if turtle || self.cut { &held } else { controls },
            imu,
            noise: self.sensor_noise,
            vibration_reference: self.disturbances.vibration_reference(),
            state: &self.state,
            on_ground: self.on_ground || (self.launching.is_some() && self.params.launch.carried),
            airspeed: -through_air.z,
            time: self.time,
            dt,
            level: self.tutor & Self::TUTOR_LEVEL != 0,
            range,
            flow,
            gps,
        });

        if turtle {
            motors = if controls.armed { self.turtle_motors(controls) } else { [0.0; MAX_ROTORS] };
            self.fc.motors_taken(controls.armed);
        }
        if self.cut {
            motors = [0.0; MAX_ROTORS];
        }
        self.impact = 0.0;
        self.motor_commands = motors;
        self.surface_commands = surfaces;

        if let Some((elapsed, yaw)) = self.launching {
            self.ride_the_catapult(elapsed, yaw, dt);
            self.time += dt as f64;
            return;
        }
        let before = self.state;
        let mut around = self.surroundings(dt);
        around.reversed = turtle || self.fc.motors_reversed();
        self.state
            .integrate(&self.params, motors, surfaces, &around, dt);
        if self.noclip {
            self.on_ground = false;
        } else {
            self.move_and_collide(&before, dt);
        }
        if !self.state.is_sound() {
            self.recover(before);
        }
        self.time += dt as f64;
    }

    /// A step that left the state with a NaN or an infinity in it, or with
    /// a rotation that is no rotation, is undone: the craft is put back
    /// where it was before the step, stopped dead, and the step is reported.
    /// Nothing known does this any more; this is so that whatever might
    /// cannot freeze the game or go on as NaN.
    fn recover(&mut self, before: State) {
        self.recoveries += 1;
        if self.recoveries.is_power_of_two() {
            eprintln!(
                "polot: the flight model went wrong at {:.3} s ({:?}); put back to the last good state, stopped ({} so far)",
                self.time, self.state, self.recoveries
            );
        }
        self.state = State {
            velocity: Vec3::ZERO,
            angular_velocity: Vec3::ZERO,
            accel_body: before.rotation.inverse() * Vec3::Y * self.params.gravity,
            heli: crate::heli::HeliState { flap: Vec3::ZERO, ..before.heli },
            ..before
        };
        if !self.state.is_sound() {
            // Bad before the step too (set so from outside): start afresh
            // where it was, or at the origin if even that is lost.
            let at = if before.position.is_finite() { before.position } else { Vec3::ZERO };
            let time = self.time;
            self.reset(at, 0.0);
            self.time = time;
        }
    }

    /// Turtle mode's motor signals: the motors on the side of the airframe
    /// the stick points to (right for roll right, front for stick forward),
    /// as hard as it is pushed. A diagonal picks out one corner.
    fn turtle_motors(&self, controls: &Controls) -> PerRotor {
        // Body frame: +X right, -Z ahead; stick forward is pitch positive.
        let stick = Vec3::new(controls.roll, 0.0, -controls.pitch);
        let push = stick.length().min(1.0);
        let mut motors = [0.0; MAX_ROTORS];
        if push < 0.15 {
            return motors;
        }
        let toward = stick / stick.length();
        for (signal, mount) in motors.iter_mut().zip(&self.params.motors) {
            let arm = Vec3::new(mount.position.x, 0.0, mount.position.z).normalize_or_zero();
            if arm.dot(toward) > 0.3 {
                *signal = push * push;
            }
        }
        motors
    }

    fn surroundings(&mut self, dt: f32) -> Surroundings {
        // No further down than ground effect reaches. (The helicopter's
        // rotor has its own, which looks as far as it always did.)
        let radii = if self.params.is_heli() { 4.0 } else { crate::dynamics::GROUND_EFFECT_REACH };
        let reach = radii * self.params.prop_radius;
        let s = &self.state;
        let mut clearance = [f32::INFINITY; MAX_ROTORS];
        for (clear, m) in clearance.iter_mut().zip(&self.params.motors) {
            let hub = s.position + s.rotation * m.position;
            if let Some(below) = self.world.clearance_below(hub, reach) {
                *clear = below;
            }
        }
        Surroundings {
            wind: self.wind_now,
            clearance,
            turbulence: self.disturbances.turbulence(&self.state.rotor_speed, dt),
            reversed: false,
            battery: self.battery,
            pull: self.pull,
            health: self.rotor_health,
        }
    }

    /// Contact at the end of the step's move from `from`, or on the way if
    /// the move is long for the spheres the craft is made of: looked at only
    /// at its end, a small quad diving (its spheres 16 mm, 25 mm a step) went
    /// through the ground now and then. The step ends at the first touch.
    fn move_and_collide(&mut self, before: &State, dt: f32) {
        let from = before.position;
        let to = self.state.position;
        let way = from.distance(to) / (0.5 * self.params.collision_radius);
        // (Not finite: a step gone wrong, undone after this.)
        let looks = if way.is_finite() { (way.ceil() as u32).clamp(1, 64) } else { 1 };
        for look in 1..=looks {
            if look < looks {
                self.state.position = from.lerp(to, look as f32 / looks as f32);
            } else {
                self.state.position = to;
            }
            if self.collide(before, dt) {
                break;
            }
        }
    }

    /// Rigid-body contact with the world; whether there was any. The airframe is five spheres (one
    /// under each motor, one in the middle); each touching sphere gets an impulse at
    /// its contact point, so glancing and off-centre hits spin the quad.
    /// `before` is the state the step set out from.
    fn collide(&mut self, before: &State, dt: f32) -> bool {
        let p = &self.params;
        let s = &mut self.state;
        let radius = p.collision_radius;
        let inv_mass = 1.0 / p.mass;
        let rotation = s.rotation;
        // World-space inverse inertia applied to a vector.
        let inv_inertia = |v: Vec3| rotation * ((rotation.inverse() * v) / p.inertia);

        let mut velocity = s.velocity;
        let mut spin = rotation * s.angular_velocity;
        // As it arrived, before any contact pushed back: what a blow is
        // told by. (Told by the speeds as the contacts are worked through,
        // a foot was taken to arrive faster for the push the foot before it
        // had just got: a level drop at 9.5 m/s read 10.5.)
        let (arrived, arrived_spin) = (velocity, spin);
        let mut push_out = Vec3::ZERO;
        self.on_ground = false;
        let mut touching = false;
        // The contact points the ground has pushed back at this step, and
        // which way it pushed (the sum of its normals there).
        let mut pressed: u32 = 0;
        let mut ground = Vec3::ZERO;
        let mut held = None;
        let mut hardest = 0.0f32;

        // A few passes let simultaneous contacts (all feet on the ground)
        // settle against each other.
        for pass in 0..4 {
            for (point, &local) in p.contact_points.iter().enumerate() {
                let arm = rotation * local;
                self.hits.clear();
                self.world
                    .sphere_hits(s.position + arm, radius, &mut self.hits);
                for hit in &self.hits {
                    let n = hit.normal;
                    touching = true;
                    self.on_ground |= n.y > 0.7;
                    if pass == 0 {
                        // Move out of the obstacle, counting each direction once.
                        let remaining = hit.depth - push_out.dot(n);
                        if remaining > 0.0 {
                            push_out += n * remaining;
                        }
                    }

                    // Contact point relative to the centre of mass.
                    let r = arm - n * radius;
                    let approach = (velocity + spin.cross(r)).dot(n);
                    if pass == 0 {
                        hardest = hardest.max(-(arrived + arrived_spin.cross(r)).dot(n));
                    }
                    if approach >= 0.0 {
                        continue;
                    }
                    // Bounce off hard hits, but let gentle contact come to rest.
                    let bounce = if pass == 0 && approach < -1.0 {
                        p.restitution
                    } else {
                        0.0
                    };
                    let k = inv_mass + n.dot(inv_inertia(r.cross(n)).cross(r));
                    let jn = -(1.0 + bounce) * approach / k;
                    if n.y > 0.7 {
                        pressed |= 1 << point;
                        ground += n;
                    }
                    velocity += n * (jn * inv_mass);
                    spin += inv_inertia(r.cross(n * jn));

                    // Friction opposes sliding, limited by the normal impulse.
                    let at_contact = velocity + spin.cross(r);
                    let slide = at_contact - n * at_contact.dot(n);
                    let speed = slide.length();
                    if speed > 1e-4 {
                        // A wheel rolls fore and aft and grips sideways:
                        // each way is held back by its own grip. (Taken
                        // together along the slide, the least rocking from
                        // side to side made a wheel grip fore and aft as
                        // if it slid sideways: the plane did not roll off
                        // with three times the thrust it takes.)
                        // (A steered nose wheel rolls the way the rudder
                        // has turned it: to the right with right rudder.)
                        let ahead = if point == 0 && p.nose_wheel_steering != 0.0 {
                            let turned = p.nose_wheel_steering * self.surface_commands[RUDDER].clamp(-1.0, 1.0);
                            rotation * (Quat::from_rotation_y(-turned) * Vec3::NEG_Z)
                        } else {
                            rotation * Vec3::NEG_Z
                        };
                        let ahead = (ahead - n * ahead.dot(n)).normalize_or_zero();
                        let ways = if point < p.wheels && ahead != Vec3::ZERO {
                            [(ahead, p.friction * wheel_grip(1.0)), (n.cross(ahead), p.friction * wheel_grip(0.0))]
                        } else {
                            [(slide / speed, p.friction), (Vec3::ZERO, 0.0)]
                        };
                        for (t, grip) in ways {
                            let sliding = slide.dot(t);
                            let kt = inv_mass + t.dot(inv_inertia(r.cross(t)).cross(r));
                            let jt = (sliding.abs() / kt).min(grip * jn) * sliding.signum();
                            velocity -= t * (jt * inv_mass);
                            spin -= inv_inertia(r.cross(t * jt));
                        }
                    }
                }
            }
            // Nothing near: nor will there be on the next passes.
            if !touching {
                return false;
            }
        }
        self.impact = self.impact.max(hardest);
        // Scuffing along a surface bleeds off spin.
        spin *= (-4.0 * dt).exp();
        // Standing on three feet or more and all but still, it stands: the
        // little that the passes above leave over is theirs, not the
        // craft's. Left in, a craft at rest crept (a quad whose motors
        // pushed unevenly, far too little to lift a foot, was levered onto
        // its side in a quarter of a minute), and its accelerometer and gyro
        // chattered, which a firmware's estimator takes for flight. Lifting
        // off, or tipping over an edge, fewer feet are pressed and this
        // does not hold it. Nor does it hold what the ground could not: a
        // craft pushed along it (by a slope, the wind, its own propeller)
        // harder than its feet grip slides or rolls off, and one turned
        // harder than its weight on its feet resists turns, as the passes
        // above have it. (Held whatever the push, the plane would not taxi
        // below half throttle and a quad sat on a slope of 40 degrees.)
        if pressed.count_ones() >= 3 && velocity.length() < 0.05 && spin.length() < 0.2 {
            // What this step's forces would do to the craft were it free:
            // how hard they press it on the ground, and push it along it.
            let free = rotation * s.accel_body - Vec3::Y * p.gravity;
            let normal = ground.normalize_or_zero();
            let load = -free.dot(normal);
            let push = free + normal * load;
            // Its wheels, as far as it stands on them, roll with a push
            // fore and aft.
            let wheels = (1u32 << p.wheels) - 1;
            let feet = pressed.count_ones() as f32;
            let on_wheels = (pressed & wheels).count_ones() as f32 / feet;
            let along = push.normalize_or_zero().dot(rotation * Vec3::NEG_Z);
            let grip = p.friction * (1.0 - on_wheels * (1.0 - wheel_grip(along)));
            // And how they would turn it. The ground holds against being
            // tipped by pushing back off-centre, as far out as the feet
            // stand (whichever way: which of them are pressed changes from
            // step to step), and against being turned round by friction.
            let weight = p.mass * load;
            let turn = rotation * (p.inertia * (s.angular_velocity - before.angular_velocity)) / dt;
            let round = turn.dot(normal);
            let off_centre = (turn - normal * round).length() / weight;
            let (mut furthest, mut mean) = (0.0f32, 0.0);
            for (point, &local) in p.contact_points.iter().enumerate() {
                if pressed & (1 << point) != 0 {
                    let foot = rotation * local;
                    let out = (foot - normal * foot.dot(normal)).length();
                    furthest = furthest.max(out);
                    mean += out / feet;
                }
            }
            let stands = push.length() <= grip * load
                && off_centre <= furthest
                && round.abs() <= p.friction * weight * mean;
            if stands {
                velocity = Vec3::ZERO;
                spin = Vec3::ZERO;
                held = Some(normal);
            }
        }
        // The accelerometer feels the hit.
        s.accel_body += rotation.inverse() * ((velocity - s.velocity) / dt);
        s.velocity = velocity;
        s.angular_velocity = rotation.inverse() * spin;
        s.position += push_out;
        let rested = before.velocity == Vec3::ZERO && before.angular_velocity == Vec3::ZERO;
        if let (Some(normal), true) = (held, rested) {
            // Held from rest, it has not turned or slid this step either:
            // only come to rest on the ground, along its normal. (The
            // little each step moved it before it was stopped added up: a
            // plane at a tenth of the throttle crept forward a millimetre
            // in 5 s, a helicopter spooling up turned 23 degrees in 10 s.)
            // Not from rest, the step's motion is what settles it on its
            // feet.
            let moved = s.position - before.position;
            s.position = before.position + normal * moved.dot(normal);
            s.rotation = before.rotation;
        }
        true
    }
}

/// How well a wheel grips, as a share of the friction of what it stands on,
/// against a push whose direction lies `along` its rolling (the cosine of
/// the angle between them): all of it sideways, a twenty-fifth fore and aft.
fn wheel_grip(along: f32) -> f32 {
    0.04 + 0.96 * (1.0 - along * along)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::control::mix;
    use crate::sensors::SensorNoise;

    /// High up, with perfect sensors so results are exact.
    fn airborne() -> Sim {
        let mut sim = Sim::default();
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 100.0, 0.0), 0.0);
        sim
    }

    fn run(sim: &mut Sim, seconds: f32, controls: &Controls) {
        for _ in 0..(seconds * Sim::RATE_HZ) as u32 {
            sim.step(controls);
        }
    }

    #[test]
    fn the_tutor_levels_the_craft_and_banks_it_by_the_stick() {
        let mut sim = Sim::default();
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 20.0, 0.0), 0.0);
        sim.tutor = Sim::TUTOR_LEVEL | Sim::TUTOR_HOLD_HEIGHT;
        sim.state.rotation = Quat::from_rotation_z(0.6) * Quat::from_rotation_x(-0.4);
        let centred = Controls { throttle: 0.5, armed: true, ..Default::default() };
        run(&mut sim, 2.0, &centred);
        let up = (sim.state.rotation * Vec3::Y).y;
        assert!(up > 0.999, "centred sticks should level it, up.y = {up}");
        // Height held with the stick in the middle.
        let before = sim.state.position.y;
        run(&mut sim, 3.0, &centred);
        assert!(sim.state.velocity.y.abs() < 0.1, "should hold its height, climbing {}", sim.state.velocity.y);
        assert!((sim.state.position.y - before).abs() < 0.5);
        // Stick right: right side down, by about half the most allowed.
        run(&mut sim, 1.5, &Controls { roll: 0.5, ..centred });
        let right = sim.state.rotation * Vec3::X;
        let bank = (-right.y).asin().to_degrees();
        assert!((bank - 15.0).abs() < 3.0, "bank {bank} degrees");
        // Stick forward: nose down.
        run(&mut sim, 1.5, &Controls { pitch: 0.5, ..centred });
        let nose = sim.state.rotation * Vec3::NEG_Z;
        assert!(nose.y < -0.15, "nose should be down, nose.y = {}", nose.y);
        // Stick up climbs at the rate asked.
        run(&mut sim, 2.0, &Controls { throttle: 1.0, ..centred });
        assert!((sim.state.velocity.y - Sim::HOLD_CLIMB).abs() < 0.4, "climb {}", sim.state.velocity.y);
    }

    #[test]
    fn the_pilots_own_stick_curves_set_the_rate_of_turn() {
        use crate::control::{AxisRate, Rates};
        let slow = AxisRate { center: 60.0, max: 200.0, expo: 0.0 };
        let rates = Rates { roll: slow, pitch: slow, yaw: slow };
        let params = DroneParams::default();
        let fc = Box::new(BuiltinFc::with_rates(params.clone(), rates));
        let mut sim = Sim::with_fc(params, fc);
        sim.state.position = Vec3::new(0.0, 50.0, 0.0);
        let controls = Controls { throttle: 0.5, roll: 1.0, pitch: 0.0, yaw: 0.0, armed: true, ..Controls::default() };
        for _ in 0..400 {
            sim.step(&controls);
        }
        // Full right stick: 200 degrees a second, where the stock curve gives 720.
        let rolling = -sim.state.angular_velocity.z.to_degrees();
        assert!((rolling - 200.0).abs() < 25.0, "rolling at {rolling} deg/s");
    }

    /// Bank, in degrees, after flying `seconds` with the roll stick at `roll`.
    fn bank_after(mode: FlightMode, roll: f32, seconds: f32) -> f32 {
        let p = DroneParams::default();
        let mut sim = Sim::new(p.clone());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 50.0, 0.0), 0.0);
        sim.mode = mode;
        let c = Controls { throttle: p.hover_throttle(), roll, armed: true, ..Controls::default() };
        for _ in 0..(seconds * Sim::RATE_HZ) as u32 {
            sim.step(&c);
        }
        let up = sim.state.rotation * Vec3::Y;
        up.y.clamp(-1.0, 1.0).acos().to_degrees()
    }

    #[test]
    fn angle_holds_a_bank_and_horizon_rolls_over_at_full_stick() {
        // A third of the stick: both hold a moderate bank, acro keeps turning.
        let angle = bank_after(FlightMode::Angle, 0.3, 1.5);
        let horizon = bank_after(FlightMode::Horizon, 0.3, 1.5);
        assert!((5.0..30.0).contains(&angle), "angle banks {angle}");
        assert!((5.0..30.0).contains(&horizon), "horizon banks {horizon}");
        // Full stick: angle stops at its greatest bank, horizon goes round.
        let mut furthest = 0.0f32;
        for tenth in 1..=10 {
            furthest = furthest.max(bank_after(FlightMode::Horizon, 1.0, 0.1 * tenth as f32));
        }
        assert!(furthest > 150.0, "horizon at full stick reached only {furthest}");
        assert!(bank_after(FlightMode::Angle, 1.0, 1.0) < 70.0);
        // Let go, both come level.
        assert!(bank_after(FlightMode::Horizon, 0.0, 1.0) < 1.0);
    }

    #[test]
    fn view_only_passes_no_sticks_and_the_built_in_controller_hovers() {
        let p = DroneParams::default();
        let mut sim = Sim::new(p.clone());
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 20.0, 0.0), 0.0);
        sim.mode = FlightMode::ViewOnly;
        // The pilot pushes everything; none of it arrives.
        let c = Controls { throttle: 1.0, roll: 1.0, pitch: -1.0, yaw: 1.0, armed: true, ..Controls::default() };
        for _ in 0..4000 {
            sim.step(&c);
        }
        let s = &sim.state;
        assert!((s.position - Vec3::new(0.0, 20.0, 0.0)).length() < 0.5, "drifted to {:?}", s.position);
        assert!(s.velocity.length() < 0.1 && s.angular_velocity.length() < 0.05);
    }

    #[test]
    fn the_tutor_holds_a_locked_stick_at_centre() {
        let mut sim = Sim::default();
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 20.0, 0.0), 0.0);
        sim.tutor = Sim::TUTOR_LEVEL | Sim::TUTOR_HOLD_HEIGHT | Sim::TUTOR_LOCK_ROLL | Sim::TUTOR_LOCK_PITCH;
        let pushed = Controls { throttle: 0.5, roll: 1.0, pitch: 1.0, yaw: 0.5, armed: true, ..Controls::default() };
        run(&mut sim, 2.0, &pushed);
        assert!((sim.state.rotation * Vec3::Y).y > 0.999, "locked sticks must not bank it");
        assert!(sim.state.angular_velocity.y.abs() > 0.3, "the yaw stick is free and should turn it");
    }

    #[test]
    fn turtle_mode_turns_a_quad_off_its_back() {
        let mut sim = Sim::default();
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 0.3, 0.0), 0.0);
        // On its back, on the ground.
        sim.state.rotation = Quat::from_rotation_z(std::f32::consts::PI);
        run(&mut sim, 1.5, &Controls::default());
        let up = |sim: &Sim| (sim.state.rotation * Vec3::Y).y;
        assert!(up(&sim) < -0.9, "should lie on its back, up.y = {}", up(&sim));
        // Armed the usual way it cannot get up: the stick does nothing useful.
        sim.turtle = true;
        let push = Controls { roll: 1.0, armed: true, ..Default::default() };
        let mut flipped_after = None;
        for step in 0..3000 {
            sim.step(&push);
            if up(&sim) > 0.3 {
                flipped_after = Some(step);
                break;
            }
        }
        assert!(flipped_after.is_some(), "never came over, up.y = {}", up(&sim));
        // Stick let go, mode off: it settles the right way up.
        sim.turtle = false;
        run(&mut sim, 2.0, &Controls::default());
        assert!(up(&sim) > 0.9, "should rest upright, up.y = {}", up(&sim));
        assert!(sim.on_ground);
    }

    /// In turtle mode the built-in controller is shown a disarmed craft, to
    /// keep out of it, and still says the craft is armed while it is: its
    /// motors run. (The HUD and the flight log had it disarmed.)
    #[test]
    fn turtle_mode_reports_the_craft_armed() {
        let mut sim = Sim::default();
        sim.reset(Vec3::new(0.0, 0.3, 0.0), 0.0);
        sim.turtle = true;
        run(&mut sim, 0.1, &Controls { roll: 1.0, armed: true, ..Default::default() });
        assert!(sim.motor_commands.iter().any(|&m| m > 0.0));
        assert_eq!(sim.fc.status().armed, Some(true));
        run(&mut sim, 0.1, &Controls { roll: 1.0, ..Default::default() });
        assert_eq!(sim.fc.status().armed, Some(false));
    }

    #[test]
    fn turtle_mode_does_nothing_until_armed_and_pushed() {
        let mut sim = Sim::default();
        sim.reset(Vec3::new(0.0, 0.3, 0.0), 0.0);
        sim.turtle = true;
        run(&mut sim, 0.5, &Controls { roll: 1.0, ..Default::default() });
        assert!(sim.motor_commands.iter().all(|&m| m == 0.0));
        run(&mut sim, 0.5, &Controls { throttle: 0.8, armed: true, ..Default::default() });
        assert!(sim.motor_commands.iter().all(|&m| m == 0.0), "throttle alone turns nothing");
        run(&mut sim, 0.1, &Controls { roll: 1.0, armed: true, ..Default::default() });
        let turning = sim.motor_commands.iter().filter(|&&m| m > 0.0).count();
        assert_eq!(turning, 2, "roll right turns the two motors on the right");
    }

    #[test]
    fn noclip_falls_through_the_ground() {
        let mut sim = Sim::default();
        sim.reset(Vec3::new(0.0, 1.0, 0.0), 0.0);
        sim.noclip = true;
        run(&mut sim, 2.0, &Controls::default());
        assert!(sim.state.position.y < -5.0 && !sim.on_ground);
        sim.noclip = false;
        sim.reset(Vec3::new(0.0, 1.0, 0.0), 0.0);
        run(&mut sim, 2.0, &Controls::default());
        assert!(sim.state.position.y > 0.0 && sim.on_ground);
    }

    #[test]
    fn disarmed_quad_free_falls() {
        let mut sim = airborne();
        run(&mut sim, 1.0, &Controls::default());
        let vy = sim.state.velocity.y;
        assert!((-9.81..-9.2).contains(&vy), "vy = {vy}");
    }

    #[test]
    fn hover_throttle_holds_altitude() {
        let mut sim = airborne();
        let c = Controls {
            throttle: sim.params.hover_throttle(),
            armed: true,
            ..Default::default()
        };
        run(&mut sim, 3.0, &c);
        // A little sink while the motors spin up, then it should hold.
        let v = sim.state.velocity;
        assert!(v.length() < 0.3, "velocity = {v}");
        assert!(sim.state.position.y > 99.0);
        assert!((sim.state.rotation * Vec3::Y).y > 0.9999);
    }

    #[test]
    fn sticks_command_the_configured_rates() {
        let cases: [(fn(&mut Controls), fn(&Sim) -> f32, f32); 3] = [
            (|c| c.roll = 1.0, |s| -s.state.angular_velocity.z, 720.0),
            (|c| c.pitch = 1.0, |s| -s.state.angular_velocity.x, 720.0),
            (|c| c.yaw = 1.0, |s| -s.state.angular_velocity.y, 540.0),
        ];
        for (i, (set, read, expect)) in cases.into_iter().enumerate() {
            let mut sim = airborne();
            let mut c = Controls {
                throttle: 0.3,
                armed: true,
                ..Default::default()
            };
            run(&mut sim, 0.3, &c);
            set(&mut c);
            run(&mut sim, 0.5, &c);
            let got = read(&sim).to_degrees();
            assert!(
                (got - expect).abs() < expect * 0.05,
                "axis {i}: {got} deg/s, want {expect}"
            );
        }
    }

    #[test]
    fn roll_right_drops_the_right_side() {
        let mut sim = airborne();
        let c = Controls {
            throttle: 0.3,
            roll: 0.3,
            armed: true,
            ..Default::default()
        };
        run(&mut sim, 0.2, &c);
        assert!((sim.state.rotation * Vec3::X).y < -0.05);
    }

    #[test]
    fn takes_off_from_the_ground_and_stays_level() {
        let mut sim = Sim::default();
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::ZERO, 0.0);
        let mut c = Controls {
            armed: true,
            ..Default::default()
        };
        run(&mut sim, 1.0, &c);
        assert!(sim.on_ground);
        c.throttle = 0.5;
        run(&mut sim, 1.0, &c);
        assert!(sim.state.position.y > 2.0, "y = {}", sim.state.position.y);
        assert!((sim.state.rotation * Vec3::Y).y > 0.999);
    }

    /// Height of the centre of mass when standing on its feet.
    fn rest_height(sim: &Sim) -> f32 {
        sim.params.stance()
    }

    fn up(sim: &Sim) -> Vec3 {
        sim.state.rotation * Vec3::Y
    }

    #[test]
    fn dropped_quad_comes_to_rest_level_on_the_ground() {
        let mut sim = Sim::default();
        sim.reset(Vec3::new(0.0, 1.0, 0.0), 0.0);
        // Slightly tilted, so it lands on one side first.
        sim.state.rotation = Quat::from_rotation_z(0.3);
        run(&mut sim, 3.0, &Controls::default());
        let s = &sim.state;
        assert!(sim.on_ground);
        assert!(
            (s.position.y - rest_height(&sim)).abs() < 0.005,
            "y = {}",
            s.position.y
        );
        assert!(
            s.velocity.length() < 0.02 && s.angular_velocity.length() < 0.05,
            "{s:?}"
        );
        assert!(up(&sim).y > 0.999, "up = {}", up(&sim));
        // At rest the accelerometer reads 1 g upwards.
        assert!(
            (s.accel_body.y - 9.81).abs() < 0.3,
            "accel = {}",
            s.accel_body
        );
    }

    #[test]
    fn a_wall_stops_the_quad() {
        let mut world = World::flat_ground();
        world.add_box(
            Vec3::new(0.0, 5.0, -10.0),
            Quat::IDENTITY,
            Vec3::new(20.0, 10.0, 0.5),
        );
        let mut sim = Sim::default();
        sim.world = Arc::new(world);
        sim.reset(Vec3::new(0.0, 3.0, 0.0), 0.0);
        sim.state.velocity = Vec3::new(0.0, 0.0, -25.0);
        let mut min_z = f32::MAX;
        for _ in 0..3000 {
            sim.step(&Controls::default());
            min_z = min_z.min(sim.state.position.z);
        }
        // Wall face is at z = -9.75; the quad's spheres reach 0.128 m ahead of its centre.
        assert!(min_z > -9.75, "went into the wall: z = {min_z}");
        assert!(sim.on_ground && sim.state.velocity.length() < 0.05);
    }

    #[test]
    fn clipping_a_post_spins_the_quad() {
        let mut world = World::flat_ground();
        // A post just right of the flight line: only the right-hand motors hit it.
        world.add_box(
            Vec3::new(0.16, 5.0, -5.0),
            Quat::IDENTITY,
            Vec3::new(0.1, 10.0, 0.1),
        );
        let mut sim = Sim::default();
        sim.world = Arc::new(world);
        sim.reset(Vec3::new(0.0, 3.0, 0.0), 0.0);
        sim.state.velocity = Vec3::new(0.0, 0.0, -10.0);
        let mut yaw_rate = 0.0f32;
        for _ in 0..800 {
            sim.step(&Controls::default());
            if sim.state.angular_velocity.y.abs() > yaw_rate.abs() {
                yaw_rate = sim.state.angular_velocity.y;
            }
        }
        // Right side held back: the nose swings right, which is negative about +Y.
        assert!(yaw_rate < -3.0, "yaw rate = {yaw_rate}");
        assert!(
            sim.state.position.z < -5.5,
            "should glance off and carry on"
        );
    }

    #[test]
    fn triangle_meshes_are_solid() {
        // A 4 m square platform 2 m up, as two triangles.
        let (a, b, c, d) = (
            Vec3::new(-2.0, 2.0, -2.0),
            Vec3::new(2.0, 2.0, -2.0),
            Vec3::new(2.0, 2.0, 2.0),
            Vec3::new(-2.0, 2.0, 2.0),
        );
        let mut world = World::flat_ground();
        assert!(world.add_triangles(vec![a, c, b, a, d, c]));
        let mut sim = Sim::default();
        sim.world = Arc::new(world);
        sim.reset(Vec3::new(0.0, 3.0, 0.0), 0.0);
        run(&mut sim, 2.0, &Controls::default());
        let y = sim.state.position.y;
        assert!((y - 2.0 - rest_height(&sim)).abs() < 0.01, "y = {y}");
    }

    fn armed(throttle: f32) -> Controls {
        Controls {
            throttle,
            armed: true,
            ..Default::default()
        }
    }

    #[test]
    fn an_emptying_pack_runs_flat_and_the_craft_comes_down() {
        let mut p = DroneParams::default();
        // A small pack, to be spent in seconds.
        p.capacity_ah = 0.05;
        let mut sim = Sim::new(p.clone());
        sim.noclip = true;
        run(&mut sim, 1.0, &Controls { throttle: 0.0, armed: true, ..Default::default() });
        run(&mut sim, 20.0, &Controls { throttle: 1.0, armed: true, ..Default::default() });
        assert!(sim.state.battery_used_ah > p.capacity_ah, "spent: {} Ah", sim.state.battery_used_ah);
        assert!(sim.state.battery_voltage < 1.0, "flat: {} V", sim.state.battery_voltage);
        // Full throttle, and falling.
        run(&mut sim, 1.0, &Controls { throttle: 1.0, armed: true, ..Default::default() });
        assert!(sim.state.velocity.y < -3.0, "falls: {}", sim.state.velocity.y);
        // Not past the collapse: within a twentieth more.
        assert!(sim.state.battery_used_ah < p.capacity_ah * 1.06);
    }

    #[test]
    fn the_battery_does_as_the_pilot_chose() {
        use crate::dynamics::BatteryMode;
        // Full throttle for half a minute: what is the voltage at the end
        // under load, and a moment after letting go?
        let fly = |mode: BatteryMode| {
            let mut sim = Sim::new(DroneParams::default());
            sim.battery = mode;
            sim.noclip = true;
            run(&mut sim, 30.0, &Controls { throttle: 1.0, armed: true, ..Default::default() });
            let loaded = sim.state.battery_voltage;
            run(&mut sim, 0.5, &Controls { throttle: 0.0, armed: true, ..Default::default() });
            (loaded, sim.state.battery_voltage, sim.state.battery_used_ah)
        };
        let full = DroneParams::default().open_circuit_voltage(0.0);
        let (infinite_loaded, _, infinite_used) = fly(BatteryMode::Infinite);
        assert!((infinite_loaded - full).abs() < 0.01, "{infinite_loaded} vs {full}");
        assert!(infinite_used > 0.05, "mAh are still counted");
        let (sagging_loaded, sagging_rested, _) = fly(BatteryMode::Sagging);
        assert!(sagging_loaded < full - 0.5, "sags under load: {sagging_loaded}");
        assert!(sagging_rested > full - 0.2, "and recovers to full: {sagging_rested}");
        let (_, emptying_rested, _) = fly(BatteryMode::Emptying);
        assert!(emptying_rested < sagging_rested - 0.3, "runs down: {emptying_rested}");
    }

    #[test]
    fn punch_out_sags_the_battery_and_it_recovers() {
        let mut sim = airborne();
        let full = sim.params.open_circuit_voltage(0.0);
        run(&mut sim, 0.5, &armed(1.0));
        let s = sim.state;
        assert!(s.battery_current > 100.0, "current = {}", s.battery_current);
        assert!(
            s.battery_voltage < full - 3.0,
            "voltage = {}",
            s.battery_voltage
        );
        assert!(s.battery_used_ah > 0.0);
        run(&mut sim, 0.5, &armed(0.0));
        let v = sim.state.battery_voltage;
        assert!(v > full - 0.5 && v < full, "voltage = {v}");
    }

    #[test]
    fn a_tired_battery_gives_less_thrust() {
        let climb_after = |used_ah: f32| {
            let mut sim = airborne();
            sim.state.battery_used_ah = used_ah;
            run(&mut sim, 1.0, &armed(1.0));
            sim.state.velocity.y
        };
        let (fresh, tired) = (climb_after(0.0), climb_after(1.15));
        assert!(tired < 0.9 * fresh, "fresh {fresh} m/s, tired {tired} m/s");
    }

    #[test]
    fn thrust_rises_close_to_the_ground() {
        let p = DroneParams::default();
        let lift = |clearance: f32| {
            let mut s = State {
                rotor_speed: [1000.0; MAX_ROTORS],
                ..State::default()
            };
            let around = Surroundings {
                clearance: [clearance; MAX_ROTORS],
                ..Surroundings::default()
            };
            s.integrate(&p, [0.2; MAX_ROTORS], [0.0; 4], &around, 0.001);
            s.accel_body.y
        };
        let (free, near) = (lift(f32::INFINITY), lift(0.04));
        assert!(
            near > 1.1 * free && near < 1.4 * free,
            "free {free}, near {near}"
        );
        // As measured on quads: about a tenth more two rotor radii up.
        let r = p.prop_radius;
        let two = lift(2.0 * r) / free;
        assert!((1.09..1.12).contains(&two), "two radii up: {two}");
        // Capped close to the ground, where the craft stands: a quarter.
        assert!((1.24..1.26).contains(&(near / free)) && lift(0.01) == near, "{}", near / free);
        // From there it falls away with height, without a jump, and has
        // gone altogether where the sim stops looking for the ground.
        let mut last = near / free;
        for hundredths in 50..=900 {
            let now = lift(0.01 * hundredths as f32 * r) / free;
            assert!(now <= last + 1e-5 && last - now < 0.01, "{hundredths}: {last} -> {now}");
            last = now;
        }
        assert_eq!(lift(crate::dynamics::GROUND_EFFECT_REACH * r), free);
        for (radii, gain) in [(3.0, 0.045), (4.0, 0.025), (6.0, 0.011)] {
            let now = lift(radii * r) / free - 1.0;
            assert!((now - gain).abs() < 0.003, "{radii} radii up: {now}");
        }
    }

    #[test]
    fn ground_effect_leaves_an_idling_craft_on_the_pad_and_a_low_hover_alone() {
        for airframe in crate::Airframe::ALL {
            let p = airframe.params();
            if p.is_plane() || p.is_heli() {
                continue;
            }
            // Armed, throttle shut, for five seconds: it never leaves the pad.
            let mut sim = Sim::new(p.clone());
            sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.0);
            let idle = armed(0.0);
            run(&mut sim, 0.5, &idle);
            for _ in 0..5000 {
                sim.step(&idle);
                assert!(sim.on_ground && (sim.state.position.y - p.stance()).abs() < 1e-3, "{airframe:?}: {}", sim.state.position);
            }
            // Hovering with its feet a propeller's width off the ground
            // takes within a tenth of the thrust it takes in free air.
            let hub = p.stance() + p.motors[0].position.y + 2.0 * p.prop_radius;
            let gain = crate::dynamics::ground_effect_gain(p.prop_radius, hub);
            assert!(gain < 0.10, "{airframe:?}: {gain}");
        }
    }

    #[test]
    fn it_lands_from_a_slow_descent_without_bouncing() {
        for airframe in [crate::Airframe::Racer, crate::Airframe::Whoop, crate::Airframe::Kayoumini, crate::Airframe::Heavy] {
            let p = airframe.params();
            let mut sim = Sim::new(p.clone());
            sim.reset(Vec3::new(0.0, p.stance() + 1.0, 0.0), 0.0);
            // The tutor holds a rate of descent of 0.6 m/s; on the ground
            // with the stick low it shuts the throttle.
            sim.tutor = Sim::TUTOR_LEVEL | Sim::TUTOR_HOLD_HEIGHT;
            let down = armed(0.3);
            let (mut landed, mut highest_after) = (None, 0.0f32);
            for step in 0..6000 {
                sim.step(&down);
                if landed.is_none() && sim.on_ground {
                    landed = Some(step);
                }
                if landed.is_some() {
                    highest_after = highest_after.max(sim.state.position.y - p.stance());
                }
            }
            let landed = landed.unwrap_or_else(|| panic!("{airframe:?} never came down: {}", sim.state.position));
            println!("{airframe:?}: down after {landed} ms, highest after that {highest_after:.3} m");
            assert!(sim.on_ground && highest_after < 0.05, "{airframe:?} came back up by {highest_after} m");
            assert!((sim.state.rotation * Vec3::Y).y > 0.99, "{airframe:?} fell over");
        }
    }

    /// Lift of the rotors turning as they do in the hover, as a share of
    /// the weight, with the craft sinking at `sink` times the speed of
    /// their downwash there (climbing, if negative) and no turbulence.
    fn lift_sinking(p: &DroneParams, sink: f32) -> f32 {
        let each = p.mass * p.gravity / p.rotors() as f32;
        let disc = std::f32::consts::PI * p.prop_radius * p.prop_radius;
        let downwash = (each / (2.0 * p.air_density * disc)).sqrt();
        let mut s = State {
            rotor_speed: [(each / p.thrust_coeff).sqrt(); MAX_ROTORS],
            velocity: Vec3::new(0.0, -sink * downwash, 0.0),
            ..State::default()
        };
        s.integrate(p, [0.0; MAX_ROTORS], [0.0; 4], &Surroundings::default(), 1e-6);
        // Without the frame's own drag.
        let drag = 0.5 * p.air_density * p.drag_area.y * (sink * downwash).abs() * sink * downwash;
        (s.accel_body.y * p.mass - drag) / (p.mass * p.gravity)
    }

    #[test]
    fn sinking_into_its_own_wake_a_rotor_loses_a_fifth_of_its_thrust() {
        use crate::Airframe;
        for airframe in [Airframe::Racer, Airframe::Whoop, Airframe::Air75, Airframe::Kayoumini, Airframe::Three, Airframe::LongRange] {
            let p = airframe.params();
            assert!((lift_sinking(&p, 0.0) - 1.0).abs() < 0.01, "{airframe:?} in the hover");
            // At about the downwash's own speed: 0.80 of the hover's thrust.
            for sink in [0.8, 1.0, 1.3] {
                let lift = lift_sinking(&p, sink);
                assert!((0.75..0.85).contains(&lift), "{airframe:?} sinking at {sink}: {lift}");
            }
            // In and out of it without a jump, never much above the hover's
            // thrust, and above it again once the wake is left behind.
            let mut last = lift_sinking(&p, -1.0);
            let mut most = 0.0f32;
            for hundredths in -99..=300 {
                let now = lift_sinking(&p, 0.01 * hundredths as f32);
                assert!((now - last).abs() < 0.012, "{airframe:?} at {hundredths}: {last} -> {now}");
                most = most.max(now);
                last = now;
            }
            assert!(most < 1.11, "{airframe:?}: {most}");
            assert!(lift_sinking(&p, 2.6) > 1.0, "{airframe:?} past its wake");
        }
    }

    #[test]
    fn a_throttle_punch_arrests_a_descent_through_the_wake() {
        // Sinking at 5 m/s on the hover's throttle for a second, the
        // rotors in their wake; then full throttle. Height lost before it
        // stops sinking: 0.33 m (the racer) to 1.39 m (the twelve-rotor).
        for airframe in crate::Airframe::ALL {
            let p = airframe.params();
            if p.is_plane() || p.is_heli() {
                continue;
            }
            let mut sim = Sim::new(p.clone());
            sim.reset(Vec3::new(0.0, 300.0, 0.0), 0.0);
            let hover = armed(p.hover_throttle());
            run(&mut sim, 1.5, &hover);
            for _ in 0..1000 {
                sim.step(&hover);
                sim.state.velocity = Vec3::new(0.0, -5.0, 0.0);
            }
            let from = sim.state.position.y;
            let mut stopped = None;
            for step in 0..3000 {
                sim.step(&armed(1.0));
                if sim.state.velocity.y >= 0.0 {
                    stopped = Some(step);
                    break;
                }
            }
            let lost = from - sim.state.position.y;
            println!("{airframe:?}: stopped after {stopped:?} ms, {lost:.2} m lower");
            assert!(stopped.is_some() && lost < 1.6, "{airframe:?}: {stopped:?}, {lost} m");
            assert!((sim.state.rotation * Vec3::Y).y > 0.9, "{airframe:?} tipped over");
        }
    }

    #[test]
    fn a_craft_at_rest_on_level_ground_stays_exactly_still() {
        // Armed, throttle shut, noisy sensors, ten seconds: not a hair's
        // breadth of creep and nothing for an estimator to take for flight.
        for airframe in crate::Airframe::ALL {
            let p = airframe.params();
            let mut sim = Sim::new(p.clone());
            sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.3);
            let idle = armed(0.0);
            run(&mut sim, 1.0, &idle);
            let (at, facing) = (sim.state.position, sim.state.rotation);
            for step in 0..10_000 {
                sim.step(&idle);
                let s = &sim.state;
                assert!(
                    s.velocity == Vec3::ZERO && s.angular_velocity == Vec3::ZERO && s.rotation == facing,
                    "{airframe:?}, step {step}: {s:?}"
                );
                assert!((s.position - at).length() < 1e-5, "{airframe:?}, step {step}: {} from {at}", s.position);
            }
            // A breeze that its feet hold against changes nothing.
            sim.wind = Vec3::new(3.0, 0.0, 1.0);
            run(&mut sim, 5.0, &idle);
            assert!(sim.state.velocity == Vec3::ZERO && (sim.state.position - at).length() < 1e-5, "{airframe:?} in a breeze");
        }
    }

    /// A slope of `degrees`, falling away towards -Z, and a sim of
    /// `airframe` set down on it at rest.
    fn on_a_slope(airframe: crate::Airframe, degrees: f32) -> Sim {
        let tilt = Quat::from_rotation_x(degrees.to_radians());
        let mut world = World::default();
        world.add_box(Vec3::ZERO, tilt, Vec3::new(400.0, 1.0, 400.0));
        let p = airframe.params();
        let mut sim = Sim::new(p.clone());
        sim.world = Arc::new(world);
        sim.reset(tilt * Vec3::Y * (0.5 + p.stance() + 0.002), 0.0);
        sim.state.rotation = tilt;
        sim
    }

    #[test]
    fn a_quad_slides_down_a_slope_steeper_than_its_feet_hold_and_stays_on_a_gentler_one() {
        use crate::Airframe;
        for airframe in [Airframe::Racer, Airframe::Whoop, Airframe::Kayoumini] {
            let holds_to = airframe.params().friction.atan().to_degrees();
            // Five degrees less than friction holds: it stays where it is put.
            let mut sim = on_a_slope(airframe, holds_to - 5.0);
            let from = sim.state.position;
            run(&mut sim, 3.0, &Controls::default());
            let moved = sim.state.position.distance(from);
            assert!(moved < 0.03 && sim.state.velocity == Vec3::ZERO, "{airframe:?} on {} degrees: {moved} m", holds_to - 5.0);
            // Five degrees more: off it goes, and keeps going.
            let mut sim = on_a_slope(airframe, holds_to + 5.0);
            let from = sim.state.position;
            run(&mut sim, 3.0, &Controls::default());
            let moved = sim.state.position.distance(from);
            println!("{airframe:?} on {:.0} degrees: {moved:.2} m in 3 s", holds_to + 5.0);
            assert!(moved > 1.0 && sim.state.velocity.length() > 0.5, "{airframe:?} on {} degrees: {moved} m", holds_to + 5.0);
        }
    }

    #[test]
    fn a_gale_blows_a_light_quad_along_the_ground_and_a_breeze_does_not() {
        // The Kayoumini's feet hold 0.50 N; a wind of 30 m/s on its side
        // is 1.32 N, one of 10 m/s 0.15 N.
        let p = crate::Airframe::Kayoumini.params();
        let blown = |wind: f32| {
            let mut sim = Sim::new(p.clone());
            sim.gusts = false;
            sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.0);
            sim.wind = Vec3::new(wind, 0.0, 0.0);
            run(&mut sim, 3.0, &Controls::default());
            sim.state.position.x
        };
        assert!(blown(10.0) < 0.01, "{} m", blown(10.0));
        assert!(blown(30.0) > 1.0, "{} m", blown(30.0));
    }

    #[test]
    fn the_plane_rolls_off_at_a_modest_throttle_and_stands_below_it() {
        let p = crate::Airframe::Plane.params();
        // What its wheels resist rolling with: 0.42 N, which the propeller
        // makes at about a seventh of the throttle.
        let resistance = wheel_grip(1.0) * p.friction * p.mass * p.gravity;
        let throttle_for = |thrust: f32| {
            let (mut lo, mut hi) = (0.0f32, 1.0f32);
            for _ in 0..30 {
                let mid = 0.5 * (lo + hi);
                if p.static_thrust(mid) < thrust { lo = mid } else { hi = mid }
            }
            0.5 * (lo + hi)
        };
        let taxi = |throttle: f32| {
            let mut sim = Sim::new(p.clone());
            sim.sensor_noise = SensorNoise::none();
            sim.reset(Vec3::new(0.0, p.stance(), 0.0), 0.0);
            run(&mut sim, 1.0, &armed(0.0));
            let from = sim.state.position;
            run(&mut sim, 5.0, &armed(throttle));
            (from.z - sim.state.position.z, sim.state.velocity.length())
        };
        let (below, above) = (throttle_for(0.7 * resistance), throttle_for(1.4 * resistance));
        println!("rolling resistance {resistance:.2} N: stands at throttle {below:.3}, rolls at {above:.3}");
        assert!(above < 0.2, "{above}");
        assert_eq!(taxi(below), (0.0, 0.0));
        let (way, speed) = taxi(above);
        println!("at {above:.3}: {way:.2} m in 5 s, {speed:.2} m/s");
        assert!(way > 0.5 && speed > 0.2, "{way} m, {speed} m/s");
    }

    #[test]
    fn the_wind_gusts_unless_told_not_to() {
        let mut sim = airborne();
        let hover = armed(sim.params.hover_throttle());
        // No wind: none, exactly.
        run(&mut sim, 1.0, &hover);
        assert_eq!(sim.wind_now, Vec3::ZERO);
        sim.wind = Vec3::new(0.0, 0.0, 8.0);
        let (mut least, mut most) = (f32::MAX, f32::MIN);
        for _ in 0..20_000 {
            sim.step(&hover);
            least = least.min(sim.wind_now.z);
            most = most.max(sim.wind_now.z);
        }
        println!("a wind of 8 m/s blew at {least:.1} to {most:.1} m/s over 20 s");
        assert!(least < 6.5 && most > 9.5 && least > 0.0, "{least} to {most}");
        sim.gusts = false;
        run(&mut sim, 1.0, &hover);
        assert_eq!(sim.wind_now, sim.wind);
    }

    #[test]
    fn spinning_rotors_drag_when_moving_edge_on() {
        // Coasting level at 20 m/s on hover throttle.
        let mut sim = airborne();
        sim.state.velocity = Vec3::new(0.0, 0.0, -20.0);
        let c = armed(sim.params.hover_throttle());
        run(&mut sim, 0.3, &c);
        let speed = sim.state.velocity.z.abs();
        // Frame drag alone would take off about 0.9 m/s in this time.
        assert!(speed < 17.5 && speed > 14.0, "speed = {speed}");
    }

    /// Largest body rate seen while holding hover throttle for a second.
    fn wobble(vertical_speed: f32) -> f32 {
        let mut sim = airborne();
        let c = armed(sim.params.hover_throttle());
        run(&mut sim, 0.5, &c);
        sim.state.velocity = Vec3::new(0.0, vertical_speed, 0.0);
        let mut worst = 0.0f32;
        for _ in 0..1000 {
            sim.step(&c);
            // Keep the descent going so the whole second is spent in the wake.
            sim.state.velocity.y = vertical_speed;
            worst = worst.max(sim.state.angular_velocity.length());
        }
        worst
    }

    #[test]
    fn descending_through_its_own_wake_shakes_the_quad() {
        let (hover, sinking, climbing) = (wobble(0.0), wobble(-7.0), wobble(7.0));
        assert!(
            hover < 0.01 && climbing < 0.01,
            "hover {hover}, climbing {climbing}"
        );
        assert!(sinking > 0.2, "sinking {sinking} rad/s");
        // Dropping much faster than the downwash leaves the wake behind again.
        assert!(wobble(-25.0) < 0.01);
    }

    #[test]
    fn noisy_sensors_reach_the_controller_and_runs_repeat() {
        let fly = |noise: SensorNoise| {
            let mut sim = airborne();
            sim.sensor_noise = noise;
            let c = armed(sim.params.hover_throttle());
            run(&mut sim, 1.0, &c);
            (sim.motor_commands, sim.state.position)
        };
        let (clean, _) = fly(SensorNoise::none());
        let (noisy, end) = fly(SensorNoise::default());
        assert!(clean[..4].iter().all(|&m| m == clean[0]), "{clean:?}");
        assert!(noisy[..4].iter().any(|&m| m != noisy[0]), "{noisy:?}");
        // Same seed, same inputs: identical flight.
        assert_eq!((noisy, end), fly(SensorNoise::default()));
    }

    #[test]
    fn mixer_output_stays_in_range() {
        let p = DroneParams::default();
        for throttle in [0.0, 0.5, 1.0] {
            for d in [
                Vec3::splat(0.5),
                Vec3::splat(-0.5),
                Vec3::new(0.5, -0.4, 0.5),
            ] {
                for m in mix(&p, throttle, d) {
                    assert!((0.0..=1.0).contains(&m), "{m}");
                }
            }
        }
    }

    /// A small number generator, so that the random crashes below are the
    /// same every run.
    struct Dice(u64);

    impl Dice {
        fn roll(&mut self, lo: f32, hi: f32) -> f32 {
            self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
            lo + (hi - lo) * ((self.0 >> 40) as f32 / (1u64 << 24) as f32)
        }
    }

    /// Height of the steep mountain below at (x, z), less its roughness: a
    /// cone rising 3 m for every metre in (72 degrees), 400 m high.
    fn mountain_height(x: f32, z: f32) -> f32 {
        (400.0 - 3.0 * (x * x + z * z).sqrt()).max(0.0)
    }

    /// The steep mountain as a triangle mesh on a 6 m grid, each corner up
    /// to 3 m off the cone, so that its faces lean every way.
    fn mountain(dice: &mut Dice) -> World {
        const N: usize = 50;
        const STEP: f32 = 6.0;
        let half = N as f32 * STEP * 0.5;
        let mut corners = Vec::new();
        for i in 0..=N {
            for j in 0..=N {
                let (x, z) = (i as f32 * STEP - half, j as f32 * STEP - half);
                corners.push(Vec3::new(x, mountain_height(x, z) + dice.roll(-3.0, 3.0), z));
            }
        }
        let at = |i: usize, j: usize| corners[i * (N + 1) + j];
        let mut triangles = Vec::new();
        for i in 0..N {
            for j in 0..N {
                let (a, b, c, d) = (at(i, j), at(i + 1, j), at(i + 1, j + 1), at(i, j + 1));
                triangles.extend([a, c, b, a, d, c]);
            }
        }
        let mut world = World::flat_ground();
        assert!(world.add_triangles(triangles));
        world
    }

    /// Runs `sim` for `steps`, failing on the first step that leaves it
    /// unsound or that the sim had to undo.
    fn crash(sim: &mut Sim, steps: u32, what: &str) {
        for step in 0..steps {
            sim.step(&Controls::default());
            assert!(
                sim.state.is_sound() && sim.recoveries == 0,
                "{what}, step {step}: {:?}",
                sim.state
            );
        }
    }

    #[test]
    fn dropped_from_high_onto_a_steep_mountain_it_stays_sound() {
        // As it happened: a disarmed craft let go 1200 m up falls at its
        // terminal speed onto a steep slope and tumbles down it. Every
        // step, every number stays finite. (The frame spun itself up after
        // the hit until its rotation went to NaN.)
        let world = Arc::new(mountain(&mut Dice(1)));
        let mut dice = Dice(2);
        for airframe in [crate::Airframe::Racer, crate::Airframe::Whoop, crate::Airframe::Heavy] {
            // Let go 1200 m up, tilted and turning a little; by the
            // mountain's height it falls as fast as it ever will.
            let mut sim = Sim::new(airframe.params());
            sim.noclip = true;
            sim.reset(Vec3::new(0.0, 1200.0, 0.0), 0.4);
            sim.state.rotation = Quat::from_rotation_x(0.5);
            sim.state.angular_velocity = Vec3::new(0.3, 0.1, -0.2);
            crash(&mut sim, 30_000, &format!("{airframe:?} falling"));
            let falling = sim.state;
            sim.noclip = false;
            sim.world = world.clone();
            for drop in 0..20 {
                // Onto the slope, anywhere round the cone.
                let (r, around) = (dice.roll(30.0, 110.0), dice.roll(0.0, std::f32::consts::TAU));
                let (x, z) = (r * around.cos(), r * around.sin());
                sim.state = State {
                    position: Vec3::new(x, mountain_height(x, z) + 6.0, z),
                    rotation: Quat::from_scaled_axis(Vec3::new(dice.roll(-3.0, 3.0), dice.roll(-3.0, 3.0), dice.roll(-3.0, 3.0))) * falling.rotation,
                    ..falling
                };
                // And ten seconds tumbling down the mountain.
                crash(&mut sim, 10_000, &format!("{airframe:?} at {:.0} m/s, drop {drop}", falling.velocity.length()));
            }
        }
    }

    #[test]
    fn nothing_falls_through_the_ground_at_the_speeds_it_reaches() {
        // Half a metre above a sheet of triangles and a height field, dropped
        // at any attitude at up to 45 m/s (no craft here falls or dives
        // faster), and at a wall head-on.
        let mut sheet = World::default();
        let (a, b, c, d) = (Vec3::new(-50.0, 0.0, -50.0), Vec3::new(50.0, 0.0, -50.0), Vec3::new(50.0, 0.0, 50.0), Vec3::new(-50.0, 0.0, 50.0));
        sheet.add_triangles(vec![a, c, b, a, d, c]);
        let mut field = World::default();
        field.add_heightfield(&[0.0; 21 * 21], 21, 21, 5.0, Vec3::new(-50.0, 0.0, -50.0));
        let mut dice = Dice(7);
        for (what, world) in [("sheet", Arc::new(sheet)), ("field", Arc::new(field))] {
            for airframe in crate::Airframe::ALL {
                for drop in 0..60 {
                    let mut sim = Sim::new(airframe.params());
                    sim.world = world.clone();
                    let up = 2.0 + 0.045 * drop as f32;
                    sim.reset(Vec3::new(dice.roll(-20.0, 20.0), up, dice.roll(-20.0, 20.0)), 0.0);
                    sim.state.rotation = Quat::from_scaled_axis(Vec3::new(dice.roll(-3.0, 3.0), dice.roll(-3.0, 3.0), dice.roll(-3.0, 3.0)));
                    let speed = 15.0 + 0.5 * drop as f32;
                    sim.state.velocity = Vec3::new(0.0, -speed, 0.0);
                    for _ in 0..600 {
                        sim.step(&Controls::default());
                    }
                    assert!(sim.state.position.y > -0.5, "{airframe:?} fell through the {what} at {speed} m/s: {}", sim.state.position);
                }
            }
        }
    }

    #[test]
    fn hundreds_of_random_hard_hits_on_a_steep_mountain_stay_sound() {
        let mut dice = Dice(12345);
        let world = Arc::new(mountain(&mut dice));
        for airframe in crate::Airframe::ALL {
            for trial in 0..30 {
                let mut sim = Sim::new(airframe.params());
                sim.world = world.clone();
                let (x, z) = (dice.roll(-120.0, 120.0), dice.roll(-120.0, 120.0));
                sim.reset(Vec3::new(x, mountain_height(x, z) + 4.0, z), 0.0);
                let tilt = Vec3::new(dice.roll(-3.0, 3.0), dice.roll(-3.0, 3.0), dice.roll(-3.0, 3.0));
                sim.state.rotation = Quat::from_scaled_axis(tilt);
                sim.state.velocity =
                    Vec3::new(dice.roll(-20.0, 20.0), -dice.roll(30.0, 120.0), dice.roll(-20.0, 20.0));
                sim.state.angular_velocity =
                    Vec3::new(dice.roll(-30.0, 30.0), dice.roll(-30.0, 30.0), dice.roll(-30.0, 30.0));
                crash(&mut sim, 2_000, &format!("{airframe:?} trial {trial}"));
            }
        }
    }

    #[test]
    fn a_step_gone_wrong_is_undone() {
        let mut sim = airborne();
        run(&mut sim, 0.1, &Controls::default());
        let before = sim.state;
        // Wind of NaN poisons the airframe's drag, and through it everything.
        sim.wind = Vec3::NAN;
        sim.step(&Controls::default());
        assert_eq!(sim.recoveries, 1);
        assert!(sim.state.is_sound());
        assert_eq!(sim.state.position, before.position);
        assert_eq!(sim.state.rotation, before.rotation);
        assert_eq!(sim.state.velocity, Vec3::ZERO);
        // With the cause gone it flies on.
        sim.wind = Vec3::ZERO;
        run(&mut sim, 0.1, &Controls::default());
        assert_eq!(sim.recoveries, 1);
        assert!(sim.state.velocity.y < -0.5);
    }
    #[test]
    fn cut_motors_stop_whatever_the_arm_switch_says_and_fly_again_when_let_go() {
        let mut sim = airborne();
        let hover = Controls { throttle: sim.params.hover_throttle(), armed: true, ..Default::default() };
        run(&mut sim, 1.0, &hover);
        assert!(sim.state.rotor_speed[0] > 500.0);
        // Cut: the signals are nothing, the rotors run down, it falls.
        sim.cut = true;
        run(&mut sim, 1.5, &Controls { throttle: 1.0, ..hover });
        assert_eq!(sim.motor_commands, [0.0; MAX_ROTORS]);
        assert!(sim.state.rotor_speed[0] < 200.0, "rotor at {} rad/s", sim.state.rotor_speed[0]);
        assert!(sim.state.velocity.y < -8.0, "falling at {} m/s", sim.state.velocity.y);
        // The controller saw a disarmed craft meanwhile: nothing is wound
        // up, and let go the rotors hold it up again without a lurch.
        sim.cut = false;
        let mut fastest = 0.0f32;
        for _ in 0..1000 {
            sim.step(&hover);
            fastest = fastest.max(sim.state.angular_velocity.length());
        }
        let lift = sim.state.accel_body.y / sim.params.gravity;
        assert!(sim.state.rotor_speed[0] > 500.0 && lift > 0.8, "rotor at {} rad/s, lift {lift} g", sim.state.rotor_speed[0]);
        assert!(fastest < 1.0, "turned at up to {fastest} rad/s as the motors came back");
        // A reset leaves the cut to whoever set it.
        sim.cut = true;
        sim.reset(Vec3::new(0.0, 100.0, 0.0), 0.0);
        assert!(sim.cut);
    }

    #[test]
    fn a_damaged_rotor_makes_its_share_and_the_controller_copes_untold() {
        // All four at 85 %: at the hover's throttle the craft sinks as if a
        // sixth heavier.
        let mut sim = airborne();
        let hover = Controls { throttle: sim.params.hover_throttle(), armed: true, ..Default::default() };
        run(&mut sim, 2.0, &hover);
        sim.rotor_health = [0.85; MAX_ROTORS];
        run(&mut sim, 0.5, &hover);
        let lift = (sim.state.rotation * sim.state.accel_body).y / sim.params.gravity;
        assert!((lift - 0.85).abs() < 0.04, "lift {lift} g at the hover's throttle");

        // One rotor at half: the controller, told nothing, holds the craft
        // level all the same, turning that motor harder than the others.
        let mut sim = airborne();
        run(&mut sim, 1.0, &hover);
        sim.rotor_health[0] = 0.5;
        let mut worst = 1.0f32;
        for _ in 0..3000 {
            sim.step(&hover);
            worst = worst.min((sim.state.rotation * Vec3::Y).y);
        }
        assert!(worst > 0.97, "tipped to {} degrees", worst.acos().to_degrees());
        assert!((sim.state.rotation * Vec3::Y).y > 0.999, "settles level");
        // (Short of thrust at this throttle it sinks into its own wash,
        // which rocks it a little.)
        assert!(sim.state.angular_velocity.length() < 0.5, "turning at {}", sim.state.angular_velocity);
        let others = sim.motor_commands[1..4].iter().sum::<f32>() / 3.0;
        assert!(sim.motor_commands[0] > 1.05 * others, "signals {:?}", &sim.motor_commands[..4]);
        // Whole again, it flies as before.
        sim.rotor_health = [1.0; MAX_ROTORS];
        run(&mut sim, 2.0, &hover);
        assert!((sim.state.rotation * Vec3::Y).y > 0.999);
    }

    #[test]
    fn a_blow_is_told_by_the_speed_it_met_the_ground_at() {
        let mut sim = Sim::default();
        sim.sensor_noise = SensorNoise::none();
        sim.reset(Vec3::new(0.0, 5.0, 0.0), 0.0);
        let mut hardest = 0.0f32;
        let mut in_the_air = 0.0f32;
        for _ in 0..3000 {
            sim.step(&Controls::default());
            if sim.state.position.y > 1.0 && sim.state.velocity.y < 0.0 {
                in_the_air = in_the_air.max(sim.impact);
            }
            hardest = hardest.max(sim.impact);
        }
        // Dropped 5 m: some 9.5 m/s at the ground (a little is lost to the air).
        assert_eq!(in_the_air, 0.0);
        assert!(hardest > 8.5 && hardest < 10.0, "met the ground at {hardest} m/s");
        // Come to rest, it meets nothing.
        assert!(sim.on_ground && sim.impact < 0.05, "at rest: {}", sim.impact);
    }

}
