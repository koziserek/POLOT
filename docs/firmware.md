# Flight-controller firmwares and hardware in the loop

Part of POLOT's documentation: [README](../README.md), contents there.

The built-in controller and the real firmwares that can fly the craft:
Betaflight (on the PC and on a board of your own), Rotorflight, ArduPilot
and PX4.

## Flight controllers

Choose one on the start screen, press F2 in flight to cycle, or start with
`-- --map=... --fc=betaflight`, `betaflight-sitl`, `betaflight-hitl`, `ardupilot-sitl`,
`px4-sitl`, `px4-autonomy` (PX4 set up for offboard programs and
missions, see [PX4 for autonomy](autonomy.md#px4-for-autonomy-offboard-programs)) or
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
   Since 0.12 only ports that the system says may be a Betaflight board
   are spoken to, on every system
   ([Which serial ports are spoken to](controllers.md#which-serial-ports-are-spoken-to)).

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
  the radio's receiver ([The radio without its cable](controllers.md#the-radio-without-its-cable)).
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
