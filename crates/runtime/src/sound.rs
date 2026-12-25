//! The sound of the props, synthesised from their speeds.
//!
//! Each rotor is a set of tones locked to its own rotation: the blade-pass
//! frequency (turns per second times the number of blades) with a few
//! harmonics, and a faint motor whine. On top comes air noise that pulses
//! as the blades pass. Because every rotor has its own pitch, they beat
//! against each other whenever the flight controller is working, which is
//! most of what a quad sounds like.
//!
//! This is a plausible sound, not a recording or an acoustic model.

use std::f32::consts::TAU;

use polot_core::DroneParams;

/// Relative level of the blade-pass tone and its harmonics.
const HARMONICS: [f32; 4] = [1.0, 0.55, 0.3, 0.15];
/// Level of the motor whine, relative to the blade-pass tone.
const MOTOR_LEVEL: f32 = 0.12;
/// Level of the air noise, relative to the blade-pass tone.
const NOISE_LEVEL: f32 = 0.9;
/// How loudness grows with rotor speed (as a power of speed / top speed).
const LOUDNESS_POWER: f32 = 1.7;
/// Output level of one rotor at top speed, before the final limiter.
const ROTOR_LEVEL: f32 = 0.16;
/// Share of a rotor's sound that reaches the ear on the far side.
const FAR_EAR: f32 = 0.55;
/// A glider has no propeller to hear, only the air over it: the airspeed,
/// m/s, at which that rush is at `WIND_LEVEL`. It grows with the square of
/// the speed and is never more than four times that.
const WIND_SPEED: f32 = 15.0;
const WIND_LEVEL: f32 = 0.035;

/// Synthesiser for the prop sound. Feed it rotor speeds as often as they are
/// known and ask it for stereo samples as the audio device wants them.
pub struct PropSound {
    sample_rate: f32,
    /// Rotor speed (rad/s) at which the sound is at full level.
    top_speed: f32,
    blades: f32,
    /// What the motor whine is a multiple of: its pole pairs.
    pole_pairs: f32,
    /// Speed each rotor had at the end of the last buffer, rad/s.
    speed: Vec<f32>,
    /// Rotation of each rotor, in turns (kept within 0..1).
    turn: Vec<f32>,
    rng: u32,
    /// State of the noise filters, per rotor: (low-pass, previous input).
    noise: Vec<(f32, f32)>,
    /// How much of each rotor reaches the left and the right ear.
    ears: Vec<(f32, f32)>,
    /// Output level of one rotor at top speed.
    level: f32,
    /// For an airframe with no rotor (a glider): the airspeed at the end of
    /// the last buffer and the one to come to, m/s, and the state of the
    /// two filters the rush of air is made with.
    wind: Option<Wind>,
}

#[derive(Clone, Copy, Default)]
struct Wind {
    was: f32,
    now: f32,
    low: f32,
    lower: f32,
}

impl PropSound {
    /// The sound of a 5" quad. `top_speed` is the rotor speed (rad/s) at
    /// full throttle.
    pub fn new(sample_rate: f32, top_speed: f32) -> Self {
        let mut sound = Self::for_airframe(sample_rate, &DroneParams::default());
        sound.top_speed = top_speed.max(1.0);
        sound
    }

    /// The sound of this airframe's rotors: as many as it has, each heard
    /// from the side it sits on, big props with two blades.
    pub fn for_airframe(sample_rate: f32, params: &DroneParams) -> Self {
        let n = params.rotors();
        let top_speed = params.steady_rotor_speed(1.0, params.open_circuit_voltage(0.0));
        let (reach, _) = params.reach();
        let ears = params
            .motors
            .iter()
            .map(|m| {
                // -1 fully left, +1 fully right.
                let side = (m.position.x / reach).clamp(-1.0, 1.0);
                let far = |s: f32| 1.0 - (1.0 - FAR_EAR) * s.max(0.0);
                (far(side), far(-side))
            })
            .collect();
        Self {
            sample_rate,
            top_speed: top_speed.max(1.0),
            blades: if params.prop_radius > 0.09 { 2.0 } else { 3.0 },
            pole_pairs: 7.0,
            speed: vec![0.0; n],
            // Start the rotors out of step so they don't add up to one tone.
            turn: (0..n).map(|r| (r as f32 * 0.31).fract()).collect(),
            rng: 0x9E37_79B9,
            noise: vec![(0.0, 0.0); n],
            ears,
            // Twice the rotors are not twice as loud.
            level: ROTOR_LEVEL * (4.0 / n.max(1) as f32).sqrt(),
            wind: (n == 0).then(Wind::default),
        }
    }

    /// How fast the airframe goes through the air, m/s, for the next
    /// buffers: all there is to hear of one without a rotor. The others'
    /// propellers drown it, and they take no notice.
    pub fn set_airspeed(&mut self, airspeed: f32) {
        if let Some(wind) = &mut self.wind {
            wind.now = if airspeed.is_finite() { airspeed.abs() } else { 0.0 };
        }
    }

    fn white(&mut self) -> f32 {
        // xorshift32
        self.rng ^= self.rng << 13;
        self.rng ^= self.rng >> 17;
        self.rng ^= self.rng << 5;
        (self.rng >> 8) as f32 / 8_388_608.0 - 1.0
    }

    pub fn sample_rate(&self) -> f32 {
        self.sample_rate
    }

    /// Write the next `out.len()` stereo samples (left, right), with the
    /// rotors moving smoothly from their last speeds to `rotor_speed`
    /// (rad/s, in the airframe's rotor order) over the length of the buffer.
    pub fn render(&mut self, rotor_speed: &[f32], out: &mut [(f32, f32)]) {
        let n = out.len();
        if n == 0 {
            return;
        }
        out.fill((0.0, 0.0));
        let nyquist = 0.45 * self.sample_rate;
        for r in 0..self.speed.len().min(rotor_speed.len()) {
            let from = self.speed[r];
            let to = rotor_speed[r].abs();
            self.speed[r] = to;
            if from < 1.0 && to < 1.0 {
                continue;
            }
            let (left, right) = self.ears[r];
            let mut turn = self.turn[r];
            let (mut low, mut last) = self.noise[r];
            for (i, sample) in out.iter_mut().enumerate() {
                let speed = from + (to - from) * (i as f32 + 1.0) / n as f32;
                let turns_per_s = speed / TAU;
                turn += turns_per_s / self.sample_rate;
                turn -= turn.floor();
                let level = (speed / self.top_speed).min(1.3).powf(LOUDNESS_POWER);

                let blade_pass = turns_per_s * self.blades;
                let mut tone = 0.0;
                for (k, &amp) in HARMONICS.iter().enumerate() {
                    let harmonic = (k + 1) as f32;
                    if blade_pass * harmonic < nyquist {
                        tone += amp * (TAU * turn * self.blades * harmonic).sin();
                    }
                }
                if turns_per_s * self.pole_pairs * 2.0 < nyquist {
                    tone += MOTOR_LEVEL * (TAU * turn * self.pole_pairs * 2.0).sin();
                }

                // Air noise: white noise with the lows and the very highs
                // taken off, louder each time a blade goes by.
                let white = self.white();
                low += 0.35 * (white - low);
                let hiss = low - last;
                last = low;
                let chop = 0.6 + 0.4 * (TAU * turn * self.blades).sin();
                let s = self.level * level * (tone + NOISE_LEVEL * hiss * chop);
                sample.0 += left * s;
                sample.1 += right * s;
            }
            self.turn[r] = turn;
            self.noise[r] = (low, last);
        }
        if let Some(mut wind) = self.wind {
            // The rush of air: noise with the highs taken off, more of them
            // left in and louder the faster it goes.
            if wind.was > 0.5 || wind.now > 0.5 {
                for (i, sample) in out.iter_mut().enumerate() {
                    let speed = wind.was + (wind.now - wind.was) * (i as f32 + 1.0) / n as f32;
                    let white = self.white();
                    let open = (0.02 + 0.006 * speed).min(0.5);
                    wind.low += open * (white - wind.low);
                    wind.lower += 0.5 * open * (wind.low - wind.lower);
                    let level = WIND_LEVEL * (speed / WIND_SPEED).powi(2).min(4.0);
                    let s = 2.0 * level * (wind.low + wind.lower);
                    sample.0 += s;
                    sample.1 += s;
                }
            }
            wind.was = wind.now;
            self.wind = Some(wind);
        }
        // Gentle limiter: transparent at normal levels, never clips.
        for sample in out.iter_mut() {
            sample.0 = sample.0.tanh();
            sample.1 = sample.1.tanh();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATE: f32 = 48_000.0;
    const TOP: f32 = 3380.0;

    /// Strength of one frequency in the left channel (Goertzel).
    fn strength(samples: &[(f32, f32)], hz: f32) -> f32 {
        let k = 2.0 * (TAU * hz / RATE).cos();
        let (mut a, mut b) = (0.0f32, 0.0f32);
        for s in samples {
            let c = s.0 + k * a - b;
            b = a;
            a = c;
        }
        (a * a + b * b - k * a * b).max(0.0).sqrt() / samples.len() as f32
    }

    fn one_second(sound: &mut PropSound, speed: [f32; 4]) -> Vec<(f32, f32)> {
        let speed = &speed[..];
        let mut out = vec![(0.0, 0.0); RATE as usize];
        // In buffers of uneven size, as a frame loop would ask for them.
        let mut done = 0;
        for size in [480usize, 1003, 37, 800].iter().cycle() {
            let end = (done + size).min(out.len());
            sound.render(speed, &mut out[done..end]);
            done = end;
            if done == out.len() {
                break;
            }
        }
        out
    }

    #[test]
    fn silent_when_stopped() {
        let mut sound = PropSound::new(RATE, TOP);
        let out = one_second(&mut sound, [0.0; 4]);
        assert!(out.iter().all(|s| s.0 == 0.0 && s.1 == 0.0));
    }

    #[test]
    fn pitch_is_the_blade_pass_frequency_of_each_rotor() {
        let mut sound = PropSound::new(RATE, TOP);
        // 150, 160, 170 and 180 turns per second: 450 to 540 Hz with 3 blades.
        let speed = [150.0, 160.0, 170.0, 180.0].map(|t| t * TAU);
        one_second(&mut sound, speed); // settle from standstill
        let out = one_second(&mut sound, speed);
        for hz in [450.0, 480.0, 510.0, 540.0] {
            let on = strength(&out, hz);
            let off = strength(&out, hz + 15.0);
            assert!(on > 8.0 * off, "{hz} Hz: {on} vs {off} beside it");
        }
    }

    #[test]
    fn louder_when_faster_and_never_clips() {
        let rms = |out: &[(f32, f32)]| {
            (out.iter().map(|s| s.0 * s.0).sum::<f32>() / out.len() as f32).sqrt()
        };
        let mut sound = PropSound::new(RATE, TOP);
        one_second(&mut sound, [1050.0; 4]);
        let hover = one_second(&mut sound, [1050.0; 4]);
        one_second(&mut sound, [TOP; 4]);
        let full = one_second(&mut sound, [TOP; 4]);
        assert!(rms(&full) > 3.0 * rms(&hover));
        assert!(rms(&hover) > 0.01, "hover should be clearly audible");
        assert!(full.iter().all(|s| s.0.abs() < 1.0 && s.1.abs() < 1.0));
    }

    /// A glider has no propeller: standing still it is silent, and flying
    /// there is the rush of the air, quiet beside a motor, louder the
    /// faster it goes, the same for both ears.
    #[test]
    fn a_glider_is_heard_by_the_air_over_it_alone() {
        let rms = |out: &[(f32, f32)]| (out.iter().map(|s| s.0 * s.0).sum::<f32>() / out.len() as f32).sqrt();
        let glider = polot_core::Airframe::Glider.params();
        let mut sound = PropSound::for_airframe(RATE, &glider);
        let second = |sound: &mut PropSound, airspeed: f32| {
            sound.set_airspeed(airspeed);
            let mut out = vec![(0.0, 0.0); RATE as usize];
            for chunk in out.chunks_mut(480) {
                sound.render(&[], chunk);
            }
            out
        };
        assert!(second(&mut sound, 0.0).iter().all(|s| *s == (0.0, 0.0)));
        // (Settled at each speed first.)
        second(&mut sound, 11.0);
        let slow = second(&mut sound, 11.0);
        second(&mut sound, 22.0);
        let fast = second(&mut sound, 22.0);
        println!("the glider at 11 m/s: {:.4} rms; at 22 m/s: {:.4}", rms(&slow), rms(&fast));
        assert!(rms(&slow) > 0.002 && rms(&fast) > 2.5 * rms(&slow));
        assert!(fast.iter().all(|s| s.0 == s.1 && s.0.abs() < 0.5));
        // A quad at the hover is several times as loud as the glider cruising.
        let mut quad = PropSound::new(RATE, TOP);
        one_second(&mut quad, [1050.0; 4]);
        let hover = rms(&one_second(&mut quad, [1050.0; 4]));
        println!("a quad at the hover: {hover:.4} rms");
        assert!(hover > 5.0 * rms(&slow));
        // And an airframe with a motor makes no such sound of its own.
        let mut plane = PropSound::for_airframe(RATE, &polot_core::Airframe::Plane.params());
        plane.set_airspeed(30.0);
        let mut out = vec![(0.0, 0.0); 4800];
        plane.render(&[0.0], &mut out);
        assert!(out.iter().all(|s| *s == (0.0, 0.0)));
    }

    #[test]
    fn no_click_between_buffers() {
        let mut sound = PropSound::new(RATE, TOP);
        let mut speed = 800.0;
        let mut out = Vec::new();
        for _ in 0..200 {
            let mut buffer = [(0.0, 0.0); 240];
            speed += 9.0;
            sound.render(&[speed; 4], &mut buffer);
            out.extend_from_slice(&buffer);
        }
        // Tones only reach a few kHz: neighbouring samples stay close.
        let worst = out
            .windows(2)
            .map(|w| (w[1].0 - w[0].0).abs())
            .fold(0.0, f32::max);
        assert!(worst < 0.25, "jump of {worst} between samples");
    }
}
