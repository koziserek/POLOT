//! The frames and fake sensors that autopilots other than Betaflight want:
//! a north-east-down world, a forward-right-down body, a place on the globe,
//! a barometer and a compass.

use polot_core::glam::{Quat, Vec3};

/// Where the map's origin is put on the globe (the default home of PX4's
/// own simulators, near Zurich), degrees and metres above sea level.
pub const HOME_LATITUDE: f64 = 47.397_742;
pub const HOME_LONGITUDE: f64 = 8.545_594;
pub const HOME_ALTITUDE: f64 = 488.0;

/// The earth's magnetic field at home, as north, east, down, in gauss.
pub const MAGNETIC_FIELD_NED: [f32; 3] = [0.2147, 0.0111, 0.4276];

const EARTH_RADIUS: f64 = 6_378_137.0;

/// A vector of ours (X east or right, Y up, -Z north or forward) as north,
/// east, down: or, for one in the body's frame, as forward, right, down.
/// The same shuffle does both.
pub fn ned(v: Vec3) -> [f32; 3] {
    [-v.z, v.x, -v.y]
}

/// Our body-to-world rotation as the (w, x, y, z) quaternion that takes the
/// forward-right-down body to the north-east-down world.
pub fn attitude_ned(rotation: Quat) -> [f32; 4] {
    // Changing both frames by the same rotation only shuffles the axis.
    let axis = ned(Vec3::new(rotation.x, rotation.y, rotation.z));
    [rotation.w, axis[0], axis[1], axis[2]]
}

/// Latitude and longitude (degrees) and altitude above sea level (m) of a
/// point of the map.
pub fn geodetic(position: Vec3) -> (f64, f64, f64) {
    let north = -position.z as f64;
    let east = position.x as f64;
    let latitude = HOME_LATITUDE + (north / EARTH_RADIUS).to_degrees();
    let longitude =
        HOME_LONGITUDE + (east / (EARTH_RADIUS * HOME_LATITUDE.to_radians().cos())).to_degrees();
    (latitude, longitude, HOME_ALTITUDE + position.y as f64)
}

/// The point of the map at a latitude and longitude (degrees) and altitude
/// above sea level (m): the other way round from [`geodetic`].
pub fn from_geodetic(latitude: f64, longitude: f64, altitude: f64) -> Vec3 {
    let north = (latitude - HOME_LATITUDE).to_radians() * EARTH_RADIUS;
    let east = (longitude - HOME_LONGITUDE).to_radians() * EARTH_RADIUS * HOME_LATITUDE.to_radians().cos();
    Vec3::new(east as f32, (altitude - HOME_ALTITUDE) as f32, -north as f32)
}

/// Air pressure in pascal at an altitude above sea level, standard
/// atmosphere.
pub fn pressure_at(altitude: f64) -> f64 {
    101_325.0 * (1.0 - 2.255_77e-5 * altitude).powf(5.255_88)
}

/// What a compass fixed to the body reads, gauss, forward-right-down.
pub fn magnetometer(rotation: Quat) -> [f32; 3] {
    let [n, e, d] = MAGNETIC_FIELD_NED;
    // The field in our world axes, turned into the body's.
    let world = Vec3::new(e, -d, -n);
    ned(rotation.inverse() * world)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn level_and_facing_north_is_the_identity() {
        let q = attitude_ned(Quat::IDENTITY);
        assert_eq!(q, [1.0, 0.0, 0.0, 0.0]);
        let m = magnetometer(Quat::IDENTITY);
        assert!((m[0] - MAGNETIC_FIELD_NED[0]).abs() < 1e-6);
        assert!((m[2] - MAGNETIC_FIELD_NED[2]).abs() < 1e-6);
    }

    #[test]
    fn a_place_on_the_globe_comes_back() {
        let p = Vec3::new(120.5, 33.0, -250.25);
        let (lat, lon, alt) = geodetic(p);
        assert!(from_geodetic(lat, lon, alt).distance(p) < 1e-3);
    }

    #[test]
    fn turning_right_is_positive_yaw() {
        // Ours: a turn to the right (clockwise from above) is about -Y.
        let q = attitude_ned(Quat::from_rotation_y(-0.5));
        // About +down in north-east-down.
        assert!(q[3] > 0.0 && q[1].abs() < 1e-6 && q[2].abs() < 1e-6);
    }
}
