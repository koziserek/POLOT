# POLOT

FPV drone simulator with a Rust core and a Godot 4 front end, built around a
low-latency control loop and real Betaflight firmware.

**New here?** [Your first flight](docs/GETTING_STARTED.md): download, plug in,
fly.

What state it is all in, what has been checked, the caveats, and how to
reach the firmwares' configurators: [docs/STATUS.md](docs/STATUS.md).

A film of Citadel v2 (65 s, with music), made with the game's film rig
(`scripts/film/`): [3840x2160](https://github.com/koziserek/POLOT/releases/download/v0.4.6/POLOT-citadel-2160p.mp4)
(1.1 GB) or [1280x720](https://github.com/koziserek/POLOT/releases/download/v0.4.6/POLOT-citadel-720p.mp4)
(97 MB). They hang on the 0.4.6 release but are not part of the game's
download.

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
- **Wind:** a steady wind, chosen on the start screen.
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

## Airframes

The core flies any multirotor of up to twelve rotors: an airframe is a list of
rotors (where each sits, which way it turns, and how much of its thrust it
keeps if it works in another's wash) plus the numbers for its mass, props,
motors and battery. There are ten, five planes and a helicopter
(`crates/core/src/airframe.rs`), picked on the start screen or with
`-- --drone=<name>`:

| Name | What | Weight | Thrust to weight |
| --- | --- | --- | --- |
| `racer` | 5" FPV quad on 6S (the default) | 0.65 kg | 15 |
| `whoop` | tiny whoop, 65 mm, ducted 31 mm props, 1S | 23 g | 3.3 |
| `air75` | BetaFPV Air75 whoop, 75 mm, 40 mm props, 1S 550 mAh (LiHV) | 35 g | 4.8 |
| `kayoumini` | 2.5" freestyle quad, 1103 11 000 KV, 2S 420 mAh (LiHV) | 84 g | 8.9 |
| `three` | 3" freestyle quad, 1404 motors, 4S | 0.22 kg | 15 |
| `longrange` | 7" long-range quad with a camera, 6S | 0.95 kg | 11 |
| `heavy` | heavy-lift quad, 15" props | 8 kg | 2.9 |
| `hexa` | hexacopter, 10" props, 4S | 2.8 kg | 2.6 |
| `x8` | coaxial quad, eight 15" rotors on four arms | 14 kg | 3.0 |
| `x12` | coaxial hexa ("6x2"), twelve 15" rotors on six arms | 24 kg | 2.7 |
| `plane` | 1.5 m high-wing trainer on three wheels, 10" prop, 3S | 1.8 kg | 0.9 |
| `wing` | 1.1 m FPV flying wing, elevons, 7" pusher prop, 4S | 1.0 kg | 1.3 |
| `glider` | 2.8 m glider, no motor, airbrakes on the throttle stick | 2.4 kg | (none) |
| `tug` | 2 m towplane, 15" prop, 6S | 4.2 kg | 1.1 |
| `aerobat` | 1.2 m aerobatic plane, 12" prop, 4S | 1.5 kg | 1.9 |
| `heli` | 700-size model helicopter, 1.5 m rotor at 1800 rpm, 12S | 3.8 kg | (collective) |

All are estimates of typical builds, as the racer is, but for the Air75: its
weight (21 g, and 14 g of LAVA 550 mAh pack), motors and propellers are its
maker's, and the rest worked out from them (it hovers at about 37 % of the
motors' signal; not compared with a real one in flight), and the Kayoumini,
an owner's own craft (frame 18 g, squished X of 86 by 69 mm, Gemfan Hurricane
2520 props, HDZero AIO15) added up part by part and fitted to bench runs of
like motors. Its thrust to weight is without sag: held flat out, the small
pack gives about 5.4. The two on high-voltage packs start at 4.35 V a cell,
the others at 4.20. Flat out and level
the 15" craft make 16 to 18 m/s and the hexa 14: a prop's thrust is taken
to run out where the air comes through it at its pitch speed, and the
flat, low-pitch props of the big craft and the 7" are given where real ones
of their kind run out, 1.3 to 1.5 times their written pitch, not the pitch
itself (which held them all to 12 m/s). The built-in controller,
ArduPilot and PX4 fly every one of them; their gains are the racer's, scaled
by how much less hard an airframe's rotors can turn it and how much more
slowly its motors answer (`DroneParams::authority` and `motor_lag`). Betaflight
flies the small quads, the racer, the 3", the 7", the 2.5" and the two whoops, each
with its own settings folder (`betaflight/`, `betaflight-three/` and so on in
the user-data folder), on its stock tune: the whoop's and the 3"'s rotors
turn them as hard for their inertia as the racer's do, the 7"'s half as
hard, and the stock tune flies it as a real 7" flies on it, a little soft. The whoop hovers about half way up the
throttle stick with the built-in controller, as with
Betaflight: both take the stick as the motors' signal, from idle to full
(worked out from its thrust, not read off a flight); it bounces off
what it touches, and is watched in the chase view from an arm's length.
It has not been tried with ArduPilot or PX4. Spawn points, the drawn model, the on-board
camera and the prop sound follow the airframe.

### The plane

A plane's wing, tail and fuselage are flat panels (`Panel`), eight of them
here. Each makes lift and drag from the air it meets where it sits, the
turning of the airframe and the propeller's wash included: lift in
proportion to the angle of attack up to the stall, a flat plate broadside to
the air beyond it. Roll and pitch damping, the dihedral's effect, adverse yaw,
the stall and a dropped wing come out of that by themselves. Ailerons,
elevator and rudder change the angle of attack of the panels they are on. The
propeller is the multirotors' rotor model pointing forward, so thrust falls
off with airspeed. The wheels roll fore and aft and grip sideways.

It cruises level at about 14 m/s on two-thirds throttle, glides at about 12
to 1 with the motor off, and leaves the ground after some 20 m. Where there is no room for that, `T` sends it off a catapult: 0.4 s
up a short ramp, leaving it at 16 m/s, which its sensors feel like any other
part of the flight. Give it throttle first.

The built-in controller, ArduPilot (as ArduPlane, built by the same script)
and PX4 fly it by rates: the sticks ask for a rate of roll and of pitch, the
throttle is the motor's and the rudder is the pilot's. The built-in
controller also levels it (the `/` key, as for the multirotors): in angle
mode the sticks set a bank of up to 45 degrees and a pitch of up to 25, and
centred they bring the wings and the nose level; horizon levels it round the
middle of the sticks and gives rates at their ends. The firmwares are on
their stock plane gains and get an airspeed reading. Race tracks and spawn
points are laid out for multirotors; a plane needs open ground.

That is the trainer, `plane`. Four more are built of the same panels, their
numbers those of typical models of their kind, from memory and not measured
on real ones:

| | `plane` | `wing` | `glider` | `tug` | `aerobat` |
| --- | --- | --- | --- | --- | --- |
| Span, m | 1.5 | 1.1 | 2.8 | 2.0 | 1.2 |
| Stall, m/s | 8.7 | 9.5 | 8.2 | 9.3 | 7.8 |
| Best glide | 11.7 to 1 | 10.1 | 18.9 | 10.8 | 9.0 |
| Cruise, m/s | 14 | 17 | 11 | 17 | 14 |
| Top speed, m/s | 20 | 31 | | 26 | 21 |
| Best climb, m/s | 4.3 | 11 | | 7.3 | 9 or more |
| Roll at full stick, deg/s | 180 | 240 | 60 | 150 | 360 |

- The **wing** has no tail: two elevons do the ailerons' and the elevator's
  work, and its motor pushes from behind. It lands on its belly.
- The **glider** has no motor. Its throttle stick works the airbrakes, as on
  real model gliders: at the bottom they are fully out, at the top fully in,
  and full brakes make its glide three times as steep. `T` pulls it up a line,
  as a winch does, and lets it go at about 70 m. It lands on a skid.
- The **tug** is a towplane, with the power to climb at 7 m/s by itself.
- The **aerobat** has more thrust than weight: it flies inverted and hangs on
  its propeller at three-quarters throttle.

The built-in controller and ArduPilot fly all five (the wing by its elevons,
the glider with its airbrakes on the throttle channel); PX4 flies all but the
glider. For the four new ones ArduPilot's rate gains are scaled from its
stock ones, as the stock ones turned the aerobat nearly twice as fast as
asked. The models of the four are drawn from the sim's own panels and have
not been looked at on a screen yet.

### Towing a glider

A tow flight puts two craft in the air on one line: a tug and the glider
behind it, both stepped in the same loop, the line pulling on each at its tow
hook. Choose it on the start screen ("Tow flight": who you fly, the tug, the
height to let go at) or with `-- --tow=<tug|glider|watch>[,<tug airframe>[,<height>]]`,
and `--tow-spot=<x>,<z>` for where the glider is to land. The tug is the
towplane or a multirotor with a hook: `heavy`, `hexa`, `x8` or `x12` (the 7"
has a hook too but does not get the glider off the ground).

The craft you are not flying flies itself. The tug takes up the slack, takes
off, climbs round a wide oval over the field at 12 m/s (about 4 m/s up with
the glider behind), levels, lets the line go at the height asked, comes down
and lands where it started. A multirotor tug lifts to 3 m, pulls the glider
off and climbs straight ahead at about 2 m/s. The glider on tow holds its
place behind the tug and banks with it; let go, it flies to its landing spot
(a marker on the ground, 150 m to the left and 250 m ahead unless given),
circles down with its airbrakes, turns in against the wind and lands. With
"watch" both fly themselves: a mission from take-off to two landings.

| Key | What |
| --- | --- |
| `Tab` | change craft: the view, the readouts and your sticks go to the other one, and the one you left flies itself on from where it was |
| `F5` | let the line go |
| `F10` | hand the craft you are with to its program, or take it back |
| `R` | both back on the field, the line whole |

With a pilot aboard nothing moves until they arm; the glider's pilot arms
with the throttle down (brakes out) and then pushes it up. In "watch", `Tab`
only changes the view and `F10` takes the craft over.

The line is a damped spring with no weight or drag, slack below its length
(20 m). A weak link breaks it at 1.3 times the glider's weight, 31 N; a
normal tow pulls 10 to 19 N, and a jerk onto a slack line breaks it. The
glider lets go by itself when it is far out of place or the line hangs slack
for half a second. On the ground run a wing runner holds the glider's wings
level up to 5 m/s. The two craft do not collide with each other.

Measured in the tests, still air, let go at 150 m: 43 s to height, the glider
down 10 m from its spot at 0.3 m/s of sink, the tug 12 m from its start. With
4 m/s of gusting wind the glider lands 10 m off and the tug 50 m, blown
sideways on its roll-out, which it does not steer.

A tow flight is for one player, on the built-in controller, with no race
track, and not in the flying school. The other craft makes no sound yet, the
line is drawn straight even when slack, and the oval (580 by 120 m) and the
glider's place 20 m behind the start are not checked against a map's
buildings or hills: fly it on open ground. Seen so far in stills and in
automated flights only, not flown by a pilot.

### The helicopter

A 700-size electric model as it is usually built (`crates/core/src/heli.rs`):
a two-bladed main rotor of 1.5 m turning clockwise seen from above, a
flybarless head with a CCPM 120 swashplate on three servos, a tail rotor of
25 cm geared 4.5 to 1 off the main rotor with a fourth servo for its pitch,
a 520 KV motor geared 10.5 to 1 on 12S, and an ESC whose governor holds the
headspeed. Its outputs are the ESC's throttle (the first motor signal, which
asks the governor for a share of 2400 rpm: 75 % is 1800) and the four servos
(the surfaces channels: swashplate servo 1 left front, 2 right front, 3
behind, then the tail).

- **Rotors:** both are worked out by blade element and momentum theory with
  a uniform inflow. Thrust comes from the blade pitch and the air through the
  disc: the induced flow, which lags the thrust a little (dynamic inflow),
  climbing and descending, and flying across, which gives translational lift.
  Torque is the induced and the profile power; the blades stall past a mean
  lift coefficient of 1.1 and their drag rises steeply. Sinking slowly into
  its own wake the induced flow follows the measured curve of the vortex ring
  state (thrust drops and shakes); faster down the rotor is a windmill.
- **Rotor speed** is a state: the motor drives it through a one-way bearing,
  the governor's PI loop holding the headspeed against the collective's load
  (up to 150 A); with the motor off the rotor turns on what the air gives it.
- **Cyclic:** the disc tilts after the swashplate with a lag of about a
  third of a rotor turn and is left behind when the body turns, which damps
  it; tilted, it pulls the body round through the hub's stiffness and the
  thrust acting 26 cm above the centre of mass. Flying across, it blows back
  and leans to the advancing side.
- **Tail rotor** on the boom, 0.93 m behind the shaft, pushing against the
  main rotor's torque; its power is taken from the main rotor. It pushes the
  helicopter sideways too, so it hovers banked about 5 degrees right.
- Fuselage drag, a horizontal stabiliser in the rotor's wash and a vertical
  fin; two skids, and the rotor's tips can hit things.

It hovers at 2.8 degrees of collective at 1800 rpm, the main rotor taking
about 570 W (13 A from the pack), and flies at 34 m/s (120 km/h) banked
forward at the 30 degrees the self-levelling allows, drawing about 2.9 kW. With the motor off and three degrees
of negative collective it autorotates at about 7 m/s down at 10 m/s forward,
the rotor at 1230 to 1300 rpm; a flare at 12 m and the collective pulled at
the bottom put it down at half a metre a second.

**Flying it.** The throttle stick is the collective, straight from -12
degrees at the bottom to +12 at the top: the middle is zero thrust, and it
hovers at about 62 %. Below the middle it is pushed down, which is how a
helicopter descends quickly; keep the stick low on the ground only briefly
(it pushes into the ground and draws current). On the built-in controller,
arming starts the governor, which brings the rotor up to speed in about
three seconds (wait for it before lifting); the controller flies it by
rates in acro and levels it in angle and horizon, with the hover's bank
taken into account. The throttle hold (C, or a switch of the radio's set
under "Throttle hold" in the controller's mapping) stops the motor with the
craft still armed and the controls working: lower the collective at once
to keep the rotor turning, and flare at the bottom; let go of it and the
governor brings the rotor back, for a power recovery. Disarming in the air
does the same, but then the rotor must spool up from the start.

On ArduPilot (ArduCopter built for a traditional helicopter, `arducopter-heli`,
by the same script) the arm switch arms, and once the firmware has armed it
raises the motor interlock on channel 8 (RC8_OPTION 32), which starts the
rotor: about three seconds of governor ramp. The collective is the same
straight line from -12 to +12 degrees in stabilize as in acro (H_COL_MIN
1250, H_COL_MAX 1750, IM_STB_COL_* straight). Stabilize self-levels and
holds the heading; acro flies by rates; loiter and altitude hold work on the
GPS and the barometer with the stick in the middle. The throttle hold (C)
lowers the interlock with the firmware still armed: the rotor's drive stops
for autorotation, and when the hold is let go the interlock goes up again
and ArduPilot's governor ramp brings the rotor back (from 40 m with the
collective at -3 degrees the rotor kept above 1350 rpm, and let go at 15 m
it was back at speed by 8 m). Disarming in the air also stops the rotor's
drive. Inverted flight has not been tried. Betaflight does not fly it; on
PX4 and Rotorflight the hold is not passed on.

On PX4 (both setups) it is PX4's own helicopter airframe (`CA_AIRFRAME 11`,
tail on a servo: `heli_settings` in `crates/runtime/src/px4.rs`), flown by
PX4's multicopter rate, attitude and position controllers. The ESC is on
output 1, the tail servo on 2 and the swashplate's on 3 to 5 (PX4 counts the
tail as its first servo); the swashplate is given as three servos at 300, 60
and 180 degrees, so that a roll or pitch torque of one is a full servo
throw (24 degrees) of cyclic. A flat throttle curve (`CA_HELI_THR_C*` 0.75)
asks the ESC's governor for 1800 rpm, which PX4 winds up to over
`COM_SPOOLUP_TIME` = 4 s after arming (wait for it before lifting). The
throttle stick goes through the collective curve (`CA_HELI_PITCH_C*`): in
the FPV setup the same straight line from -12 to +12 degrees as on the
built-in controller, hovering at 62 % stick; in the autonomy setup from zero
at the bottom to twice the hover's 2.8 degrees at the top, so that the hover
is at half thrust (`MPC_THR_HOVER` 0.5) and thrust goes with the setpoint as
PX4's position controller expects. The tail is held against the rotor's
torque by PX4's yaw compensation from the throttle and the collective
(`CA_HELI_YAW_TH_S`, `CA_HELI_YAW_CP_S`, worked out from the model), the rate
loop doing the rest. The rate gains are worked out as for ArduPilot: a large
feed-forward (`MC_ROLLRATE_FF`/`MC_PITCHRATE_FF` 0.045, the cyclic the hub's
lag takes away at a rate of turn) and small P and I (roll 0.023/0.12, pitch
0.077/0.38); the yaw torque filter is opened up to 10 Hz. Disarming (PX4's
kill switch, as for every airframe here) stops the motor and centres the servos too: no
throttle-hold autorotation on PX4. In the FPV setup's hold mode the climb
loop has the least gain PX4 allows, since there half the setpoint is no
thrust at all; hold there has not been flown.

Flown by the tests: in the FPV setup (`px4_flies_the_heli`) it arms in
about 7 s, takes off and turns 3.2 rad/s in roll and pitch at half stick
(3.1 asked) and 2.2 in yaw (2.4 asked), and holds still with the sticks
centred. In the autonomy setup (`px4_hovers_the_heli_in_position_mode`) it
climbs on the stick in position mode, holds its place within 0.09 m for
ten seconds at 2.8 degrees of collective, and lands, PX4 disarming it
after. An offboard program (`OFFBOARD_FRAME=heli` with the
`px4_offboard_setpoints_and_failsafes` test) flies it to position setpoints
within 0.16 to 0.28 m, to velocity setpoints within 0.18 m/s, to attitude
setpoints within a degree or two, and through the hold and radio-loss
failsafes back home to a landing 0.07 m from where it took off.

On Rotorflight (`--fc=rotorflight-sitl`, see
[Rotorflight](#rotorflight-the-helicopter)) the arm switch arms, and once the
firmware has armed its own governor spools the rotor up: about three seconds
to the headspeed. The collective is the same straight line from -12 to +12
degrees; acro flies by rates, angle and horizon level it once it is in the
air.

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
every mesh in the map, see below. Geometry is static: it cannot be changed once
the sim is running. Water is not solid; a quad that goes in sinks to the bottom.

## Maps

A map is an ordinary Godot scene, made in the editor or by a script.
`main.gd` loads one, walks its nodes and starts the drone at the node named
`Spawn` (position and heading). Nodes named `Spawn_...` are further places to
start from, on the number keys.

- every `MeshInstance3D` becomes a collider: a box for a `BoxMesh`, otherwise
  the mesh's triangles;
- a node with the metadata `collision_faces` (a `PackedVector3Array` of
  triangles) uses those instead, for simplified shapes or for things drawn
  with a `MultiMesh`;
- the metadata `ground_plane` adds endless level ground at that height;
- nodes in the group `no_collision` are skipped, with their children.

| Map | |
| --- | --- |
| `maps/valley.tscn` (default) | A lake valley late in the afternoon with a 14-gate course: forest edge, gates floating on the lake, a dive tower. Generated by `maps/valley.gd`, no asset files. |
| `maps/citadel.tscn` | A seven-tier white city on a mountain spur, a kilometre across and 300 m tall, with farmland out to a river. Eight spawn points. See below. |
| `maps/citadel_race.tscn` | The same city with a 12-gate race lap through it. |
| `maps/citadel_fancy.tscn` | The same city under a photographed sky, with photographed stone, plaster, roof tiles, rock and grass laid over it. |
| `maps/citadel_simple.tscn` | The same city for a weaker graphics card: plain houses and trees drawn by the map's own scripts, lighter shadows. About a tenth of the triangles and draw calls. Needs none of the bought kits. |
| `maps/citadel_v2.tscn` | Citadel v2: the same city as a fixed scene, built once and saved, to be changed by hand in the Godot editor, with its race tracks stored in it. See below. |
| `maps/flat.tscn` | Level checkered ground, a slalom and a few towers. For tuning. |

The sim opens on a start screen (`godot/menu.gd`) to pick the map, the time
of day, the wind, the drone and the flight controller; the choices are
remembered. Any scene put in `godot/maps/` shows up in the list, with the
picture `maps/thumbs/<name>.jpg` if there is one. Esc in flight comes back to
the start screen. Between the two a loading screen (`godot/loading.gd`)
names the map and reads it on a background thread with a bar; the last
seconds, as the map sets itself up on the main thread, the screen stands
still (Citadel v2: about 14 s in all on the RTX 5090).

To skip it, name the map on the command line:
`godot --path godot -- --map=res://maps/citadel.tscn`, with `--time=morning`
(or `noon`, `golden`, `dusk`), `--wind=20,270` (km/h, and the compass bearing
it blows from), `--battery=sagging` (or `infinite`, `emptying`),
`--battery-mah=650` (a pack of your own) and `--fc=betaflight` as wanted.

How much the picture costs is one choice on the start screen ("Picture:
quality", `godot/quality.gd`), `--quality=` on the command line, or F9 in
flight: `high` (everything), `medium`, `low`, and `air`, made for an M3
MacBook Air: 1080 lines brought up to the screen by Apple's MetalFX, two
simpler shadow ranges at half the reach, no ambient occlusion, thinner ground
cover, fewer lanterns lit, and at most 60 frames a second, all its screen
shows, to stay cool. Automatic takes `air` on Apple's plain M chips, `medium`
or `low` on the bigger ones and on graphics built into a processor, else
`high`. `--quality-set=ssao=true,max_fps=0` changes single values. The game
fills the screen if told so there (on a Mac unless told not to), or with
`--full-screen`; `--windowed` holds it in a window.

How edges are smoothed, and at what resolution the world is drawn, goes with
that level unless chosen by itself ("Picture: smoothing", kept in
`user://picture.cfg`, see `godot/picture.gd`) or with `--aa=` on the
command line, which holds from the start screen too. On High (`--aa=fsr2-0.77`)
the world is drawn at 77 % of the window's resolution and FSR 2 brings it
up to full size, smoothing edges over the frames as it goes: the leaves'
cut-out edges and thin lines (cornices, branches, gate frames) come out
smoother than with MSAA, which smooths only the edges of triangles, and it
costs the graphics card 1.1 ms a frame less than MSAA 2x + SMAA on Citadel
v2's streets at 3840x2160 (9.0 against 10.1 ms, RTX 5090). `--aa=fsr2` is
FSR 2 at full resolution (as dear as MSAA, the sharpest), `fsr2-0.67`
cheaper and softer, `2x` MSAA 2x + SMAA (the old default), `4x`, `8x`,
`smaa` (SMAA alone, 0.9 ms less than 2x, thin lines shimmer), `taa` (Godot's
TAA, which leaves ghosts behind edges in a fast turn) and `off`. Ambient
occlusion (SSAO) costs about 1.1 ms there; its quality setting changes
nothing measurable, so it is left as it is.

Times of day are in `maps/daylight.gd`: it moves the map's sun and recolours
its light, sky and haze, so a new map gets them without doing anything. A map
with a photographed sky lists a photograph per time instead (the fancy
citadel has four). The wind gusts round its set speed by about
a third of it, mostly along its own direction, over seconds.

### The citadel

`maps/citadel/citadel_greybox.glb` is a blockout: every house, wall and tower
is a plain block at its real size and place. It is written by
`maps/citadel/tools/build_citadel.py`, and `maps/citadel/design/` holds the
plan of the city that comes with it (start with `DESIGN_BRIEF.md`).

`maps/citadel.gd` dresses that model when the map loads and does not change
it: blocks become houses with stone walls, windows, doors and tiled roofs,
finished by what kind of building they are; walls, cliffs and streets get
masonry and paving; the ring walls get machicolated parapets and the outer wall is rebuilt
hollow (see below); the mountain, fields,
streams and trees are filled in. To change the layout, edit and rerun the
generator; the dressing follows whatever the model contains. To replace a
block with a real building, see "How to find and replace things" in the brief.

Two things are not in the model at all. The plain is flat there; the map lays
shaped land under it (`maps/citadel_land.gd`, from the height map
`maps/citadel/land/land.bin` written by `maps/citadel/tools/build_land.py`)
and moves the roads, streams, villages and out-wall onto it. Within 680 m of
the city nothing moves. `land_height(x, z)` in `citadel.gd` is that ground.
And the city's water works are built at load by `maps/citadel_water.gd`: a
waterfall on the mountain, a canal along the saddle, aqueducts on the walls
of tiers 3 and 5, and inside the walls only, planted ledges on the saddle's
south face and glasshouses on ledges of its north face. The hill's cliffs are
natural rock, with masonry only in patches and in the last few metres under
each tier's wall.
The brief's "Water and the saddle" says how it is meant to work.

The dressing is split by subject: `maps/citadel_houses.gd` builds the houses
(windows, doors and shop fronts are set back into the walls by the wall
shader, with sills, shutters, awnings and roof overhangs as real shapes near
by), `maps/citadel_clutter.gd` puts stalls, barrels, carts, lamps and washing
lines in the streets, and `maps/citadel_plants.gd` with `maps/vegetation.gd`
grows the trees, hedges and ground cover: four levels of detail per tree,
chosen tree by tree in the shaders, and grass and flowers only near the
camera. Tree trunks are solid; leaves, hedges and street clutter mostly are
not.

Shadows of clouds drift over the land of every map, with the wind: darker
patches drawn by the ground, stone, roof and plant shaders
(`maps/shaders/clouds.gdshaderinc`), not cast by anything. How dark they are
goes with the time of day (`maps/daylight.gd`); a map with a clear sky turns
them off in its metadata `cloud_shadows`.

The sun's own shadows are set up alike on the citadels, the valley, the
islands, the Bistro and the bought levels (`maps/sun_shadow.gd`): four ranges
ahead of the camera, the nearest to 8 % of the shadow's reach (104 m on the
citadels), each melting into the next. Godot scales a light's shadow bias
with the size of each range, so a large bias lifts the foot of every shadow
off what casts it far out and lets it slide back as the boundary between two
ranges passes: shadows changing shape in front of the drone. The bias is
kept small (0.05) for that; flown over the Citadel, the shadows of points
crossing a range boundary now change by a fifth more than elsewhere instead of
twice as much, and are as near to a fine single-range reference at 100 m as at
30 m. The larger nearest range costs about 0.2 ms a frame on the graphics card
on Citadel v2 at 3840x2160. The simple citadel has two ranges to 600 m, the
nearest to 90 m.

`maps/citadel_race.tscn` is the same map with `race_course` switched on: one
lap of about 2.5 km, a start arch and 12 numbered gates, laid out in
`_build_course()`: along the keel and off its tip, down to the
road and in at the main gate, round tier 1, up a tier at a time to tier 6,
through the keel tunnel, up the sloping tunnel into the citadel court, round
the white tower and back onto the keel. Spawn point 2 is just before the
start arch.

The outer wall is built by `maps/citadel_ramparts.gd` in place of the
greybox's solid ring, to the same plan (10 m thick, radius 470 m). Its
stone (wall, towers, barbican, gate arches) is dark grey, a basalt to the
city's white marble; where the bought kits are there, it is drawn with the
gothic kit's ashlar picture laid over it as the map loads, the one the
city's kit towers and houses have, at the same 1.6 m to a repeat
(`maps/rampart_stone.gd`; not saved, and not with `POLOT_NO_KIT_LOD`). It has a
solid foot 10 m high, then three roofed galleries one over the other (floors
at 10, 16 and 22 m): each a corridor 5.4 m wide and 4.8 m high with an
archer's slit through the field side every 4.5 m and an arcade of arches
open to the city. On top, at 28 m, is the wall-walk, with a parapet and
merlons standing out on corbels: machicolations. A round tower 23 m across
stands every 15 degrees, with two taller ones at the main gate; the
galleries and the wall-walk pass through all of them, the lowest gallery
opens into the gate passage, and the top one crosses over it. All of it is
solid as drawn except the corbels, and all of it is there to fly through.
The inside of the galleries is limewashed so that it is not too dark to
see.

The slits are classic arrow loops: a slot 0.1 m wide in the outer face, the
embrasure splaying 22 degrees either side towards the inside, so that an
archer has a wide field of fire through a slot that is hard to hit
(`LOOP_SLOT` and `LOOP_SPLAY` in `maps/citadel_towers.gd`, used for every
loop). They are real openings, in the galleries and in the towers.

Every tower is hollow (`maps/citadel_towers.gd`): a shell 2.5 m thick
with a floor at street level, at each gallery's level, at the wall-walk's
and one or more above it, and a newel stair in a round shaft against the
wall from the bottom to the deck on top, with a doorway on to every floor.
Each gallery has a doorway into the tower behind its middle, the wall's 22
towers have a passage in from the street through the wall's foot, and the
wall-walk passes through every tower by doorways in its flanks, along the
field half of the walk, so that the back of the tower stands whole down to
the walk (along the walk's middle the passage would cross the curved shell
nearly lengthwise and take away most of the back). The doorways are the
passage's width: they are whole pieces of the shell left out, and what of
those lies either side of the passage is walled up again (on the field
side it would open past the walk's edge, down to the ground). Below the wall-walk
the towers have only arrow loops; windows (open, to fly through) are only
above it, out of a ladder's reach. The two towers either side of each of
gates 2 to 6 are hollow and square, built in place of the greybox's
blocks: a doorway from the street, a newel stair filling the inside up to
a doorway on to the wall-walk, loops, and merlons round the deck.

Midway between every two towers, flights of stairs 2.4 m wide go up from
gallery to gallery and out on to the wall-walk, on the city side of the
corridor, leaving 3 m of it clear for people and carts; from the court
behind the main gate a stair on each side climbs to the lowest gallery. The
gate's two leaves stand open in the court and its portcullis is drawn up
into the top of the passage (drawn only).

Before the main gate stands a barbican: a tunnel 50 m long, 10 m wide and
9 m high, built as the wall is. Over the tunnel run two sets of three
galleries back to back (floors at 10, 16 and 22 m), with arrow loops to the
field on both flanks, and on top the wall-walk, 18 m wide between
machicolated parapets, which runs on to the wall's own with nothing in the
way; its top galleries open into the wall's top gallery over the gate, and
its galleries and walk have doorways into the gate's two towers. Stone ribs
cross the tunnel every 9 m, three shafts drop into it from the roof (a
drone fits down them), a second portcullis hangs half way along, a stair
turret on each flank joins the galleries and the walk, and at its outer end
is a gatehouse with a raised portcullis between two hollow round towers the
size of the wall's own, each with a guard room off the passage. It is the
only way in at ground level, and the roads of the plain, which the greybox
brought together at the gate itself, are bent to meet in a paved court
before its mouth. The ring walls of tiers 2 to 7 get the same parapet on
corbels in white stone (not solid, as before).

What the design brief had only as planned is built by
`maps/citadel_works.gd`, each thing at the place the generator writes to
`maps/citadel/land/works.json`: a humped stone bridge with an arch to fly
under wherever a road crosses a stream (eight), a barred water gate drawn on
the out-wall where each stream leaves (five), a wood yard at two villages,
the head of each tier's cistern on its square (a roofed draw-well and a
grating; the cisterns themselves are not there), the water mains as cover
slabs up the ramps, a valve house, a foot stair up the cliff from each of tiers 1 to 5 to the next,
and the goods hoist beside the keel. The foot stairs are of timber: eight
flights a metre wide turning back and forth between landings in a frame of
posts, braces and rails against the rock, with a gangway to a postern door
at the top. Bridges, the stairs' treads, landings and posts, well kerbs and
the hoist's posts are solid; the stairs' rails and braces are not.

The same script builds what the brief's notes asked for on things that were
already there. Under the squares of tiers 2 to 5 the generator cuts a
cistern into the model's rock, a hall 12 m wide and 6 m high with a ramp
4 m wide down from either end of the square, and the script floods it.
Gates 2 to 6 each get a gatehouse between their towers, leaves standing
open and a portcullis drawn up; the seventh gate's tunnel gets lamps, a low
wall round its mouth in the court and a lodge. Out in the townlands there are 16 patrol posts
on the out-wall, a wheel, a mill race and a ford of stepping stones at each
of the 12 watermills, a well and a cross on a green and fenced garden plots
in each of the 11 villages, and 70 field barns. Gatehouses, patrol posts,
barns and the cisterns are solid; the rest is drawn only.

Waste water has its own system, cut into the model by the generator like
the cisterns, and it pierces no wall and no cliff.

- **Tiers 2 to 6.** Down the middle of each main street runs a gutter 0.5 m
  wide that falls 1 in 200 to an inlet every 48 m: steel bars over a shaft
  1.4 m square. The shaft drops into a covered sewer under the street,
  3.4 m wide and 3.4 m high, 14 m down at its high point so that it passes
  under the cistern. Each sewer falls 1 in 100 both ways round the tier to a
  low point on the far side; the citadel has a smaller one under its court.
  From each low point a chute and a short run lead down to the high point
  of the sewer below, so the low points lie east and west by turns.
- **Tier 1** stands on a stone floor 10 m thick (the flat land that used to
  lie under the city is left out there). It has no covered sewer: an open
  groove 0.6 m wide runs down the middle of its main street, 0.2 m deep at
  the main gate and falling 1 in 200 both ways round the tier, which makes
  it nearly 7 m deep in the west, where it runs in under the saddle. It is
  covered all the way by stone tiles a metre long, each with three holes;
  the tiles are solid.
- **The outflow** is there, at tier 1's level: tier 2's sewer comes down a
  chute to meet the groove, and a main runs on inside the rock, under the
  line of the outer wall, falling 1 in 100 and then dropping into a cavern
  170 m long, 48 m wide and 44 m high. The cavern lies wholly below the
  plain, under the saddle outside the wall. Nothing leads out of it.

The map adds the water, a lamp every 30 degrees in the sewers and the bars.
The bars are drawn, not solid, so the inlet shafts are a way in for a drone.

Fresh water falls too: every open channel drops at least 1 in 200 along its
length. The canal and the leat on the saddle stand on walls that are
tallest at the basin under the waterfall, the trough on tier 5's wall
starts on a plinth 2.9 m high, and the arcades on tier 3's wall have their
tallest piers where the water comes on. Tier 1 gets its water from a small
canal on a stone bench along the foot of tier 2's wall, fed on each side of
the saddle by a fall down its face: the bench is over 6 m high there and
comes down to hand height at its ends (bearing 8 on the north side; bearing
-56 on the south, short of the ramp to gate 2), where a basin takes the
water. It steps out round the foot stair at bearing 100. In the outer wall
a stone trough at hand height runs along the sills of the lowest gallery,
filled from a tank at every tower and falling 1 in 200 from each to the
next.

The town has three smithies: a farrier's forge near the main gate on the
north side, an armourer's by the garrison barracks on the south, and a
blacksmith's further round to the north. Each takes a workshop lot of tier
1's outer row, against the wall, which the houses leave empty. The forge is
the one from the bought village kit where that is installed (not on
`citadel_simple`), and otherwise one drawn to the same measures: open to
the street, with hearth, bellows, anvil, quench tub and tools. Beside it is
a yard with a charcoal bin, bar iron, a trough and a cart wheel behind a
low wall, and a sign with a horseshoe. Walls and roof are solid and the
front is open, so the forge can be flown into.

`maps/citadel_fancy.tscn` is the same map with `fancy` switched on. The sky
is a panorama photograph, which also lights the scene, and each drawn surface
keeps its colour and layout but takes its stones, stains, bumps and roughness
from a photographed one (`maps/shaders/surface.gdshaderinc`). The pictures
are in `maps/citadel/fancy/`, about 100 MB, all from
[Poly Haven](https://polyhaven.com) under CC0. Their `.import` files are kept
in the repository because the compression and mipmap settings in them matter.

### Citadel v2

`maps/citadel_v2.tscn` is the citadel as a fixed scene: the city that
`citadel.tscn`'s scripts build, bought kits and all, built once and saved,
so that it can be changed by hand in the Godot editor and the change stays.
Nothing is generated when it loads (about 5 s instead of 13). The parts
with hundreds of nodes (the outer wall, trees, the kit houses, kit props
and kit trees, street clutter, the small things on the houses, the works)
are scenes of their own in `maps/citadel_v2/areas/`, instanced in it: open
one to change it, or use "Editable Children" on it. The rest has its meshes
as files in `maps/citadel_v2/` (greybox blocks by tier under `model/`,
houses under `dressing/`) and its materials in `maps/citadel_v2/materials/`.
About 35 MB in all, in the repository.

**Back up `godot/maps/citadel_v2/fab/` yourself.** What the kit pieces are
made of (their meshes, materials, shaders and textures as imported, some
1.2 GB) is copied there by the bake, and like the kits themselves it is not
in the repository (`.gitignore`). v2 needs that folder and nothing else of
the packs: it opens without `godot/fab_assets`. Without the folder it does
not open, and the start screen does not offer it; every other map is as
before. A release build (`scripts/build-release.sh`) ships the folder with
v2 and leaves `fab_assets` out as always.

Its race tracks are stored in it under `Courses`: the map's own lap
(`classic`) and each of the ten tracks of `maps/tracks.gd` in each gate
size (`first_laps_training` and so on), one Marker3D per gate in lap order,
standing at the gate's foot and turned the way it is flown, with the
metadata `lift` (how high the opening's foot is over it) and `dive`.
`tracks.gd` uses a stored track as it stands instead of laying it out
again, so moving a building never moves a gate; moving a marker moves its
gate. Gate style does not change where gates go, nor does the craft, so one
layout serves both styles and every drone. After changing the city, check
that no gate has something in it:

```sh
godot --headless --path godot -s tools/check_citadel_v2_courses.gd
```

It lays out every stored track, looks at each gate's opening and the way in
and out of it, lists the gates that are not clear and exits with their
number. To build v2 again from the scripts (this replaces it, and every
change made to it by hand; the kits must be installed, and it runs with a
window, since the kits' textures are read back from the graphics card):

```sh
godot --path godot -s tools/bake_citadel_v2.gd    # -- --no-kits for the city without them
```

When the outer wall's generator (`maps/citadel_ramparts.gd`) changes, v2's
copy of it (`maps/citadel_v2/areas/Ramparts.scn`) can be brought up to date
without baking v2 again: the tool builds the generated wall, compares it
mesh by mesh with v2's, and replaces only the meshes that differ, keeping
the nodes and their materials and settings. Then make the occluders again
(below) and check the courses (above):

```sh
godot --headless --path godot -s tools/rebuild_citadel_v2_ramparts.gd    # -- --dry-run to only list what differs
```

Likewise the far forms of v2's kit pieces (under `maps/citadel_v2/fab/`, with
the kits) when `citadel_kits.gd`'s `far_form` changes:

```sh
godot --headless --path godot -s tools/update_citadel_v2_far_pieces.gd   # -- --dry-run to only list them
```

What the hill, the walls and the houses hide from the camera is not drawn
(Godot's occlusion culling, `rendering/occlusion_culling/use_occlusion_culling`).
The occluder that does the hiding is worked out from what is solid, as the
drone feels it (every collider within 1 km or so of the centre), by
`maps/occluders.gd` and the Rust behind it (`polot_core::occluder`): the
ground is cut into columns 1 m across, a slab of a column is kept only where
no surface passes through it and it is closed above and below, and the
slabs are merged into large faces. So it is never larger than the stone it
stands for: gates, galleries, arrow loops, arcades and anything thinner
than a metre stay open, and the greybox blocks that stand in for the kit
houses are shrunk by 0.4 m first. The generated citadels work it out as
they load (about 1.3 s); v2 keeps it in `maps/citadel_v2/occluders.res`,
used by `maps/citadel_v2/occluders.tscn`, which v2 instances as
"Occluders". After changing v2 by hand, make it again, and check that
nothing has gone missing (every stop of the benchmark's paths drawn with
the culling off and on, the pictures compared):

```sh
godot --headless --path godot -s tools/build_citadel_v2_occluders.gd
godot --path godot --resolution 1280x720 -s tools/check_occluders.gd -- --map=res://maps/citadel_v2.tscn --every=10
```

Only the camera's picture is culled this way: the sun's shadows are still
drawn for everything (Godot does not use occluders for shadows). The
culling costs about half a millisecond of CPU a frame whatever it hides,
so `maps/occluder_switch.gd` (on the "Occluders" node) keeps it on only
while the camera is over the city and lower than 200 m: from out on the
fields, or from high over the city with all of it in view, it would hide
almost nothing.

`maps/citadel_v2.gd` does what is left at run time: the lap, the grass and
flowers scattered round the camera as it moves (as on the other citadels),
the house lamps at dusk, and telling the tree shaders where the camera is.

It also gives the bought packs' trees (`Dressing/Kit_trees`, 1,359 trees of
10,000 to 43,000 triangles each) stand-ins for far away
(`maps/tree_impostors.gd`). When the map loads, each kind of tree is drawn
unlit from the front, the side and above into one picture (a few frames,
off screen); beyond 420 m every tree is three crossed cards showing those
pictures, one draw per 256 m square for all kinds together. The whole trees
fade out (Godot's visibility-range fade) over the same 60 m either side of
420 m as the cards fade in pixel by pixel, so nothing pops; the cards fade
out at 3 km, where the trees used to vanish at once at 1 km. Whole trees
cast their shadows to 200 m and the cards beyond. The pictures are taken
of the scene as it is, so a tree changed in the editor is pictured as
changed; nothing is saved. The trees and their shadows were the largest
part of the sun's shadow cost on v2 (switching their shadows off saved 2.2
ms a frame on the `street` path and 3.0 ms on `walls`, 2,400 to 3,500
shadow draw calls). `POLOT_NO_IMPOSTORS=1` leaves the trees whole, to
compare.

The mountain, the saddle outside the city wall and the fields some 3 km
round the city are shaped as a
[Terrain3D](#terrain3d) height map: `maps/citadel_v2/terrain/terrain3d.tscn`
(open it to sculpt; its data is in `maps/citadel_v2/terrain/data/`, 36
regions of 1024 m with a sample every 2 m, about 39 MB). v2 instances
`maps/citadel_v2/terrain.tscn` as "Terrain3D", a node that puts the
terrain in when the plugin is there. The terrain is made by a tool from
what v2 has, and can be made again after v2 is changed:

```sh
godot --headless --path godot -s tools/build_citadel_v2_terrain.gd   # -- --preview=/tmp/t.png for a shaded map of it, --dry to write nothing
```

It starts from the mountain mesh, the saddle (a box of rock 80 m wide and
152 m high) and the plain's ground, and lays on them: flanks of rock
leaning on the saddle's sides, sheer and cut into terraces by the wall,
spreading wider further out, so that the saddle is a spur of the mountain
with its paved top as it was; and low foothills where the mountain meets
the plain, their edge wandering, in place of the circle it stood on. Then
it weathers it all, with `tools/erode_citadel_v2_terrain.py` (Python and
numpy, which the tool runs through Nix; about 1.5 minutes, the same result
every time): streams cut valleys into the mountain (stream-power erosion,
at 8 m and then at 4 m for the gullies and couloirs) and leave ridges
between them; in a few stretches harder beds of the limestone stand out as
cliff bands; rock steeper than 60 degrees falls and lies as talus at 36
degrees below it (thermal erosion), which is where the scree is drawn; an
apron of debris lies against the foot; and snow lies above about 1050 m
where the ground is not too steep for it (lower on faces turned from the
sun, and down the couloirs). Everything built keeps the
ground it stands on: every mesh and multimesh instance standing on the
ground there (houses, walls, roads, streams, trees, the water works on the
mountain) keeps the height that was under it, with the shaping fading in
around it (on the mountain, nothing rises higher than it was within 90 m
of the waterfall). Where the terrain would lie on or under the plain it
has holes, and the plain is drawn as before. It replaces the mountain mesh
east of x = -3060; the rest of that mesh stays (`terrain/mountain_back.res`).
The tool says which built things now stand in a hollow of the foothills.

The fields round the city (6 km square) are hills of up to about 40 m:
broad swells with ridges and knolls on them, from a few hundred metres off
the city wall (the land round it is left level) out to the edge, where
they fade into the flat plain beyond. The plain's streams keep their beds
and the hills fall to them in valleys some hundreds of metres across;
the rain off the hills has cut dells (the erosion step, gentler than on
the mountain). In stretches of the low ground by the streams lie marshes:
wet ground with rushes and peat half a metre over the plain, with shallow
pools (`terrain/marsh_water.res`, drawn as the streams are). Houses, roads,
bridges and the like keep their ground, the hills easing down to them from
some 140 m off, so that they stand in broad vales; the trees and hedges are
set on the new ground (`Vegetation.scn`; the hedges cut into pieces of at
most 8 m first, so that they follow it), each by as much as the ground
under it was raised, which they keep, so that running the tool again moves
them only by what changed. Under a race track the ground stays 2.5 m below
the gates' openings within 14 m of the line between gates, rising 1 in 6
beyond. The terrain shader draws the plain's fields on the hills (their
plots, crops and rows, from the plain's material as the map loads,
`terrain.gd`), so that they carry on over them, and the marshes from the
control map. The fields stand 0.4 m over the plain everywhere, so that the
plain shows only by what is built, under it. The grass and flowers round
the camera stand on the terrain too; their heights are read from the
regions' height maps as the map loads (asked of Terrain3D for every tuft
they cost more than half the frame rate along the walls).
Running it again replaces the terrain, sculpting done on it in the editor
included; `tools/bake_citadel_v2.gd` empties `maps/citadel_v2/`, terrain
and all.

The terrain is not painted with Terrain3D's textures: its shader
(`maps/citadel_v2/terrain/terrain.gdshader`, Terrain3D's own with the
colouring replaced) draws it as v2's shaders draw the rest, so it meets
their meshes without a seam: grass as the plain's where it meets the
plain, scrub higher up, the mountain's limestone weathered grey (as light
as the range behind it, not as white as the city's cut stone), paler
scree, snow where the tool found it lies, coursed blocks where the builders
cut it, darker in gullies, and the shadows of clouds; towards the west edge
it goes over to the mountain mesh's colours. Close up, a photographed rock
(`maps/citadel/fancy/cliff_*`) is laid on from three sides for its grain
and bumps. The tool leaves masks for it in the colour map (cut, snow,
scree, hollow). The scattered grass and
flowers stand on the terrain where it rises over the plain, and keep off
its rock.

The hill itself (the ring cliffs between the tiers and the keel, the blade
of rock the upper city stands on; `model/hill/rock_mesh.res`) is drawn by
`maps/shaders/hill.gdshader` as half the rock as it lay and half the
builders' work. On the keel, natural white limestone up to about 135 m:
beds some 9 m thick of differing tone with a band of shade under each,
master joints every few tens of metres, nearly straight, stepping aside a
little at bed joints and opened into clefts the rock is rounded into, rain
streaks, lichen low down; the masons cut it back plumb for a few metres
where a street runs along its foot. Above that, faces cut back to a plane
in quarried blocks, ending in benches along the bed joints; from about
180 m, coursed masonry, each course's blocks a different length. On the ring cliffs, rock shows through the
dressed face in patches, with a few metres of masonry capping each storey.
Every line it draws (bed joints, clefts, mortar) is averaged over the pixel
it falls in, so far off it pales and thins instead of breaking into dashes
that crawl as the drone moves, and the bumps that go with each line fade
before they get smaller than a pixel. The grain, stains and relief of the
rock are the photographed cliff (`maps/citadel/fancy/cliff_*`) at three
sizes (5, 17 and 62 m), its light and dark only, so the rock stays white.
The heights are uniforms of `materials/rock_material.tres` (`natural_to`,
`built_from`); it changes only how the hill is drawn, not its shape or
what the drone collides with.

Without the plugin built v2 still loads, with the mountain as it was
before, and says so (`POLOT_NO_TERRAIN=1` does the same, to compare). The
drone collides with the terrain through `collision_heightfields` (see
[Collisions](#collisions)), and the lap's gates and racing lines see it.

`maps/citadel_simple.tscn` is the same map with `simple` switched on, for a
graphics card that cannot keep up with the other two. With the bought kits
installed, `citadel` and `citadel_fancy` draw 20 to 45 million triangles in
6,500 to 16,000 draw calls a frame, nearly all of it kit houses, kit trees
and their shadows. The simple map leaves the kits out even when they are
there: houses are the plain blocks with drawn windows of
`maps/citadel_houses.gd`, trees are those of `maps/vegetation.gd`, and there
are none of the kit's white towers on the ring walls, gate banners or
kit props. The sun casts two ranges of
shadow instead of four, out to 600 m instead of 1300 m, into a 4096 shadow
map instead of 8192, and ambient occlusion is off. That comes to 2 to 3.5
million triangles in 700 to 1,200 draw calls. Walls, streets, land, water
works, the outer wall with its towers, the lap and the spawn points are the
same, so a line learnt on one map holds on the others, except round the
white towers on the ring walls, which only the kit maps have.

How the kit pieces are drawn with distance is set up as the map loads, by
`maps/kit_lod.gd`, the same on v2 (from its `Dressing/Kit_*` nodes as they
are saved, edits included; nothing is written back) and on the generated
citadels. Each piece the kits place is one instance of a multimesh per piece
and square of ground, some fifteen thousand multimeshes in all, each drawn
once per material of its piece. Within 180 to 200 m of a square its houses
are drawn so, whole, though a tile's 7 mm front edge goes at some 30 m and
each tile or bevelled stone is a flat face or a plain block from some 70 m
(`maps/kit_spare.gd`, further forms in the pieces' own meshes); beyond, the pared-down pieces of the square (no ironwork,
flat roof slopes, of each piece the simplest of the forms Godot simplified it
to that still keeps its size, to within 0.8 m: Godot wears some shapes
away, the gothic spire cone to a ring 1.6 m high) are baked into one mesh with
one material (`maps/shaders/kit_far.gdshader`, the kits' pictures as layers
of texture arrays at 512 pixels), one draw call a square instead of about
fifty. Small things (lanterns, barrels, carts, bushes, ivy) under 1.5 m
are drawn until they are about four pixels across (at most 150 m); bigger
ones whole to 90 m and then baked per square, with simpler forms of their
own, to 400 m. Only things over 1.4 m cast a shadow (2.5 m once baked). The
baking itself (placing the copies) is done by `MeshMerge` in the game's
library, a few seconds as v2 loads. Nothing appears or goes at a fixed
distance any more: whole and baked houses cross-fade over 20 m, small
things fade out, and so do the kit trees at 1 km and the other ranged
dressing (awnings, dirt, street life, wall openings, the works, the
ramparts' near and far forms). The fades are dithered (`maps/dither_fade.gd`):
a fading thing stays opaque and leaves out some of its pixels in a fixed
screen pattern, and a near and a far form fading over the same band from
the same middle leave out exactly opposite pixels, so every pixel is drawn
by one of them. Godot's own visibility-range fade draws a fading thing
half see-through instead (alpha-blended, without depth and without motion
for FSR 2), which made a ring of glassy, flickering houses round the
camera. For this the kits' materials are drawn by shaders of the same look
written out for them, the glowing window glass of the Gothic kit's houses
and round towers too (without it a whole house or tower with a window kept
Godot's fade); the few with features those do not cover, and the
kit trees, keep Godot's fade. `POLOT_NO_KIT_LOD=1` draws the kits as saved,
to compare.

Gates, arches and flags for any map are in `maps/course_kit.gd`.

v2 has woodwork of its own that the generated citadels do not
(`maps/citadel_v2_woodwork.gd`, saved as the scene
`maps/citadel_v2/areas/Woodwork.scn`, instanced as "Dressing/Woodwork"):

- 64 signposts (the kits' own: the village kit's below tier 4, the gothic
  kit's above) along the main streets of every tier, inside the gates and
  at the foot of the ramps up to them, by the timber stairs and in the main
  gate's court; and 31 notice boards (two posts, a board of planks under a
  little roof, bills pinned to it, written on, some sealed) by the gates,
  the squares and some of the fountains.
- Markets in the squares of tiers 2 to 5, which had none (the generator's
  stalls did not go round the cisterns' ramps): 38 stalls in rows along
  both sides of the main street that runs through each square, with an
  aisle before each, and the street, the cistern's ramps and its well head
  left clear. Potatoes and grain sold from the village kit's cart at three
  sizes (a heap of potatoes in it, or sacks lying in it with an open sack
  and a measure of grain before it) and from hand carts; tool sellers (the
  village kit's rack of smith's tools on a board behind the counter,
  hammers, axes and chisels on it, a rake, a spade, a fork and a scythe
  leaning by it, a grindstone); armourers (helmets on the counter, shields
  on the board, spears in a rack, swords in a barrel, a mail shirt on a
  stand, the kit's anvil). The counters are the kit's tavern table.
- On the city side of each of the 24 towers of the outer wall (the gate's
  two with them), a balcony outside the window of the top room, its floor
  level with the window's sill: planks on three joists and knee braces, a
  railing with a flower box, a roof of shingles on two posts.
- In the top room of every big tower (the wall's 22, the gate's two, the
  barbican's two), six bunk beds against plain stretches of the wall (not
  before a window, a loop, a door or the stair), 156 in all, and a rug.
- The hanging gardens (the planted ledges on the saddle's faces) get the
  ladders and hoists the design brief says they are reached by. For each
  of the eight stretches of ledges, a way up at one end: a flight of
  ladders from the street to the first ledge (9 m up) and from each ledge
  to the next (8 m), its rails a hand's height over the kerb at the top,
  outside the ledges' lips, every other flight 1.7 m along the face from
  the one below, so that the way zig-zags up in two columns (94 flights,
  none over 10.5 m). On the sunny side, where the ledges are open, each
  flight is fixed by iron brackets to the lip of the ledge it leaves and
  of the one it reaches, and is stepped onto over the kerb; from the top
  ledge ladders against the face go on up to the saddle's top (two, with a
  landing on brackets between them, where that is more than 10 m). On the
  shaded side, where a glasshouse stands on every ledge, each flight
  stands on a landing of boards out from the lip (on two bearers and
  struts, a rail along its outer edge, open where the ladder below is
  stepped off), and a plank door in the glass behind each landing leads in
  (46 landings). At the other end of the stretch, two guide posts fixed to
  the lips up to over the saddle's edge, a cage hanging between them level
  with a ledge, its rope going up to a crane on the edge: a mast and a jib
  worked by a treadwheel under a roof where the top has room for one
  (twice), by a windlass where it has less (four times), and where not
  even the mast fits, a pulley on a beam across the posts' heads. On the
  ledges water butts, crates and sacks, and on the sunny side bean poles.

What a drone would hit is solid as plain boxes: stalls, carts, posts,
signposts, notice boards, beds, the balconies' floors, rails and roofs,
ladders, landings, hoist posts, cages and cranes; the small things on them
are not. The kit pieces are drawn by distance with v2's own props
(`kit_lod.gd`, baked into the same far squares), the rest as stretched
boxes and cylinders (`citadel_soup.gd`), faded out with distance as the
other clutter is.

Those boxes and cylinders have surfaces of the kits' own
(`maps/shaders/woodwork.gdshader`): weathered timber for beams, posts,
rails, rungs, handles and single planks; the village kit's grey planks for
floors (landings, cages, a cart's bed), its rough nailed boards for
backboards, notice boards, doors and wheels, its reddish boards for
chests, flower boxes and painted shields; wooden shingles drawn from the
timber, course by course, on the roofs of the balconies, notice boards and
treadwheels; rusty iron for brackets, hoops and hinges, bright steel for
blades and helmets, rings of mail on the mail shirts; the kit sack's cloth
for awnings (striped), sacks, mattress ticking and pillows, the gothic
kit's bedding for blankets and a rug's border, its banner's woven lozenges
for a rug's field; thatch for rope and baskets, its speckled butts for
grain, plaster for the bills, the gothic kit's clay for pots, its
headstone's stone for the grindstone, the village kit's leather for
potatoes' skins and sword grips; and for the bean vines and the plants in
boxes and pots, leaves strewn from the vegetation's own picture
(`maps/vegetation/leaves.png`). Each is laid over a face in metres, the
grain along its longer side (along a beam, a plank, a rail), from a place
picked by where the thing stands, so that no two look alike; a thing's
colour is still its own (the picture's average colour is divided out). All
sixteen are two texture arrays (colour with roughness, and relief; 1024 px
a layer; 39 MB, some 45 MB on the graphics card) in
`maps/citadel_v2/fab/woodwork/`, made by the tool below from the kits'
textures that v2's bake copied into `maps/citadel_v2/fab/textures/`: like
them, not in the repository, and going out with v2 in a release build.
They are drawn by the one material, so the woodwork has no more draw calls
for them.

The places are worked out from v2 as it stands: what is solid (as the
drone feels it: is there room here, how far down is the ground, is it open
to the sky), the small things standing about (props, clutter, garden beds,
a step before every door) and the stored tracks (nothing within 9 m of a
gate or 3 m of the straight way from one gate to the next). After changing
v2, build it again (this replaces the scene, and any change made to it in
the editor), then check the courses (above); the occluders need not be
made again (they stand for stone that is still there, and the woodwork
would hide little):

```sh
godot --headless --path godot -s tools/build_citadel_v2_woodwork.gd   # -- --dry-run to only count, --list to say where
godot --path godot -s tools/build_citadel_v2_woodwork.gd -- --textures   # the surfaces made again (with a window)
```

The kits' two signposts were not among the pieces the bake copied, and
the surfaces are made from what it copied: the tool copies the signposts
into `maps/citadel_v2/fab/` and makes the surfaces there the first time
(and the surfaces again with `--textures`), and that run has to be with a
window, without `--headless` (the signposts' textures are read back from
the graphics card, as the bake reads them, and a texture array is saved
as the graphics card holds it). Baking v2 again empties the folder, and
the tool then has to be run so again. Back the folder up after that:
without them the woodwork's scene does not load (v2 opens without it).
`POLOT_NO_WOODWORK=1` leaves the woodwork out, drawn and solid, to
compare.

**Props.** On top of the woodwork the city is dressed with eleven families
of things made here in code (`maps/props/`, placed by
`maps/citadel_v2_props.gd`), none of them from the bought kits:

| Family | What and where |
| --- | --- |
| flags | pennants on the towers' roofs and the kit spires, gonfalons at the barbican and in the squares |
| smoke | plumes over a tenth to a sixth of the chimneys, more over the mill, the ovens and the forges |
| birds | pigeons round the white tower and the squares, crows at the wall towers, gulls at the harbour, swifts in the streets |
| fire | braziers on the wall-walk, torches in the gate passages, cressets at gates and squares, a forge at each smithy |
| laundry | washing lines across the lanes, drying poles from upper windows, awnings on the main streets |
| street | at about half the doors: signs, water butts, firewood, brooms, ladders, handbarrows, troughs, flower boxes on the sills |
| works | a masons' yard under the outer wall with scaffold and a treadwheel crane, two scaffolds on cliff walls |
| mills | six windmills on the hilltops round the city, a turning wheel at each watermill |
| fields | fences and gates round pasture, dew ponds, hurdles, beehives, sheds, stooks and wains, wayside crosses |
| boats | two jetties on the great river with a cog, a smack, a barge and small boats; punts under three bridges |
| siege | the defenders' gear only: springalds at the crenels with bolt racks and stores, pavises, pitch cauldrons, alarm bells, watchmen's shelters, fire buckets, water barrels, hoardings over the battlements, one mangonel on the barbican's roof, stake rows and chevaux de frise outside the gate |

The besiegers' engines the family also has (siege towers, rams, mantlets,
trebuchets) are not placed, and the map refuses them.

Finding the places takes thousands of collider queries, so it is done ahead
and the list kept (`maps/citadel_v2/props/places.res`, 6,567 places); the map
only builds the pieces from it, in about 0.4 s. After houses, walls, tracks
or racing lines change, make the list again:

```sh
godot --headless --path godot -s tools/build_citadel_v2_props.gd   # -- --dry-run, --list, --only=a,b, --probe
```

What a drone can hit is solid (2,284 boxes in the hidden mesh `Props/Solid`:
poles, braziers, butts, firewood, scaffolds, mills, fences' gates, boats, the
wall-walk's gear); cloth, smoke, flames, birds, ropes and flower boxes are
not. Everything is kept 2 m clear of the tracks' gates, the spawns and the
racing lines. What moves takes the sim's wind (in a calm, light air of
2.5 m/s, so that flags and washing are not dead). Street pieces cast no
shadow.

At High the props add about 104 draws to the 2,270 of an average place in
the city (4.5 %) and 46 shadow draws (1.5 %), 0.8 % more triangles. Medium
has seven tenths of what is not solid, Low a third without shadows, the
MacBook Air level a fifth (1.4 % more draws); the solid pieces are there at
every level. Timed at 3840x2160 on High, twice each way: the streets at
143 fps with them and 147 without (2.5 %), the walls at 154 and 156; the
cost is on the CPU side (0.2 ms more to hand the frame over), none measured
on the GPU. `POLOT_PROPS=flags,smoke` (or `--props=`) builds
only those families, `none` none, for comparing.

Weak so far: the outworks are sparse north of the gate, the hoardings'
timber is too fresh against the dark wall, the harbour is jetties on a bank
without a quay, the villages outside the wall are not dressed, and the
birds have been seen only in stills.

### Citadel v2 by night

By night the props' flames and coals glow but light nothing (no light is
added to the 16 shadowed lanterns), the birds roost, and only the siege
gear, the works and the mills cast shadows.


`maps/citadel_v2_night.tscn` is Citadel v2 under a full moon: a scene
inherited from `citadel_v2.tscn`, so every change made to v2 is in it too,
with its own script (`maps/citadel_v2_night.gd`) over v2's. As it loads:

- The scene's sun becomes the moon: from the south, 30 degrees up,
  cool and weak, with shadows in two ranges to 400 m (by night the sun's
  four to 1300 m are hard to tell from these, and these pay for the fog and
  the lights). The sky is `maps/shaders/sky_night.gdshader`: the moon's
  disc with a halo, stars, a band of the Milky Way, thin clouds lit by the
  moon, the air lighter low down. The ambient light is a dark blue and
  weak, so that the moon's shadows give the tiers their shape; the exposure
  fixed, colours a little greyer, glow stronger, and the darkest shade
  lifted a little off black (the tonemapper's toe would crush it).
- About 40 % of the kits' windows are lit, by household
  (`maps/night_windows.gd`): a household is a cell of a house front by a
  storey; a quarter of them are dark, the others have 30 to 90 % of their
  windows lit, in one colour from candle orange to warm white, dim seen
  edge on (stained glass dim, in its own colours). The village
  kit's glass, which has no light of its own, is lit too. A window is the
  same near and far: near, the shader works its state out from the piece's
  own transform; far, `kit_lod.gd` bakes the glass in groups by state (the
  state in the vertices' colour).
- The kits' 4,478 lanterns and lamp posts glow three times as bright and
  are drawn to 300 m; 64 real lights (`maps/night_lights.gd`) are handed
  to the ones nearest the camera every few frames, each fading out by the
  distance of the furthest one lit, so that none is seen to come on or go
  out. A light keeps its lantern while that stays near. The 16 nearest
  cast shadows (two hemispheres each, not a cube's six faces), fading in
  and out over half a second as their lanterns come near or leave
  (`POLOT_LANTERN_SHADOWS=n`, 0 for none; `POLOT_LANTERN_SHADOW_MODE=cube`).
  On the streets they cost some 15 to 25 fps (157 to 140 and 153 to 130 in
  two runs; cube shadows half as much again): as the camera moves, the
  shadows of newly near lanterns are drawn again, each over whole baked
  house blocks. The lanterns' own meshes are on render layer 2, which their
  lights leave out of their shadows. Beyond them, every lantern has a
  light volume (`maps/night_pools.gd`, one draw) that adds its warm falloff
  to the surfaces round it from the depth and normal buffers, so that the
  streets keep their pools of light seen from the walls and the air. Once
  the colliders are in (main.gd calls the map's `colliders_ready`), it is
  found how far each lantern's light gets in 32 directions before a wall
  (`Drone.ray_distances`, 143,000 rays in some 80 ms on all cores), and the
  volumes stop there instead of shining through houses
  (`POLOT_LANTERN_WALLS=0` to compare).
- Further off, every lantern and lit window is also a glowing point
  (`maps/night_glints.gd`, 33,000 in one draw), never smaller than two
  pixels, so that the city keeps its lights from the fields and from the
  air.
- Mist and fog worked out per pixel (`maps/shaders/night_fog.gdshader`):
  one quad over the screen sums, exactly along each pixel's view ray up to
  what it shows, the fog in a few layers, each in closed form. Outside the
  outer wall, a thick mist a few metres deep on the low ground; over
  everything, the city too, a thin haze; inside, a slab of fog in each tier
  from its floor to the top of the wall that holds it, like water in
  terraced basins: tiers 1 and 2 about 50 m to see across, tier 3 about
  100 m, tiers 4 and 5 mild, none above (`TIER_FOG`, `OUTSIDE_MIST`,
  `OUTSIDE_HAZE` in `citadel_v2_night.gd`). The tiers' fog gets half the
  open mist's moonlight and some warm lantern light. (The mist once lay in
  drifts, from noise looked up once per pixel: the same all the way up a
  direction, it stood in the sky as curtains, like an aurora. The haze
  once stopped at the outer wall's radius, a wall of haze of its own.)
  Whatever stands in it
  lies between its own colour and the fog's: a dark tree in pale mist is
  darker than the mist. (The mist used to be a fog volume in Godot's
  volumetric fog, whose cells, 5 to 11 m across at 150 to 300 m, painted
  pale mist round the trees and hills standing in it: `POLOT_NIGHT_FOG=old`
  brings it back to compare; a number there scales the new fog's
  densities.) It costs about 0.1 ms of GPU time. Volumetric fog remains
  for the thin air the moon shines through and the lanterns glow in (to
  200 m). The richer-light key (E) leaves it as it is.
- The city's warm glow: a fog volume over the tiers glowing with the light
  of its windows (`maps/shaders/night_city_glow.gdshader`) and, seen from
  further than the volumetric fog reaches, an ellipsoid round the city that
  adds the glow of each view ray's stretch through it
  (`maps/shaders/night_city_dome.gdshader`).
- A moonlit haze over the land: some 800 m to see across, and nothing is
  drawn beyond 1,280 m (the night's `view_distance`). The night sky has the
  same haze from the horizon to about 30 degrees up, so far ground and sky
  meet in it with no line; above that the stars are clear.
- Water is near black, to show what it reflects, with a faint moonlit
  sheen so that it reads as water from above.

Night materials go on before `kit_lod.gd` sets the kits up, and what is
changed on meshes v2 shares is put back as the night map goes, so a day map
loaded afterwards is as it was. The start screen's time of day does not
apply to it. To try other looks: `POLOT_NIGHT_MOON="bearing,elevation"`,
`POLOT_NIGHT_DARK=1..3` (1 the brightest, 2 the default) and
`POLOT_NIGHT_SHADOW="ranges,reach"`.

At 3840x2160 on an RTX 5090 it runs about as fast as the day map: streets
133-136 fps, walls 149-150, keel360 186 (day about 133, 145 and 190).

### The flying school

Twelve maps, `School 01 Throttle` to `School 12 Pro`, that take someone who
has never flown to a championship course, and eight of drills to improve
on after them (below). Choose one on the start screen
with "The lesson" as its track. The order is the one the best-known
teaching material agrees on: Joshua Bardwell's lessons "How To Fly An FPV
Multirotor" (managing altitude in hover, slow forward flight, turning,
putting it all together, low-altitude manoeuvring, coordinated turns, the
figure-8 drill, flips, rolls and the split-S), Oscar Liang's advice to
start with self-levelling and leave it for rate mode as soon as possible,
the simulators' training programmes (one stick at a time, each step
checked), and MultiGP's time-trial tracks of a few 5 ft gates and flags.

| | Lesson | What it teaches | Help given |
| --- | --- | --- | --- |
| 1 | Throttle and hover | take off, hold 2 m and 5 m, land | levelled; the other three sticks held |
| 2 | Yaw | face four towers, a full turn each way | levelled, height held; roll and pitch held |
| 3 | Forward, stop and back | fly out along a line, brake, return tail first | levelled, height held; roll and yaw held |
| 4 | Sideways | slide right and left, stop over the pad | levelled, height held; pitch and yaw held |
| 5 | The square | all four sticks; once with the height held, once without; land on the pad | levelled, then levelled only |
| 6 | Rate mode | hover, three wide gates, turn round, land | none |
| 7 | The circuit | coordinated turns round a left-hand oval of seven gates | none |
| 8 | The figure eight | a left loop and a right loop, the change between them | none |
| 9 | Up, down and low | a climb to 8 m, a descent, a slalom at knee height | none |
| 10 | Split-S, dive and power loop | a loop over a gate, a dive through a ring on a tower, over a bar and back under | none |
| 11 | Club time trial | five 1.5 m gates and five flags against the clock | none |
| 12 | Championship course | thirteen 2.1 m by 1.8 m gates: slalom, dive, ladder with a split-S, power loop | none |

Lessons 1 to 6 are scripted: a panel at the top says what to do, a ball of
light shows where, and each step is checked before the next (a bar fills
while a position has to be held). `N` skips a step, `Backspace` starts the
lesson again, `R` puts the drone back on the pad. Lessons 7 to 12 are
courses timed by lap, complete after three laps.

On a school map the start screen shuts the choices the lesson cannot be
flown with, each showing what it uses: the only track is the lesson;
lessons 1 to 6 are flown in still air with the 5" racer, and 1 to 5 with
the built-in flight controller; the courses do not offer the planes. What
you had chosen is kept, and comes back on any other map.

The help comes from the sim itself (`Drone.set_tutor`, `Sim::tutor`):
self-levelling (the roll and pitch stick set an angle of up to 30 degrees
and centre means level), a held height (the throttle stick sets a rate of
climb of up to 2.5 m/s and its middle hovers), and any of the roll, pitch
and yaw sticks held at centre. Held sticks and the held height work with
every flight controller; the levelling is the built-in controller's, so
the scripted lessons want that one.

A lesson is a list of steps in `maps/school.gd`, run by `lesson.gd`: a
sentence, an optional ball to be inside, a test of the flight, and how
long it must hold.

#### Improvement drills

Eight more maps, `School 13 Improve Hover` to `School 20 Improve Hang`, for
pilots who have finished the school: scripted drills in rate mode with no
help, after Hucubama's two videos "Stop Wasting Time in the Simulator. Do
THIS Instead." (part 1, a daily routine) and "... The Advanced Routine"
(part 2). Only the videos' chapter titles were read: what each drill
asks for here is this sim's reading of the title, not the videos' own
instructions.

| | Drills | What is checked |
| --- | --- | --- |
| 13 | Height and compass | hover 10 s at 2 m, 1 m, 4 m; face each tower in turn without leaving the ball; a full turn on the spot taking 10 s or more, each way |
| 14 | Lines and brakes | out 60 m faster than 10 m/s and stop in the ball, home nose first the same way; sideways faster than 6 m/s with the nose held north, stopping on the cones |
| 15 | Orbits and the eight | once round a pole with the nose on it, each way; round it flying forward in under 12 s; figure eights round two poles, then two in under 45 s |
| 16 | Drops, skims and gaps | throttle off for a 15 m fall, caught between 3 and 8 m, then between 1 and 3 m; 100 m of grass under 1 m high faster than 5 m/s; three 1 m gaps between pillars; home never faster than 5 m/s |
| 17 | Trippy spin and reverse slalom | up a lane of cones yawing round at least twice, and back spinning the other way; six poles tail first, alternate sides, both ways |
| 18 | Split-S thread and dive track | through a ring over a bar and back under it within 5 s, three times; three dives through ever smaller rings, each with a gate beyond, then all within 25 s |
| 19 | Apex wall and wall stop | over a 12 m wall with under 3 m to spare and down under 4 m within 8 m of it, both ways; at the wall faster than 12 m/s and stop within 3 m, then 1.5 m, then from 18 m/s |
| 20 | Hang time and helix | upside down with the throttle off for 1 s, then 2 s, caught above 3 m; three turns round a 30 m pole climbing from under 3 m to over 20 m, and back down |

A drill that goes wrong (out of the band, too slow, the wrong side of a
pole) starts again, and the radio line says why. The drills do not shut
any choice on the start screen except the planes: any multirotor, any
flight controller, any wind.

### The islands

`maps/islands.tscn`: an island in the open sea with a swell that really
comes ashore. Two kilometres of sea are simulated on the graphics card as
shallow water over the map's own sea bed, a metre to the cell: the swell
arrives from the west, shoals, breaks on the reef and in the bay, runs up
the sand and drains back, wraps round the sea stacks and washes over the
sandbar to the cay. Beyond the simulated square the water runs on to the
horizon. On the deep water lies the wind's own sea, from a wave spectrum:
it runs the way the wind chosen on the start screen blows, grows with it,
and shows whitecaps from a fresh breeze up; more wind also raises the swell.

The land is one heightfield (`_bed` in `maps/islands.gd`), which the
solver, the picture and the collider are all made from; it is worked out on
the first start and kept in the user-data folder. The sea is solid at
still-water level: a drone that comes down in it stays afloat. Six places
to start from; the rule-laid tracks fit. Its own course is 12 gates and
940 m: north up the beach, round the sea stack, back over the bay through
gates on floats, over the pier, down a dive tower on the south beach.

It needs the Forward+ renderer and a strong graphics card (60 pictures a
second at 4K on an RTX 5090 with room to spare; not measured on less).
Start with `POLOT_SEA_WATCH=1` to have the solver report on itself, and
`POLOT_SEA_COLD=1` to start with a sea at rest instead of one run ahead.

The solver and the water and land shaders are from "Realistic Shoreline &
Ocean Waves" by Reboot16, the wind sea from "GodotOceanWaves" by 2Retr0;
see the licensing note.

### The Bistro

`maps/bistro.tscn`: a street corner in Paris, the Amazon Lumberyard Bistro,
to fly between houses, under awnings and strings of lights, round lamp
posts and cafe tables. The level is 900 MB and is not in this repository:

    scripts/fetch-bistro.sh

downloads it into `godot/bistro/` (which git ignores), and the start screen
offers the map once it is there. Godot imports it on the next start, which
takes a minute or two. The map script takes the level's scene without its
scripts, sounds, sun and sky, lights it as this project's maps are lit (so
the times of day work, and its lamps burn at dusk), and makes solid the
simplified meshes the level brings for its houses and streets, with a box
for each loose thing. It is a film set: there is nothing behind the houses.

Its own course is for the tiny whoop (`-- --drone=whoop`, or the drone list
on the start screen): 15 gates with openings of 0.8 by 0.7 m, their sills
at knee height, and 170 m round. Up the street past the bistro's terrace,
through the archway, round the lamp posts where the street opens into the
round place, back through the archway and between the two bollards at its
mouth, down the west street, round the lamp post at its end and home. Every
leg was checked against what is solid in the level.

### Racing

On a map with a course (the valley, `citadel_race`) laps are timed by
`godot/race.gd`. The clock starts when you first fly through the start arch;
a lap is the arch, every gate in order, and the arch again, and each lap runs
straight into the next. A gate counts only in its turn (either direction), so
a missed one has to be gone back for; a pointer shows the next gate and how
far it is, through walls. The readout shows the lap time, gates done, the
last and best lap, and the best lap ever flown on that map, which is kept in
`best_laps.cfg` in Godot's user data folder. Enter restarts the race from the
spawn point nearest the start. The clock stops while the sim is paused.

A course piece of your own joins in by calling `Kit.mark()` with the place
and size of its opening.

#### The racing line (F3)

F3 shows the fastest line round the course for the drone being flown: a
narrow glowing magenta line through every gate. F3 again hides it. The
lines of the tracks that come with the game (every map's own course and
lesson, every track laid out by rule in every gate size, for every
multirotor) are worked out ahead of time and shipped in
`godot/racing_lines.res`, so they show at once. Any other course (a scenery
pack's, or one changed since) is worked out the first time, which takes up
to 40 seconds while you fly on; after that it is kept (`racing_lines.cfg`
in Godot's user data folder, per course and drone). The radio line gives
the lap time the model reckons, the top speed on it, and whether the line
was shipped, worked out before or just now.

It is worked out in `crates/core/src/racing_line.rs`, on a thread of its
own:

- What the drone can do comes from the flight model itself: it is flown at
  every speed up to 90 m/s with its thrust at every angle to the airflow,
  motors full and then off, and the force that results is kept. So each
  airframe gets its own line: the racer (some 10 g of thrust, 48 m/s flat
  out) cuts the corners hard, the 3" (42 m/s) and the 7" (34 m/s) a little
  less, the whoop and the heavy craft go wide and slow (12 m/s for the
  whoop, 14 for the hexa, 16 to 18 for the 15" craft), and the turn rate of
  each caps how tight it can bend at speed.
- The line is a smooth closed curve through one point in each gate's
  opening (kept the drone's own size inside its edges) and free points
  between the gates. Where the straight way from one gate to the next is
  blocked, a search on a grid finds a clear way first and the free points
  start along it.
- A search then moves the points to shorten the lap. A line's lap time is
  the fastest each bend allows, then as hard as the drone can speed up out
  of it and brake into the next, with gravity on the climbs and dives;
  every stretch of it that is not clear costs time, so the line keeps
  clear. A ball the drone's size is swept along the whole line for this,
  not only set down at points of it, so that nothing between two points
  (a pole, a step, a sign with no thickness, the inside of a thick wall)
  is missed. Where the search settles with the line still through
  something, it starts again from a clear way round that stretch.

A course that is more of a labyrinth, as the citadel's own lap is (off the
rock at the top of the town, over its gatehouse and in at the far mouth of
the tunnel under it), is planned another way (`plan_routed`,
`crates/core/src/corridor.rs`): the way from each gate to the next is looked
for first, over the whole course on cells of 1 m, with half a metre more room
than the craft needs where there is any, and through each upright gate only
the way it faces; the search above then starts from a line already clear. The
game does so for a course with no line of its own where anything stands in the
straight way between two gates, and the tool below where its other tries fail.

The craft is treated as a point that can turn its thrust any way at once:
how long it takes to tip from one attitude to another, wind, ground effect
and the battery sagging are left out, so the lap times are a little faster
than anyone flies. Where the line could not keep clear of something (a
tunnel too tight for a big craft), the radio line says so. The plane has
no racing line.

Whether a line is clear is looked at again once it is found, another way:
every 0.1 m along it for a ball the craft's size (its arms, its props and
3 cm more, so whatever its attitude), and between each two looks for a
surface crossed.

The shipped lines are worked out by a tool that builds each map and lays
out each track exactly as the game does (with the solid gates, whose
openings are those of the light ones too), plans the lines twenty at a
time keeping 5 cm more than the craft's room, and keeps only those found
clear by the close look: one that is not is planned again 0.15 m and then
0.3 m further from everything, and left out if it still touches something
(the game then works it out itself). A craft wider than a course's
narrowest opening (the coaxial hexa in the 1.5 m gates, the four big craft
in the bistro's whoop course) gets no shipped line either. Maps can share a
course (the citadel's three looks do, and the citadel with and without its
bought kits mostly does): its line is checked on each, and left out if it
is not clear on all of them. The game ships 1630 lines; what is left out
and why is listed when the file is made.

After a change to the planner (bump `racing_line::VERSION` and `VERSION` in
`racing_line.gd`; `tests/racing_lines_test.gd` fails until the file is
made again), or to a map or the tracks, make it again (an hour or two on
a 24-core machine; it can be stopped and run again, and goes on where it
was):

```sh
cd godot
T="godot --headless --path . -s tools/precompute_racing_lines.gd --"
$T --work=/tmp/lines                                            # plan
POLOT_NO_KITS=1 $T --work=/tmp/lines --world=nokits --maps=citadel,citadel_fancy
$T --work=/tmp/lines --verify                                   # every line on every map it is for
POLOT_NO_KITS=1 $T --work=/tmp/lines --world=nokits --maps=citadel,citadel_fancy --verify
$T --work=/tmp/lines --pack                                     # writes racing_lines.res
```

The citadel is built from the bought kits where they are installed and
draws its own houses where they are not, so it is done in both (the second
and fourth lines; without the kits installed, leave them out and the file
will lack the lines of the kits' citadel). `--maps=`, `--tracks=`,
`--sizes=`, `--drones=`, `--budget=` and `--jobs=` narrow it down;
`--retry` plans again what was left out as not clear.

For a new airframe or a changed map, `--add` with each command (and a new
`--work` folder) starts from the lines shipped now: they are checked on the
maps built, planned again where they are no longer clear, and kept by
`--pack` where they were not looked at.

### Scenery packs

Every scenery pack converted from Fab with the GodotFab addon (its demo level,
`godot/fab_assets/<pack>/L_*.tscn`) shows on the start screen as a map,
"Pack: ...". The packs are licensed assets and are not in this repository.
`maps/fab_map.gd` wraps a level: it replaces the level's own sky and
environment (tuned for another renderer) with this sim's, keeps its sun and
lamps, and gives the drone something to hit. The packs collide with their
full meshes, millions of triangles; each collision shape is coarsened to
suit its size (`Drone.simplify_faces`), grass and flowers are left out,
trees keep a post for a trunk, and small things become boxes. The result is
saved beside the level as `polot_colliders.bin`. Spawn points are found
on open, level ground near the middle of the scenery. Start one directly
with `--map=res://fab_assets/<pack>/L_<level>.tscn`.

### Tracks

The start screen asks for a map, then a track, then the gates. A track is
"No track", the map's own course where it has one ("Classic course": the
valley, the citadel, the flat field), or one of ten laid out by rule over
whatever the map is made of (`maps/tracks.gd`):

| Track | Level | Gates | What it is |
|---|---|---|---|
| First laps | Beginner | 6 | A wide, level oval with long gaps |
| Sprint | Easy | 7 | Two long legs and two sweeping ends |
| Flow | Easy | 9 | Linked curves, left and right, gently rising and falling |
| Figure eight | Medium | 10 | Two loops crossing at different heights |
| Slalom | Medium | 12 | An oval whose long sides are slaloms |
| Rollercoaster | Medium | 10 | Big climbs and drops, and a gate to dive through |
| Low level | Hard | 12 | At ground height, close to the scenery |
| Technical | Hard | 14 | Tight turns and short gaps in a small space |
| Grand tour | Hard | 18 | The long one, with every kind of leg |
| Gauntlet | Expert | 16 | Crossing lap, slaloms, steep height changes, a dive |

The rules follow what track builders say makes a lap good to fly: one line
that flows, gaps that vary (a fast leg, then gates close together), turns
both ways, height as part of the line, and each gate in sight of the one
before. A lap starts at an arch in front of a spawn point. The outline is
tried there in several directions and sizes, and at other spawn points if
need be; every gate must stand in free space with the straight line from the
gate before clear of the scenery, and is lifted over or moved round what is
in the way. The same map and track always give the same lap. Where the
scenery leaves no room a lap can come out a gate or two short.

Gates come in three sizes (4.0 x 3.2 m for training, 2.1 x 1.8 m, the
7 x 6 ft championship gate, and 1.5 x 1.5 m, the standard 5 x 5 ft gate) and
two styles: realistic (solid frames on legs) and virtual (outlines of light
with nothing to hit). Records are kept per map, track and gate choice.
Directly: `--track=<id>` (`first_laps`, `sprint`, `flow`, `figure_eight`,
`slalom`, `rollercoaster`, `low_level`, `technical`, `grand_tour`,
`gauntlet`, `classic`, or empty for none) and `--gates=<size>,<style>`
(`training`, `championship` or `standard`; `realistic` or `virtual`).

## Flight controllers

Choose one on the start screen, press F2 in flight to cycle, or start with
`-- --map=... --fc=betaflight`, `betaflight-sitl`, `betaflight-hitl`, `ardupilot-sitl`,
`px4-sitl`, `px4-autonomy` (PX4 set up for offboard programs and
missions, see [PX4 for autonomy](#px4-for-autonomy-offboard-programs)) or
`rotorflight-sitl` (the helicopter only).

| | What it is | Sensor → motor delay |
| --- | --- | --- |
| Built-in | Simple acro rate PID in `crates/core`. No setup. | none |
| Betaflight (in-process) | Real Betaflight, built as a library and stepped in lockstep with the physics, its gyro at 8 kHz, flying DShot with the sim's motor speeds as telemetry (RPM filter, dynamic idle) and the sim's battery on its meters. Deterministic. | none |
| Betaflight SITL | Real, unmodified Betaflight as a separate process over UDP (gyro at 1 kHz, no DShot, so no RPM filter). | 1 ms |
| Betaflight on your flight controller | Real Betaflight on your own board over USB (hardware in the loop), the radio straight to the board's receiver. Tried on Linux and a Mac; on Windows built for, not tried. | 1 ms |
| ArduPilot SITL | Real, unmodified ArduCopter as a separate process, flown in acro. | 1 ms, loop at 400 Hz |
| PX4 SITL | Real, unmodified PX4 as a separate process, flown in acro. | 1 ms, loop at 250 Hz |
| PX4 SITL, autonomy setup | The same PX4 with its stock modes and failsafes, for offboard programs and missions. Multirotors and the helicopter. | 1 ms, loop at 250 Hz |
| Rotorflight SITL | Real, unmodified Rotorflight as a separate process in lockstep, flying the helicopter. | none, loop at 4 kHz |

Both Betaflight options need a one-off build (git, make, gcc, python3, openssl;
on NixOS the script fetches them itself):

```sh
scripts/build-betaflight.sh
```

It checks out Betaflight 2026.12.2 (as the hardware-in-the-loop build) into
`third_party/`, applies `patches/betaflight-inprocess.patch` and builds both
variants. The patch only takes effect in the in-process build, where it
also:

- samples the gyro at 8 kHz, as boards do: the sim hands it eight samples
  a step, each made at its moment (the rates carried on by their rate of
  change, each rotor's vibration at its true frequency, white noise of the
  same strength per hertz as the sim's sensors);
- flies DShot with telemetry, the sim's motor speeds as its ESCs', so the
  RPM filter and dynamic idle work (the dynamic notch needs ARM's DSP
  library and stays out, as in every PC build of Betaflight);
- reads the sim's battery on its meters;
- makes its own first settings (`bfsimConfigure`): the stock SITL's lack
  its DShot settings, and it would throw them all away for defaults.

The sim's own 1 kHz gyro (for the SITL, ArduPilot, PX4 and the built-in
controller) shows no rotor vibration above half its sample rate, as a real
gyro's anti-alias filter keeps out what it cannot sample (it used to fold a
700 Hz rotor back to 300 Hz). While the sim is paused, the SITL, which runs
on its own clock, is fed a craft standing still with centred sticks, so that
nothing builds up in it; the others run on the sim's clock and simply wait.

Betaflight keeps its settings in `eeprom.bin` under Godot's user data folder
(`betaflight/`). While either Betaflight option is running, Betaflight
Configurator can connect to `tcp://127.0.0.1:5761` to change rates, PIDs and
modes. On first run POLOT sets up arming on AUX1 and MSP on the second
serial port (TCP 5762, to read whether it has armed) and nothing else, so
you fly Betaflight's defaults.

Betaflight needs about six seconds after starting before it will arm.

### Betaflight on your own flight controller (hardware in the loop)

`--fc=betaflight-hitl`, or "Betaflight on your flight controller" on the
start screen. Betaflight runs on your own board, plugged in by USB, on its
own processor and clock as in a real craft; your radio talks to the
receiver on the board, so the sticks never pass through the computer. Each
millisecond the sim sends the board the craft's true rates and forces, how
fast each motor turns, its battery's voltage and current, and how its
sensors shake and hiss. The board makes its own gyro and accelerometer
readings from these at its own rates (8 kHz for the gyro), the motors'
vibration in them at their true frequencies, so its RPM filter and
notches meet what they would in a real craft; it reads the sim's motor
speeds as its ESCs' RPM telemetry and the sim's battery on its meters (sag,
warnings and cell count), and answers with its motor outputs, which the
sim flies. The answer comes back in about 0.6 ms, so the motors always lag
the sensors by one step, 1 ms (the flight readout's settings lines, O,
say so), and by more when the computer or the USB is late. A real craft has
no such delay, and a high tune that is steady in the air shakes with 2 or
3 ms of it. So the sim measures the delay and sends the craft's turning as
far ahead (up to 4 ms), from its true acceleration: in simulation, with the
Kayoumini's own tune, that stops the shaking.

When the sim pauses, the board stays armed but sees a craft standing
still, and keeps its PID's I-term at nothing, so the flight goes on when
the sim does (it will not arm while paused). If the sim stops talking to
it for a tenth of a second, it disarms.

The board also takes the sim's **barometer** (the air pressure at the
craft's height, never quite still) with every frame, and its **GPS** (the
ideal or the realistic receiver, F7: position, velocity, satellites and
accuracy) twenty times a second, in place of any the board has. Betaflight's
altitude and position hold, GPS rescue, its home distance and arrow then
work as on a real craft; `feature GPS` turns its GPS on
(`scripts/boxer-hitl.cli` has it). A realistic GPS that has lost its fix
sends nothing, and Betaflight's goes stale as a real one would. The
firmware for 0.9.1 and the sim's after it work together, without either. On starting, the sim checks how the board is set up: it wants
DShot and as many motors as the craft has (and, with firmware from before
`yaw_motors_reversed` was seen to, that off: it is now ignored in the loop,
as the sim's propellers turn the usual way), and says if bidirectional DShot is off (the RPM filter then has nothing).

It needs Betaflight built for your board with `patches/betaflight-hitl.patch`
(on Betaflight 2026.12.2; the same change is the one commit on the
[`hitl-2026.12.2` branch of POLOT-HITLfirmwares](https://github.com/koziserek/POLOT-HITLfirmwares/compare/2026.12.2...hitl-2026.12.2)). Such a build **has no motor outputs**: no timer,
DMA or pin is set up for them and no DShot command or ESC passthrough
reaches them, so it is for the sim only and cannot fly a real craft. Take
the board off a craft all the same, or at least take the propellers off.

**Ready-made firmware** is in a repository of its own,
[POLOT-HITLfirmwares](https://github.com/koziserek/POLOT-HITLfirmwares), for some fifty common
STM32F405 flight controllers (SpeedyBee, Matek, Flywoo, BetaFPV, GEPRC,
HGLRC, iFlight, Foxeer, T-Motor, SkyStars, HAKRC, JHEMCU, Aocoda, Axisflying):
`betaflight_hitl_<BOARD>.hex` on its
[release page](https://github.com/koziserek/POLOT-HITLfirmwares/releases/latest); its front page
lists the boards. The firmware changes only when the sim asks for a newer
one, not with every release of the game. `<BOARD>` is your board's name as Betaflight gives
it: in Configurator's CLI tab, `version` says `board_name ...` (as
`FLYWOOF405S_AIO`). On Windows (or anywhere, without a source checkout):

1. In Betaflight Configurator, CLI tab: `diff all`, and save what it
   prints (your settings).
2. Firmware Flasher tab: Load Firmware [Local], choose the `.hex`, tick
   Full chip erase, Flash Firmware.
3. CLI tab again: paste your settings back and `save` (some may need
   changing, see below).
4. Close Configurator (the sim needs the port), plug the board in, and
   choose "Betaflight on your flight controller" in the sim. It finds the
   board among the COM ports itself (or name it: `POLOT_HITL_PORT=COM5`).

To go back to ordinary Betaflight, flash it again with Configurator as for
any update. A board not in the list, or another Betaflight version, needs
the firmware built from source, on Linux (or WSL); there the scripts also
back the board up byte for byte and put it back exactly:

```sh
scripts/fc-image.sh backup                        # the board's firmware and settings, byte for byte
scripts/build-betaflight-hitl.sh FLYWOOF405S_AIO  # your board's board_name (several may be named)
scripts/fc-image.sh flash third_party/build/betaflight_hitl_FLYWOOF405S_AIO.hex --backup fc-backups/<the backup>
```

On Windows the sim's loop runs at time-critical priority under the
multimedia scheduler, with the system timer at 1 ms.

Flashing erases the settings: paste them (or the backup's `diff_all.txt`)
back into Betaflight's command line, and set up arming on your radio's arm switch
(`aux`, or the Modes tab in Configurator) and DShot with bidirectional
telemetry, as for a real craft. `scripts/fc-image.sh restore
fc-backups/<the backup>` puts back the board exactly as it was.

- `scripts/fc-image.sh` touches one device: the board it has itself sent to
  its bootloader. If something is there already (a radio that is off but
  plugged in may be), it stops. It flashes only a file named for the board,
  and wants the board's backup named.
- `scripts/fc-image.sh` reads and writes the whole flash through the
  board's bootloader (USB DFU), which on Linux needs access to USB device
  `0483:df11` (a udev rule; the script says which). If the board does not
  come up in its bootloader, unplug it, plug it in and run it again;
  switching the radio off first helps (a receiver sending on UART1 can
  catch the bootloader's ear).
- `scripts/hitl_probe.py` stands in for the sim to try a board: how fast it
  answers, what keeps it from arming, its motor outputs.
- With another flight controller chosen in the sim, the board can be just
  the radio's receiver ([The radio without its cable](#the-radio-without-its-cable)).
- Without the sim the board is ordinary Betaflight, and Configurator works
  on it as usual; it will not arm (`NOGYRO`) until the sim talks to it.
- Of the STM32F405 boards one has been tried, the Flywoo
  F405S AIO; the others are built for, not tried. F411 boards should work
  too if built (`scripts/build-betaflight-hitl.sh`) and if it fits their
  smaller flash. G4, F7 and H7 boards are built for too (their USB is made
  to answer at once as well, and to take in a frame's packets as they
  come); of these two have been tried, both G4 (the BETAFPVG473 and the
  HDZERO_AIO15, from a Mac: answers in 0.9 ms, median). Gyro alignment and the like do
  not matter: the board's own sensors are not used. For the answer to come
  back within the millisecond the patch makes the F4's USB send an answer
  at once (it waited for the next frame, and only every 16th frame at
  that), and the board look at its USB port 4000 times a second.

#### A build that also flies (experimental)

`scripts/build-betaflight-hitl.sh --flyable <BOARD>` builds firmware that
does either: powered up, it is ordinary Betaflight with the board's own
sensors and motors; when the sim wants it, for hardware in the loop or only
for its sticks, it restarts into hardware in the loop, where its motors are
not set up at all. Ready-made files of it, `betaflight_hitl_flyable_<BOARD>.hex`,
are at [POLOT-HITLfirmwares](https://github.com/koziserek/POLOT-HITLfirmwares)
beside the ones for the sim only.

- **It has not been flown.** It has run on two boards, a BetaFPV Air75's
  (BETAFPVG473) and an HDZero AIO15, without propellers: it starts as ordinary Betaflight,
  restarts into the loop and is ordinary again after a power cycle, its
  settings unchanged. Try yours the same way before you fly with it.
- The mode is settled as the board starts and never changes while it runs.
  It restarts into hardware in the loop only when asked to over USB while
  disarmed, and for that one run: any restart after it is into flight.
- Once it has been in the loop it does not arm to fly (`REBOOT_REQD`) until
  its power has been cut: a restart alone, by a `save` say, leaves it on the
  desk with its pilot at the radio. Any simulator frame does the same.
- When the USB cable is pulled out in hardware in the loop the board disarms
  and will not arm. With a battery on it stays so: take the battery off too,
  and it flies again when next powered up.
- While it is set up to fly it refuses the simulator's frames, and the sim
  sends it none.
- `version` in Betaflight's command line says which it is doing.
- It keeps the settings the craft flies with. In hardware in the loop three
  are taken otherwise, without being changed: `yaw_motors_reversed` is off,
  the sim's GPS is on (no `feature GPS` needed), and the video transmitter
  is at its power level labelled `PIT`, or else its lowest. The simulated
  battery's cell count does not change the PID profile either. The rest,
  the PIDs and rates among them, are the craft's own in the sim too.
- Take the propellers off before plugging a craft into the computer.

### Rotorflight (the helicopter)

[Rotorflight](https://github.com/rotorflight/rotorflight-firmware), the
Betaflight fork for RC helicopters, flies the helicopter (`--drone=heli
--fc=rotorflight-sitl`, or "Rotorflight SITL" on the start screen, which
greys it out for every other airframe). It needs a one-off build:

```sh
scripts/build-rotorflight.sh    # -> third_party/rotorflight/build/rotorflight_SITL.elf
```

It is pinned to a master commit (4.7.0-dev), not a release: the SITL target
does not build in 4.6.0 and was only brought back to life upstream after it.
The game looks for `rotorflight_SITL.elf` beside the other firmwares, then in
that build folder (`POLOT_ROTORFLIGHT_DIR` names another folder).

**How it is flown.** The firmware runs unmodified as a separate process, in
lockstep with the sim (`SITL_LOCKSTEP=1`): its clock is the timestamp of the
sensor packets (UDP 9003), and it answers each with its outputs (UDP 9002).
Its gyro and PID loop are built for 4 kHz and run once per packet, so each
1 ms step sends four packets a quarter of a millisecond apart and waits for
each answer; fed once a step, everything it reckons by its loop time (the
governor's ramps, the integrators, the filters) ran four times too slow.
The outputs of the step's last answer are flown in the same step. The
sticks go over MSP (`MSP_SET_RAW_RC`) on TCP 5762 a hundred times a second,
in Rotorflight's channel order: roll, pitch, throttle, yaw, collective (the
throttle stick), arm (AUX1) and the flight mode (AUX2: acro, angle, horizon on
`/`). The throttle channel is the governor's: it goes up once the firmware
says it has armed, and Rotorflight's electric governor then spools the rotor
up to 1800 rpm in about three seconds, holding it from the motor's electrical
rpm, which goes back in the sensor packet (a 10-pole motor geared 10.5 to 1).
Its M1 output is the model's ESC signal; S1 is the swashplate servo behind
the shaft, S2 left front, S3 right front, S4 the tail. The HUD shows the
firmware's own arm state and mode, and what keeps it from arming.

Self-levelling (angle, horizon) takes over only once Rotorflight reckons the
helicopter airborne; until then it flies by rates. Disarming stops the motor
but not the servos, as a throttle hold.

**Its settings** are in `eeprom.bin` under Godot's user data folder
(`rotorflight/`). On first start, and again whenever POLOT's settings change,
POLOT lays them over the saved config through the CLI (the SITL has no
config-file option): the fixed ones of `scripts/rotorflight-defaults.cli`
(switches, swash and tail type, the governor) and those worked out from the
airframe in `crates/runtime/src/rotorflight.rs`: the mixer's rates and limits
so that full stick is the model's ±12° of collective and 10° of cyclic
(Rotorflight counts 1000 as 12°; ±500 µs is a full servo throw, 24° of blade
pitch), the pitch and tail directions, the tail servo's hover centre, the
hover's 5° bank against the tail rotor's push as the level (`acc_trim_roll`),
the governor's headspeed, poles and gearing, straight rates (360°/s roll and
pitch, 270°/s yaw), and PID gains from the hub's lag and stiffness and the
body's inertia (feed-forward 63, roll P 120 I 32, pitch P 402 I 107, tail P
68 I 91). What it applied is in `rotorflight/polot-defaults.cli`, the CLI's
answers in `provision.log`. Delete `eeprom.bin` to start again from scratch.

**Rotorflight Configurator** connects to `tcp://127.0.0.1:5761` (manual
connection) while the game flies it. As the firmware only runs while the sim
steps it, the configurator stalls while the game is paused. Saving reboots
the firmware, which in the SITL ends the process: pick the controller again
(F2) to start it on the new settings. The SITL keeps a blackbox in
`blackbox_flash.bin` (up to 128 MiB) beside `eeprom.bin`, which the
configurator can download.

### ArduPilot and PX4

Each needs its own one-off build, which downloads about 1 GB and takes some
minutes (on NixOS the scripts fetch their tools themselves):

```sh
scripts/build-ardupilot.sh    # ArduCopter 4.7.3, and ArduPlane and ArduCopter-heli from the same source
scripts/build-px4.sh          # PX4 1.18.0
```

POLOT plays the simulator to them: ArduPilot through its JSON interface
for outside simulators, PX4 through its MAVLink simulator link. Both take
their clock from the sim, so they run exactly in step with it. They get a
gyro, accelerometer, compass, barometer and GPS (the map's origin is put near
Zurich), a rangefinder, an optical flow sensor, and the sticks as an ordinary radio's channels.

The rangefinder is a lidar looking straight down out of the craft's belly,
of the TF-Luna or LightWare kind: 0.1 to 40 m, 100 readings a second, 2 cm
of noise and half a percent of the range, measured against the map's own
solids (`crates/core/src/rangefinder.rs`). Fixed to the frame, banked it
reads the slant range; too near, or nothing within 40 m, it says so rather
than give a number. The flight readout (U) shows it. PX4 gets it as
`DISTANCE_SENSOR` and learns from it how high the ground is (its own height
it takes from it only within a metre of the ground); ArduPilot gets it as
`rng_1`, its simulated rangefinder (`RNGFND1_TYPE 100`, added to an older
`polot.parm` on the next start), which ArduCopter's altitude hold, loiter
and position hold use to keep their height over the ground (its surface
tracking; loiter is view only here, so ArduCopter left to hover there now
follows the ground under it). ArduPilot 4.7 reads
`rng_1` only from a line that also has the attitude as angles, so that is
sent beside the quaternion. Acro uses none of it.

**Terrain following with PX4.** In PX4's altitude and position modes, with
`MPC_ALT_MODE=1`, the height it keeps is the height over the ground under
it: it rises up a slope and sinks into a dip. PX4 1.18 takes no mission
waypoint at a height over the terrain (`MAV_FRAME_GLOBAL_TERRAIN_ALT` is
refused), so in a mission the heights stay over the take-off point, as in
the plans below; terrain following is for position mode (stick or offboard
velocity). The setting is `RANGEFINDER_TERRAIN_PARAMS` in
`crates/runtime/src/px4.rs`, not given in the acro set; for a try,
`POLOT_PX4_SET=MPC_ALT_MODE=1,COM_FLTMODE4=2,COM_FLTMODE5=2,COM_FLTMODE6=2`
puts position mode on `/` (angle). The test
`px4_follows_the_terrain_by_the_rangefinder` flies the racer that way at
3.15 m over level ground, up a slope of 4 m in 20 m and over a terrace:
it climbs 3.94 m with the ground and stays 2.35 to 3.14 m over it (lowest
at the foot of the slope), and PX4's own height over the ground is never
more than 0.26 m from the truth.

Both are set up to be flown from the sticks: acro mode, armed by the arm
switch, no failsafes that take the sticks away, the frame type that matches
the airframe (PX4 is given the rotors' positions outright), and rate gains
worked out for it from the ones that fly the racer cleanly; their stock tunes
shake an airframe that small and strong. ArduPilot's settings are written to
`polot.parm` in a folder for each airframe under Godot's user data
(`ardupilot/<name>/`) on first run and can be edited there; PX4's are given
on every start (`settings_for` in `crates/runtime/src/px4.rs`).

- ArduPilot keeps the motors still for two seconds after arming, and takes
  about ten seconds after starting before it will arm. Mid-stick throttle is
  a hover, as ArduPilot has it.
- PX4 can take up to half a minute after starting before it will arm, while
  its estimator settles.
- A ground station on this computer (QGroundControl, Mission Planner) finds
  either by itself on UDP 14550.
- A reset carries the quad back to the start with the firmware still running;
  its position estimate takes a moment to catch up, which acro does not use.

### GPS: ideal or realistic

The GPS the firmware gets is a choice on the start screen (under the flight
controller), or `--gps=ideal` / `--gps=realistic` on the command line, and
is kept with the other settings. F7 switches between the two in flight,
without starting the flight or the firmware again (the switch lasts for
that flight only); the radio says which is on.

- **Ideal** (the default) is the true position and velocity ten times a
  second, a 3D fix on 12 satellites said to be good to 30 cm. It is what
  POLOT always gave; a mission flown with it tracks better than any real
  craft would.
- **Realistic** is a receiver of the u-blox M8/M9/M10 kind drones carry
  (`crates/core/src/gps.rs`, which gives its sources): in open sky its
  position wanders slowly by about 1.4 m (CEP, 50 %) across and 2 m up,
  its velocity is off by 5 cm/s, and each fix arrives 120 ms late, ten a
  second. It sees 18 satellites spread over the sky, and a ray is cast to
  each of them through the map's solids: under a roof, in a tunnel or
  between tall walls it loses them, its accuracy worsens with the geometry
  of those left (the dilution of precision), with fewer than four or five
  the fix drops to 2D and then to none, and out in the open again it uses
  a satellite after a second and has its fix back a second after that, at
  first three times less accurate. Near walls an extra multipath error of
  up to 3 m comes and goes. The fix, the satellites and the accuracy it
  reports go with what it is doing; the flight readout (U) shows them. The
  same flight gives the same errors every time.

PX4 gets all of it in its `HIL_GPS`, a lost fix as fix type 0. Flown at
4 m/s under a roof 10 m up (the test below), the fix went 4 m in, PX4's
estimator flew on its inertial sensors for 5 s and then had no position
across; out again, the fix was back 2 s later and PX4's position 2 s
after that.

ArduPilot makes its GPS itself from the position it is sent, and its JSON
interface has no field for a fix or satellites. It gets:

- the wander, the multipath and the worse accuracy across, added to the
  position it is sent (not up: its barometer reads the same height);
- the fix lost under cover (a 2D fix counts as none: its simulated
  receiver has only a fix or none), the satellites and the accuracy, as its
  `SIM_GPS1_ENABLE`, `SIM_GPS1_NUMSATS` and `SIM_GPS1_ACC` set while it
  flies, over a MAVLink link of POLOT's own (its SERIAL2, UDP 14562): its
  simulated u-blox then says "no fix" as a real one would;
- velocity noise (`SIM_GPS1_VERR`) and a slow height error, which is
  ArduPilot's own: a sine wave of 2 m every 12.6 s (`SIM_GPS1_NOISE`),
  not the receiver's wander. Its own latency (100 ms) and rate (5 Hz)
  stay.

Under the same roof ArduPilot said "no fix" half a second after the fix
went, its EKF lost its position 7 s later, and found it again 16 s after
the fix came back. (Its simulated receiver reports a fix as RTK fixed,
type 6.)

With the realistic GPS the Citadel's mission is no longer flyable as
planned, which is what a real craft would find. The hexacopter took off in
the court before the barbican on 15 satellites, flew at 1.7 m instead of
the 4 m planned (PX4 takes its height from the GPS) and 1.2 m to the side
on average (2 m at most; 0.01 m with
the ideal GPS), lost its fix 33 m from the start in the barbican's
tunnel and was landed there by PX4. Started in the street behind the main
gate it saw 7 satellites, an accuracy of 5.8 m, and PX4 would not arm (it
wants 3 m).

ArduPilot keeps a parameter it is sent; a flight with the ideal GPS after a
realistic one sets these back to ArduPilot's own values, and so does F7
going back to the ideal GPS in flight.

Switched in flight (F7) the position the firmware is given moves by the
receiver's error, a metre or two, at once: the realistic receiver is taken
to have been on all along, so its first fix comes 120 ms after the key with
a 3D fix, and on the way back the truth comes on the next step. Neither
firmware minded. Tried with the hexacopter holding its place on the flat
field, ideal, realistic for 30 s, ideal for 25 s and realistic again: PX4
(autonomy setup, position mode, 7.6 m up) said nothing, followed the
receiver's wander up to 2.4 m away from where it had been and came back
to within 5 cm 4 s after the switch back, its height steady (it takes it
from the barometer). ArduPilot (loiter, 21.6 m up) the same: no warning,
2.4 m at most, back to within 3 cm 6 s after the switch back, its height
within 0.1 m.

### Optical flow: holding a place without the GPS

Beside the rangefinder sits an optical flow sensor of the PMW3901 kind (a
Matek 3901-L0X, or the flow boards PX4 and ArduPilot fly with): a small
camera looking straight down that reports how far the ground's image has
moved, as an angle, 50 times a second (`crates/core/src/optical_flow.rs`).
Nothing is rendered: the flow is the sensor's velocity over the ground
across its line of sight divided by the distance to the surface along that
line (a ray cast into the map's solids, slanted when the craft banks), plus
the craft's own rotation, which a real one sees too and a flight
controller takes out again with its gyro. With it go the gyro integrated
over the same interval, the interval, the distance and a quality of 0 to
255. Its signs are PX4's and ArduPilot's (checked against PX4's EKF2 and
ArduPilot's own simulated sensor): moving forward reads as positive flow
about the right axis, moving right as negative flow about the forward axis.

Its limits, from data sheets and the two firmwares' documentation:

- 0.08 m to 10 m; full quality to 3 m, falling to a quarter at 10 m, none
  beyond or nearer;
- at most 7 rad/s of flow: faster, it saturates and says quality 0;
- 0.05 rad/s of noise at full quality, more as the quality falls, the same
  every run;
- what it looks at: the map says which surfaces are water (a mesh in the
  group `water`, or the metadata `water_level` on a node: the islands' sea,
  the valley's lake, the citadel's channels; seen, though not solid) and
  which are plain (metadata `surface` = `plain`; none yet), and everything
  else counts as textured. Water gives it a tenth of full quality at best,
  a plain floor a fifth;
- light: how bright the scene is, from the time of day (the sun's height
  and strength, `Daylight.light_level`): full by day and at golden hour,
  a fifth at dusk, none in the dark. Shade under a roof or in a tunnel is
  not counted.

Below a tenth of full quality it finds nothing to track and reports no
motion at all, as a real one does over still water or a blank floor: a
flight controller has to ignore such readings by their quality. The flight
readout (U) shows its quality and the flow it sees, under the rangefinder.

**PX4** gets it in every setup as `HIL_OPTICAL_FLOW`, at the
rangefinder's place (`EKF2_OF_POS_Z`) and with no added delay
(`EKF2_OF_DELAY` 0: it is integrated up to the moment it is sent). The
FPV setup does not fuse it (`EKF2_OF_CTRL` 0, though PX4's own default is
to): its hold goes by the GPS alone, as before. The autonomy setup fuses it,
with the sensor's limits (`AUTONOMY_FLOW_PARAMS` in `crates/runtime/src/px4.rs`:
`EKF2_OF_CTRL` 1, `EKF2_OF_QMIN` 40 so that water and darkness are not
taken, `SENS_FLOW_MINHGT` 0.08, `SENS_FLOW_MAXHGT` 8, `SENS_FLOW_MAXR` 7).
The GPS stays on beside it (`EKF2_GPS_CTRL` as PX4 has it). Where the GPS
fix goes, EKF2 goes on with the flow and the rangefinder: its velocity
stays known and its position across drifts only slowly (it still calls
it a position, `ESTIMATOR_STATUS` says so), so position mode
(and offboard position and velocity) keeps holding; with only the flow to
go on PX4 keeps under 8 m over the ground. Without the flow, EKF2 flies on
its inertial sensors for 5 s, then has no position, and PX4 drops from
position mode to altitude mode: the sticks then set the attitude, and the
craft goes where the wind takes it.

The test `px4_holds_its_place_on_optical_flow_without_gps` flies the
hexacopter in the autonomy setup with the realistic GPS, in a wind of 2 m/s,
4 m up in position mode, north under a roof 10 m up to 30 m past its
edge, where the fix has gone, and lets go of the sticks for 30 s. With the
flow it stayed in position mode, its estimate kept a position all along,
and it was never more than 0.35 m from where it stopped (0.19 m at the
end). With `EKF2_OF_CTRL=0` PX4 was already in altitude mode before it got
there, and the craft drifted with the wind, 10 m in 5 s, out from under the
roof 40 m later, where the fix came back and PX4 took position mode again.

**ArduPilot**'s JSON interface has no field for a flow sensor, and its own
simulated one (`SIM_FLOW_*`) works from ArduPilot's idea of flat ground
under it, knowing nothing of the map. So POLOT sends the sensor as a MAVLink
flow sensor would, `OPTICAL_FLOW` messages (rates, quality, distance) over
the link it already keeps to ArduPilot's SERIAL2 for the GPS, and sets
`FLOW_TYPE 5` and `FLOW_POS_Z` in `polot.parm` (added to an older one on
the next start). ArduPilot reads it, logs it and passes it on to a ground
station (the rangefinder test checks it reports our quality), and its
FLOWHOLD mode flies by it; its EKF3 still navigates by the GPS. To have it
use the flow too, set `EK3_SRC2_VELXY 5` (and `EK3_SRC2_POSXY 0`) and either
`EK3_SRC_OPTIONS 1` to fuse both sets' velocities at once, or a switch to
change source set (`RCx_OPTION 90`). Not flown that way yet.

### Armed, as the firmware has it

The readout's first line says whether the flight controller itself has
armed, not where your arm switch is: a firmware may refuse to arm, and a
ground station may arm it with the switch off. Where the two agree it reads
`ARMED` or `DISARMED`; where they do not, `DISARMED (switch on), PX4 says:
Arming denied: ...` or `ARMED by PX4 (switch off)`. After it comes the
firmware's own flight mode (`PX4 MISSION`, `ArduPilot LOITER`,
`Betaflight ANGLE`). The drawn flight displays show armed the same way.

- PX4 says whether it is armed with every motor output; its mode and its
  warnings come from the MAVLink link it keeps for a gimbal, which sends to
  UDP 13280. Ports 14550 and 14540 stay free for QGroundControl and offboard
  programs.
- ArduPilot gets a second MAVLink link (its SERIAL1) to UDP 14570, on which
  it is heard once a second: armed and the mode may lag by that much.
- Betaflight is asked ten times a second over MSP on its second serial port,
  TCP 5762 (set up on the next start; 5761 stays the configurator's). When
  it will not arm, its arming disable flags are named: `THROTTLE`,
  `BOOTGRACE`, `ARM_SWITCH` and so on.
- PX4 and ArduPilot also say which waypoint of a mission they are flying
  to, for the flight director (see Flight displays).
- The built-in controller arms whenever the switch does.

Until a firmware has said anything (PX4 while it starts), the switch stands
for it. The flying school's steps still go by the switch.

## Layout

| Path | What |
| --- | --- |
| `crates/core` | Flight model (rigid body, motors, drag), collision world and contact response, the `FlightController` trait and the built-in controller. Depends only on `glam` and `parry3d`. |
| `crates/runtime` | Real-time loop, stick input (a USB radio or gamepad, or a radio receiver behind a flight controller's USB port), and the bridges to Betaflight, ArduPilot and PX4. |
| `crates/godot` | GDExtension exposing a `Drone` node. |
| `godot/` | Godot project: start screen (`menu.gd`), map loading, cameras and keys (`main.gd`), flight displays (`osd.gd`), lap timing (`race.gd`), radio (`radio.gd`). Maps are in `godot/maps/`. |
| `docs/STATUS.md` | What state everything is in: what was checked and how, caveats, things to remember. |
| `patches/`, `scripts/` | Betaflight patch, and the build scripts of the three firmwares. |

Coordinates follow Godot everywhere: X right, Y up, -Z forward.

## Build and run

You need git, Rust (any recent stable, via [rustup](https://rustup.rs)) and
Godot 4.6 or newer, the standard build (not .NET). Checked with Rust 1.99 and
Godot 4.7.2 on Linux.

```sh
git clone https://github.com/koziserek/POLOT.git
cd POLOT

# Build the flight core and the Godot extension
cargo build

# One-off: let Godot import the citadel model
godot --headless --path godot --import

# Fly
godot --path godot                                        # start screen
godot --path godot -- --map=res://maps/valley.tscn        # valley
godot --path godot -- --map=res://maps/citadel.tscn       # citadel
godot --path godot -- --map=res://maps/citadel_race.tscn  # citadel with its own race lap
godot --path godot -- --map=res://maps/flat.tscn --track=slalom --gates=standard,virtual
godot --path godot -- --map=res://maps/citadel_fancy.tscn # citadel, photographed surfaces
godot --path godot -- --map=res://maps/flat.tscn          # flat test field
```

On NixOS without Godot installed, prefix the `godot` commands with
`nix shell nixpkgs#godot -c`.

### NixOS, and Nix anywhere

The repository is a flake. Without installing anything:

    nix run github:koziserek/POLOT                # the game, built-in flight controller
    nix run github:koziserek/POLOT#firmware       # once: build Betaflight, ArduPilot and PX4
    nix run github:koziserek/POLOT#full           # the game with every flight controller

Arguments after `--` go to the game, as with `run.sh`:
`nix run github:koziserek/POLOT -- --map=res://maps/islands.tscn --drone=whoop`.

`polot` (the default package) is an ordinary Nix build: the library, and
the Godot project with everything imported, run by nixpkgs' Godot. It has
the game's own maps; the Bistro and the scenery packs from Fab are not in
the repository and so not in it. The radio plays the repository's `Music/`,
which is in the package; `POLOT_MUSIC` points it at a folder of your own. It brings GStreamer along, so `--video` works
without setting anything up.

`polot-full` adds two commands. `polot-firmware` builds the firmwares
(Betaflight, ArduPilot, PX4 and Rotorflight) as
`scripts/build-*.sh` do, into `~/.local/share/polot/third_party`: this is
not a Nix build, because ArduPilot's and PX4's build systems fetch their
submodules and Python packages themselves (some 3 GB, and a good while).
Name the ones wanted to build fewer: `polot-firmware betaflight`.
`polot-full` starts the game looking for them there.

To install on NixOS, in a flake-based configuration:

```nix
{
  inputs.polot.url = "github:koziserek/POLOT";

  # ... and in a module, with `inputs` passed to it:
  environment.systemPackages = [ inputs.polot.packages.x86_64-linux.polot-full ];

  # Reading a gamepad or a radio directly needs the "input" group; a radio
  # receiver on a flight controller's USB port needs "dialout".
  users.users.yourname.extraGroups = [ "input" "dialout" ];

  # Lets the sim's loop run at real-time priority (see "Loop timing").
  security.pam.loginLimits = [
    { domain = "yourname"; type = "-"; item = "rtprio"; value = "20"; }
  ];
}
```

Log out and in again after changing groups or limits. `nix develop` gives a
shell with cargo, Godot and what `scripts/build-release.sh` needs.

### A build to hand out

    scripts/build-release.sh

first runs `scripts/check.sh` (tests, real Betaflight in process, every map
and craft started headless, the board scripts against pretend devices; some
six minutes; `--no-check` leaves it out), then

writes `dist/POLOT-linux/` and `dist/POLOT-linux.tar.gz`: the game as a
folder that runs on an x86-64 Linux with a Vulkan graphics card, without
Godot, Rust or this repository. In it are the game's own maps, the Bistro
if it has been fetched (which takes the build from 320 MB to nearly 1 GB),
the built-in flight controller, the music in `Music/` if there is any, and
a folder `credits/` naming what is other people's work. Not in it: the
scenery packs from Fab. The Bistro goes in without its sounds, one of which
may not be sold (`scripts/fetch-bistro.sh --silence` takes them out of a
level fetched earlier). The library is linked against
glibc 2.31 (with `cargo zigbuild`), so that it loads on systems older than
the one it was built on; the Steam Runtime "sniper" has that version.

The firmwares are not in it. The start screen shows a flight controller
that is not installed as such and does not offer it; a folder `firmware/`
beside the executable, holding what `third_party/build/` holds here, would
bring them back.

    scripts/build-release.sh --windows

writes `dist/POLOT-windows/` and `dist/POLOT-windows.zip`, the same game for
64-bit Windows 10 and 11, built here on Linux. The library is cross-compiled
by a Rust toolchain of its own that rustup fetches (1.97.1 with Windows'
standard library, so the one in use is left alone; on NixOS it is
installed again if the rustup it came with has since been collected), with
zig as the MinGW linker. Terrain3D's Windows library is built by
`scripts/build-terrain3d.sh --windows`, with MinGW's GCC. The export uses
Godot's own Windows template. Both libraries need only what Windows itself
has. The Bistro is left out of it (0.8 GB), to keep the download under
GitHub's 2 GiB for one file. On Windows only the built-in flight controller flies (the firmwares
are Linux programs), gamepads and radios are read through Godot rather
than straight from the system (see "Stick input"), and the sim loop runs
without real-time priority. It has been run under Wine (Vulkan on the
RTX 5090, Citadel v2 by day and by night at 150 to 165 fps at 1920x1080,
Terrain3D drawn) and **never on Windows itself**: its maker has no Windows
computer, and reports are welcome. The program is not
signed, so Windows warns before running it the first time.

    scripts/build-release.sh --macos

writes `dist/POLOT-macos/POLOT.app` and `dist/POLOT-macos.zip`, for Macs
with Apple Silicon and macOS 13 or later (MetalFX needs it), also built here on Linux. The
flake's `macos` shell brings Rust with macOS' standard library, zig as the
linker, a macOS SDK (from a mirror of Apple's, whose licence is Apple's;
`POLOT_MACOS_SDK` names another copy) and `rcodesign`. Terrain3D's Mac
library is the plugin's own (`scripts/build-terrain3d.sh --macos`). Godot
exports for Apple Silicon only with every texture imported again as ASTC;
these Macs read the desktop formats as well, so the export is made as for
an Intel Mac, with Godot's program for both kinds of Mac in it. The app is
signed ad hoc, without Apple's certificate: macOS blocks a downloaded copy
until it is allowed in System Settings, Privacy & Security. The built-in
flight controller flies, and Betaflight on a board of your own; the Bistro
is left out. It has been
run on an M3 MacBook Air, with a radio as a USB joystick and with Betaflight
on a board (hardware in the loop).

`-- --shot=FILE [--shot-after=SECONDS]` on any build saves what the screen
shows after that long (10 s by default) and quits: a build handed out
cannot run scripts given on the command line (Godot's templates refuse
them), so this is how a build is seen to work, e.g. under Wine:
`wine POLOT.exe -- --map=res://maps/citadel_v2.tscn --shot=Z:/tmp/c.png --shot-after=40`.

### Terrain3D

[Terrain3D](https://github.com/TokisanGames/Terrain3D) (MIT) is a terrain
plugin for Godot: a height map in regions of up to 2048 m, sculpted and
painted in the editor, drawn as one mesh that is finer near the camera. It
is not in the repository; one command fetches release 1.1.0 (for Godot 4.5
to 4.8) and builds it, debug and release, into `godot/addons/terrain_3d/`:

    scripts/build-terrain3d.sh

It needs git and Nix (for scons and zig) and takes about 6 minutes the first
time, seconds after that. With `--windows` it builds the release library
for Windows instead, beside these (MinGW's GCC, about 2 minutes: built by
zig the library loads on Windows but godot-cpp's engine classes go
unregistered in it, and no terrain is drawn). `run.sh` runs it once by itself when the plugin
is missing and Nix is there, and `scripts/build-release.sh` puts the plugin
in the build handed out, with its licence under `credits/`. zig compiles it
against glibc 2.31, as `cargo zigbuild` does our library, so the same build
serves the editor and the build handed out. In the editor, turn the plugin
on under Project Settings, Plugins, to get its sculpting tools. The Nix
package (`nix run`) does not have it yet: Citadel v2 is drawn there
without its terrain.

The drone does not collide with Godot's physics, so it does not feel
Terrain3D's own collision (turn it off: `collision_mode` Disabled). A map
hands it the terrain's heights instead: the metadata
`collision_heightfields` on a node, an Array of {heights, cols, rows,
spacing, origin}, one per region, which `_add_colliders` gives to
`Drone.add_heightfield_collider` (a parry3d height field, split along the
same diagonals as Terrain3D draws, NaN for holes); see
`maps/citadel_v2/terrain/terrain.gd`. A height map has one height per
point: overhangs, sheer faces and tunnels stay meshes laid over it, with
holes in the terrain where they go in.

### Real Betaflight (optional)

Needs make, gcc, python3 and openssl; on NixOS the script fetches them itself.
The first build takes a few minutes.

```sh
scripts/build-betaflight.sh
godot --path godot -- --map=res://maps/valley.tscn --fc=betaflight
```

Without this the sim flies with the built-in controller. See "Flight
controllers" above.

Both builds (the SITL process and the in-process library) get the sim's
GPS and barometer through Betaflight's virtual ones: the GPS's place on the
globe (the map's origin near Zurich, as for PX4 and ArduPilot) and
velocity, ideal or realistic (F7; with no fix, none, and Betaflight's goes
stale), and the barometer's height above sea level, never quite still.
`feature GPS` is among the sim's own settings. Betaflight's virtual GPS
always says 12 satellites, whatever the realistic receiver has.

### Stick input

On Linux the sim reads a gamepad or USB radio directly, which needs read
access to `/dev/input`. If the HUD says "keyboard" with a stick plugged in, add
yourself to the `input` group and log in again:

```sh
sudo usermod -aG input $USER
```

On NixOS, add `"input"` to your user's `extraGroups` instead.

Elsewhere (Windows, macOS) the game passes on Godot's own joystick input every
frame (`Settings.feed_joypads`, `Drone.feed_joystick`,
`crates/runtime/src/host_input.rs`), mapped the same way: a joystick Godot
does not know as a gamepad, or one named like a radio, is taken as a radio
with its channels as AETR and arming on the channel its layout has (Radio switches on the
start screen: 9, the Boxer's SE, or 5 with the usual one); a gamepad flies mode 2
with A to arm and B to reset; and a mapping of the pilot's own works as on
Linux. The radio's receiver over a flight controller's USB port works there
through a hardware-in-the-loop board only (below). The sticks reach the sim once a frame rather than as each report
arrives.

### The radio without its cable

A flight controller running Betaflight, plugged in by USB with an
ExpressLRS or Crossfire receiver on it, serves as the radio's receiver for
the sim (`crates/runtime/src/crsf_input.rs`). The sim finds the board under
`/dev/serial/by-id`, asks its command line which UART the receiver is on,
and gives the command `serialpassthrough`, which joins that UART to the USB
port until the board is next powered up. Then it reads the receiver's own
CRSF stream: channels in AETR order at the receiver's full 11 bits and at
the radio link's packet rate, channel 5 to arm (9 with the Boxer's layout
chosen). When the link is lost for
0.3 s the sticks go to failsafe, as when a cable is pulled.

- Nothing is saved on the board. Unplug it and plug it in again to get
  Betaflight back, for the configurator say.
- While it is bridging, the board is in its command line and will not arm.
- It needs read and write access to the serial port: the `dialout` group.
- The receiver has to be powered from USB (on most boards it is) and bound
  to the radio, and the radio has to be on with that model chosen, sending
  by radio and not as a USB joystick.
- A receiver that has never been bound to the radio: start once with
  `POLOT_RECEIVER_BIND=1`. The sim then tells the receiver to go into
  bind mode (an ExpressLRS receiver blinks twice, pauses, and so on); choose
  Bind in the radio's ExpressLRS script. It is remembered from then on.
- An ExpressLRS receiver that finds no radio within a minute of power-up
  goes into its Wi-Fi mode (its LED blinks fast) and is then deaf to the
  bridge and to the bind command. Switch the radio on first, or unplug the
  board and plug it in again.
- `POLOT_RECEIVER=off` leaves every board alone;
  `POLOT_RECEIVER=/dev/ttyACM1` names the port.

The HUD names it "radio receiver over USB bridge" with the link quality.

**A board with the hardware-in-the-loop firmware**
([Betaflight on your own flight controller](#betaflight-on-your-own-flight-controller-hardware-in-the-loop))
does either, by turns: with "Betaflight on your flight controller" chosen it
flies the craft; with any other flight controller chosen it is only the
radio's receiver. Nothing has to be flashed, set or unplugged to change
over. As a receiver it needs no `serialpassthrough`: the sim asks it for its
channels 500 times a second with frames that also keep it from arming, so
any receiver Betaflight reads will do, on a serial port or not. The sticks
come at a microsecond's resolution, the switches at four. When the board
says that it has lost the radio, the craft disarms.

- On **Linux** it is found by itself, as above.
- On a **Mac** and on **Windows** choose "Radio receiver on a flight
  controller's USB port" under Controller map: the system does not say which
  port is a flight controller's, so none is tried until then, or until the
  board has flown the craft (the game says so if it finds no radio).
- It needs the firmware of 0.9.1 or later, and one program at a time can
  have the port: close Configurator.
- Tested against a board played by a test, not yet with a real one.

### Flight modes

The `/` key goes round four ways of taking the sticks; the readout names the
one in use when it is not acro.

| Mode | Built-in | Betaflight SITL | ArduPilot | PX4 |
| --- | --- | --- | --- | --- |
| Acro | rates | acro | acro | acro |
| View only | hovers | angle, height held by the sim | loiter | hold |
| Angle | the stick sets the bank, centred is level | angle | stabilize | stabilized |
| Horizon | level round the centre, rates at the ends of the stick | horizon | stabilize | stabilized |

In **view only** nothing of the sticks is passed on but the arm switch: the
craft keeps its place, and ArduPilot or PX4 waits there for a ground
station (a mode chosen from the ground station stands, because the
firmware takes a mode from the radio only when its switch moves). It is how
a mission is watched, see below. The firmwares are told the mode on a radio
channel: Betaflight on AUX2 (angle and horizon are added to its saved
configuration on the next start, over whatever is there), ArduPilot on
channel 5 and PX4 on channel 6. Planes have acro and view only. On the start screen a
flight controller that does not fly the drone chosen is greyed out
(Betaflight flies the small quads only: racer, 2.5", 3", 7" and the whoops). Not in the
flying school, which sets its own help.

### Missions with QGroundControl

PX4 in POLOT flies missions planned in
[QGroundControl](https://qgroundcontrol.com) (on NixOS
`nix run nixpkgs#qgroundcontrol`). Start POLOT with PX4 (`--fc=px4-sitl`,
or F2), press `/` once for view only, and QGroundControl finds the craft by
itself. What it needs beyond that is a map to plan on, since the places are
not on the globe: POLOT puts a map's origin near Zurich (47.397742 N,
8.545594 E, 488 m), with the map's x to the east and its z to the south.

```sh
scripts/qgc-map.sh          # draws the Citadel from above, 10 cm to the pixel, and cuts 14 500 tiles
scripts/qgc-map.sh serve    # serves them on http://localhost:8123
```

In QGroundControl choose the map provider `CustomURL` with the type `Custom`
(Application Settings, General in 4.4, Maps in 5), and give the map server
as `http://localhost:8123/{z}/{x}/{y}.png` (in 4.4 under Offline Maps,
Options, "Custom Map URL"; in 5 on the Maps page). The Citadel is then the
map of the Plan and Fly views, at every zoom, and waypoints are placed on
its streets by hand. QGroundControl keeps the tiles it has fetched: after
drawing the map anew, delete its default tile set under Offline Maps. The
tiles are drawn from the map as it is on this computer and stay in `dist/`.

`missions/citadel-gates.plan` is a mission made this way round: from the
spawn point before the barbican, through the barbican and the main gate,
round each tier's street, through the keel, up each ramp and through the
gates of tiers 2 to 6, into the keel's tunnel on tier 6 and up the sloping
tunnel that is the seventh gate, to land in the court of the fountain. It
keeps 4 m over the ground all the way (heights in the plan are over the
take-off point, so they rise with the city to 217 m), at 4 m/s, in 392
items over 2.7 km. Open it in the Plan view, upload, and start it from the
Fly view; the hexacopter (`--drone=hexa`) has the battery for it.

PX4 only asks to be disarmed, and in a mission refuses until it has found
for itself that it has landed; left armed on the ground it winds itself up
and drags the craft away. So POLOT uses its kill switch (channel 7), which
stops the motors whatever PX4 thinks and disarms after five seconds: when
your arm switch goes off, in any mode and in the air too, and in view only
two seconds after the craft has come to rest from a flight. After that,
with your switch still on, switch it off and on to arm again.

`missions/citadel-gates-fast.plan` is the same way at 10 m/s, in 149
items: under nine minutes from take-off to landing. Its waypoints lie far
apart wherever there is room overhead, so on the ramps it flies up to some
metres higher than 4 m (PX4 climbs to a waypoint's height at once, not
along the leg), it cuts the streets' curves within 3 m, and it slows to
2.5 m/s for the sloping tunnel. It strays up to 2 m to the side where the
slow one keeps within 1.3.

The way was laid from a few points given by hand
(`scripts/qgc/citadel-gates.route`) by `scripts/qgc/route.gd`, which finds
the ground under every 3 m of it, steps aside from what stands in the
street and checks the result against the map's solids (`SPARSE=1` for the
fast one); `scripts/qgc/plan.py` writes the plan, and
`scripts/qgc/fly_plan.py` uploads and starts one without a ground station.
Any other map is drawn by `scripts/qgc/overhead.gd` and cut by
`scripts/qgc/tiles.py` likewise.

Three things about PX4 that a plan made by hand runs into:

- **Level ground wants one height exactly.** Where a waypoint and the next
  differ in height at all, PX4 lets itself arrive at up to its full climb
  rate, and see-saws about the waypoint: a plan that followed every dip of
  the paving swung between 3 and 8 m. `plan.py` gives every point within
  half a metre of the last one's height that height. In QGroundControl,
  type the same altitude for the waypoints of one street.
- **It climbs to a waypoint's height at once**, not along the leg: under a
  roof, waypoints on a slope lie close together.
- **A higher climb limit is not faster.** At 15 m/s (`MPC_Z_V_AUTO_UP`) it
  shot 15 m over the head of every ramp and came back down for the
  waypoint; PX4's own 3 m/s stays.

PX4 is given each airframe's hover throttle and counts a waypoint's height
as reached within 3 m (`settings_for`); `POLOT_PX4_SET=NAME=value,...`
gives it anything else for a try. PX4 keeps a parameter it was once given
until it is given another.

### PX4 for autonomy: offboard programs

The PX4 above is set up to be flown from the sticks: every mode is acro or
hold, and nothing lands, returns or disarms it by itself. For a program that
flies the craft (a companion computer's, MAVSDK, MAVROS, pymavlink) or for
missions with failsafes as on a real craft, choose **PX4 SITL, autonomy
setup** on the start screen, or start with `--fc=px4-autonomy`. It is PX4
much as it comes; only what differs from stock, or matters, is set
(`AUTONOMY_PARAMS` in `crates/runtime/src/px4.rs`), on top of the same
airframe geometry, gains and hover throttle as the FPV setup. It keeps its
saved parameters apart from the FPV setup's (`px4/<drone>-autonomy/` under
Godot's user data), so neither leaks into the other. Multirotors and the
helicopter (see [The helicopter](#the-helicopter)), not the planes.

The `/` key steps the radio's six-way mode switch (channel 6) through four
positions, each safe to pass through; the other two are for ground stations
and programs:

| Switch | Mode | `/` key |
| --- | --- | --- |
| 1 | Position: centred sticks hold the place | acro |
| 2 | Hold | view only |
| 3 | Mission | (ground station) |
| 4 | Altitude | angle |
| 5 | Offboard | (program) |
| 6 | Stabilized | horizon |

A program connects as to any PX4 SITL: PX4 sends to UDP **14540** on this
computer and listens on the port it sends from (14580), so a program binds
14540 (`udpin:127.0.0.1:14540` in pymavlink, `udp://:14540` in MAVSDK).
QGroundControl stays on 14550 alongside. The usual way: press `/` once for
view only (your sticks are no longer passed on, so they cannot override the
program), stream setpoints at 10 Hz or more, switch PX4 to offboard
(`MAV_CMD_DO_SET_MODE` 1, 6) and arm it (`MAV_CMD_COMPONENT_ARM_DISARM`);
the arm switch can stay off. PX4 takes a mode from the switch only when it
moves, so the program's mode stands. Position, velocity
(`SET_POSITION_TARGET_LOCAL_NED`, local NED from where it was switched on)
and attitude with thrust (`SET_ATTITUDE_TARGET`) all fly. To take over, press
`/` until position (acro), or move the sticks quickly in angle or position:
PX4 hands the craft to the sticks (`MAN_OVERRIDE_SPD`).

What it does by itself:

| When | It | Set by |
| --- | --- | --- |
| Offboard setpoints stop for 1 s | holds where it is, at once; back in offboard by itself when they come again (unless another mode was chosen meanwhile) | `COM_OF_LOSS_T`, `COM_OBL_RC_ACT` |
| The radio is lost for 0.5 s, in any mode | holds for 5 s, then returns home, lands and disarms | `COM_RC_LOSS_T`, `COM_FAIL_ACT_T`, `NAV_RCL_ACT` |
| A ground station (or a program that says it is one) heard and then silent for 10 s, armed | returns | `COM_DL_LOSS_T`, `NAV_DLL_ACT` |
| The battery is critical / an emergency | returns / lands | `COM_LOW_BAT_ACT` |
| It has landed | disarms 2 s later | `COM_DISARM_LAND` |
| Armed and not taken off within 10 s | disarms | `COM_DISARM_PRFLT` |

Returning flies straight home at 30 m over it (or at its height, if higher;
lower within a cone of 45 degrees over home), descends to 10 m and lands
(`RTL_*`). 30 m is meant to be over the trees and houses; in a tunnel or
under a roof it returns as blindly as a real one would. There is no
geofence. The battery is PX4's own simulated one, not the sim's, and in
SITL it never runs below half (`SIM_BAT_MIN_PCT`), so the battery failsafe
is set but does not fire; `POLOT_PX4_SET=SIM_BAT_MIN_PCT=5` should let it
(not tried).

Your arm switch going off still stops the motors at once, in any mode and
whoever armed the craft, with PX4's kill switch (see above). Armed by a
program with your switch off, switch it on and off. After PX4 has disarmed
by itself (a landing), your switch going off holds nothing, so a program can
arm again straight away.

`crates/runtime/tests/px4_offboard.rs` is such a program, as a test; it
needs nothing running on 14540:

```sh
cargo test --release -p polot-runtime --test px4_offboard -- --ignored --nocapture --test-threads=1
```

It flies the hexacopter (`OFFBOARD_FRAME`) through position, velocity and
attitude setpoints, cuts the setpoints and then the radio and checks what
PX4 does and how soon, and flies a circle for three minutes
(`OFFBOARD_MINUTES`), lands by command and checks the disarm and the arm
switch. On a quiet machine: positions held within 0.1 m, velocities within
0.22 m/s, attitudes within 0.2 degrees; hold 1.1 s after the setpoints
stopped and offboard again 0.05 s after they came back; hold 0.7 s after the
radio went, return at 5.7 s, landed at home and disarmed at 20 s; the
circle followed 0.63 m off (rms, the lag of PX4's path following), 0.71 at
most, for three minutes; disarmed 3.3 s after touching down; motors stopped
30 ms after the arm switch went off. With other builds loading the machine
it flies less tidily, and may miss a bound.

### Video to QGroundControl

POLOT can send the on-board camera's picture to a ground station the way a
digital FPV system (DJI O3, Walksnail and the like) sends it to goggles:
1280x720 at 30 frames a second, H.264 in RTP over UDP to 127.0.0.1:5600,
what QGroundControl and PX4's Gazebo simulations use. Turn it on on the
start screen ("Video to QGroundControl"), or start with
`--video=udp://host:port` (`--video` alone is 127.0.0.1:5600,
`--video=off` none). It is off unless asked for.

In QGroundControl: Application Settings, General, Video: Source "UDP h.264
Video Stream", UDP port 5600. The Fly view then shows it. Without a ground
station:

```sh
gst-launch-1.0 udpsrc port=5600 caps="application/x-rtp,media=video,clock-rate=90000,encoding-name=H264,payload=96" \
  ! rtpjitterbuffer latency=50 ! rtph264depay ! avdec_h264 ! videoconvert ! autovideosink sync=false
```

or `ffplay -fflags nobuffer -protocol_whitelist file,udp,rtp stream.sdp`
with an SDP file saying `m=video 5600 RTP/AVP 96`, `a=rtpmap:96 H264/90000`
and `c=IN IP4 127.0.0.1`.

The picture comes from a camera of its own that follows the on-board one
(its tilt, field of view and gimbal), whatever the window shows, and is
read back from the graphics card without waiting for it. Each frame's RTP
timestamp is the sim time it shows. The encoding is GStreamer's
(`gst-launch-1.0` with its base and good plugins, and x264enc from
gst-plugins-ugly or else openh264enc from gst-plugins-bad), run as a
separate program, so the game
does not need it unless the video is on; if it is not found the flight
readout (U) says so and the flight goes on. On NixOS:

```sh
nix shell nixpkgs#gst_all_1.gstreamer nixpkgs#gst_all_1.gst-plugins-base nixpkgs#gst_all_1.gst-plugins-good \
  nixpkgs#gst_all_1.gst-plugins-bad nixpkgs#gst_all_1.gst-plugins-ugly nixpkgs#gst_all_1.gst-libav
# nix shell sets no plugin path: give GStreamer its plugins, e.g.
export GST_PLUGIN_PATH_1_0=$(for p in base good bad ugly; do printf %s: "$(nix build --no-link --print-out-paths nixpkgs#gst_all_1.gst-plugins-$p)/lib/gstreamer-1.0"; done)
```

The link between the craft and the home point (the spawn point, where the
pilot stands with the goggles' antenna 1.5 m up) is worked out 20 times a
second (`crates/core/src/video_link.rs`): 27 dBm into 2 dBi antennas at
5.8 GHz, free-space loss, the ground's reflection cancelling the direct ray
once the craft is low and far, 12 dB for every solid surface the line of
sight passes through (a wall about 24 dB; what the quad collides with is
what blocks it), and 2 dB of slow fading. What the signal leaves over the
receiver's sensitivity (-95 dBm) sets:

- the encoder's bitrate, 25, 15, 8, 4, 2 or 1 Mbit/s (down at once, up one
  step after 2 s with 2 dB to spare), so a poor link is really blocky;
- lost packets, none above 8 dB, then rising to 30 % in runs: the ground
  station's decoder smears and greys out what it misses until the next
  keyframe (one a second);
- below the sensitivity nothing is sent and the picture freezes; with 2 dB
  back for 0.8 s the receiver locks on again and the picture restarts from
  a keyframe;
- 5 ms of latency over the air on a clean link, up to 45 ms at the edge.

In the open at 50 m up that is 25 Mbit/s to about 800 m, a few Mbit/s at
2 to 4 km, and lost at about 6.5 km; behind a wall the bitrate drops, behind
a building (two walls, 24 dB) the picture is gone beyond about 400 m, and in
a tunnel at once. Low down it reaches less: 2 km at 2 m up, where the
ground's reflection cancels the signal.

That is what the makers give for such systems with their stock antennas in
the open: DJI's O3 air unit 10 km at the power the FCC allows (under 33 dBm
radiated) and 2 km at Europe's (under 14 dBm), Walksnail's Avatar HD 4 km
(from their spec sheets). Through buildings all of them do far worse. Other
radios are a choice on the start screen (under the video), or
`--video-range=` on the command line; each is a transmit power and antennas
in the same budget, not a distance cut off, so a wall costs all of them the
same:

| `--video-range=` | Radios | Lost in the open, 50 m up | 2 m up |
| --- | --- | --- | --- |
| `low` | 25 mW (14 dBm), stock 2 dBi antennas: Europe's limit | 1.5 km | 1 km |
| `stock` (the default) | 500 mW (27 dBm), stock 2 dBi antennas | 6.5 km | 2 km |
| `long` | 1 W (30 dBm), and a 10 dBi patch aimed at the craft from the ground | 20 km | 4 km |

The long range setup is what Walksnail's 2 W Avatar GT is sold for (20 km).

**F6** switches the link's realism off and on in flight: off, the link is
ideal, full bitrate, nothing lost and 5 ms of latency, however far and
whatever is in the way; on (the default, every flight starts with it), the
budget above. The radio says which. Only the video link is simulated: the
pilot's control link (the sticks to the flight controller) is not, it
reaches everywhere.

The flight displays show the link while the video is on: signal bars (five
with the 18 dB the full bitrate needs, one in the last 3 dB), the bitrate
and the signal in dBm, VIDEO LOST and REACQUIRING when it goes (see Flight
displays). The flight readout (U) says it in words, e.g.
`video 720p30 8 Mbit/s, signal -84 dBm, 2.1% lost`.

What it costs: drawing the world a second time at 720p, 30 times a
second. In a 4K window on the Citadel that took the game from 18.8 to
21.6 ms a frame (53 to 46 fps). A picture is back from the graphics card
two or three frames after it was drawn (about 50 ms at 46 fps), and
encoded and sent about 17 ms after that on a clean link (5 of them the
air's), 45 to 55 ms at the edge of the range: it is a preview to watch,
not to fly by.

## Controls

| | Gamepad (mode 2) | Radio over USB | Keyboard (no stick device) |
| --- | --- | --- | --- |
| Throttle | left stick Y, bottom = 0 | channel 3 | W / S |
| Yaw | left stick X | channel 4 | A / D |
| Pitch / roll | right stick | channels 2 / 1 | arrow keys |
| Arm | A toggles | channel 9 high (Boxer layout) or 5 (usual), or the radio's first button | Space toggles |
| Reset | B | R key | R |
| Catapult (plane) | T key | T key | T |
| Music on / off, next station | M, N keys | M, N keys | M, N |
| Previous / next song | < and > keys | < and > keys | < and > |
| Music quieter / louder | [ and ] keys | [ and ] keys | [ and ] |
| Props quieter / louder | - and = keys | - and = keys | - and = |
| What every key does | F1 or ? | F1 or ? | F1 or ? |

The quad arms once the arm switch is on and throttle is below 10 %. Space
arms and disarms with a stick device too.
F2 switches flight controller, F3 shows the racing line (above), `.` marks the moment in the flight log (below), F6 switches the video link's realism (distance and walls fade it, or it is ideal; under Video to QGroundControl), F7 the GPS between realistic and ideal (under GPS), F8 the flight director (under Flight displays), / the flight mode (above), J and K tilt the camera down and up by 5
degrees (it starts at 25), H and L narrow and widen its field of view by 5
degrees (vertical, starts at 95), F switches a fisheye lens on and off, B the look
of a small camera (blur while turning and while flying fast and low, colour
fringes, dark corners, noise, exposure that follows the scene), G the gimbal view (the camera keeps level and the arrow keys aim it), E richer light (light bouncing between
surfaces and haze the sun shines through, at a cost in frame rate), V changes
the view (on board, chase, from the ground at the spawn point; in the chase
view drag with the left mouse button to look around the quad and use the
wheel for distance), P pauses, Enter restarts the race, U, I and O show and
hide the flight readout, the race readout and the settings lines, Y goes through the styles of flight readout, Z is turtle mode and X noclip (all three below), Shift+M turns the prop sound on and off. Esc pauses the flight and shows the list of keys with "confirm exit (Q)" over it: Q leaves (to the start screen, or out), Esc again carries on. F1 or ? puts the list of keys on the screen alone, with the readouts taken off until it is closed (the flight goes on underneath). On maps with several spawn points
(the citadel) the number keys jump between them.

## Two players

**Two players**, under Fly on the start screen, splits the screen side by
side: two pilots in one world, each with the drone chosen, the built-in
flight controller, a flight display, a race clock and a flight log of their
own. They start next to each other and see each other's craft, but fly
through one another. On the command line: `-- --two-players --map=...`.

Each player needs a gamepad or a radio; player 1's is chosen as in a flight
alone (Controller map), player 2 gets another, in its usual layout. Two of
the same make are told apart. A player without one has the keyboard (player
1, if neither has any). A controller unplugged disarms its craft; the other
flight goes on.

The keys act on one player, named at the bottom of their half; `Tab`
changes it. `Space` is always the keyboard pilot's. For both: `P` pause,
`Enter` restart the race, `E` richer light, `Esc` then `Q` leave, `F1` keys.

Trees, grass and hidden parts follow each player's own view. On Citadel v2
the ground's detail, and by night which lanterns are lit, still follow
player 1. Not in the flying school, and no video to QGroundControl.

## The flight log

Every flight begun from the start screen is written down, from its first
arming until the level is left, as a CSV file a spreadsheet or a plotting
tool opens: `flights/` in the game's user folder (on Linux
`~/.local/share/godot/app_userdata/POLOT/flights/`, on Windows
`%APPDATA%\Godot\app_userdata\POLOT\flights\`), named by date, map and
drone. Another flight controller chosen after the craft has armed goes on
in a file of its own (`-2`, `-3`...). A row every 10 ms
(`crates/runtime/src/flight_log.rs`), written by a thread of its own so
that the sim never waits for the disk: time, armed, flight mode, the
sticks, position (east, north, up from the map's origin), height over the
ground, speed and velocity, bank, pitch and heading, rates of turn, each
motor's command and speed, the battery, the GPS's fix, satellites and
position, whether on the ground, the mark, and which flight controller flew
the craft. Some 90 MB an hour of
flying; nothing is deleted.

**`.` (full stop) marks a moment**: its row has the mark's number (1, 2, 3...) in its
column, every other row 0, and the file is written out to the disk
at once. The first mark says on screen where the file is.

## Text size

`(` and `)` make the start screen, and the text written over the flight,
smaller and larger in steps of an eighth, from 75 % to 300 %; the size is
kept for next time. Until it is first changed it follows the screen: 200 %
on a 4K screen. On the start screen everything grows and the picture in the
middle gives way; in flight only the race and settings lines, the flying
school's lessons, the radio's line and the help grow, never the flight
display. The flying school's lesson is written along the bottom, over the
settings lines, and the flight display keeps above both.

## Camera tilt and stick curves

G hangs the on-board camera in a **gimbal**: it keeps level whatever the
craft does and turns with its heading, the left and right arrows pan it
and the up and down arrows (or J and K, in steps) tilt it, from straight
down to 60 degrees up. G again fixes it to the craft at the tilt it had.
While it is on the arrow keys do not fly the craft from the keyboard.

The start screen has two things a pilot sets once and keeps:

- **Camera tilt**: how far the on-board camera looks up, 0 to 80 degrees,
  or "as the airframe has it". `J` and `K` in flight change it too, and
  what they leave is kept for the next flight. Multirotors only.
- **Stick curves** of the built-in controller (the button under the flight
  controller): for roll, pitch and yaw the rate of turn round the stick's
  centre, the rate at full stick and the expo, Betaflight's "actual" rates,
  with the curves drawn as they are changed. They are given as the 5-inch
  racer flies them; a bigger airframe turns slower in proportion. A
  firmware (Betaflight, ArduPilot, PX4) keeps its own rates, set in the
  firmware.

Neither applies to lessons 1 to 5 of the flying school, which are flown
level, seen from outside, and judged with the controller's own curves.

- **Controller and its mapping**: which gamepad or radio is flown with,
  by name, or whichever is found. A radio receiver on a flight controller's
  USB port is in the list when such a board is plugged in; with it chosen
  no joystick is read, and with a joystick chosen the receiver is not
  flown with. With "my own mapping" on, each of
  throttle, roll, pitch and yaw takes any of the device's axes, either way
  round; arming takes a switch (one that reports as a button, or one on an
  axis: a radio's channel) or a push button; a button can put the craft
  back on its pad; and the sticks can have play round their centre. "Find"
  waits for you to move the stick, flip the switch or press the button and
  takes whichever it was. The dialog shows what the device says and what
  the mapping makes of it as you go. A radio receiver read through a flight
  controller's USB port takes the same mapping, its channels as the axes.
- **Setups**: the stick curves, the camera tilt, the controller with its
  mapping and the flight controller, kept under a name and taken back from
  a list. Each is a small text file in `setups/` in the user-data folder
  (`~/.local/share/godot/app_userdata/POLOT/setups/` on Linux): the
  dialog's "Where are these files?" says where and opens the folder. A file
  copied in from elsewhere shows in the list.

## Radio

Music while you fly. The repository and the builds come with twelve stations
of 14 songs each in `Music/` (old tunes, from Dies Irae and Greensleeves to
Shchedryk and Molihua, played as bardcore, chiptune, doom counterpoint,
grunge, electro jazz, medieval drum and bass, rave, synthwave and more;
made by the game's author, 168 Ogg Vorbis files, 330 MB). Put folders of
your own beside them, or point `POLOT_MUSIC` at another folder; where
there is no `Music` at all, `~/Music` is used. Every folder in it is a station, named after the folder, holding MP3,
Ogg Vorbis or WAV files (folders inside it count as part of it); songs lying
loose in `Music` make one more station.

```
Music/
  Synthwave/    01 first.mp3  02 second.mp3 ...
  Drum and bass/ ...
```

A station plays its songs in the order of their names, one after another,
and starts again after the last. `M` switches the music on and off, `N` goes
to the next station, `<` and `>` to the previous and next song. Each station
is picked up at the song it was left at. Whether music was on, and which
station, is remembered between starts; it keeps playing on the start screen.
A file that will not play is passed over. `[` and `]` turn the music down
and up, `-` and `=` the props; both volumes are remembered. The prop
sound's switch moved to `Shift+M`.

## Flight displays

`Y` goes through four styles of flight readout; `U` shows and hides whichever
is chosen, and the choice is remembered. `--hud=0` to `3` picks one from the
command line. They are drawn by `godot/osd.gd`.

| Style | |
| --- | --- |
| plain text | The lines at the top left: state, throttle, speed, altitude, battery. |
| analog | Big blocky characters with a black edge on a coarse grid, as a flight controller burns them into an analog video feed: battery and cell voltage, flight time, speed, altitude, mAh, current, throttle, a crosshair with a horizon bar, the distance home and an arrow towards it, warnings in the middle. |
| digital | Small clean readouts on dark plates, as digital goggles show them: battery along the bottom left, distance, height and speeds in the middle, time on the right, a compass strip with a home marker on top. |
| glass cockpit | A business jet's primary flight display laid over the view: a pitch ladder lying on the real horizon, roll scale, speed and altitude tapes with the height over the ground, vertical speed, a compass tape, a green flight path marker where the craft is actually going, a magenta diamond on the next gate and a bug for it on the compass, power and battery as an engine page, wind, load in g. |

With the video to QGroundControl on, each style shows the video link too:
the analog one compactly under the cell voltage (bars and the bitrate, `VID
LOST` blinking with VIDEO LOST in the middle when it goes, `VID ACQ` while
it locks on again), the digital one on a plate under the armed state (bars,
bitrate and signal, the plate red when lost), the glass cockpit under the
clock (bars, `VID 15 MBPS -78 DBM`, cyan when ideal) with VIDEO LINK LOST or
VIDEO REACQUIRING flashing over the ladder. The bars go green, amber, red as
the margin falls, so the picture can be seen going before it goes. With the
video off nothing of it is shown.

What does not move in a display (its plates, the fixed scales, the names of
the readouts, the controller and the craft) is drawn once into a canvas
item of its own behind the rest, and again only when the window's size,
the style or those names change; only what moves is drawn every frame.
At 3840x2160 that took the glass cockpit's own drawing from 0.54 to 0.34 ms
of the main thread a frame (`godot --headless --path godot -s
tests/osd_test.gd` measures it and checks that the still part is not drawn
again). The settings lines at the bottom (O) take the sim's rate and the
frame rate four times a second, so the line is not laid out anew every
frame.

The analog and digital styles show the craft's own attitude, as a flight
controller would; the glass cockpit follows the camera when the view is from
on board, so its ladder lies on the world. With the fisheye lens the flight
path marker and the gate diamond are left out, since they would be in the
wrong place.

### The flight director (F8)

F8 puts a flight director on the glass cockpit display, as a jet's has: two
magenta command bars across the craft's amber mark. Fly so that they cross
on it: the level bar above the mark asks for more nose up, the upright bar
to the right of it for more bank right. A magenta bug on the speed tape (and
the number over it) is the speed to fly, a hollow one under the compass the
heading to point the nose, a tick on the throttle ring the throttle that
gives the thrust asked for, and a small ring on the view the point being
chased. The label under the mark says what it follows. F8 again turns it
off. It is drawn on the glass cockpit only: with another display chosen, F8
switches to the glass cockpit (Y goes back).

What it follows is picked by itself, in this order:

- `RACING LINE`, once the racing line (F3) has been worked out for the
  course and drone, now or in an earlier session; shown or not. It is
  followed from the gate before the next one to the next, at the speeds it
  was planned for, or slower where the craft's tilt limit (angle mode)
  will not take a bend that fast. The line grazes the gates' edges, so
  through each opening it is followed half way in from where it runs
  (faded out over 10 m either side). Gone past the next gate without
  going through it, the gate's own guidance (next) brings the craft back.
- The next gate of the race (`START`, `GATE 3`, `FINISH`): along the
  gate's axis into its opening, from the side the craft is on. Off to one
  side the point chased stays out in front of the gate, so the craft swings
  onto the axis before it gets there; a missed gate is come back to from
  the far side. Speed: what the craft's tilt holds on a 14 m turn, 4 to
  15 m/s (16 m/s for the plane).
- `WP 2`: the waypoint PX4 or ArduPilot is flying to in a mission (PX4's
  MISSION mode, ArduPilot's AUTO), as the firmware itself says on the link
  POLOT listens on (see Armed, as the firmware has it), along the leg from
  the waypoint before (from where the craft is, for the first), at 5 m/s
  braking into it.

With none of these it shows `FD: NO PATH`.

How it works (`godot/flight_director.gd`): a point some way along the path
(0.9 s of flight ahead, at least 5 m, 30 m for the plane) is chased. The
velocity wanted is the speed to fly towards that point (on the racing line:
along the line, and back onto it over the same 0.9 s); the acceleration
asked for makes up the difference from the velocity flown in about half
that time, plus what the racing line's own bends ask for at the speed
flown. Turning comes before speeding up when the tilt runs out. With gravity added,
that is the thrust a multirotor or the helicopter must point: it gives the
bank and pitch at the present heading, tilting no further than the craft
can (30 degrees in the built-in controller's angle and horizon modes, which
go no further; else what the thrust allows, 35 for the helicopter). For the
plane the bank is that of a level turn giving the sideways part and the
pitch the climb to the point plus the wing's angle of attack. The commands
are smoothed (more so for a moment after the path changes) so they do not
jump.

The waypoint is the one in `POSITION_TARGET_GLOBAL_INT`, which both
firmwares send with the place they fly to, and its number the one in
`MISSION_CURRENT` (`crates/runtime/src/mavlink.rs`; in the game
`get_fc_status()["waypoint"]`). ArduPilot is asked for both
(`SET_MESSAGE_INTERVAL`, every 5 s) on the link its state is heard on.
PX4's gimbal link takes no requests, so PX4's are heard on its onboard
payload link as well, which sends to UDP 14030 and streams the position
target by itself (slowly: the link is held to 4 kB/s; it is asked for more).

## Turtle mode and noclip

`Z` switches turtle mode on and off, for a multirotor lying on its back.
With it on and the craft armed, the flight controller is left out and the
roll and pitch stick turns motors backwards: those on the side the stick
points to (the right pair for roll right, the front pair for stick forward,
one corner for a diagonal), as hard as it is pushed. That lifts that side
and tips the craft over the other. A prop turning backwards makes 60 % of
its usual thrust. Then switch the mode off and fly on. Betaflight has this
as "flip over after crash" and ArduPilot as its Turtle mode, both needing
DShot ESCs that the firmwares' simulator builds do not have, so here the
simulator does it itself and it works the same whichever flight controller
is flying; the firmware sees a disarmed craft meanwhile and has to arm
again afterwards.

`X` switches noclip on and off: nothing is solid, the ground included, so
keep flying or it falls for ever. `R` brings it back.

## Benchmark

`godot/tools/bench.gd` measures the frame rate the way the game is flown:
`main.tscn` on a map, the racer, its on-board camera and the glass-cockpit
flight display, carried along fixed paths at flying speeds. The drone node
is pinned to the path every frame (after the sim has moved it and after
`main.gd` has drawn its displays), so the picture is the game's own FPV
camera with the craft's model in front of it; the sim keeps running on its
thread with the craft disarmed at the spawn. Each path is flown once three
times as fast to warm up (shaders, ground cover, caches) and then once
measured. Vsync is off.

```sh
scripts/bench.sh --resolution=3840x2160 -- --map=res://maps/citadel_v2.tscn
scripts/bench.sh --resolution=2560x1440 --repeat=2 -- --map=res://maps/valley.tscn
scripts/bench.sh --offscreen -- --map=res://maps/citadel_v2.tscn --path=street --toggle=sun_shadows,grass
scripts/bench.sh -- --map=res://maps/citadel.tscn --render-scale=0.67 --scaler=fsr2
```

`bench.sh` options (before `--`): `--resolution=WxH` (3840x2160), `--repeat=N`,
`--out-dir=` (`bench-results/`), `--offscreen` (draw into a private headless
Wayland compositor, weston at 1000 Hz, on the same graphics card, so it runs
beside a desktop in use; the game draws into it through XWayland, as it does
on a Wayland desktop, and needs `Xwayland` on the path),
`--offscreen=wayland` (the same, the game a Wayland client of weston; see
below), `--set=section/key=value` (a project setting for
this run only, through a temporary `godot/override.cfg`, e.g.
`--set=rendering/rendering_device/vsync/swapchain_image_count=3`) and
`--godot=` (or `$GODOT`; `$GODOT_ARGS` goes to Godot). `bench.gd` options
(after `--`):

- `--map=` the map; `--path=a,b` some of its paths (default all);
- `--render-scale=0.67` and `--scaler=fsr2|fsr|bilinear` (FSR 2 by default);
- `--aa=` the smoothing, as in the game (`godot/picture.gd`): FSR 2 from 77 %
  unless told, `--aa=2x` for MSAA 2x + SMAA as before;
- `--split=near|apart` two views side by side, as two players would have
  (the second 15 m behind, or flying the path from its other end), their
  times and draw calls together; `--fisheye=0|1` the fisheye lens, without
  or with occlusion culling in its view;
- `--toggle=a,b` switch things off to see what they cost: `sun_shadows`,
  `lights`, `light_shadows`, `kits` (everything from the bought packs),
  `houses`, `clutter`, `trees`, `grass`, `water`, `ssao`, `ssil`, `ssr`,
  `glow`, `fog`, `vfog`, `sdfgi`, `clouds`, `msaa`, `smaa`, `hud`, `sim`
  (paused), `lod_off` (every mesh at full detail), `map_scripts` (the map's
  own `_process`);
- `--hud=0..3` the flight display (3, glass cockpit, by default);
- `--warmup-speed=3`, `--shots=<dir>` (five pictures along each path),
  `--series` (every frame's numbers in the JSON),
  `--inventory` (no flying: instances, triangles and shadow casters under
  each part of the map), `--out=` the JSON file (bench.sh sets it).

The paths: on the citadels (generated, simple, fancy and v2 share the plan)
`street` (the main streets of tiers 1, 2 and 3 at 20 m/s, hopping over the
walls between them), `walls` (in over the barbican and the main gate, then
along the outer wall above its towers at 55 to 62 m, 25 m/s), `fields` (low
over the fields and orchards to the east, 25 m/s) and `keel360` (once round
in 16 s from above the tip of the keel, the whole city in view); on the
valley `course` (its race course at 2 m, 16 m/s); on the islands `coast`.

For each path it prints and writes: average fps, 1 % and 0.1 % lows (the
mean frame time of the slowest 1 % and 0.1 % of frames, as fps), the worst
frame, `scripts` (every node's `_process` of the frame, from the first to
the last: the game's scripts, the sim's hand-over), `render-cpu` (the CPU
time RenderingServer spends culling and recording the frame:
`get_frame_setup_time_cpu` plus the viewport's measured CPU time), `gpu`
(the viewport's GPU time, from timestamps), draw calls, primitives and
objects of the camera's pass and of the shadow passes, the main thread's CPU
time per frame (from `/proc`), and whether the path is GPU-bound (GPU busy
more than 85 % of the frame) or else which is the larger, the main thread's
CPU time or the GPU's (`CPU>GPU`, `GPU>CPU`). `--series` adds every frame's
numbers to the JSON: frame time, scripts, render CPU, GPU (ms), draw calls
(all, and of them in the shadow passes) and where the camera was (x, y,
z), to find where on a path the slow frames are. `--toggle=clutter_shadows`
keeps the clutter drawn but casting no shadow.

With `--offscreen=wayland` the main thread and the graphics card take turns:
the frame time is the main thread's time plus the GPU's, so both count in
full. NVIDIA's driver, presenting to a Wayland compositor that offers no
explicit sync (`wp_linux_drm_syncobj_manager_v1`; weston's headless backend
offers only the older `zwp_linux_explicit_synchronization_v1`), waits in
every present (`vkQueuePresentKHR`, a `poll` inside the driver) until the
graphics card has finished the frame; the next frame's work starts only
then. Through XWayland, and on a desktop with explicit sync (KDE Plasma 6.1
and later, on its own or through XWayland), the next frame is prepared while
the graphics card draws the last one, and the frame time is about the larger
of the two. A small test (a fixed spin of the main thread, a shader of fixed
cost, 3840x2160) shows it: 6 ms of main thread and 2.3 ms of GPU make 8.6 ms
frames drawn natively into weston, 6.3 ms through XWayland.

## Test

```sh
cargo test                                            # flight model
cargo test -p polot-runtime -- --ignored           # everything below
cargo test -p polot-runtime --test virtual_pad -- --ignored   # stick input, needs /dev/uinput
cargo test -p polot-runtime --test betaflight -- --ignored    # needs scripts/build-betaflight.sh
cargo test -p polot-runtime --test autopilots -- --ignored --test-threads=1   # every airframe on ArduPilot and PX4; needs scripts/build-ardupilot.sh, build-px4.sh
cargo test -p polot-runtime --test autopilots -- --ignored --nocapture gps   # PX4 and ArduPilot with the realistic GPS, under a roof
cargo test --release -p polot-runtime --test autopilots -- --ignored --nocapture optical_flow   # PX4 holding its place under a roof on optical flow, and without
cargo test --release -p polot-runtime --test px4_offboard -- --ignored --nocapture --test-threads=1   # PX4's autonomy setup flown by an offboard program
cargo run --release -p polot-runtime --example monitor        # loop timing and stick readout
godot --headless --path godot -s tests/flight_director_test.gd  # the flight director's guidance
godot --headless --path godot -s tests/racing_lines_test.gd     # the shipped racing lines are from this planner
godot --headless --path godot -s tests/osd_test.gd             # the flight displays: still parts drawn once, cost a frame
godot --headless --path godot -s tools/check_citadel_v2_courses.gd   # Citadel v2's stored gates are clear of the city
godot --headless --path godot -s tests/woodwork_test.gd        # Citadel v2's woodwork: saved whole, every thing with a surface, solid where it should be
godot --headless --path godot -s tests/props_test.gd           # Citadel v2's props: every family placed, standing on something, no besiegers' engines, solid where it should be
```

## Licence

POLOT is free software under the GNU General Public License, version 3
(`LICENSE`): you may use, study, change and pass it on, and what you pass on,
changed or not, stays under the same licence with its source. It comes with
no warranty. Copyright (C) 2026 the POLOT authors.

That covers the program and what this repository holds, except the parts
named below, which keep their own licences (all of them allow being passed
on with a GPL program):

Betaflight is GPL-3.0. `patches/betaflight-inprocess.patch` and
`patches/betaflight-hitl.patch` are modifications of Betaflight and are under
the same licence, as are the `betaflight_hitl_*.hex` files built with the
second ([where their source is](docs/FIRMWARE_SOURCE.txt); the ready-made
ones are at [POLOT-HITLfirmwares](https://github.com/koziserek/POLOT-HITLfirmwares)). Loading the in-process library
makes Betaflight part of the running program, which POLOT's own licence
allows. ArduPilot (GPL-3.0) and PX4 (BSD-3-Clause) run unmodified, as
separate programs that POLOT only talks to.

In `godot/maps/shore/`: the shallow-water solver (`sim/`, `shore_sim.gd`)
and the water and land shaders are from "Realistic Shoreline & Ocean Waves"
by Reboot16 / Enrico K., MIT (`LICENSE.txt` there), changed as their
headers say; the textures in `tex/` are from Poly Haven (CC0) or made by
that project's generator (MIT). `ocean/` is the wave generator of
"GodotOceanWaves" by Ethan Truong (2Retr0), MIT (`ocean/LICENSE.txt`).

The Bistro level that `scripts/fetch-bistro.sh` downloads is
"Bistro-Demo-Tweaked" by John James Gutib, built from Logan Preshaw's Godot
port of the Amazon Lumberyard Bistro: assets CC BY 4.0, which asks for
credit wherever pictures or copies of it go. Its `ATTRIBUTION` file comes
with it; one of its ambient sounds is CC BY-NC, and POLOT plays none of
its sounds.

Not in this repository, and not under its licence: the scenery packs bought
on Fab (`godot/fab_assets/`), whose licence lets their levels go out inside
a finished game but not the assets by themselves; and the radio's music
(`Music/`), which is the authors' own.
