# The craft

Part of POLOT's documentation: [README](../README.md), contents there.

Every airframe, the planes, towing a glider, and the helicopter.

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
slowly its motors answer (`DroneParams::authority` and `motor_lag`). Since
0.12 the built-in controller also lets its integral in later on the big
craft after a stick moves (from 2 kg up, by the motors' lag: 4.1 Hz on the
hexa, 2.1 Hz on the heavy quad, the X8 and the X12, where the racer's is
5 Hz), as Betaflight's advice for big craft has it: a roll stopped with the
throttle shut overshoots by 0.2 to 3.3 % and a pitch by 0.4 to 4.5 %, where
they were 4.5 to 13.9 % and 3.9 to 18.5 %. The price: half a second into a
held stick the rate reads up to 1.2 % low. The racer and the light quads
are untouched, and the 7" keeps 5 Hz. The Air75 and the Kayoumini still
overshoot by 11 % and 15 % with the throttle shut: that is their slow
motors, which hang on motor resistances (0.3 and 0.37 ohm) that are not
confirmed against the real ones. Betaflight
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

Since 0.12 every airframe has a model of its own, drawn part by part round
the sim's own rotor layout and measures (`godot/craft_<name>.gd`, built with
`godot/craft_kit.gd`): fourteen were added to the Air75's and the
Kayoumini's, so the racer, the whoop, the 3", the 7", the four big
multirotors, the five planes and the helicopter no longer share plain
shapes. A whole craft is one mesh and one draw. `tests/craft_model_test.gd`
and `tests/plane_model_test.gd` measure each against the sim: a rotor drawn
on every rotor and as big as the sim's, the lowest thing drawn where the
sim stands the craft, the camera in the nose, and what moves moving (rotors,
control surfaces, the helicopter's swashplate, a plane's propeller turning
the way the sim's does). The whoop and the 3" now stand in the sim where
their models stand (on the ducts and the battery; on the pack strapped
under the frame), and the racer stands lower than it did, on what is drawn
of it; the maps' spawn points stay 6 cm over the ground and each craft is
set down from there by its own standing height. Lying on its back the
racer rests about 26 mm high; that is left as it is. The models were
looked at in stills, not by a pilot in flight.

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
asked. Each of the five has a model of its own since 0.12, drawn to the
sim's measures and checked against them by `tests/plane_model_test.gd`.

- The wing's propeller reaches 24 mm below its belly, as on real wings of
  its kind, which are thrown by hand and landed with the motor stopped. So
  the drawn propeller comes to rest level when it stops, clear of the
  ground, as a belly-lander's does. While it turns on the ground it still
  dips into it.
- The glider's wing-tip contact points were 37 mm under the drawn tips;
  they are now where a tip skid's underside is, so a wing goes down on to
  its tip at 9.3 degrees of bank, not 7.7. The glider keeps its low tail,
  as the sim has it.
- The towplane's nose wheel steers with the rudder, 14 degrees either way.
  The trainer's does not in the sim (its drawn wheel does).
- The planes' propellers turn clockwise seen from the cockpit, as a usual
  tractor propeller does, so the torque rolls them left (the other way up
  to 0.12.2). The wing's pusher turns the same way. Slipstream swirl and
  P-factor are not modelled.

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
| `Tab` | change craft: the view, the readouts and your sticks go to the other one, and the one you left flies itself on from where it was (one pilot; with two it says which player the keys act on) |
| `F5` | let the line go |
| `F10` | hand the craft you are with to its program, or take it back |
| `F11` | replay the flight so far, both craft and the line ([Recordings and replay](recordings.md#recordings-and-replay)) |
| `R` | both back on the field, the line whole |

With a pilot aboard nothing moves until they arm; the glider's pilot arms
with the throttle down (brakes out) and then pushes it up. In "watch", `Tab`
only changes the view and `F10` takes the craft over.

**Flying the tug by hand, open its throttle over half a second or more.**
Slammed open, it parts the weak link: opened in 0.01 s the line's load
reaches 34.6 N and it breaks (the link holds 30.6 N); over 0.5 s it reaches
25.8 N, over 1 s 20.1 N, and holds. The keyboard's throttle moves slowly
enough by itself.

The line is a damped spring with no weight or drag, slack below its length
(20 m). A weak link breaks it at 1.3 times the glider's weight, 31 N; a
normal tow pulls 10 to 19 N, and a jerk onto a slack line breaks it. The
glider lets go by itself when it is far out of place or the line hangs slack
for half a second. On the ground run a wing runner holds the glider's wings
level up to 5 m/s. The two craft do not collide with each other.

Measured in the tests, still air, let go at 150 m: 43 s to height, the glider
down 10 m from its spot at 0.3 m/s of sink, the tug 12 m from its start. With
4 m/s of gusting wind the glider lands 10 m off and the tug stops 44 m from
its start along the strip, no longer blown off it sideways. (Figures of
0.11.0 and of the worker who changed the landing; with the steering nose
wheel the still-air mission's glider makes one more circle and lands 3.2 m
from its spot.)

**In a crosswind** the tug's program now steers its landing roll: the nose
wheel turns with the rudder, the rudder brings the nose to the strip in the
flare, and the stick is held into the wind. Measured in the tests:

| Wind | Widest beside the line in the roll | Stopped beside the line |
| --- | --- | --- |
| still air | 0.1 m | 0.0 m |
| 5 m/s from the left | 1.2 m | 0.1 m |
| 5 m/s from the right | 1.0 m | 0.1 m |
| 5 m/s across and 3 m/s against | 1.4 m | 0.1 m |
| 5 m/s from the left, gusting | 1.8 m | 1.2 m |

Before, with 5 m/s across, it turned into the wind and stopped 53 m beside
the line. Where it stops along the strip still varies with how the wind
carried it round the last turn (33 to 86 m from its start).

**The way is looked along before a program sets off.** When the flight is
set up, and when the landing spot is moved, the tug's pattern (once round
the oval of 580 by 120 m at the lowest height planned for each point; for a
multirotor tug straight out and back) and the ground round the glider's
spot (260 m round it) are checked against everything solid on the map, with
4 m to spare. If something is in the way the tug's program stays on the
ground, its phase reads "blocked", and the readout says "THE PATTERN IS
BLOCKED: CHOOSE OPEN GROUND" or "THE LANDING SPOT IS BLOCKED: CHOOSE OPEN
GROUND". A pilot can still fly either craft by hand. Nothing is raised or
led round. So the Citadel refuses a program-flown tow, where the tug used
to fly into the walls. Not checked: the glider's glide from where it is let
go to its spot, whether the spot is within its reach, a tug flown by a
pilot, and a program that takes a craft over in the air where the pattern
is blocked (it flies the pattern anyway).

**Two pilots** can fly a tow on the split screen, one the tug and one the
glider: see [A tow for two](two-players.md#a-tow-for-two).

A tow flight is on the built-in controller, with no race track, and not in
the flying school. The other craft makes no sound yet, and the line is
drawn straight even when slack. On the valley a glider kept on the ground
runs into the start pad and the weak link breaks: lift it off early there,
or fly the flat field. Seen so far in stills and in automated flights only,
not flown by a pilot.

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

Since 0.12 the built-in controller damps the helicopter's roll and pitch
loops (a D term on the gyro, low-passed at 25 Hz): a roll stopped with the
stick overshoots by under 1 % where it was 16 %, at the price of reaching
90 % of the rate asked in about 55 ms instead of 40 ms and of the swash
servos moving about three times as much in a hover. Rotorflight, ArduPilot
and PX4 are not touched by it. The model stands 10 to 15 cm taller than a
real 700 (from memory of such models, not measured); lowering it needs the
drawn landing gear made again and the flight trimmed again, and is left.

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
[Rotorflight](firmware.md#rotorflight-the-helicopter)) the arm switch arms, and once the
firmware has armed its own governor spools the rotor up: about three seconds
to the headspeed. The collective is the same straight line from -12 to +12
degrees; acro flies by rates, angle and horizon level it once it is in the
air.
