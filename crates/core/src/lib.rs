//! Engine-independent multirotor flight model.
//!
//! Coordinates match Godot so no conversion is needed at the boundary:
//! right-handed, **X right, Y up, -Z forward**, metres, seconds, radians.
//! The body frame uses the same axes, with thrust along body +Y.

pub mod airframe;
pub mod control;
mod corridor;
pub mod dynamics;
pub mod fc;
pub mod gps;
pub mod occluder;
pub mod optical_flow;
pub mod heli;
pub mod params;
pub mod racing_line;
pub mod rangefinder;
pub mod sensors;
pub mod sim;
pub mod tow;
pub mod tow_pilot;
pub mod video_link;
pub mod world;

pub use airframe::{Airframe, Layout};
pub use control::{AxisGains, AxisRate, Controls, FlightMode, RateController, Rates};
pub use dynamics::{BatteryMode, Pull, State, Surroundings};
pub use fc::{BuiltinFc, FcInput, FcLinkStats, FcStatus, FlightController, Outputs, Waypoint};
pub use gps::{Gps, GpsFix, GpsMode, GpsReading};
pub use optical_flow::{FlowReading, OpticalFlow};
pub use heli::{Heli, HeliState, SWASH_SERVOS, TAIL_SERVO};
pub use params::{
    Airbrake, Control, DroneParams, Launch, MotorMount, Panel, PerRotor, PlaneTune, Surfaces, AILERON, ELEVATOR,
    MAX_ROTORS, MAX_SURFACES, RUDDER, SPOILER,
};
pub use rangefinder::{Range, Rangefinder};
pub use sensors::{Reading, SensorNoise, ACCEL_SHAKE_COS, ACCEL_SHAKE_SIN, GYRO_SHAKE_COS, GYRO_SHAKE_SIN};
pub use sim::Sim;
pub use tow::{Craft, Line, Pair, Tow};
pub use tow_pilot::{Blocked, LandingSpot, TowFlight, TowPlan};
pub use world::{Hit, Seen, World};

pub use glam;
