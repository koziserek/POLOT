# POLOT

FPV drone simulator with a Rust core and a Godot 4 front end, built around a
low-latency control loop and real Betaflight firmware. It flies quads from a
23 g whoop to a 24 kg coaxial hexa, five planes and a helicopter, on its own
flight controller or on real Betaflight, ArduPilot, PX4 and Rotorflight,
with a radio, a gamepad or the keyboard.

![Citadel v2, the largest map](godot/maps/thumbs/citadel_v2.jpg)

**New here?** [Your first flight](docs/GETTING_STARTED.md): download, plug in,
fly.

What state it is all in, what has been checked, the caveats, and how to
reach the firmwares' configurators: [docs/STATUS.md](docs/STATUS.md).

A film of Citadel v2 (65 s, with music), made with the game's film rig
(`scripts/film/`): [3840x2160](https://github.com/koziserek/POLOT/releases/download/v0.4.6/POLOT-citadel-2160p.mp4)
(1.1 GB) or [1280x720](https://github.com/koziserek/POLOT/releases/download/v0.4.6/POLOT-citadel-720p.mp4)
(97 MB). They hang on the 0.4.6 release but are not part of the game's
download.

## Contents

Here: [get it and run it](#get-it-and-run-it), [the first
flight](#the-first-flight), [the keys most used](#the-keys-most-used),
[what 0.12 brought](#what-012-brought), [licence](#licence). The rest is in
`docs/`, one file to a subject:

| Read | For |
| --- | --- |
| [Your first flight](docs/GETTING_STARTED.md) | from download to a first lap |
| [Flying](docs/flying.md) | the start screen, picture quality, every key, flight modes, flight displays and the flight director, the minimap, camera tilt and stick curves, setups, text size, turtle mode and noclip, the radio's music |
| [The craft](docs/craft.md) | the sixteen airframes, the planes, towing a glider, the helicopter |
| [Maps, tracks and racing](docs/maps.md) | the maps, the citadel in full, the flying school, racing and the racing line, scenery packs, tracks |
| [Controllers](docs/controllers.md) | which gamepad or radio is flown with, the controller map, stick calibration, the radio through a flight controller's receiver, which serial ports are spoken to |
| [Two players](docs/two-players.md) | the split screen, the matches (race, deathmatch, chase), a tow for two |
| [Flight logs, recordings and replay](docs/recordings.md) | the flight log, the pair log for two craft, Recordings, replay and its keys |
| [Flight-controller firmwares](docs/firmware.md) | Betaflight on the PC and on a board of your own (hardware in the loop), Rotorflight, ArduPilot and PX4 |
| [GPS, optical flow, missions and video](docs/autonomy.md) | the sensors for autonomy, missions with QGroundControl and the map server, PX4's autonomy setup, video to QGroundControl |
| [Options](docs/options.md) | every command-line option and environment variable |
| [How the sim works](docs/how-it-works.md) | the loop, the flight model, loop timing and real-time priority, collisions |
| [Building](docs/building.md) | the source tree, building and running from it, NixOS, a build to hand out, Terrain3D |
| [Tests and the benchmark](docs/testing.md) | what the tests are and how to run them, the benchmark |
| [Where POLOT stands](docs/STATUS.md) | what each release brought, what has and has not been checked, known problems, what is open |

## Get it and run it

Everything is on the
[release page](https://github.com/koziserek/POLOT/releases/latest). You need
a graphics card with Vulkan, or an Apple Silicon Mac.

GitHub takes files of up to 2 GiB, and since 0.12 the citadel's map tiles
are in the downloads, so a download may come in parts
(`NAME.part-0`, `NAME.part-1`). Join them first; `NAME.sha256` lists what
the pieces and the whole must hash to.

**Linux** (x86-64):

```sh
cat POLOT-linux.tar.gz.part-* > POLOT-linux.tar.gz
tar xzf POLOT-linux.tar.gz
./POLOT-linux/POLOT.x86_64
```

It runs on X11 (on a Wayland desktop through XWayland).
`POLOT_DISPLAY=wayland ./POLOT-linux/POLOT.sh` talks to Wayland itself;
on KDE with an NVIDIA card about every other exit then hangs and the
program has to be killed. With Nix, nothing to download:
`nix run github:koziserek/POLOT`.

**Mac** (Apple Silicon, macOS 13 or later):

```sh
cat POLOT-macos.zip.part-* > POLOT-macos.zip     # only if it came in parts
```

Unzip it and open `POLOT.app`. It is not signed with Apple's certificate,
so macOS blocks it the first time: allow it in System Settings, Privacy &
Security, and open it again. The 0.12 build has not been started on a Mac.

**Windows** 10 or 11, 64-bit, in `cmd`:

```bat
copy /b POLOT-windows.zip.part-0+POLOT-windows.zip.part-1 POLOT-windows.zip
```

(only if it came in parts). Unzip it and run `POLOT.exe`; Windows warns
that it does not know the program. **Nobody has checked this build on
Windows**, only earlier ones under Wine on Linux: if it does not work for
you, please open an issue.

**From the source**, with git, Rust and Godot 4.6 or newer
([Building](docs/building.md)):

```sh
git clone https://github.com/koziserek/POLOT.git && cd POLOT
cargo build
godot --headless --path godot --import
godot --path godot
```

On Mac and Windows the built-in flight controller flies, and Betaflight on
a board of your own; ArduPilot, PX4, Rotorflight and Betaflight without a
board need Linux.

## The first flight

1. Plug in a gamepad, or a radio in USB joystick mode, and **move a stick**:
   a controller is picked up when it is touched (new in 0.12). With
   neither, the keyboard flies.
2. On the start screen choose the flying school's first lesson (the School
   row in the map list opens the lessons) and press Fly, or Enter.
3. Throttle down, arm, and raise the throttle.

| | Gamepad | Radio by USB | Keyboard |
| --- | --- | --- | --- |
| Throttle, yaw | left stick | left stick (mode 2) | W / S, A / D |
| Pitch, roll | right stick | right stick | arrow keys |
| Arm | A | its arm switch (SE on a Boxer, else channel 5) | Space |
| Back to the start | B | SF on a Boxer, else the R key | R |

More, and what to do if the sticks come out wrong:
[Your first flight](docs/GETTING_STARTED.md), [Controllers](docs/controllers.md).

## The keys most used

| Key | What |
| --- | --- |
| `F1` or `?` | every key |
| `Space`, `R` | arm and disarm; back to the start |
| `/` | flight mode: acro, view only, angle (levels itself), horizon |
| `V` | view: on board, chase, from the ground |
| `P` | pause |
| `F3` | the racing line; `Enter` restarts the race |
| `F2` | next flight controller |
| `Y`, `U` | the style of flight display; show or hide it |
| `'` | the minimap: off, small, large |
| `F11` | replay the flight so far |
| `.` | mark this moment in the flight log |
| `F9` | next picture quality |
| `M`, `N` | music on and off, next station |
| `(`, `)` | text smaller, larger |
| `Esc`, then `Q` | leave |

Every key: [Flying](docs/flying.md#controls).

## What 0.12 brought

None of it has been flown by a pilot yet; it is checked by automated tests
and flights, on Linux. In full: [STATUS](docs/STATUS.md#what-0120-brought-2026-12-26).

- **Player against player** on the split screen: a race with a fair start
  and a ghost, a deathmatch, a chase, and a tow flown by two
  ([Two players](docs/two-players.md)).
- **Replay and Recordings**: every flight can be watched again, in flight
  on `F11` or from the start screen, with both craft of a tow or a match
  ([Recordings and replay](docs/recordings.md#recordings-and-replay)).
- **A minimap** in the corner ([Minimap](docs/flying.md#minimap)).
- **A new start screen**, with the craft chosen standing on the map's
  picture ([The start screen](docs/flying.md#the-start-screen)).
- **A model of its own for every airframe**
  ([The craft](docs/craft.md#airframes)).
- **Planes** level themselves in angle and horizon mode on the built-in
  controller ([Flight modes](docs/flying.md#flight-modes)).
- **Towing**: the tug steers its landing in a crosswind, and a tow whose
  way is blocked stays on the ground
  ([Towing a glider](docs/craft.md#towing-a-glider)).
- **Controllers**: one is picked up when touched, sticks can be calibrated,
  and only a board you chose is spoken to
  ([Controllers](docs/controllers.md)).
- **Flight logs** say what was flown and are tidied away
  ([The flight log](docs/recordings.md#the-flight-log)).
- **The map server for QGroundControl** is a switch on the start screen,
  and the map tiles are in the builds
  ([Missions](docs/autonomy.md#missions-with-qgroundcontrol)).
- **Builds** carry everybody's licences and come in parts
  ([A build to hand out](docs/building.md#a-build-to-hand-out)).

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

The start screen's typefaces, Barlow Condensed and IBM Plex Sans, are under
the SIL Open Font License 1.1 (`godot/ui/fonts/*-OFL.txt`). A build carries
the licences of everything in it, the Godot Engine's and the Rust crates'
among them, in its `licences/` folder, and "Licences" on the start screen
shows them.

Not in this repository, and not under its licence: the scenery packs bought
on Fab (`godot/fab_assets/`), whose licence lets their levels go out inside
a finished game but not the assets by themselves; and the radio's music
(`Music/`), which is the authors' own.
