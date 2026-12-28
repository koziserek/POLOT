# Tests and the benchmark

Part of POLOT's documentation: [README](../README.md), contents there.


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

`scripts/check.sh` runs the lot before a release: `cargo test` over the
workspace, Betaflight in process, every script in `godot/tests/*_test.gd`,
every map and craft started headless, and the board scripts against
pretend devices. What each suite covers and how it last came out is in
[STATUS.md](STATUS.md#tests).

Every game test is run the same way, with the sound off:
`godot --headless --audio-driver Dummy --path godot -s tests/<name>.gd`. It
quits with 1 if a check failed. The game tests that came with 0.12:

| Test | What it checks |
| --- | --- |
| `craft_model_test` | every multirotor's and the helicopter's model against the sim: a rotor drawn on every rotor and as big, the lowest thing drawn where the sim stands the craft, the camera in the nose, what moves moving |
| `plane_model_test` (extended) | the five planes' models; each propeller turning as the sim's and throwing the air back; the wing's propeller coming to rest level |
| `plane_modes_test` | all five planes through the `/` key: acro, view only, angle, horizon on the built-in controller |
| `tow_blocked_test` | a tow whose pattern or landing spot is blocked stays on the ground and says why |
| `tow_two_test` | a tow by two scripted pilots, both role orders: take-off, climb, each half's camera and readout, F10 for each player, the release by key and by radio switch, both programs landing after a hand-over, a reset |
| `versus_race_test` | the head-to-head race: the locked start, the head start worked out from the racing lines, the gap on both displays, the ghost, the winner, the rematch, a straight fight where there is no line |
| `versus_deathmatch_test` | rays stopped by the ground and a tower, hits and life, the beam as each player sees it, shot down and back, the keys, both ways of winning |
| `versus_chase_test` | scoring while close behind, the change-over, the leader on the ground, the winner |
| `versus_realism_test` | what a hit, a crash and a reset cost at each of the three levels |
| `input_test` | the stick calibration and the controller pick-up rule through the game's library |
| `flight_log_test` (extended) | the log's `#` lines and new columns |
| `replay_test` | a recorded flight shown again: position and attitude against the flight, the sim's clock standing still, F11 and back, a log of 0.11 loading, a missing map refused |
| `pair_log_test` | the pair log written, listed and replayed for a tow, a tow of two pilots, a deathmatch and a race; the two craft's clocks; a file cut short; a file of a later version |
| `minimap_test` | the georeference against the tiles, threaded tile reads and their cache, the fallbacks, the keys and options, the path's length bound, a recording |
| `map_server_test` | the tiles served over HTTP as `scripts/qgc/serve.py` serves them, finer zooms cut and enlarged, the plain tile, the folders looked in; since 0.13 WebP tiles going out as PNGs of exactly their picture, and `serve.py` started beside the game's server and held to the same answers where python3 with Pillow is on the path (not in `scripts/check.sh`'s shell) |
| `menu_look_test` | the start screen's look: the theme and its typefaces in force, and at each window size nothing outside the window or lying over another |
| `menu_craft_test` | the craft on the start screen's picture: the model the flight draws, made off the main thread, a tow shown as tug and glider |
| `licences_test` | the licences window and the engine's notices written out |
| `options_test` (since 0.13) | every option's wrong values and misspelt names refused with one line; the list of options held against what the scripts read |
| `close_test` (since 0.13) | closing the start screen's window and Escape keep what was chosen |
| `shore_test` (since 0.13) | the islands' sea: the steps owed per frame and the wet sand's cadence; with a window, the swell bit for bit the same over runs |

In Rust, 0.12 added tests for the big craft's stop after a turn with the
throttle shut, the planes levelling from a steep bank, the tug's landing
across a wind, the blocked tow, two pilots on one tow, the serial ports
chosen without being opened, the receiver's board choice, the device
pick-up rule, the calibration's arithmetic, the keeping of flight logs,
the flight log's reader and the pair log; and three more for virtual
controllers (`--test virtual_pad`: a stray joystick, two players by
movement, a calibrated pad).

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
