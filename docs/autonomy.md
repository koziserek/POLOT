# GPS, optical flow, missions and video

Part of POLOT's documentation: [README](../README.md), contents there.

What the firmwares are given besides the gyro, and what is there for
autonomy work: the GPS, the optical flow sensor, the firmware's own arm
state, missions planned in QGroundControl, PX4's autonomy setup, and the
on-board camera streamed to a ground station.

## GPS: ideal or realistic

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

## Optical flow: holding a place without the GPS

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

## Armed, as the firmware has it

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
  to, for the flight director (see [Flight displays](flying.md#flight-displays)).
- The built-in controller arms whenever the switch does.

Until a firmware has said anything (PX4 while it starts), the switch stands
for it. The flying school's steps still go by the switch.

## Missions with QGroundControl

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

Since 0.12 the game serves the tiles itself (`godot/map_server.gd`): switch
on "Map server for QGroundControl" on the start screen, or start with
`--map-server` or `--map-server=PORT` (8123 unless told). It is what
`scripts/qgc-map.sh serve` is, inside the game: it listens on this computer
only, goes on through the flights (QGroundControl asks for tiles while one
flies), and is remembered as it was left. The address stands beside the
switch while it serves; if it does not, the reason does (no tiles, or the
port taken, in which case it tries again every 3 s). A zoom finer than the
folder has is cut from the finest tile there and enlarged, and anywhere the
map does not reach is plain green. The tiles are looked for, in this order:

1. the folder `POLOT_QGC_TILES` names;
2. `dist/qgc/citadel/tiles` in the source tree, where `scripts/qgc-map.sh`
   puts them; in a build, `qgc-tiles` beside the program (on a Mac also
   inside the app, `POLOT.app/Contents/Resources/qgc-tiles`);
3. `qgc-tiles` in the game's user folder.

The builds of 0.12 have the tiles in them, so the switch works there
without drawing anything. The minimap reads the same folder. Since 0.13
the tiles are kept as WebP (59 MB where the PNGs were 760 MB), and since
QGroundControl's releases up to 5.1 show only PNG, JPEG and GIF tiles, the
map server in the game and `scripts/qgc-map.sh serve` turn each into a PNG
as it is asked for (about 5 ms); an older PNG set is served as it is. Tested by
`godot/tests/map_server_test.gd`; not yet tried with QGroundControl itself
since it moved into the game.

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

## PX4 for autonomy: offboard programs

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
helicopter (see [The helicopter](craft.md#the-helicopter)), not the planes.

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

## Video to QGroundControl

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
