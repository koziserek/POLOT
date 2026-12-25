# How the sim works

Part of POLOT's documentation: [README](../README.md), contents there.

The loop from the sticks to the picture, the flight model, the loop's
timing, and what is solid.

## How the loop works

```text
radio / gamepad ──evdev thread──▶ InputHub ──▶ sim thread, 1 kHz ──▶ Snapshot ──▶ Godot frame
                                               (flight controller + physics)
```

- **Sticks** are read straight from the kernel (Linux evdev) on their own
  thread, woken by each USB report. They never wait for a rendered frame.
- **The sim** runs at a fixed 1 kHz on a dedicated thread against the wall
  clock, sampling the newest stick values right before each step.
- **Rendering** only draws: each frame takes the newest state and coasts it
  forward over the fraction of a millisecond since it was computed. V-sync is
  off and the swapchain is kept short.

## Flight model

All in `crates/core/src/dynamics.rs`, with parameters in `params.rs`.

- **Battery:** open-circuit voltage falls as charge is used, and terminal
  voltage sags with current through the pack's internal resistance.
- **Motors and ESCs:** an ESC signal is a fraction of battery voltage. Current
  follows from back-EMF and winding resistance, within drive and braking
  limits; rotor speed follows from motor torque against prop load.
- **Rotors:** thrust fades with airflow down through the disc and rises a
  little with airflow across it; a spinning rotor moving edge-on drags;
  reaction, spin-up and gyroscopic torques act on the frame.
- **Own wake:** sinking at about the speed of the downwash costs thrust and
  makes it fluctuate independently per rotor (propwash wobble), a swing
  every 35 turns of the rotor or so, as measured on model rotors (20 to 50:
  Stack, Caradonna and Savas, 2005): some 6 Hz on a small quad. This part is
  an empirical approximation, not derived from fluid dynamics.
- **Ground effect:** thrust rises within about two prop diameters of a surface.
- **Sensors:** the gyro and accelerometer the flight controller sees carry
  broadband noise and vibration at each rotor's turning frequency.
- **Wind:** chosen on the start screen; it gusts round its set speed.
- **Radio switches:** with the RadioMaster Boxer layout (by itself for a Boxer by USB; the
  start screen's Radio switches, or the usual one, arm on channel 5):

  | Switch | Channel | Does |
  | --- | --- | --- |
  | SE | 9 | arm |
  | SB | 6 | flight mode: acro, angle, horizon |
  | SA | 5 | turtle mode |
  | SF (momentary) | 10 | reset to the spawn point |
  | SC | 7 | flight readout: none, digital, glass cockpit |
  | SD | 8 | camera: realistic (fisheye, richer light, a small camera's look) or standard |
  | S1 | 11 | camera angle, centred on the start screen's (or the drone's own) |
  | S2 | 12 | field of view, centred on 95 degrees, 50 to 140 |

  The radio's model needs S1 and S2 mixed onto channels 11 and 12, and
  ExpressLRS in its Wide switch mode for them to come through finely. For
  Betaflight on your flight controller, `scripts/boxer-hitl.cli` sets the
  board's switches to match (ARM on SE, angle and horizon on SB).
- **Battery:** chosen on the start screen: emptying (sags under load and
  runs down, as a real pack), sagging (sags under load and recovers, never
  runs down) or infinite (always full). An emptying pack runs flat: past
  its capacity the voltage collapses within another twentieth of it, and
  the craft comes down. Each drone comes with a pack (300 mAh for the
  whoop, 1300 for the racer, 2200 for the 7-inch, and so on); give your own
  capacity there too, remembered for each drone. Betaflight on your flight
  controller, and in-process, reads the battery on its meters, warnings and
  all.

The prop sound is synthesised from the same rotor speeds
(`crates/runtime/src/sound.rs`): each rotor hums at its own blade-pass
frequency, so you hear the motors work. It is a plausible sound, not an
acoustic model.

Random effects use a fixed seed, so flights are repeatable.

The default parameters describe a generic 5" quad on 6S and are estimates, not
fitted to a real aircraft. To see what they add up to:

```sh
cargo run --release -p polot-core --example characterize
```

## Loop timing and real-time priority

The sim loop sleeps most of each millisecond and has to wake on time. The HUD
shows how it is scheduled and how many steps started late.

- **real-time**: the loop preempts ordinary programs and stays on time even
  with every core busy. Used automatically when your user is allowed
  real-time priority, which most desktops do not allow by default.
- **short-slice**: the fallback without privileges (Linux 6.12+). On an idle or
  moderately busy machine the loop is on time; with every core busy a few
  percent of steps start 1-4 ms late.

A late step only delays that step: the sim catches up to the wall clock, and
drawing coasts across the gap. To get real-time priority, raise your `rtprio`
limit and log in again. On NixOS:

```nix
security.pam.loginLimits = [
  { domain = "yourname"; type = "-"; item = "rtprio"; value = "20"; }
];
```

Elsewhere add `yourname - rtprio 20` to `/etc/security/limits.conf`.

Betaflight SITL runs beside the sim on its own clock, and the two clocks
drift by a millisecond in a quarter of a minute. A step that finds no fresh
motor outputs therefore waits for them, up to half a millisecond; without
that, each time the firmware's answers crept across the step boundary a
third of the steps flew on outputs a step old for a second or two (measured:
3 % of all steps, now 0.01 %). The firmware's threads also get real-time
priority, one under the loop's. The HUD says so when 1 % or more of the
steps go unanswered. `POLOT_SCHED=loop` leaves the firmware an ordinary
process, `POLOT_SCHED=default` the loop as well, for comparing.

## Collisions

Because the sim runs off Godot's thread it cannot use Godot's physics, so the
core does its own with [Parry](https://parry.rs). The airframe is a handful of
spheres (the racer's: one per motor, one in the middle; the big ones': feet,
body and one per rotor) and every touching sphere gets an impulse at
its contact point, so the quad rests on the ground on its own, bounces off hard
hits and spins when it clips something off-centre.

A hard hit can leave a small craft tumbling at a few thousand degrees a
second; the frame's gyroscopic torque is integrated implicitly, so it does
not spin itself up from there. Should a step still leave a NaN or an
infinity anywhere in the state, the sim undoes it: the craft is put back
where it was a millisecond before, stopped, and a warning goes to stderr
(`polot: the flight model went wrong ...`).

Whatever should be solid must be registered with the `Drone` node before it
enters the scene tree: `add_ground_collider(height)`,
`add_box_collider(transform, size)` or, for arbitrary geometry,
`add_mesh_collider(mesh.get_faces(), transform)`, and for a height map
`add_heightfield_collider(heights, cols, rows, spacing, origin)` (a node's
metadata `collision_heightfields` lists them). `godot/main.gd` does this for
every mesh in the map, see [Maps](maps.md). Geometry is static: it cannot be changed once
the sim is running. Water is not solid; a quad that goes in sinks to the bottom.
