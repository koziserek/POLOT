# Where POLOT stands

Written 2026-12-13 and last brought up to date on 2026-12-28, with release 0.13.0 (the planes'
propellers the usual way round, the islands' sea the same every run, the
minimap over Citadel v2 its own, maps without shadows, wrong options
refused, the Linux build on Wayland, downloads 0.7 GB smaller; the next
section) after
0.12.2 (the Bistro in the Windows and Mac builds) after 0.12.1 (two fixes
on 0.12.0), all below. 0.12.0: player against player on the split screen (race, deathmatch,
chase) and a tow flown by two, replay and a Recordings list, a pair log for
flights of two craft, a minimap, a new start screen with the craft on the
map's picture, a model of its own for every airframe, planes levelling
themselves in the game, a tug that steers its landing and a tow that looks
along its way first, controllers picked up when touched, stick calibration,
only chosen boards and plausible serial ports spoken to, flight logs tidied
away, the map server inside the game, licences and map tiles in the builds,
and the README split into `docs/` (see the next section); on top of
0.11.0: a review's corrections to the flight model, the built-in controller,
the loop and the racing lines, four more planes, towing a glider, ArduPilot
fed by the sim as an outside inertial unit (against SITL), a faster citadel
and eleven families of props in it (see the next section); on top of
0.10.1: the Kayoumini no longer shaking on a board in the loop (the sim makes
up for the delay of the board's answers) nor wobbling on the built-in
controller, the rotor wake's turbulence paced by the rotor's turns (a light
quad sinks with the throttle shut), a cabled radio flying again after a
board did, and the flight log naming the controller; on top of
0.10.0: a Mac build, picture quality levels (High, Medium, Low, MacBook Air)
and full screen, plainer far forms of the city's tiles and stones, two players
on a split screen, a board with our firmware as the radio's receiver only,
firmware that both flies and does hardware in the loop, G4 boards tried, the
Air75 and the Kayoumini with high-voltage packs and models of their own, the
citadel's own racing line and 353 more lines, and [a page for a first
flight](GETTING_STARTED.md). What came before:
0.9.2: the sim's barometer and GPS for Betaflight in the loop (on the pilot's own board, through the HITL firmware, and on the PC), every flight written down as a CSV file from its first arming with "." to mark a moment, and the songs on < and >; on top of 0.9.1: the RadioMaster Boxer's switches and knobs in the game (arm, flight mode, turtle, reset, readout, camera, camera angle, field of view), Betaflight's own turtle mode on a board in the loop, a tidier start screen, and Citadel V2's own picture; on top of 0.9.0: battery modes on the start screen (emptying, sagging, infinite), an emptying pack running flat, a pack of the pilot's own for each drone, and the sim's own Betaflight (SITL and in-process) on 2026.12.2, the in-process one with its gyro at 8 kHz, the RPM filter and the sim's battery; on top of 0.8.0: Betaflight on the pilot's own flight controller on Windows too, with ready-made firmware for 48 STM32F405 boards, the motors always 1 ms behind the sensors, the board making its own gyro readings at 8 kHz from the sim's motion, vibration and noise, the sim's battery on its meters, pausing holding the board armed, and a firmware with no motor outputs at all; on top of 0.7.0: Betaflight on the pilot's own flight controller, plugged in by USB (hardware in the loop, Linux so far: the sim sends the board the craft's gyro, accelerometer and motor speeds each millisecond and flies its motor outputs, the radio straight to the board's receiver; patches/betaflight-hitl.patch on Betaflight 2026.12.2, scripts to back up, flash and restore a board), the radio receiver bridge working with Betaflight 2026, and the sticks on screen (F4 or ;); on top of 0.6.2: the city's glow over the night map without the oval hole it had over the city, and the night map's picture remade; on top of 0.6.1: the night fog without its aurora-like curtains, twice as dense, under a moon a quarter as bright, and a picture for the night map on the start screen; on top of 0.6.0: Citadel v2 by night in a new fog worked out per pixel (no lighter outlines round things in it; dense in the lower tiers, lighter higher up, none on the top), the 16 nearest lanterns casting shadows and lantern light stopped at walls, and woodwork through the city (signposts, notice boards, market stalls with carts of potatoes and grain, tools, armour and weapons, balconies on the tier 1 towers, bunk beds and rugs in the big towers, ladders in short flights and hoists up the hanging gardens, all textured); on top of 0.5.4: a Windows build (64-bit Windows 10 and 11, the built-in flight controller, without the Bistro; run under Wine, not yet on Windows itself) and the helicopter's throttle hold (C or a radio switch: the motor stopped with the craft armed, on the built-in controller and ArduPilot); on top of 0.5.3: Citadel v2 by night in a moonlit haze, 800 m to see across, ground and sky meeting in it with no hard line at the horizon (and nothing drawn beyond 1280 m, so the night is faster too), a loading screen, the citadel loading about 5 s faster, the plane levelling itself in angle and horizon mode, and racing lines for Citadel v2 and its night map (1373 shipped); on top of 0.5.2: the night map without the invisible shell round the city that the drone hit (the city glow's ellipsoid had been made solid); on top of 0.5.1: Citadel v2 by night, a map of its own (moonlight from the south, stars, mist in the valleys, lanterns and lit windows, every lantern lighting the streets round it, the city's glow seen from afar), and the waterfall in streaks with spray at its foot; on top of 0.5.0: Citadel v2's fields round the city in hills, valleys and marshes (6 km square of Terrain3D, the trees and hedges on the new ground, the fields' plots carried over the hills), the outer wall, its towers and the barbican in the gothic kit's ashlar, dark (basalt to the city's marble), the kit towers on the tiers keeping their cones far off (the far forms of the kit pieces keep their size; the gothic roofs are flat slopes far off), the tower doorways on the wall-walk walled up either side of the walk, and the kits' glowing window glass dithered too (in 0.4.6 nearly every house still faded see-through); on top of 0.4.6: houses no longer see-through and flickering while they hand over between their near and far forms (the fades are dithered now, never alpha-blended), the outer wall's towers whole at the back again (the wall-walk passes through their flanks), and `nix run github:koziserek/POLOT` building again; on top of 0.4.5: Citadel v2 drawn about 1.6 times as fast (at 3840x2160 on an RTX 5090, 150 to 210 fps over the city where it was 90 to 125: the bought kits' far houses baked per square, occlusion culling, far trees as pictures, FSR 2 from 77 %), everything that used to pop in now fading, sun shadows that hold still in front of the drone, the mountain and the keel shaped and dressed as rock, a picture setting on the start screen, and a craft tumbling after a hard hit no longer spinning itself up to NaN; on top of 0.4.4: racing lines worked out ahead and shipped with the game (1267 of them, collision-checked; the planner no longer cuts through walls), on top of 0.4.3 (a crash on closing the game fixed): the video link on the flight displays, its range presets, and F6 / F7
to switch the link's and the GPS's realism in flight; on top of 0.4.1's
flight director on the glass cockpit (F8) and 0.4's
helicopter (flown by the built-in controller, ArduPilot, PX4 and
Rotorflight) and optical flow, on top of 0.3's autonomy work (the PX4
autonomy setup, a rangefinder, a realistic GPS, the firmware's own arm
state, video to QGroundControl). The files in `docs/` that the README
lists describe how things work; this page says what state they are in, what has and has not been checked, and
what to remember when coming back to it.

## What 0.13.0 brought (2026-12-28)

Checked by scripts and tests; flown by nobody, and none of the three
builds was started by a person.

- **The planes' propellers turn the usual way**: clockwise seen from the
  cockpit, so the torque rolls a plane left (trainer, wing, tug, aerobat;
  `PLANE_PROPELLER` in `crates/core/src/airframe.rs`). Every measurement is
  the exact mirror of what it was; the tug lands within 2 m as before. The
  flying wing's pusher turns the same way as the tractors (an ordinary
  propeller put on to push). Slipstream swirl and P-factor are not
  modelled. The trainer's fingerprint is now `1421d47c6c1134ff`; the
  multirotors, the glider and the helicopter fly bit for bit as before.
- **The minimap over Citadel v2 shows Citadel v2** (it showed the first
  citadel's tiles): a tile set of its own drawn from above, WebP, zoom 13
  to 20, 3746 tiles, 25 MB, made by `scripts/qgc-map.sh minimap` (run whole
  once) into `dist/minimap/citadel_v2` and copied into a build as
  `minimap-tiles/`. The night map uses the same set under its night tint.
  The copy into a Mac build is unrun.
- **The islands' sea is the same every run**: after the same number of
  solver steps the swell is bit for bit identical (49 runs, idle and with
  the card busy, 720p and 4K, 30 to 144 pictures a second; the old sea gave
  4 different seas in 7 runs). Under "Caveats and known problems" for the
  causes. It is another realisation than 0.12.2's (the surface differs by
  3.2 cm on average). The wet sand and the foam advance 71 times a second
  of sea at any frame rate (`GROUND_EVERY` in `shore_sim.gd`), not once a
  picture; a slow frame's backlog is dropped past 8 steps. A step costs
  357 µs where it cost 433. On an RTX 5090 only.
- **Quitting Citadel v2 on its first frames ends** (Godot 4.7 hangs when
  closed with background tasks queued, godotengine/godot#126038): the
  library waits for them as the game closes (`finish_background_work`).
- **A wrong option says so and ends the game** with one line beginning
  `POLOT:` and exit code 2 (`godot/options.gd`): a value that does not
  exist (`--map=flta`, `--drone=rocket`), a name the game does not know
  (`--mpa=flat`, with the nearest named), a value set apart by a space
  (`--map flat`), and a game option before the `--`. Before, a wrong map
  crashed a build and other wrong values were passed over in silence.
  `--map=flat` is enough: the bare name of a map. Tools' and tests' own
  options are listed but not checked.
- **Closing the start screen's window keeps what was chosen**, and so does
  Escape (map, wind, time and drone were lost).
- **The Linux build talks to Wayland by default**, with X11 where Wayland
  cannot be had and `POLOT_DISPLAY=x11 ./POLOT.sh` to ask for it. A build
  with no display to draw on says what is missing in one line and ends
  with 1, where Godot crashed; a driver asked for that cannot be had is
  said in one line (`crates/runtime/src/display_check.rs`, off with
  `POLOT_DISPLAY_CHECK=off`). On NixOS `./POLOT.sh` takes the X11 libraries
  that nix-ld lacks from nixpkgs when X11 is wanted and nix is at hand.
  Tried in a test build on one computer (KDE, NVIDIA, NixOS); no full
  build was made after the last of these changes.
- **The QGroundControl tile set is WebP**: 59 MB against 760 MB as PNG
  (quality 90; 44.1 dB PSNR against the PNG on a sample of 1,209 tiles of
  the set as it was with shadows, 46 MB then;
  the clear edges exact), which should take about 700 MB off each download
  (still two parts). QGroundControl's releases up to 5.1 show only PNG,
  JPEG and GIF tiles, so the map server in the game and
  `scripts/qgc-map.sh serve` turn each tile into a PNG as it is asked for
  (about 5 ms), and give the same picture: bit for bit on 248 opaque real
  tiles, within 1/255 on edge and enlarged tiles. The minimap reads WebP
  and an older PNG set alike. The user took quality 90. Not
  checked: QGroundControl itself against the new set, a build made with
  it, Windows and Mac.
- **Maps without shadows**: the citadel's tiles, Citadel v2's and the
  valley's and the islands' minimap pictures are drawn with nothing
  casting a shadow, the clouds neither (`no_shadows` in
  `godot/tools/from_above.gd`), and all were drawn again.
- **A watch for the freeze** (`crates/runtime/src/freeze_watch.rs`; under
  "Caveats and known problems"): when the picture has stood for 5 s in
  flight the game writes what it knows to `freezes/` in the user-data
  folder. It only reads; no cost in frame rate was measurable. Off with
  `POLOT_FREEZE_WATCH=off`.
- **Smaller**: a loop held more than 40 ms while paused no longer adds
  that time to the pair log's clock; the tests on the clock no longer fail
  on a busy machine (one, on a quiet machine only, is run by
  `scripts/check.sh`); the `RefCounted` leaked at exit on the valley and
  the islands is gone (the minimap's ground picture, loaded and never
  collected); the tug's wheel in `plane_model_test` is measured in the
  model's own frame (it failed while the tug still rocked after its drop);
  the PX4 catapult test says when the firmware was starved.

## What 0.12.2 brought (2026-12-27)

The Bistro map is in the Windows and Mac builds, as it is in the Linux
one. It was left out only to keep each download under GitHub's 2 GiB a
file, and since 0.12.0 every download comes in parts anyway. Each grows by
about 0.6 GB. The game itself is as in 0.12.1. Neither build was started,
so the map is untried on Windows and on a Mac.

## What 0.12.1 brought (2026-12-26)

Two fixes, nothing else.

- **Under Wayland the game always ends when it quits.** Godot 4.7's
  Wayland driver can wait for ever as it closes; POLOT's library now sees
  to it (under "Caveats and known problems", the Wayland entry, for the cause and the
  runs). The builds are unchanged in running on X11 unless asked.
- **Time on the ground is no longer counted as marked moments** in flight
  logs written by 0.9.2 and 0.10.0. Their rows end with the mark; later
  logs have the controller after it, and the count took the last column
  but one. Those logs showed hundreds of marks in Recordings and were never
  tidied away; now they are tidied like any other.

## What 0.12.0 brought (2026-12-26)

Checked by automated tests and flights and in stills, on one Linux machine.
**Nothing of it has been flown by a person.** The Mac and Windows paths are
written and compiled, not run; two real controllers at once have never been
tried; the mouse in Recordings and the replay has not been used by hand.
The trainer plane still flies bit for bit as it did. The Betaflight
hardware-in-the-loop firmware is unchanged from 0.10.0.

- **Player against player** (`two-players.md`; `godot/versus.gd`,
  `versus_hud.gd`), on the split screen, both on the built-in controller.
  A race head to head: motors locked until GO, the slower model let go
  earlier by what the shipped racing lines say it loses, a ghost of a best
  lap. A deathmatch: rays along the camera's centre line every 0.7 s, life
  by the square root of the mass (100 for the racer, 50 to 200), a hit
  sphere of 1.5 times the craft's reach and at least 0.4 m, three levels of
  what a hit and a crash cost; the one hit sees the beam stop 1.5 m short
  of them. A chase: time held within a set distance, by turns. Four tests
  fly them by script.
- **A tow for two** (`two-players.md`, "A tow for two"): one flies the tug,
  one the glider, on the one-pilot tow's physics; either lets go (F5, or
  the controller's fire button), F10 hands your own craft to its program. A
  one-pilot tow flies bit for bit as before whatever a second pilot's
  sticks say. A tug's throttle slammed open by hand parts the weak link
  (34.6 N on a 30.6 N link); opened over half a second it holds (25.8 N).
- **Replay and Recordings** (`recordings.md`): the flight log itself is the
  recording. F11 in flight shows the flight so far over the flight, which
  stands still; Recordings on the start screen lists, replays, copies,
  exports (CSV and GPX) and removes flights. Backwards, five speeds,
  stepping by 10 ms, four views. Position within 0.7 mm of the flight.
- **The flight log, format 2**: `#` lines saying what was flown, where a
  race stood and how many rows there are; the attitude as a quaternion, the
  control surfaces, position to the millimetre; 92 MB an hour (77 before).
  Tools that take line 1 as the header must skip `#` lines. Logs of 0.11
  still load.
- **The pair log** (`crates/runtime/src/pair_log.rs`): a tow or a
  two-player flight is one file, both craft on one clock (within 2 ms on a
  split screen, a tenth of a millisecond as a rule) with what happened
  between them as dated lines. It replaces the two single logs, replays
  with both craft, the line, rays and hits, and lists as one recording.
- **Flight logs are tidied away**: the newest 200 flights or 500 MB are
  kept (a choice on the start screen, or keep all), older ones deleted when
  the start screen opens; never the newest, one with a mark in it, a kept
  copy, or a file that is not the game's.
- **A minimap** (`flying.md`, "Minimap"; `godot/minimap.gd`): off, small or
  large, five scales, north or heading up; the citadels on the
  QGroundControl tiles read from disk, the valley and the islands on a
  picture each, elsewhere a grid. No second camera. No cost above the
  spread between runs at 4K High on Citadel v2; whether a frame ever stalls
  for it was not settled on a shared machine. The tiles were of
  `citadel.tscn`, not v2; v2 has had its own since (above).
- **A new start screen** ("Hangar sheet"; `godot/ui/menu_theme.gd`): a
  light sheet of cards, the map as a framed print with the craft chosen
  standing on it and turning (`godot/menu_craft.gd`), Fly the one orange
  button; Licences, Setups, Controller map, Stick curves and Recordings in
  a bar along the top; the flying school folded into one row; a layout for
  windows under about 1200 wide. Barlow Condensed and IBM Plex Sans (OFL).
  No dark form. The flight's own panels are untouched (0 differing pixels).
- **A model for every airframe**: fourteen drawn part by part
  (`godot/craft_*.gd`) beside the Air75's and the Kayoumini's, each measured
  against the sim by test. The racer, the whoop and the 3" stand in the sim
  where their models stand; spawn points stay 6 cm over the ground
  (`SPAWN_OVER_GROUND`). The wing's propeller rests level when stopped; the
  glider's wing-tip contacts moved up 37 mm to where the tips are drawn
  (9.3 degrees of bank to touch, not 7.7); the tug's nose wheel steers.
- **Planes in angle and horizon**: the built-in controller had levelled
  planes since 0.5.3, but the `/` key and the radio's switch held every
  plane to acro and view only. Now all four modes on the built-in
  controller; on a firmware still acro and view only. Level from a 60
  degree bank within a second, losing 2.2 to 5.5 m.
- **The big craft and the helicopter stop where the stick stops**: the
  integral's relax goes down with motor lag from 2 kg up (overshoot at zero
  throttle 0.2 to 4.5 %, where it was up to 18.5 %); the helicopter's rate
  loops got a D term (under 1 %, where roll was 16 %). The prices are under
  "Flight" below. The racer is untouched bit for bit.
- **Towing**: the tug steers its roll-out (a steering nose wheel, the stick
  into the wind): within 2 m of the line across 5 m/s, where it stopped
  53 m beside it. The programs' ways are looked along before they set off,
  4 m to spare; a blocked tow stays on the ground and says so. The Citadel
  therefore refuses a program-flown tow.
- **Controllers**: one becomes the controller only when moved or chosen
  (a stray joystick no longer locks out the keyboard; two players each get
  the one they touch). Stick calibration per device (ends, rest, play),
  applied before any mapping; an uncalibrated device is read bit for bit as
  before. The receiver bridge opens only the board chosen, remembered by
  its serial number. On a Mac and Windows only ports whose USB numbers (and
  on a Mac, name) fit a Betaflight board are spoken to.
- **The map server in the game** (`godot/map_server.gd`): a switch on the
  start screen and `--map-server[=PORT]`; what `scripts/qgc-map.sh serve`
  is. Tiles looked for in `POLOT_QGC_TILES`, the source tree or beside the
  build, then the user folder.
- **Picture**: ambient occlusion on at High only (Medium lost it; not
  measured there). The islands work out their sea's run ahead behind the
  loading screen over the first frames, not before the first picture (5.6 s
  to the first frame, where it was about 10 s; the time to an open view is
  about the same).
- **Builds**: a `licences/` folder with Godot's, the Rust crates', the
  typefaces' and the rest, and the build stopping without them; archives
  over 1.9 GiB cut into parts with a `.sha256`; the map tiles (750 MB)
  inside; the Linux build on X11 with `POLOT_DISPLAY=wayland ./POLOT.sh`
  as the way to Wayland. No full build was run while this was written: the
  sizes (about 3.2 GB for Linux, 2.7 GB for Windows and Mac, two parts
  each) are estimates.
- **Sound**: a craft leaving the tree stops its prop sound and its stream
  is kept 5 s, after a test showed the engine's audio thread spinning on a
  freed stream.
- **The README split**: `README.md` is what a newcomer needs; the reference
  moved into twelve files in `docs/`, every heading kept.

## What 0.11.0 brought (2026-12-25)

Checked by `scripts/check.sh` and by automated flights; none of it flown by
a pilot, and the Mac and Windows builds not started on a Mac or on Windows.
The racing lines were all worked out again with the corrected planner
(`VERSION` 7) and the props in place: 1,630 are shipped, where 1,726 were;
the planner now leaves out more that it cannot make clear. Player against player (race,
deathmatch, chase) was built and held back; it came with 0.12.

- **A review of the sim** and what it corrected. Flight: the built-in
  controller's I-term relax and its throttle stick (linear in the motors'
  signal from idle, so a racer hovers at 17 % of the stick, not 4 %), rotors
  kept at idle while armed, the wake's thrust loss in a descent, ground
  effect by rotor size, gusts round the wind, the electronics' own power, a
  craft at rest held by friction, wheels gripping sideways and rolling fore
  and aft (the trainer taxis from 14 % throttle, not 55 %), the rangefinder
  and the video link seeing water. Loop and input: no step back in time
  after a stall, longer MSP answers, a vanished serial port noticed, a board
  that goes letting the radio go, a pad kept off while a receiver flies, the
  lap clock on the sim's time, laps flown in noclip not recorded. Racing
  lines: a corridor and a cost that no longer let a line graze a wall.
  Known and left then: a zero-throttle roll overshot 11 to 18 % on the heavy
  craft and the helicopter's roll 16 % (both corrected in 0.12: the big
  craft's integral waits longer after a stick moves, under 5 % at zero
  throttle, and the helicopter's roll and pitch loops are damped, under
  1 %). Still so: the Air75 hovers on 2.15 A
  where a real one takes about 4, rolls at full throttle and 40 m/s
  overshoot, the big craft's vibration, Betaflight's virtual GPS polled at
  9 Hz.
- **Four more planes**: `wing`, `glider`, `tug`, `aerobat` (`craft.md`,
  "The plane"). Flown by the built-in controller, ArduPlane and, but for the
  glider, PX4, in automated flights. Their numbers are from memory of such
  models. In the game planes had only acro and the view-only mode until
  0.12; on the built-in controller every plane now has angle and horizon on
  `/` and the radio's switch (on a firmware, acro and view only).
- **Towing** (`craft.md`, "Towing a glider"): a tug and a glider on a line, Tab
  to change craft, and a mission that flies itself. Built-in controller
  only. Seen in stills. (Since 0.12 the tug steers its roll-out, and the
  programs' ways are looked along before they set off.)
- **ArduPilot fed from outside** (`crates/runtime/src/ardupilot_hitl.rs`,
  `tests/ardupilot_external_ahrs.rs`): the sim as an InertialLabs unit on
  ArduPilot's External AHRS driver, outputs read back from
  `SERVO_OUTPUT_RAW`. Against stock SITL the trainer flies an AUTO mission
  (height within 3 m, 4 to 7 ms of delay) and the racer holds a hover; the
  hexa's rate loop rings at 28 Hz unless the gyro is sent 4 ms ahead. This
  is the way to ArduPilot on a real board: `scripts/build-ardupilot-hitl.sh`
  builds it for the Flywoo F405S AIO (it fits), but it has never run on a
  board, there is no serial link or game menu for it yet, and that firmware,
  unlike the Betaflight one, can drive the motor pins. The G4 boards cannot
  run ArduPilot, and PX4 supports none of the three.
- **The citadel, faster with the same picture**: the fade's dither phase
  from a global uniform, not `TIME`, so the kit's houses are no longer drawn
  again in the motion pass (draws 3,790 to 2,300), and the 615 shade shapes
  merged per 128 m square. Streets 143 to 147 fps, walls 151 to 158 at 4K
  High. Ambient occlusion off would give 0.8 ms more: not adopted, the
  picture changes.
- **Props in Citadel v2**, day and night (`maps.md`, "Citadel v2", Props):
  flags, smoke, birds, fire, laundry, street things, works, mills, fields,
  boats, and of the siege gear the defenders' only. 6,567 places kept in
  `maps/citadel_v2/props/places.res` (made by
  `tools/build_citadel_v2_props.gd`; again after the map, the tracks or the
  racing lines change), 2,284 solid boxes. Counted, not timed: about 104
  more draws (4.5 %) and 46 more shadow draws at High. Timed at 4K High:
  streets 143 fps with them, 147 without; walls 154 and 156. If more is
  wanted back, thin the fields' far forms and the fires' reach first.

## In one paragraph

A multirotor and fixed-wing flight simulator: a Rust physics core stepped at
1 kHz on its own thread, drawn by Godot 4.7. Sixteen airframes, four kinds of
flight controller (a built-in one and three real firmwares running in the
loop), several maps with generated race tracks, four styles of flight
display, two players on a split screen with three kinds of match, and
every flight written down and shown again. The largest map, the citadel, is a whole city: hollow ramparts,
cisterns and sewers cut in the rock, smithies, bridges, villages. Sticks
come from a radio by cable or through a flight controller's receiver.
For autonomy work PX4 has a setup of its own with stock modes and
failsafes, an offboard link tested by a program, a downward rangefinder, a
GPS that can lose its fix under cover, an optical flow sensor that holds its
place without one, and the on-board camera streamed to
QGroundControl over a simulated digital video link.
Developed on one Linux machine; run by the user on an M3 MacBook Air too, and
never on real Windows. Almost all of the newer flying (ArduPilot, PX4, the big
multirotors, the planes, towing, the matches) has been verified by automated
flights, not by a pilot on the sticks, and nothing of 0.12 has been flown
by a person at all.

## What flies what

| Airframe (`--drone=`) | Built-in | Betaflight | ArduPilot | PX4 | Rotorflight |
| --- | --- | --- | --- | --- | --- |
| `racer`, 5" quad, 0.65 kg | yes | yes | yes | yes | no |
| `whoop`, 65 mm, 23 g | yes | yes | not tried | not tried | no |
| `air75`, 75 mm whoop, 35 g | yes | yes | not tried | not tried | no |
| `kayoumini`, 2.5" quad, 84 g | yes | yes | not tried | not tried | no |
| `three`, 3" quad, 0.22 kg | yes | yes | yes | yes | no |
| `longrange`, 7" quad, 0.95 kg | yes | yes | yes | yes | no |
| `heavy`, quad on 15" props, 8 kg | yes | no | yes | yes | no |
| `hexa`, 10" props, 2.8 kg | yes | no | yes | yes | no |
| `x8`, coaxial quad, 14 kg | yes | no | yes | yes | no |
| `x12`, coaxial hexa ("6x2"), 24 kg | yes | no | yes | yes | no |
| `plane`, 1.5 m trainer, 1.8 kg | yes | no | yes (ArduPlane) | yes | no |
| `wing`, 1.1 m flying wing, 1.0 kg | yes | no | yes (ArduPlane) | yes | no |
| `glider`, 2.8 m, 2.4 kg | yes | no | yes (ArduPlane) | no | no |
| `tug`, 2 m towplane, 4.2 kg | yes | no | yes (ArduPlane) | yes | no |
| `aerobat`, 1.2 m, 1.5 kg | yes | no | yes (ArduPlane) | yes | no |
| `heli`, 700-size helicopter, 3.8 kg | yes | no | yes (ArduCopter-heli) | yes (its helicopter airframe) | yes |

- Betaflight flies the small quads (racer, whoop, Air75, Kayoumini, 3", 7") on its stock
  tune. Asked to fly anything else it hands over to the built-in controller
  and says so on the HUD; the start screen greys it out. `run.sh` defaults
  to `--fc=betaflight-sitl`, so pass `--fc=` together with `--drone=`.
- Every firmware flies by rates (acro) by default, with angle and horizon on
  `/` (a plane: on the built-in controller only). No failsafe takes the sticks away, except in PX4's autonomy setup
  (`--fc=px4-autonomy`, multirotors and the helicopter), which has PX4's stock modes and
  failsafes.
- The helicopter is flown by the built-in controller and by ArduCopter
  built for a traditional helicopter (`arducopter-heli`, from
  `scripts/build-ardupilot.sh`), which raises the motor interlock (channel
  8) itself once the firmware has armed, and by PX4 in its own helicopter
  airframe (`CA_AIRFRAME 11`) in both setups: acro from the sticks, and
  position mode, missions' modes and offboard in the autonomy setup.
- Rotorflight (`--fc=rotorflight-sitl`, from `scripts/build-rotorflight.sh`)
  flies the helicopter only, in lockstep with the sim (four sensor packets
  per 1 ms step: its loop runs at 4 kHz), its own electric governor holding
  1800 rpm. The start screen greys it out for every other airframe.
- A tow, a match and a tow for two are flown on the built-in controller
  only.
- Every airframe's numbers are estimates of typical builds, not measurements.

## Running it

```sh
./run.sh                                         # start screen
./run.sh --map=res://maps/valley.tscn --drone=x12 --fc=ardupilot-sitl  # skip it (--map= does)
./run.sh --drone=plane --fc=px4-sitl --map=res://maps/flat.tscn
POLOT_WINDOW=960x540 POLOT_FPS=60 ./run.sh # 1920x1080 window for recording (200 % desktop)
POLOT_DISPLAY=x11 ./run.sh                    # XWayland instead of Wayland
```

Controllers: `builtin`, `betaflight` (in-process), `betaflight-sitl`,
`betaflight-hitl` (a board of your own),
`ardupilot-sitl`, `px4-sitl`, `px4-autonomy`, `rotorflight-sitl` (heli
only). F2 cycles them in flight.
`--gps=ideal|realistic` (PX4 and ArduPilot), `--video[=udp://host:port]`
(H.264 to QGroundControl, needs GStreamer), `--video-range=low|stock|long`
(the video link's radios: 1.5, 6.5 and 20 km in the open). Other switches:
`--map=`, `--time=`, `--wind=<km/h>,<from>`, `--track=`, `--gates=`,
`--aa=off|smaa|2x|4x|8x|taa|fsr2[-scale]` (default `fsr2-0.77`), `--hud=0..3` (flight display:
text, analog, digital, glass cockpit). Every option and environment
variable is in [options.md](options.md); new with 0.12: `--versus=`,
`--drone2=`, `--laps=`, `--fair=off`, `--ghost=`, `--realism=`, `--kills=`,
`--time-limit=`, `--chase-distance=`, `--chase-seconds=`, `--chase-turns=`,
`--tow=two`, `--tow-roles=`, `--minimap=`, `--minimap-scale=`,
`--minimap-heading-up`, `--map-server[=PORT]`.

Keys added with 0.12: `F11` replay, `'` `"` `\` the minimap, `Left Ctrl`
and `Right Ctrl` to fire in a deathmatch, `/` on planes too. Keys added
before that: `F6` the video link ideal or as its budget has it, `F7`
the GPS realistic or ideal (both in flight, announced by the radio), `F8`
the flight director on the glass cockpit display,
`Y` next flight display, `Z` turtle mode, `X` noclip.

Environment: `POLOT_RECEIVER=off|auto|<port>` (the radio through a
flight controller's receiver; default `auto`, which since 0.12 reads only a
board chosen under Controller map), `POLOT_RECEIVER_BIND=1`
(bind a new receiver once), `POLOT_HITL_PORT=<port>`, `POLOT_MUSIC=<folder>`,
`POLOT_QGC_TILES=<folder>`, `POLOT_WINDOW`,
`POLOT_FPS`, `POLOT_DISPLAY`, `POLOT_SCHED=default`.
`F1` or `?` lists every key.

One-off firmware builds, all already done on this machine:

```sh
scripts/build-betaflight.sh   # SITL executable and the in-process library
scripts/build-ardupilot.sh    # ArduCopter 4.7.3 and ArduPlane, about 1 GB
scripts/build-px4.sh          # PX4 1.18.0, about 1 GB
scripts/build-rotorflight.sh  # Rotorflight SITL (master, 4.7.0-dev), for the helicopter
```

What to expect on the sticks:

| | Arms after | Throttle | Loop rate |
| --- | --- | --- | --- |
| Betaflight | about 6 s | straight to the motors | 1 kHz |
| ArduCopter | about 10 s, then holds the motors still 2 s more | mid-stick hovers | 400 Hz |
| ArduPlane | about 8 s | straight to the motor | answers every few ms |
| PX4 | 8 to 50 s, while its estimator settles | straight to the motors | 250 Hz |
| Rotorflight | about 3 s, then its governor spools the rotor up in 3 s | the collective | 4 kHz, in lockstep |

Arming needs the throttle below 10 %. If a firmware will not arm yet, switch
off and on again after a few seconds. An armed plane's propeller stays still
until the throttle comes up.

The plane takes off from its wheels in about 20 m. Where there is no room,
open the throttle and press `T`: a catapult run of 0.4 s leaves it at 16 m/s.

## Adjusting the firmwares

Everything the firmwares save lives under Godot's user data folder,
`~/.local/share/godot/app_userdata/POLOT/`. The firmware has to be running
(the game started with that controller) for a configurator to reach it, and
only one firmware runs at a time: their ports are fixed.

### Betaflight

- **Connect:** Betaflight Configurator, manual connection to
  `tcp://127.0.0.1:5761`. This works with both Betaflight options.
- **Saved in:** `betaflight/eeprom.bin`, shared by the in-process and the
  SITL option.
- **What POLOT sets:** on first run only, arming on AUX1 and two settings
  the simulated board needs (`betaflight/polot-defaults.cli`). Rates, PIDs
  and filters are Betaflight's defaults.
- **Save and reboot** in the configurator restarts the firmware; the
  in-process option boots a fresh copy that reads the new settings.
- **Start again from scratch:** delete `betaflight/eeprom.bin`.

### Rotorflight

- **Connect:** Rotorflight Configurator, manual connection to
  `tcp://127.0.0.1:5761`, while the game flies it (MSP API 12.10). It stalls
  while the game is paused: the firmware's clock is the sim's.
- **Saved in:** `rotorflight/eeprom.bin`.
- **What POLOT sets:** `scripts/rotorflight-defaults.cli` and the lines
  `crates/runtime/src/rotorflight.rs` works out from the airframe (mixer
  rates and limits, servo throws, tail centre, hover bank, governor
  headspeed and gearing, rates, PID gains), sent through the CLI on first
  start and again whenever they change (`rotorflight/polot-defaults.cli`,
  answers in `provision.log`); the pilot's other changes stay.
- **Save and reboot** ends the SITL process: pick the controller again (F2).
- **Ports:** sensors in on UDP 9003, outputs on UDP 9002, CLI and MSP on TCP
  5761 (configurator) and 5762 (POLOT's sticks and status). Betaflight's
  SITL uses the same ports: only one runs at a time.
- **Start again from scratch:** delete `rotorflight/eeprom.bin`.

### ArduPilot (ArduCopter and ArduPlane)

- **Connect:** a ground station on this machine, listening on UDP 14550:
  QGroundControl finds it by itself; Mission Planner the same; MAVProxy with
  `mavproxy.py --master=udp:127.0.0.1:14550`.
- **Folder per airframe:** `ardupilot/racer/`, `ardupilot/x12/`,
  `ardupilot/plane/` and so on, each with its own `polot.parm`,
  `eeprom.bin`, `sitl.log` and flight logs in `logs/`.
- **Two layers of settings.** `polot.parm` holds POLOT's settings for
  that airframe (frame type, acro, rates, gains) and is given to the firmware
  as defaults. Anything changed from a ground station is saved in
  `eeprom.bin` and wins over the file.
- **To change a setting for good:** edit `polot.parm` and restart, or set
  it from the ground station.
- **To undo ground-station changes:** delete that airframe's `eeprom.bin`.
- **Remember:** `polot.parm` is written once and never overwritten. After
  a change to POLOT's own defaults (`settings_for` in
  `crates/runtime/src/ardupilot.rs`), delete the file to get the new ones.
- The older files directly in `ardupilot/` (not in an airframe's folder) are
  left over from before the folders existed and are no longer read.

### PX4

- **Connect:** QGroundControl on this machine finds it by itself (UDP 14550).
  Its MAVLink console gives the firmware's shell.
- **Folder per airframe:** `px4/racer/`, `px4/hexa/`, `px4/plane/` and so on,
  with saved parameters, `sitl.log` and flight logs.
- **Remember:** POLOT gives PX4 its settings again on every start (frame
  geometry, acro, rates, gains, failsafes off). A change made in
  QGroundControl to one of those lasts until the game is restarted. Changes
  to any other parameter are kept.
- **To change one of POLOT's for good:** edit `PARAMS` or `settings_for`
  in `crates/runtime/src/px4.rs` and rebuild (the helicopter's are in
  `heli_settings` there).
- **The autonomy setup** keeps its parameters apart, in `px4/<drone>-autonomy/`,
  and is given `AUTONOMY_PARAMS` (stock modes, failsafes on, height from the
  barometer, terrain following in position mode) instead of the acro ones.
- **Version:** PX4 calls itself v1.18.0 since `scripts/build-px4.sh` tags its
  checkout; builds before that said v0.0.0 and QGroundControl warned of an old
  firmware. Run the script again to fix an old build.

### Built-in controller

Gains and rates are in `crates/core/src/control.rs` (multirotors) and
`fly_plane` in `crates/core/src/fc.rs` (the plane). No configurator.

The flying school's help (`Sim::tutor`): self-levelling is in `BuiltinFc::step`
(`FcInput::level`, 30 degrees at full stick), the held height and the held
sticks in `Sim::tutored`. Two unit tests cover them.

### How the tunes came about

- **Racer on ArduPilot and PX4:** gains brought down by hand from the stock
  tunes, which shook it badly, until the automated flight was clean.
- **Other multirotors:** the racer's gains scaled by rule, by how much less
  hard the rotors can turn the airframe and how much more slowly its motors
  answer (`DroneParams::authority`, `motor_lag`). Not adjusted by hand.
- **Plane:** both firmwares' stock plane gains, untouched.
- **Helicopter on PX4:** worked out from the model (feed-forward from the
  hub's lag, P and I from the inertia over the hub's stiffness, as for
  ArduPilot), not adjusted by hand; it flew the tests at the first try.

Expect to retune all of them once they are flown by hand.

## Tests

```sh
cargo test                                             # physics, no firmware needed
cargo test -p polot-runtime --test betaflight -- --ignored --test-threads=1
cargo test -p polot-runtime --test autopilots -- --ignored --test-threads=1 flies
cargo test -p polot-runtime --test virtual_pad -- --ignored   # needs /dev/uinput
cargo run --release -p polot-runtime --example monitor        # loop timing, stick readout
```

On NixOS prefix with `nix shell nixpkgs#cargo nixpkgs#rustc nixpkgs#gcc -c`.
The firmware tests use fixed ports, so run them one at a time
(`--test-threads=1`) and not while the game is flying a firmware.

The counts of the 0.12 rows are as reported by the workers who wrote or
changed the tests, each on its own run; the full check comes after this
page was written.

The full check (`scripts/check.sh`) then passed twice in a row on the
finished tree, on 2026-12-25 and 26, ending "All is well." both times: core
176 passed, 4 ignored; runtime units 111 passed, 1 ignored (and 1 in
`device_readers`); `betaflight` in-process 10 passed; the 28 game tests
1141 checks in all (craft_model 136, flight_director 31, flight_log 13,
input 33, kit_lod 26, layout 92, licences 10, map_server 61, menu_craft 75,
menu_look 41, minimap 49, osd 7, pair_log 93, plane_model 86, plane_modes
45, props 43, quality 19, racing_lines 7, replay 65, split 15, tow_blocked
5, tow 27, tow_two 44, versus_chase 12, versus_deathmatch 40, versus_race
31, versus_realism 23, woodwork 12); the start screen, all 30 maps and all
16 airframes started headless without a script error. Where a row below
gives another count, this one is the newer. The tests on the clock
(`realtime`, `betaflight_hitl`) can fail on a machine busy with other work.

| Suite | What it does | Last result |
| --- | --- | --- |
| Core (176 passed, 4 ignored, as reported by the worker; 89 at 0.10) | Flight model, collisions, every multirotor on the built-in controller, the plane's take-off, cruise, glide and catapult, the helicopter's spool-up, hover, sticks, forward flight and autorotation with a flared landing, the throttle hold and the governor bringing the rotor back after it, turtle mode, noclip, racing lines (kept clear of a wall, a sheet and a pole between two of their points, stopped when told, the planner's version the same as the game's), the rangefinder, the GPS model, the optical flow sensor (signs as PX4 reads them, slant range, range and quality limits, water, plain floors and darkness, noise), the video link budget, its range presets and the ideal link, the GPS switched in flight; with 0.12: the big craft not overshooting a turn with the throttle shut, every plane levelling from a steep bank in angle and horizon, the tug keeping to the strip landing across a wind, a blocked tow staying on the ground and what the look allows being flown clear of, two pilots on one tow (each flies their own craft, the weak link breaks the same, one pilot flies as before whatever a second does); the trainer still flies bit for bit as it did (ignored test, fingerprint `e239cb99d0bee873`; `1421d47c6c1134ff` since 0.13, with the propellers turned) | pass, as reported |
| Runtime units (111 passed, 1 ignored, as reported by the worker; 60 at 0.10) | With 0.12: serial ports chosen by what the system says of them, without opening any; the receiver's board choice; which stick device becomes the controller; the calibration's arithmetic, an uncalibrated device read bit for bit as before; which flight logs are kept; the flight log's `#` lines, new columns and reader; the pair log written and read, its clock across two loops with a pause (under 2 ms apart); a second seat on a tow. From before: the flight log's lines and attitude, its file made only at arming; the board's GPS report and the barometer and GPS after the frame's other fields; frames (and back from the globe), the joystick fed by the host (Windows: a gamepad in mode 2, a radio by its channels, a mapping of the pilot's own with its arm and throttle-hold switches), MAVLink framing and parsing, the waypoint of a mission heard from a firmware (`HIL_OPTICAL_FLOW` for PX4, `OPTICAL_FLOW` for ArduPilot), PX4's setups and its helicopter mixing worked through against the model's swashplate, sound, loop, CRSF frames and the bind command, MSP status; Rotorflight's packets, frames, channel order, servo mapping and swash throws against the model's, its settings and MSP; the ignored one streams through GStreamer, with the ideal link (F6) switched on and off | pass |
| `betaflight` (10) | Both Betaflight options fly the racer, the in-process one the 3" and the 7"; attitude estimate; reboot; determinism; both take the sim's GPS (a fix within a centimetre of the craft, 250 m north and 120 m east of the origin) and barometer (20 m higher reads 20.1 and 19.3 m higher) | pass |
| `autopilots` (33) | ArduPilot and PX4 each fly all seven test multirotors and the plane, and the plane off the catapult; ArduPilot flies the helicopter in acro, and in stabilize and loiter (holding its place within about a metre) down to a landing, and through the throttle hold (the interlock down while armed) from 40 m in autorotation with a power recovery at 15 m; PX4 flies it in acro, and in position mode (within 0.09 m) down to a landing; the rangefinder and terrain following; ArduPilot reading the optical flow; the GPS lost under a roof and found again; PX4 holding its place under the roof on optical flow (0.35 m) and not without it (40 m, with the wind); the firmware's own arm state, and PX4's mission waypoint heard for the flight director | pass |
| Flight log (`godot --headless --path godot -s tests/flight_log_test.gd`) | A drone armed and flown two seconds with its log written: no file before arming, the header (after the `#` line since 0.12), a row every 10 ms (222 in 2.2 s), every column in every row, the mark once in its row, the climb in the numbers; main.gd compiles | 13 ok, as reported |
| Split screen (`godot --headless --path godot -s tests/split_test.gd`) | Two players in the valley: one world, side by side on the ground, one flies while the other stands, the keys go to one player, pause, restart and leaving are for both | 15 ok, as reported |
| Two controllers (`cargo test -p polot-runtime --test virtual_pad -- --ignored`, with `POLOT_RECEIVER=off`) | Two virtual pads of one name: one for each player, never shared, one pulled out and put back; with 0.12: a pad is picked up only once moved, a stray joystick does not take the keyboard away, two players each get the pad they move, a calibrated pad | 7 passed, as reported |
| Replay (`tests/replay_test.gd`, 0.12) | A recorded flight shown again: position within 0.7 mm and attitude within 0.08 degrees of the flight over 146 moments, the sim's clock unchanged across an F11 replay and at 0 in one from the start screen, a log of 0.11 loading, a missing map refused | 65 ok, as reported |
| Pair log (`tests/pair_log_test.gd`, 0.12) | A tow, a tow of two pilots, a deathmatch and a race written as one log, listed, and replayed with both craft (worst place off: 0.8, 14.1, 0.4 and 6.0 mm); the two clocks of a split screen (median under 0.2 ms apart); a file cut mid-row; a "version 7" file with unknown lines | 93 ok, as reported |
| Matches (`tests/versus_race_test.gd`, `versus_deathmatch_test.gd`, `versus_chase_test.gd`, `versus_realism_test.gd`, 0.12) | Two craft flown by script through a head-to-head race (locked start, head start from the racing lines, the gap on both displays, the ghost, the winner, a rematch, a straight fight without a line), a deathmatch (rays, hits, life, the beam as each sees it, shot down and back, both ways of winning), a chase, and what a hit, a crash and a reset cost at each level | 31, 40, 12 and 23 ok, as reported |
| Tow for two (`tests/tow_two_test.gd`, 0.12) | Both role orders, take-off and climb by two scripted pilots, each half's camera and readout, F10 for each, player 2's F5, the radio-switch release, both programs landing after a hand-over, player 2's reset | 44 ok, as reported |
| Tow (`tests/tow_test.gd`, `tests/tow_blocked_test.gd`) | The one-pilot tow in the game; with 0.12, a blocked pattern keeping the program on the ground with its reason on the readout (flat and simple citadel only) | 27 and 5 ok, as reported |
| Planes' modes (`tests/plane_modes_test.gd`, 0.12) | All five planes through the `/` key on the built-in controller | 45 ok, as reported |
| Craft models (`tests/craft_model_test.gd`, 0.12; `tests/plane_model_test.gd`) | Every model against the sim's measures; each plane's propeller turning as the sim's and throwing the air back; the wing's propeller at rest level. `craft_model_test` used to hang at exit 3 runs in 5 (a freed drone's sound stream under the engine's mixer); it no longer puts the drone in the tree, and ended 15 runs in a row | 136 and 82 ok, as reported |
| Controllers in the game (`tests/input_test.gd`, 0.12) | The pick-up rule and the calibration through the game's library and `settings.gd` | 32 ok (33 in two of the reports) |
| Minimap (`tests/minimap_test.gd`, 0.12) | The georeference against `tiles.py`'s numbers (0.005 px off at worst), threaded tile reads and the cache's bound, the fallbacks, the keys and options, pixel to world and back at all five scales, the path held to 2048 points over 20 km, a recording | 37 ok, as reported |
| Map server (`tests/map_server_test.gd`, 0.12) | Tiles served byte for byte as `scripts/qgc/serve.py` serves them, finer zooms cut and enlarged, the plain tile, the folders looked in | 61 ok, as reported |
| Start screen (`tests/menu_look_test.gd`, `tests/menu_craft_test.gd`, `tests/licences_test.gd`, 0.12) | The theme and typefaces in force, nothing outside the window or over another at each size; the craft on the picture; the licences window and the engine's notices | 37, 75 and 10 ok, as reported |
| Flight director (`godot --headless --path godot -s tests/flight_director_test.gd`) | Its guidance worked through headless: attitude measured as angle mode measures it, thrust to bank and pitch within the tilt limit (turning first), the plane's bank and climb, the aim into a gate and along a leg, the line's nearest point, lookahead, bend acceleration, speed held to the tilt, held in through gates; sources and their order, smoothing on a switch | pass |
| Flight display (`tests/osd_test.gd`) | Each style draws its moving parts every frame and its still parts (plates, scales, names) once, again only when the size, style or a name changes | pass |
| Kit pieces by distance (`tests/kit_lod_test.gd`) | `kit_lod.gd`'s bake: every copy of a piece baked, standing where it stood, its material kept; v2's props and the woodwork's kit pieces of one square baked as one, the woodwork's pieces fading as props; `dither_fade.gd`: a kit material written out as a faded shader with its values, one it cannot write out left to Godot's fade, a glowing material keeping its glow, a game shader's includes kept, and a near and a far form leaving out exactly opposite pixels through the band | pass |
| Citadel v2's woodwork (`tests/woodwork_test.gd`) | Its saved scene loads with v2 (skipped without `maps/citadel_v2/fab/`), every kit piece in it has its place (a build run headless once saved none), its drawn layers are not solid and its hidden solid is, every drawn thing has a surface, drawn with `woodwork.gdshader` and the two texture arrays in fab, a layer for each surface | pass |
| Shipped racing lines (`godot --headless --path godot -s tests/racing_lines_test.gd`) | `godot/racing_lines.res` is from the planner the game has (its version is `racing_line::VERSION` and `racing_line.gd`'s, which a core test also holds equal), a line comes back from it to the centimetre, and all 1726 read back as clear laps with no jumps | pass |
| `autopilots`, Rotorflight (2) | `rotorflight_flies_the_heli`: arm, spool-up, take-off, each stick (half stick: roll and pitch 175°/s, yaw 128°/s), hover still, every step answered, disarm. `rotorflight_spools_up_and_hovers_the_heli`: the firmware's own arm state and mode, spool-up 3.2 s of sim time, 1800 rpm held (1920 at the top of the spool-up), a hover in angle mode at 2.9° of collective banked 5° right, angle mode holding a bank and a pitch, the configurator's port answering | pass |
| `px4_offboard` (2) | PX4's autonomy setup flown by an offboard program: setpoints, failsafes, three minutes on a circle; `OFFBOARD_FRAME=heli` flies the helicopter instead of the hexacopter (setpoints and failsafes passed with it) | pass on a quiet machine |

A firmware flight test arms, climbs, checks each stick turns the aircraft
the right way, checks it holds still with the sticks centred, checks the sim
loop kept 1 kHz, and disarms. The `trace` test in the same file prints a
take-off for tuning (`TRACE_FC`, `TRACE_FRAME`, `TRACE_LEVEL`, `TRACE_STICK`).

### What has been checked, and how

- **0.12, all of it by script or in stills, none of it by a person
  flying:** the tests above; stills at 1920x1080 of the start screen and its
  dialogs (also at 1280x720, 960x1080 and 960x720), of the minimap on
  Citadel v2, the valley and the islands in every flight display, of a tow
  for two on the flat field and the valley, of replays of a tow, a
  deathmatch and a race, and of Recordings; the islands started in a window
  with one and two players, the loading cover and then the flight; the
  start screen's theme shown not to reach the flight (0 differing pixels in
  the F1 panel and a paused frame, through the start screen and without
  it); the build script's licences block and its cutting into parts run
  alone, on a 5 MB file; `cargo check` of the runtime for
  `aarch64-apple-darwin` and `x86_64-pc-windows-gnu`.
- **By automated flight in the test harness:** everything in the table above.
- **In the game, by script:** every airframe draws correctly; ArduPilot
  started with the x12 and PX4 with the hexa; the plane flew away off the
  catapult on the built-in controller, ArduPlane and PX4; the helicopter
  drew right, spooled up, took off and flew forward on the built-in
  controller, on ArduCopter-heli and on Rotorflight (off-screen on the
  valley: armed, 1809 rpm after 6 s, 11 m up after 4 s, no missed
  steps). The citadel's
  outer wall: the drone was dropped onto each gallery, the wall-walk, the
  passages through a wall tower and a gate tower, and a tower's top, and
  came to rest where it should. The keys `Y`, `U`, `Z` and `X` were pressed
  by script and did what they should; the three drawn displays were looked
  at in screenshots. The optical flow line of the readout on the valley,
  hovering 2 m up: quality 255 at noon, 53 at dusk.
- **The flight director, by script in the game** (off-screen, flat field,
  `--track=first_laps`, training gates with frames, the racer on the
  built-in controller in angle mode flown only by the director's bank,
  pitch, throttle tick and heading bug): following the gates, every gate in
  order on two laps, lap 39.3 s; with the racing line worked out, every gate
  in order on two laps, lap 29.3 s, 0.38 m off the line on average and
  2.6 m at most (the line is followed half a metre nearer the middle of
  each gate). The hexacopter on PX4's
  autonomy setup flying a three-item mission uploaded over MAVLink: the
  director named and followed `WP 0`, `WP 1`, `WP 2` as PX4 moved on, the
  waypoint's place arriving with its number. The screenshots were looked at.
- **By a pilot with the radio:** the racer on Betaflight and the built-in
  controller, on the maps.

- **The shipped racing lines** (`godot/racing_lines.res`, 2.4 MB, made by
  `tools/precompute_racing_lines.gd` in about 1.5 hours on 20 threads):
  every track of every map the start screen offers (the ten variants in all
  three gate sizes, each map's own course, the lessons with a course), for
  the eight multirotors; 1352 different courses-and-craft, 1267 shipped.
  Each map was built and each track laid out as the game does it, and the
  key the game looks a line up by was checked in the game itself for
  seventeen of them (the citadel with solid and with light gates, its simple
  look, the islands with the sea drawn, the bistro, a lesson). Every line
  was checked against everything solid (the gates' frames too) every
  0.1 m with the craft's room round it, and on every map and in every
  world it is for: the citadel's three looks share courses, and the
  citadel was built with the bought kits and without them (the same
  courses for most tracks, other ones for Flow, Low level and
  Rollercoaster, which are shipped for both). Left out, so worked out live
  as before: 58 where the craft is wider than a gate (the coaxial hexa in
  the 1.5 m gates, the 15" craft in the bistro's whoop course), and 27
  that the planner could not keep clear (19 big craft through 1.5 and
  2.1 m gates that only just fit, and the citadel's own lap for every
  craft, whose dive from the top of the town down past the rock and the
  ramparts it does not get clear of).
  2026-12-22, with `--add`: the Air75's lines on every map, and those
  missing on Citadel v2 and its night map, whose shipped lines were all
  still clear: 1544 lines. The same day the citadel's own lap for all nine,
  and the heavy quad's and the X8's Gauntlet in 1.5 m gates, by the planner
  for labyrinths (after a design of Fable's; the old one gave up its search
  on the first leg, off the rock and in at the far mouth of the gatehouse's
  tunnel, and drew it straight through): 1555, and 1726 with the Kayoumini's, the laps planned clear of
  Citadel v2 and the simple citadel together, and checked on all five
  citadels, with the kits and without. Not flown along yet. Still left out:
  the coaxial hexa where a gate is too narrow, and it, the heavy quad and
  the X8 on the simple citadel's Low level, one gate of which has no room
  for them.
- **Flown along the shipped lines** (off-screen, the racer on the built-in
  controller in angle mode, flown only by the flight director's cues,
  started on the line a little before the start, solid gates): flat field
  First laps (training gates), islands Sprint (2.1 m gates) and citadel
  First laps (training) and Flow (1.5 m gates): every gate in order on a
  lap, nothing touched, 0.2 to 0.4 m off the line on average. Citadel
  Gauntlet and Low level (1.5 m gates) and Technical (2.1 m): stuck
  against a wall after 1, 8 and 1 gates, each time where the director was
  1.2 to 1.9 m off the line. The lines themselves were clear there, looked
  at in the game's own world; on Technical the line as the director holds
  it in towards the middle of each gate was not (7 places, where it
  stuck). Following a line that keeps 20 cm from the walls needs more than
  the director's metre or so.
- **Live racing lines and quitting:** a plan started in the game and the
  game quit half a second later: it closed cleanly (the planner is told to
  stop and waited for, as the stick readers are). A build made with
  `scripts/build-release.sh` carries `racing_lines.res` (and none of the
  bought kits) and flew the citadel's Gauntlet off-screen with no script
  error.

### What has not been checked

- **Anything of 0.12 by a person**: no match, tow for two, replay, minimap
  or plane in angle mode has been flown by hand; the start screen and
  Recordings have not been gone through with a mouse (the time bar, turning
  the path, the free camera's look) or a gamepad; two real controllers at
  once have never been plugged in (virtual ones in the tests), nor a
  gamepad's bumper as the tow's release; the stick calibration has not been
  done on a real device; the receiver's board list has not been seen with a
  real board.
- **Mac and Windows**: none of 0.12's code has run on either. The serial
  port choice (`ioreg` on a Mac, SetupAPI on Windows), the pick-up rule on
  Godot's joystick input and the tile folder inside the Mac's app are
  compiled or written and unrun; the 0.12 builds have not been started on a
  Mac, and no build ever on Windows.
- **The 0.12 builds themselves**: the full build was not run by the
  workers; the sizes are estimates. The flake's licence steps are parsed,
  not built (`cargo metadata --offline` in the Nix sandbox is untried).
- **The prop sound in a replay** (every run had the sound off), a replay at
  3840x2160, `F11` in real time, a replay from Recordings of a two-pilot
  tow, `F11` during a split-screen race, the realistic deathmatch's rotor
  and video words in the log.
- **The minimap's worst frames**: averages show no cost; whether a frame
  stalls could not be told on a shared machine. Its tiles on the Bistro and
  the scenery packs were not started.
- **Medium without ambient occlusion**: not measured, not looked at.
- **The map server with QGroundControl itself** since it moved into the
  game (the test is a client of its own).
- **A tow in a crosswind in the game** (the tug's landing is measured in
  the core's tests), and the blocked-tow look on any map but the flat field
  and the simple citadel.

- A pilot flying the shipped racing lines; how they look from the menu
  path (the keys were checked in games started from the command line,
  which build the maps the same way bar the islands' swell). The lines of
  scenery packs from Fab are not shipped (they are not part of the
  repository). The citadel's own lap has no shipped line for any craft.

- The video in QGroundControl itself (it was received with GStreamer).
- The video link's readout on the flight displays was checked off-screen
  with the craft held 50 m up at 300 m, 3 km and 9 km (lost), F6 making it
  ideal at 9 km and back, and reacquiring on the way back in; not yet by a
  pilot flying out. The link's figures are the makers' (DJI O3 10 km at
  the FCC's power and 2 km at Europe's, Walksnail Avatar HD 4 km), not
  measured; buildings cost a flat 12 dB a wall.
- F7 switching the GPS in flight was tried once each with PX4 (position
  mode) and ArduPilot (loiter) holding a hover: both held on (see the
  `autonomy.md`). Once, with ArduPilot sitting on the ground in loiter (it had not
  taken off), it reported a GPS glitch and an EKF failsafe 15 s after the
  switch to realistic and slid about; not seen in the air.
- PX4's low-battery and ground-station-loss failsafes (its simulated
  battery never runs below half), and the autonomy setup on any airframe but
  the hexacopter.
- The flight director: following an ArduPilot mission (ArduPilot is asked
  for `POSITION_TARGET_GLOBAL_INT` and `MISSION_CURRENT` the same way as
  PX4, but only PX4 was flown); the plane and the helicopter following it;
  following it by hand.
- ArduPilot following the terrain by the rangefinder, and its loiter
  tracking the ground (`SURFTRAK_MODE`), in flight.
- The whoops and the Kayoumini on ArduPilot or PX4.
- The Kayoumini's physics (after a study of Fable's) against the real one:
  its hover needs no current for the board and video (15 minutes against 8 or
  9 to be expected), and one motor resistance, right flat out, makes the
  motors about a third too slow at hover. Its owner's Betaflight tune, much
  higher than stock, shakes in the sim from 3 ms of delay, at 2 ms not but
  with little to spare.
- The helicopter on PX4 in the game (only in the test harness), in the FPV
  setup's hold mode, and in missions; autorotation on PX4 (disarming is its
  kill switch, which centres the servos too).
- Rotorflight: an actual Rotorflight Configurator session (only that its
  port answers MSP was checked), its rescue mode, autorotation (disarming in
  the air stops the motor; the governor's autorotation bailout is untried),
  its RPM filter and blackbox, and how its default yaw precompensation and
  cyclic cross-coupling suit the model; the governor overshoots by about 7 %
  at the end of the spool-up.
- The helicopter from the sticks; a full autorotation to the ground through
  ArduPilot's throttle hold (tested with a power recovery at 15 m); inverted
  flight; ArduPilot's own governor (`H_RSC_MODE 4`), which would need the
  rotor speed sent to it.

- Flying ArduPilot, PX4, the big multirotors or the plane from the sticks.
  How they feel is unknown.
- Connecting an actual configurator or ground station. For ArduPilot and PX4
  only that telemetry arrives on UDP 14550 was confirmed.
- Landing the plane by hand, or flying it in wind.
- Any platform other than this Linux machine, but for a first run of the
  Mac app on an M3 MacBook Air (2026-12-22).
- Flying through the citadel's galleries and tower passages, flying with
  any of the drawn displays, or getting off its back with turtle mode in
  the game. `citadel_simple` on a weak graphics card.

## Caveats and known problems

**The freeze.** Now and then, roughly one start in four to nine in tests, the
picture freezes a few seconds into a flight and the window cannot be closed.
The main thread is stuck in the NVIDIA driver waiting for a frame; the sim
and firmware carry on. It is not video memory and not ComfyUI. It happened
under XWayland and once under Wayland. Cause unknown. The next thing to try
is the stable NVIDIA driver instead of the beta (`nvidiaPackages.beta` in
`~/nixos-config/hosts/xs/configuration.nix`). A stack trace needs
`sudo gdb -p <pid> -batch -ex "thread apply all bt 25"`.
Not seen since: as of 2026-12-18 the user had flown for some days without
it (still the beta driver, 595.45.04). As they remember it (2026-12-22) it only
ever happened on the islands map, whose water they suspect; the notes of that
time do not name the map. None of some 40 off-screen runs
(pictures, film, benchmarks, tests) on 2026-12-17 and 18 hung, though
those do not draw into a desktop window as the game does.
(Another note of that time has the main thread using no processor and
asleep in `poll`, waking about 130 times a second; which of the two is
right is not known.)

Looked for on 2026-12-28 and not found: with vsync off, as the game runs,
nothing blocked the main loop under Wayland or XWayland (window minimised,
on another desktop, covered, outside every screen, resized, switched to
full screen; 12 starts on the islands). A hidden window only stops the
pictures: Godot goes round about 150 times a second without drawing and
draws again within a second of being shown, and the flight goes on unseen
meanwhile. With vsync on, which the game never sets, a window under
XWayland that the desktop does not present makes one picture every 2 s
(the driver waits for the picture's turn in `vkAcquireNextImageKHR`); that
is what two of the sea's test runs met, and it is neither of the freeze's
noted stacks for a game with vsync off. Since then the game keeps watch:
when the main loop stands for 5 s in flight, or makes no picture for 5 s
in a window that can be drawn to, it writes
`freezes/freeze-<date>-<time>.txt` in the user-data folder and a line on
stderr, with the window's state, the last frame times and what every
thread waits in (`crates/runtime/src/freeze_watch.rs`; off with
`POLOT_FREEZE_WATCH=off`; the thread states on Linux only). Not tried: a
locked screen, a display asleep, a mode change; all of it ran on a 30 Hz
virtual screen, not the 4K one.

**A crash just after a map loaded** (seen once, 2026-12-13, on the citadel;
there are older core dumps that may be the same). Not the freeze above. A
worker thread scattering ground cover jumped to address zero inside Godot's
script interpreter. For an operator between untyped values Godot caches
what it looked up in the function's own bytecode, and that write is not
safe when several threads run the line for the first time together, which
six cover workers did. Fixed in `godot/maps/vegetation.gd`: the workers'
sums are typed (`_ground`), and one cell of each layer is scattered alone
before six go at once. It could not be reproduced before or after the fix
(18 stress runs), so the fix rests on the core dump, not on a failing test.
Anything else run on worker threads must keep to typed arithmetic. A core
dump of a crash can be read with
`coredumpctl debug <pid> --debugger=gdb` (gdb from `nix shell nixpkgs#gdb`).

The log also fills with warnings that the alpine pack's tree bark shader
wants tangents its mesh has not got. Harmless; not silenced.

**Wayland: the program not ending on quitting** (found 2026-12-25, cured
in 0.12.1). Under Wayland, Godot 4.7's display driver can wait for ever
as it closes (godotengine/godot#123059, open: a lost wake-up between its
main thread and its "Wayland Events" thread, in two forms; in a bare Godot
project too). Seen here on KDE with NVIDIA (595.45.04) at about one exit in
ten; never under X11. POLOT's library (`crates/runtime/src/quit_guard.rs`)
wakes the engine's thread once the game has shut down, and frees the main
thread if it is the one left waiting; as a last resort it ends the program
after 10 s and says so on stderr. With the fault forced, 188 of 188 exits
ended by themselves, and 50 of 50 unforced. `POLOT_QUIT_GUARD=off` turns it
off. A hung exit lost nothing even before: logs and settings are written
before the display driver closes. `run.sh` and the Nix package keep Wayland
on a Wayland desktop, and since 0.13 the exported Linux build does too
(a test build took Wayland 5 times of 5). Not checked: other
compositors and cards, full screen, tearing, gamepads, the window's icon.
Drop the guard when Godot merges a fix.

**Quitting Citadel v2 on its very first frame** with an empty data folder
did not end, on X11 too (found 2026-12-26, cured in 0.13.0): Godot 4.7
never ends if it is closed with low-priority background tasks queued
(godotengine/godot#126038, open), and the renderer compiles every pipeline
it has not met as one. The library now queues a task of its own behind
them as the game closes and waits for it, 60 s at most
(`finish_background_work` in `crates/godot/src/lib.rs`; 1.7 to 2.7 s on
the first frame, 2 ms later; `POLOT_QUIT_GUARD=say` prints the wait). With
the wait off, 3 of 3 hung; with it, 77 of 77 cold first-frame quits ended,
on X11 and Wayland. One earlier run that did not end in 150 s was a slow
start on a busy machine (inferred: it left no stack): alone the first
frame of v2 with an empty data folder takes 43 to 57 s, beside 72 busy
processes 200 s; full graphics memory makes no difference. Drop the wait
when Godot merges a fix.

**The Linux build's X11 on NixOS.** Godot's own program finds its
libraries through nix-ld, which here has no libXext, libXinerama or
libXrender, so the build cannot use X11 as it comes; with no Wayland
either Godot crashed. The library now says so in one line, and `POLOT.sh`
fetches them through nix (about 6 s and the network the first time). Not
tried: any other Linux, an X11-only desktop.

**The islands' sea was not the same from run to run** when the graphics
card was busy (found 2026-12-25, cured in 0.13.0). Four causes, each
shown by a run with and without: the wind sea's compute passes had no
barriers between them (`ocean/wave_generator.gd`); the boundary kernel
read cells it wrote in the same dispatch (the edges are now written by the
step kernel, each by one writer); the same kernel with the same inputs
changed its last bits partway through a run on NVIDIA (now `precise`
arithmetic, and the wave table made on the processor; that the driver
swaps in another compiled form is inferred, not shown); and the sea
depended on how the steps came per frame, the wet sand and foam advancing
once a picture. After the same number of steps the swell is now identical
bit for bit. Left: the wind sea follows the real frame times, so it
repeats only at a fixed frame rate; a replay does not run the sea again
but shows the one running; only an RTX 5090 was tried. The bit-for-bit
test needs a window (`tests/shore_test.gd`; the check runs its counting
part). Nothing in the water waits on the graphics card, so the freeze did
not come from there. Seen on the way and not looked into: with vsync on,
two runs drew nothing for 60 s and 280 s while the desktop was not
presenting their window (7 s with vsync off): that is vsync under
XWayland, which the game never sets, and not the freeze (see there).

**A drone freed while its prop sound played** could leave the engine's
audio thread spinning for good: the generator's stream was freed under the
mixer. Found as a model test that never ended; in the game it could have
followed a map change, a restart or going back to the start screen (deduced
from the test's stack, not reproduced in the game). Since 0.12 a craft
leaving the tree stops its player and its stream is kept alive 5 s
(`retire_stream` in `crates/godot/src/lib.rs`).

The glider's model no longer leaks at exit (a reference cycle in its build,
mended), nor the retired sound streams (dropped when the library is let go),
nor do `tow_test` and `replay_test` print a font-size error from `osd.gd`.
The sim clock shown can step back a few ms at the very start of a flight
when the loop's thread comes up late. Nothing written over the flight lies
over anything else, in any of the four displays, on half a screen or in a
replay (`layout_test`); the islands' flight stands still and cannot be armed
while the swell comes in behind the loading screen; the tug's drawn nose
wheel turns with the rudder as the sim's does.
`godot --headless --import` dumped core once at one of the new typefaces
and passed the second time.

**Flight.**
- Turtle mode (`Z`) is the simulator's own: which motors turn for which
  stick is as described in `flying.md` and was not compared with Betaflight's
  mixing. It is tested on the built-in controller only; with a firmware
  flying, nobody has checked that it arms again cleanly afterwards.
- The flight displays (`Y`) were checked in pictures on the ground, not in
  flight.
- PX4 and ArduCopter run their control loops at 250 and 400 Hz against
  Betaflight's 1 kHz, and will feel softer on the racer.
- ArduCopter's throttle hovers at mid-stick; the others' is direct.
- A reset carries the aircraft back with the firmware still running; its
  position estimate takes a moment to catch up. Rate mode does not use it.
- Half rudder on PX4's plane rolled it the right way but barely yawed it in
  the short test; ArduPlane yawed clearly. Worth a look.
- PX4's plane dips to about 1 m off the catapult before it climbs.
- ArduPlane's acro attitude lock is off: with it on, the plane steered back
  to the attitude it stood in on the ground and flew into it.
- ArduPlane is built from the ArduCopter 4.7.3 release tag, not a Plane
  release.
- On the coaxial airframes the lower rotor of a pair simply makes 85 % of
  its thrust; the wake is not modelled further.
- The plane's model in the game is drawn to the same measures as the physics
  but by hand: change one and the other has to follow. That holds for every
  airframe's model since 0.12 (`godot/craft_<name>.gd`); the model tests say
  when they part.
- The sim against real craft, known and left: the planes have no
  slipstream swirl and no P-factor (their propellers' torque and gyroscopic
  pull are there, the usual way round since 0.13); the helicopter stands 10 to 15 cm
  taller than a real 700 (lowering it needs the drawn gear made again and a
  re-trim); the glider keeps a low tail; the 5" racer rests about 26 mm
  high on its back. The real figures are from memory, not measured.
- The Air75 and the Kayoumini overshoot a turn stopped with the throttle
  shut by 11 % and 15 %: their motors are slow (39 and 57 ms against the
  whoop's 17), which hangs on their motor resistances, 0.3 and 0.37 ohm in
  the sim against windings of roughly 0.1 and 0.14 ohm from memory. Not
  confirmed either way.
- The big craft's later integral (0.12) costs up to 1.2 % of the rate half
  a second into a held stick; the helicopter's damping makes its swash
  servos move about three times as much in a hover.
- A flying wing run at full throttle on the ground for half a second and
  then catapulted ended on its back (seen once in passing, not looked
  into).
- A tow: on the valley a glider kept on the ground runs into the start pad
  and the weak link breaks; the glide from the release to the spot is not
  looked along; a program taking a craft over in the air where the pattern
  is blocked flies it anyway. The Citadel refuses a program-flown tow.

**Maps.**
- Tracks and spawn points are laid out for multirotors. A plane wants open
  ground: the flat map, or the catapult.
- The citadel's cherry trees are costly to draw.
- Citadel v2 (`citadel_v2.tscn`, the city baked into a fixed scene, kits
  and all) needs `godot/maps/citadel_v2/fab/` (1.2 GB of copies of the kits'
  meshes and textures), which is not in the repository: a clean clone does
  not have it, and has to bake it again with the kits installed or restore
  it from a backup. Its stored tracks have shipped racing lines since
  2026-12-18 (227 of 248, the night map's the same; 1373 lines in all). The
  generated citadel's own lap fails at its first gate, by the keel's tip,
  for every airframe since the barbican was shortened, and is worked out
  live, as are the others left out. Rebaking v2 from the
  scripts (`tools/bake_citadel_v2.gd`) throws away changes made to it by
  hand.
- The kit towers on the ring walls of tiers 2 to 7 are still solid; the
  towers of the outer wall, the barbican and gates 2 to 6 are hollow.
- Citadel v2's woodwork (after 0.5.4; `maps/citadel_v2_woodwork.gd`, made by
  `tools/build_citadel_v2_woodwork.gd` into
  `maps/citadel_v2/areas/Woodwork.scn`): 64 signposts, 31 notice boards, 38
  market stalls in the squares of tiers 2 to 5 (potato and grain carts of
  three sizes, hand carts, tool sellers, armourers), a balcony on each of
  the 24 towers of the outer wall, 156 bunk beds and 26 rugs in the top
  rooms of the big towers, and for the eight stretches of the hanging
  gardens a way up, a hoist and a crane. Since 2026-12-18 the way up is in
  flights of ladders (94, none over 10.5 m, from ledge to ledge outside the
  lips, every other one 1.7 m along, so that it zig-zags; on the shaded side
  46 landings, each before a door into its glasshouse; on the sunny side on
  up the face to the saddle's top), where it was one ladder up to 150 m; and
  every drawn thing has a surface from the kits' own textures (timber,
  planks, boards, shingles, iron, steel, mail, sackcloth, wool, a woven rug,
  straw, grain, plaster, clay, stone, leather, leaves:
  `maps/shaders/woodwork.gdshader`), where it had a flat colour. The
  markets, signs, balconies and beds stand as they stood (their random draws
  kept); the things on the ledges were drawn anew. All 381 gates of the
  stored tracks clear (`check_citadel_v2_courses.gd`); each of the 227
  shipped racing lines of v2's tracks checked against it with the craft's
  room (`Drone.check_racing_line`, day and night maps): none touches it, so
  none needs working out again. Bench at 3840x2160 (FSR 2 from 77 %), with
  it and without it (`POLOT_NO_WOODWORK=1`) in turn, two runs each, the
  night with its 16 lantern shadows on both sides, another session's work on
  the machine (load 2 to 6): day streets 148.0 fps against 150.8, walls
  156.5 against 160.8, night streets 142.4 against 144.6, walls 169.0
  against 176.7 (the second runs 175.8 and 175.8). It adds 35 to 67 draw
  calls a frame (as many as with flat colours: the surfaces are one material
  and two texture arrays), no GPU time to measure (within 0.05 ms), and 0 to
  0.4 ms of the main thread's time (1 ms in the first night run along the
  walls, on a busier machine). Looked at in pictures from fixed views, not
  flown through in the game. The git-ignored `maps/citadel_v2/fab/` now also
  holds the kits' two signposts (4 MB) and the surfaces (`woodwork/`, 39
  MB), both made by the woodwork tool run with a window: a backup of that
  folder from before lacks them, and without them the woodwork's scene does
  not load (v2 opens without any of it, with errors); baking v2 again
  empties the folder, and the tool has to be run again after it.
- Speed, measured with `scripts/bench.sh --offscreen` (`testing.md`, "Benchmark") at
  3840x2160 on the RTX 5090, vsync off, Citadel v2, 2026-12-17: streets
  150 fps (slowest 1 % of frames 67 to 79), along the walls 158 (92 to 98),
  round the keel 213 (93 to 95), over the fields 364. Not yet a steady 120:
  the slowest frames, one 150 ms hitch on the streets, and a load of 17 s
  (the far houses are baked as the map loads; 7 s without) are open. Measured
  off-screen only, through XWayland; drawn straight into a Wayland
  compositor without explicit sync (`wp_linux_drm_syncobj_manager_v1`) the
  NVIDIA driver waits for each frame and the main thread's and the graphics
  card's times add up instead of overlapping (about 90 instead of 150 fps).
  0.4.6's dithered fades and whole tower backs, measured back to back with
  0.4.5's code the same day: streets 134 to 135 fps against 139 to 140
  (slowest 1 % 78 to 81 against 80), along the walls 142 to 144 against 142
  to 143. The fades cost the streets about 3 %: through the 20 m hand-over
  both forms of a house are drawn opaque, where Godot's fade drew them once,
  see-through. Since then the Gothic kit's glowing window glass is dithered
  too: in 0.4.6 it was not, and every house or round tower with a window
  (nearly all of them) still kept Godot's fade. Measured back to back the
  same day: streets 128 fps against 129 with 0.4.6's code, walls 141 against
  138, within the runs' spread. Not run on the user's own display. The baked far houses take an estimated
  0.5 GB more graphics memory (not measured). `POLOT_NO_KIT_LOD=1` and
  `POLOT_NO_IMPOSTORS=1` switch the baking and the far trees off, for comparison.
- Fades are dithered (`maps/dither_fade.gd`): in a hand-over a house is a
  fine pixel mix of its two forms, which FSR 2 smooths. The kit trees, the
  far-tree cards, the dirt by the doors (see-through itself) and any kit
  material with see-through parts or features not written out (rim,
  clearcoat, detail and the like) still use Godot's own fade, which draws them half see-through while they
  fade. The kits' materials are drawn by shaders written out to look as
  Godot's StandardMaterial3D draws them, for the features the kits use;
  checked side by side in pictures, not in flight.
- Citadel v2 by night (0.5.1, `maps/citadel_v2_night.tscn`):
  moon, night sky, lit windows by household, lanterns lit with a pool of
  64 real lights, glowing points for the city from afar, volumetric fog and
  mist (since replaced by fog per pixel: the mist over the fields and a
  fog slab in each tier, thick in tiers 1 and 2, none above tier 5;
  silhouettes in it darker than the fog, where the volumetric mist had
  ringed them with light; streets 151 and walls 162 fps against 152 and
  167 before, three runs each); after an art review (Fable), moonlight with more shape, a lighter
  horizon, the city's warm glow from afar, a light volume at every lantern
  beyond the real lights, greyer colours. From the user's comparison
  pictures: the moon from the south at 30 degrees, the middle darkness
  level, the moon's shadow two ranges to 400 m. After a second review:
  shade lifted off black (AgX's toe, by a colour correction), the water's
  moonlit sheen, lit windows warmer and dim seen edge on, the city glow
  paler. Looked at in pictures from fixed views and along the citadel
  film's shots, not flown through in the game. Bench at 3840x2160 before the
  second review: streets 133 to 136 fps, walls 149 to 150, keel360 186 (day
  about 133, 145, 190); after it, on a busier machine the same morning:
  night streets 131, walls 141, keel360 175, day walls 124, keel360 189.
  The worst frame's script time (5 to 6 ms in some runs) is not the night
  map's: frame by frame (bench `--series`), day and night alike have some
  10 frames in 8,000 over 2 ms. From the fields the tier walls hide nearly
  every house, so the city's lights show mostly from above.
- Smoother frames and loading (after 0.5.2, Fable's step 3), measured
  2026-12-18 at 3840x2160. At the game's settings (FSR 2 from 77 %): day
  streets 147.6 fps (slowest 1 % 80.8), walls 157.1 (90.3); night streets
  159.3 (94.9), walls 176.3 (100.8). The day streets' slow frames are where
  the path hops over tier 2's cliff and runs along tier 3 (about x -90,
  z 310, 75 to 90 m up): some 11,000 draw calls, 6,000 of them shadows, CPU
  and GPU time adding up. Tried: a swapchain of 3 (worse: 1 % 65 against
  79); the clutter casting no shadow (`--toggle=clutter_shadows`: +3 %,
  1 % 78 -> 82; a quality trade, not adopted); the clutter hidden (+11 %,
  1 % 95: what it costs to draw). Loading Citadel v2 from 18.8 s to 13.9 s
  (kit_lod.gd's bake: a cache that never hit for the props, and the squares
  merged in parallel by MeshMerge.merge_many); a loading screen
  (loading.gd) whose bar moves only while the map is read, as the main
  thread does the rest.
- After 0.5.2, from Fable's list: the plane levels itself in the built-in
  controller's angle and horizon modes (45 degrees of bank, 25 of pitch at
  full stick; a core test flies it off the catapult and back level from a
  30 degree bank); the hill shader's optional `weathering` of the keel and
  cliffs seen from afar (left off: pictures at 0, 1 and 2 for the user);
  the night's lantern light volumes looked at frame by frame in flight under
  FSR 2 at 77 % (`tools/flyin.gd --step=0.33 --settle=1`): steady. The
  helicopter's throttle hold: C in flight, or a radio switch set in the
  controller's mapping; the built-in controller stops the motor and
  ArduPilot gets the interlock lowered while armed (a core test and an
  autopilot test with a power recovery); PX4 and Rotorflight are not told.
- The waterfall (0.5.1): fine streaks along the fall, ragged thin edges,
  relief that catches the light (shaders/cascade.gdshader), and spray at
  its foot (waterfall_spray.gd), day and night. Looked at in pictures.
- Simpler forms for the far house squares (after 0.5.0, Fable P3,
  `POLOT_FAR_LODS=1`): Godot's simplifier over the 691 baked squares on the
  worker threads, 4.8 s at load. Off: keel360 190.6 -> 196.1 fps, walls
  +1.5 %, streets even; looked the same in pictures. Also measured and left
  as they are, for the user to compare (pictures in the scratch A/B
  folder): the shadow filter at 2 and the mesh LOD threshold at 2 px
  (streets +4 to +10 %, the filter's shadow edge a little grainy close up);
  render scale 0.5 / 0.77 / 1.0 on the streets: 164 / 149 / 134 fps;
  SSIL: no difference to be seen.
- The bought trees' shadows (after 0.5.0): the whole trees had gone on
  casting their full shadows out to their hand-over (360 to 480 m) on top
  of their cards' from 200 m: the shadow-only copy `maps.md` describes had
  never been written. Now it is (tree_impostors.gd). Shadow triangles on
  the streets 15.2 to 10.2 million; bench at 3840x2160, old and new in
  turn, twice: streets 127.4 / 121.2 against 136.2 / 126.1 fps, walls
  135.1 / 127.2 against 150.8 / 136.1. No difference seen in pictures.
- Citadel v2's fields (0.5.0): hills, valleys, marshes over 6 km square
  round the city (Terrain3D, `tools/build_citadel_v2_terrain.gd`). All 381
  gates clear; the racing lines over the citadels verified (272), one
  (grand tour, championship, x12) planned again on v2. Bench at 3840x2160,
  same day: streets 124.8 fps, walls 124.4 (129.8 and 139.2 that morning
  without the fields; 130 for both later that day without the terrain),
  fields 288. Looked at from the air and close up, not flown through in
  the game. The marsh pools are flat faces, jagged where they meet the
  banks on the 2 m grid in places; some lie among orchard trees.
- The far kit pieces keep their size (to 0.8 m) since 0.4.7: before, the
  simplest form Godot made of each was taken, and the round towers on the
  tiers lost their cone and most of their top beyond 200 m; the gothic
  houses' steep roofs were a quarter of a roof far off and are now one flat
  slope. Over all copies the far forms are 19.1 million triangles (19.4
  before). The outer wall's kit ashlar costs nothing measurable (streets
  129.8 fps, walls 139.2, same day as 128 to 129 and 138 to 141 without).
- The far kit houses (beyond 200 m) are baked without their corner, ridge and
  edge pieces and with 512 px pictures: plainer than the originals, not yet
  looked at in flight. On the generated citadels the bake has not been
  checked in the game.
- Occluders follow the colliders: in v2, a house moved by hand without its
  hidden block keeps hiding what was behind its old place until
  `tools/build_citadel_v2_occluders.gd` is run again. The terrain and the roofs
  hide nothing.
- With the bought kits the citadel is heavy: 20 to 45 million triangles a
  frame. `citadel_simple` is the same city without them (2 to 3.5 million).
  It was measured on the RTX 5090 only, never run on a weak card, and it has
  none of the kit's white towers on the ring walls of tiers 2 to 7, so the
  two cities are not solid in exactly the same places. The outer wall and
  its towers are the same on all three.
- The outer wall's galleries, tower passages and rooms, stairs and
  wall-walk, the cisterns under the squares, and the
  works of `citadel_works.gd` (bridges, foot stairs, hoist, cistern heads
  and the rest) were checked by dropping the drone onto them and in
  pictures; nobody has flown them. A drone set down on any of the stairs
  slides to the bottom.
- The foot stairs and cistern heads are placed by rule. With the bought
  kits, a planted tree or a garden bed may stand in one of them: not looked
  at site by site.
- Culverts, water mains, the valve house, drains, wood yards, mill races,
  fords, garden plots and the gates' leaves and portcullises are drawn
  only. Tiers 2 to 5 have real cisterns under their squares; tier 1 and the
  citadel have only a well head, with nothing beneath.
- The village greens, garden plots, cistern heads and the lodge by the
  seventh gate look for free ground by rule; a few may sit oddly. Only one
  village, one mill and one gate were looked at in pictures.
- A house of tier 1 may stand in front of the passage into a tower.
- The three smithies were looked at in pictures on `citadel` (kit forge)
  and `citadel_simple` (drawn forge). The sewers, the main under the saddle and the cavern were checked by
  setting the drone down in them and down an inlet shaft, and in pictures;
  not flown. They are 3.4 m square and the inlet shafts 1.4 m: tight. The
  bars over the inlets are drawn only. Tier 1 has a groove instead of a sewer, up to 7 m deep and 0.6 m wide,
  under solid tiles with holes. The falls
  (gutters, the groove and fresh water 1 in 200, sewers 1 in 100) are built
  into the geometry; no water is simulated flowing.
- Tier 1 now stands on a stone floor in the model, and the land mesh is
  left out under the city (`CITY_FLOOR` in `citadel_land.gd`). The cavern
  is wholly below the plain, because the land's surface would otherwise
  cut through it.
- On the kit maps no cherry tree is planted on tiers 1 to 5 any more (a
  birch or a cypress stands in its place: a quarter of the triangles), the
  street trees stand closer together (1,355 trees in all, 1,267 before),
  and no tree may stand on the road: `on_the_road` in `citadel_extras.gd`
  bars each tier's main street, the ramps, the ground at every gate and the
  gate court. Looked at in four pictures.
- The barbican before the main gate and the tiles over tier 1's groove were
  checked by dropping the drone on them and in pictures. The first gate of
  the citadel's lap stands inside the barbican's passage.
- The canal along tier 2's wall passes through the bases of the kit's
  towers on the kit maps (not looked at there), and the trough in the
  lowest gallery crosses each arcade opening at hand height, which leaves
  about 2.5 m of opening above it. The risers that would fill the trough's
  tanks are not modelled.
- Houses on tier 1 that are taller than 10 m stand in front of some arches
  of the outer wall's lowest galleries.
- The towers' shadow shapes are in the built map but were never clearly
  confirmed in pictures.

**Autonomy.**
- With the realistic GPS the Citadel's missions do not fly as planned: the
  fix goes in the barbican's tunnel and PX4 lands there, and in the street
  behind the main gate PX4 will not arm on 7 satellites. Real. The optical
  flow now keeps position mode holding without the GPS (tested under a
  roof); the mission through the tunnel has not been tried with it.
- The optical flow sensor is worked out, not rendered: what it looks at
  counts as textured unless the map marks it as water (the islands' sea,
  the valley's lake, the citadel's channels) or plain (metadata `surface`,
  used nowhere yet), and the light is the time of day's, not counting the
  shade of a roof or a tunnel. No motion blur, no rolling shutter, no
  delay. The FPV setup sends it to PX4 but does not fuse it.
- ArduPilot gets the optical flow over MAVLink (`FLOW_TYPE 5`) and reports
  it, but its EKF3 still navigates by the GPS alone: using the flow needs
  its source sets set up (see `autonomy.md`), not tried.
- PX4 1.18 takes no mission waypoint at a height over the terrain; terrain
  following is position and altitude mode only (`MPC_ALT_MODE` 1).
- ArduPilot 4.7.3's JSON interface reads its rangefinder only when the line
  also carries `"attitude"`, which POLOT therefore sends (a bug there).
- ArduPilot's realistic GPS is partial: no fix field in its JSON interface,
  so the fix, satellites and accuracy are set as `SIM_GPS1_*` parameters
  while it flies, and its height error is its own.
- The offboard test misses its bounds under heavy load (other builds
  running): run it on a quiet machine. So does PX4's plane off the
  catapult (beside 72 busy processes the firmware missed a tenth of its
  steps and the plane came down on its wheels; alone it sags to 0.85 to
  0.94 m against a limit of 0.5, the same with the propeller either way);
  the test says so when the firmware was starved.
- The video costs about 3 ms a frame at 4K and arrives some 70 ms late, twice
  a real digital link: for watching, not for flying by.

**Input.** The radio over a flight controller's receiver
(`crsf_input.rs`): on the Flywoo F405S AIO (Betaflight 4.5.1, CRSF on
UART1, built-in ExpressLRS receiver) it was bound to the Radiomaster Boxer
with the sim's bind command and the sticks were then read through the
bridge in the `monitor` example. Not yet flown with in the game. The
receiver goes into its Wi-Fi mode a minute after power-up if it finds no
radio, and then answers nothing: switch the radio on first, or replug. Until 0.12 any Betaflight board plugged in while the sim
ran was put into passthrough, unless `POLOT_RECEIVER=off`; now only a board
chosen under Controller map is (or one named in `POLOT_RECEIVER`), on
every system. Settings from before with the receiver chosen and no board
named still take whichever board is found, until the Controller map is
next opened.
A board with the hardware-in-the-loop build is never bridged: with another
flight controller than it chosen, the sim reads its receiver's channels from
its answers (`betaflight_hitl::pass_sticks`, 2026-12-22; also on Mac and
Windows; since 0.12 on every system only when the receiver is chosen under
Controller map, or once the board has flown the craft).
Tested against a pretend board on a pseudoterminal, passing and flying by
turns three times over in the game's library, and by the user with the
Flywoo on a Mac (2026-12-24); not on Windows. There and on a Mac a board that
has flown the craft is read afterwards without being chosen.

**The Kayoumini shaking** (reported 2026-12-24, 0.9.2 on the M3; from its
flight logs, two faults). On the user's board, with their own high tune and
the battery that never sags: 33 Hz in roll, growing with the throttle. Shown
in process with the outputs 2 ms late; gone, up to 3 ms and with uneven
delays, once the gyro is sent ahead by the delay (`BetaflightHitl::lead`).
Not yet flown on the board again. On the built-in controller: 1 Hz in roll
from half throttle up, its gains having been turned down for slow motors; the
light quads now keep the racer's (`the_light_quads_do_not_wobble_with_the_throttle_up`).
Flat out the 3" still sways there after a turn, by some 65 deg/s.

**The Kayoumini hanging with the throttle shut** (reported 2026-12-24): from a
hover it sank at 2.5 m/s, on the built-in controller and on Betaflight alike,
its motors swinging between idle and half, where the racer fell at 19 m/s
after four seconds. The wake's turbulence, at 12 Hz for every craft, rang its
controller, and the swings added up to nearly its weight. Now a swing takes
35 turns of the rotor (about 6 Hz there), smoothed twice: it falls at 13.6
m/s after six seconds on the built-in controller and 15.9 on Betaflight's
stock tune. On its owner's tune it still hangs by turns (4 to 10 m/s). In a
steady descent at nine tenths of the downwash the wobble is much as it was
(racer on Betaflight 19 deg/s RMS against 25, the 3" 24 against 35, the
Air75 49 against 50). How the real ones fall was not measured.

**Firmware that also flies** (`build-betaflight-hitl.sh --flyable`,
`USE_HITL_FLIGHT`, 2026-12-22): builds for the BETAFPVG473 and the
FLYWOOF405S_AIO; the sim restarts such a board into hardware in the loop
before using it. Run on the user's Air75 (BETAFPVG473) from an M3 MacBook
Air, 2026-12-22, without propellers: ordinary Betaflight at power-up, its
gyro, OSD and receiver found; restarted into the loop by the probe, every
frame answered (median 0.88 ms, 99 % 1.5 ms, worst 4 and 11 ms in two
runs), GPS taken; ordinary again after a replug, `diff all` the same. The
user flew the racer in the sim with it. Not hovered; the Air75 airframe not
yet flown with it. The same checks passed on an HDZERO_AIO15 (a minute of
frames, median 0.85 ms). That board once stopped answering on USB, half a
second from the Mac's charger being connected, until replugged: cause not
known. Found meanwhile and fixed in the patch, for G4, F7 and H7: ST's USB
library could forget that it was connected if told of a suspend twice, or of
a wake-up with no suspend before it (not that board's trouble, by the look of
it; built, not yet run on a board).
It keeps the craft's flying settings: in the loop `yaw_motors_reversed` is
ignored, the sim's GPS is on and the video transmitter is at its lowest
(the saved values checked unchanged; the transmitter's power not measured).
To try, in this order, without propellers: it starts as ordinary Betaflight
(sensors, `version`, receiver); motors turn from Configurator; the sim
restarts it, flies it, and its motor pins stay still; it is ordinary again
after a power cycle, its settings unchanged. Only then a hover.

The radio or gamepad is read directly from Linux's input layer
and needs read access to `/dev/input`. Since 0.12 a device becomes the
controller only once a stick on it is moved or a button pressed, or when it
is the one chosen by name; until then the keyboard flies. Before, a device
that was only plugged in took the keyboard away.

**The helicopter.** A model of the usual kind, not a validated one: uniform
inflow, flapping as a first-order lag with no cross-coupling of the axes
(a real head's pitch-roll coupling is left to the flight controller to
cancel, and there is none), no retreating blade stall or compressibility,
the governor an ideal PI loop in the ESC. The power it hovers on (about
660 W from the pack) is on the low side for a 700 (a light one at a gentle
headspeed). With the throttle stick low on the ground the collective is
-12 degrees, which pushes it down and draws some 60 A while the rotor is at
speed. The sound is the multirotors' synthesis: the main rotor's blade
passing is a low thump, the tail rotor turns three times faster than the
sound's top speed and is held at its loudest. Lessons and courses are laid
out for multirotors; the racing line is not worked out for it.

**Windows.** `scripts/build-release.sh --windows` builds it here
(`dist/POLOT-windows.zip`, 2.0 GB at 0.11; with 0.12's map tiles about
2.7 GB, in two parts, estimated): the library cross-compiled with zig,
Terrain3D with MinGW's GCC, Godot's Windows template. Run under Wine on
the RTX 5090 (Vulkan): Citadel v2 by day and night drawn whole, terrain
included, at 150 to 165 fps at 1920x1080. Never run on Windows itself, and
not going to be here (no such computer): released with that said. Not signed. Sticks come through Godot's joystick input there (same
mappings; checked in unit tests, not with a device on Windows); only the
built-in flight controller; no real-time priority for the sim loop (under
Wine its worst wake-up was 1.6 to 2.8 ms, 1.3 to 1.6 % of steps late).
**macOS.** `scripts/build-release.sh --macos` builds an app for Apple
Silicon here (`dist/POLOT-macos.zip`, 1.5 GB at 0.10, about 2.7 GB in two
parts with 0.12's music and tiles, estimated); run by the user on
an M3 MacBook Air with the Boxer as a USB joystick, 2026-12-22; hardware in
the loop from it too, on a BETAFPVG473 and an HDZERO_AIO15. No build since
0.10 has been started on a Mac.
**Other platforms** (ARM Linux, Android): shelved; the code compiles for
them, nothing was run.

**Two players on a split screen** (`godot/split.gd`, 2026-12-22; Fable's
design): built and tested by scripts, not yet flown by two people, nor on a
Mac. With 0.12 the matches (`godot/versus.gd`: race, deathmatch, chase), a
tow for two, one pair log for both, and F11 over both halves; all on the
built-in controller, all by script only. A radio's message can lie over the
right half's readout for a few seconds. The mode itself at 3840x2160, FSR 2 from 77 %, both craft climbing away
from the spawn for 12 s, one run, average (slowest 1 %) fps, two players /
one: valley 323 (196) / 412 (227), Citadel v2 106 (55) / 179 (99), by night
125 (64) / 193 (105). Left to do: Terrain3D's detail and the night lanterns
follow player 1 only; other flight controllers than the built-in one; a
controller map for player 2. Before it was built, the speed of two views measured first, with `bench.gd
--split`, at 3840x2160, FSR 2 from 77 %, two runs each (night's single
view three). Average fps, one view / two near each other / two apart:
Citadel v2 streets 153 / 105 / 102, walls 164 / 102 / 114, fields 349 /
275 / 284; by night streets 147 / 94 / 104, walls 179 / 127 / 123, fields
360 / 296 / 303; valley 383 / - / 344. The slowest 1 % of frames on the
streets: 93 one view, 56 near, 70 apart. A little flattering when apart:
the second view's grass, near trees and lanterns were not drawn for it,
and there was one flight display. The fisheye lens' view has no occlusion
culling; with it, streets 108 -> 114 fps, walls even.

## Things to remember when working on it

- **Licensed scenery.** `godot/fab_assets/` and `godot/.godotfab/` hold bought
  kits and are git-ignored. They may be used in the game but not
  redistributed, and not used to train AI models. Anyone cloning the
  repository gets only the maps that do not need them.
- **Scenery pack pictures** for the start screen are
  `godot/fab_assets/<pack>/polot_thumb.jpg`, kept with the pack and so
  not in the repository. `scripts/pack_thumb.gd` takes candidates for a new
  pack. The built-in maps' pictures are in `godot/maps/thumbs/`.
- **The radio** (`godot/radio.gd`) is an autoload in `godot/project.godot`.
  It was tested with generated tones and a silent audio device: the keys,
  the order of play and the skipping of a broken file, not how it sounds.
- **Left out of commits on purpose:** `.claude/` (worktrees), the symlinks
  in them, and import-made `*.uid` files nobody asked for.
- **The citadel's three scenes share everything.** `citadel`,
  `citadel_fancy` and `citadel_simple` are one script
  (`godot/maps/citadel.gd`) with the switches `fancy` and `simple`; a change
  to the geometry lands in all three. The outer wall
  (`godot/maps/citadel_ramparts.gd`) is about 495,000 triangles and replaces
  the greybox's `wall_outer`, which stays in the model, hidden, because the
  houses that lean on the wall still read it. The brief's once-planned items
  are built by `godot/maps/citadel_works.gd` from
  `godot/maps/citadel/land/works.json`, which the generator writes; nothing
  in the brief is `planned` any more and the model has no `TODO` nodes. The design brief describes
  the built wall; it is generated, so change
  `godot/maps/citadel/tools/build_citadel.py` and run it again, not the
  brief.
- **Flight displays** are drawn by `godot/osd.gd`; `godot/main.gd` hands it
  the numbers every frame. The chosen style is kept in `hud.cfg` in the
  game's user-data folder.
- **Turtle mode and noclip** live in the core (`Sim::turtle`,
  `Sim::noclip` in `crates/core/src/sim.rs`), so they work the same under
  every flight controller.
- **Commits go straight to `main`** and are pushed to GitHub
  (`koziserek/POLOT`) only when asked.
- **Tools come from Nix.** Godot, cargo and make are run through
  `nix shell`; the firmware build scripts fetch their own tools.
- **Headless Godot runs reorder `godot/project.godot`.** Put it back with
  `git checkout godot/project.godot` before committing.
- **Motor order.** A quad's rotors are in Betaflight's order (rear right,
  front right, rear left, front left); the hexa, x8 and x12 are in
  ArduPilot's order for their frame; PX4 is told every rotor's position, so
  any order works there.
- **Axes.** Godot's: X right, Y up, -Z forward. Positive body rates are
  nose-up about X, nose-left about Y, roll-left about Z, the opposite of
  each stick's positive direction. The firmwares get north-east-down
  (`crates/runtime/src/frames.rs`).
- **Adding an airframe** means a parameter set in
  `crates/core/src/airframe.rs`, a name in `godot/settings.gd`, and for a
  new rotor layout an entry in `frame()` in `ardupilot.rs`. The gains follow
  by rule. Add it to the `flies!` list in the tests, and to the Betaflight
  lists (`betaflight_cannot_fly` in `crates/godot/src/lib.rs`,
  `controller_flies` in `settings.gd`) if Betaflight should fly it.
- **The documentation is split** (0.12): the README is what a newcomer
  needs; the reference is in `docs/` (`flying.md`, `craft.md`, `maps.md`,
  `controllers.md`, `two-players.md`, `recordings.md`, `firmware.md`,
  `autonomy.md`, `options.md`, `how-it-works.md`, `building.md`,
  `testing.md`). A new option goes into `options.md`, a new key into
  `flying.md` and `main.gd`'s `HELP`.
- **A new airframe wants a model** (`godot/craft_<name>.gd`, a line in
  `drone_model.gd`) and passes `craft_model_test` or `plane_model_test`.
- **Anything of other people's put into a build** wants its licence in
  `scripts/build-release.sh`'s `licences/` folder, in `flake.nix` and in
  `godot/licences.gd`'s list; the build stops without it.
- **The flight log's format** is numbered in its first line (`# POLOT flight
  log 2`, `# POLOT pair log 1`); readers pass over what they do not know.
  Change the number when a column's meaning changes.
- **Untracked files stop the build** (`scripts/build-release.sh` refuses
  stray ones): commit before building a release.
- **Fixed ports, one firmware at a time:** Betaflight UDP 9002 to 9004, TCP
  5761 (configurator) and 5762 (its status); ArduPilot UDP 9202, 14570 (its
  status) and 14562 (the realistic GPS's parameters, and the optical flow); PX4 TCP 4560, UDP 13280
  (its status), offboard programs UDP 14540; ground stations UDP 14550;
  video UDP 5600; the map server TCP 8123 (this computer only).

## Reviewed before 1.0 (2026-12-22, by Fable)

Its blockers, fixed: a small quad could fall through the ground at speed
(contact is now looked at along the way); a flyable board restarted out of the
loop could arm on the desk (not now, until its power is cut; checked on an
HDZERO_AIO15 and a BETAFPVG473); `fc-image.sh` could have written to another
STM32 in its bootloader; the Boxer's switch layout was every radio's; nothing
checked a release (`scripts/check.sh`); the firmware went out without its
licence. Its other findings, each as it stands after 0.12:

- **A low picture setting, full screen and a frame cap**: done in 0.10.0
  (`godot/quality.gd`). Still not measured on an M3 Air: `POLOT -- --bench
  --map=res://maps/valley.tscn --minutes=8` (`godot/bench_app.gd`); the
  user means to fly that benchmark after 1.0.
- **On a Mac and Windows "Betaflight on your flight controller" spoke to
  every serial port**: done in 0.12. Only ports whose USB numbers fit a
  Betaflight board (0483:5740, 2e3c:5740, 314b:5740) are opened, on a Mac
  only if the device also names itself Betaflight
  (`crates/runtime/src/usb_ports.rs`). Compiled for both, run on neither;
  on Windows an STM32 printer on 0483:5740 would still get one MSP
  question.
- **On Linux the receiver bridge took any Betaflight board unasked**: done
  in 0.12. A board is opened only when the receiver is the device chosen
  and it is the board named, or it has flown the craft, or its port is
  named in `POLOT_RECEIVER`. Not tried with a real board.
- **The plane did not taxi below 55 % throttle**: done in 0.11.0 (14 %).
- **A stray joystick locked out the keyboard**: done in 0.12. A device is
  the controller only once moved or chosen. On Linux tested with virtual
  devices; the Mac and Windows path unrun.
- **The islands worked out their sea before the first picture**: done in
  0.12, behind the loading screen over the first frames. Found on the way:
  the sea was not bit for bit the same from run to run; mended in
  0.13.0 (above).
- **The Linux build runs through XWayland**: kept in 0.12; since 0.13
  the build talks to Wayland by default, as `run.sh` and the Nix package
  do. Godot's Wayland driver could hang at exit; POLOT's library handles
  that since 0.12.1 (above).
- **Flight logs were never deleted**: done in 0.12 (the newest 200 or
  500 MB kept, a choice on the start screen).
- **Godot's own licence notice was not in the builds**: done in 0.12. Every
  build carries `licences/`, the build stops without it, and the start
  screen has "Licences". The flake's part is parsed, not built; the MinGW
  runtime on Windows has no notice.
- **The README wanted splitting**: done in 0.12 (`docs/`).
- **Stick calibration**: done in 0.12 (Controller map, Sticks). Not done
  on a real device.
- **A ghost of the best lap**: done in 0.12 for a head-to-head race on the
  split screen (your own best lap of the match, or the other player's).
  Still open: a ghost for a pilot racing alone.
- **Replay**: done in 0.12 (F11, and Recordings on the start screen), with
  both craft of a tow or a match. What it leaves out is listed in
  `recordings.md`.

## Open

1. Optical flow: fly the Citadel's mission through the barbican's tunnel
   with it (PX4), and set up ArduPilot's EKF3 to use it.
1. Fly the new airframes and firmwares by hand and retune.
2. The freeze: if it comes back, the newest file in `freezes/` in the
   user-data folder names the call the main thread waits in (since
   0.13). The water is cleared of it. Then the stable NVIDIA driver.
3. Hardware in the loop: turtle mode, GPS rescue and position hold flown
   with it; an F7 and an H7 board.
4. Citadel v2 to a steady 120 fps at 4K: the slowest frames and hitches,
   the near kit houses (still one draw per piece per square), the shadow
   pass (about 4.5 to 5 thousand draws), the bake's load time; then check it
   on the user's display, and FSR 2 in fast flight.
5. Planes: a V-tail; landing one by hand; ArduPlane's and PX4's levelling
   modes from the game (the built-in controller's are in since 0.12).
6. Fly the citadel's galleries, stairs, bridges, cisterns and sewers and
   the new displays; decide whether the limewashed gallery interiors stay
   and whether the sewers (3.4 m square) want widening.
7. Compare turtle mode's choice of motors with Betaflight's, and try it
   with each firmware flying.
8. Run `citadel_simple` on a weak graphics card.
9. Citadel, still open: the brief asks for nothing more except a pond at
   each mill. Not built: cisterns under tier 1 and the citadel, the
   inside of the towers above the wall-walk, gates that move.
10. The radio through the flight controller's receiver: fly with it in the
    game and check throttle, yaw and the arm switch; measure its delay
    against the cable.
11. Before 1.0: the next release flown by hand (both whoops, the Kayoumini, the citadel's
    line, a split screen with two people), and a first start with no settings
    on each system. With 0.12 that list has grown by everything in "What
    0.12.0 brought": a match of each kind and a tow for two with two real
    controllers, a replay worked with the mouse, the minimap, a plane in
    angle mode, the stick calibration, the receiver's board list with a
    board plugged in, and the Mac and Windows builds started at all.
12. Wayland: the Linux build takes it by default since 0.13; the user
    has yet to run that build (on NixOS). Not tried on another Linux or an
    X11-only desktop.
13. The islands' sea: mended in 0.13.0. Open from it: whether the wet
    sand and foam at 71 Hz look right in motion (`GROUND_EVERY` 1 is finer
    and costs 0.03 ms a picture).
14. The Air75's and the Kayoumini's motor resistances (0.3 and 0.37 ohm
    against windings of roughly 0.1 and 0.14 from memory): their
    zero-throttle overshoot of 11 % and 15 % hangs on them.
15. The planes' propellers: turned the usual way in 0.13.0, on the
    user's word. Whether the wing's pusher should turn the other way is
    open.
16. The helicopter stands 10 to 15 cm taller than a real 700; lowering it
    needs the drawn gear made again and a re-trim.
17. ArduPilot on a real board: the firmware is not flashed onto the Flywoo
    for now, and the game's side of ArduPilot in the loop stays unbuilt.
18. The M3 benchmark (`--bench`), which the user will fly after 1.0.
19. Smaller things left by 0.12: Recordings does not keep the start
    screen's unsaved choices before a replay; a ghost for a pilot racing
    alone; a start-screen line for the minimap; Medium measured without
    ambient occlusion; the minimap's worst frames on a quiet machine; the
    tiles as one download of their own for all three systems (0.76 GB)
    instead of inside each.
