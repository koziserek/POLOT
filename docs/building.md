# Building POLOT

Part of POLOT's documentation: [README](../README.md), contents there.

The source tree, building and running from it, the Nix flake, a build to
hand out, and the Terrain3D plugin.

## Layout

| Path | What |
| --- | --- |
| `crates/core` | Flight model (rigid body, motors, drag), collision world and contact response, the `FlightController` trait and the built-in controller. Depends only on `glam` and `parry3d`. |
| `crates/runtime` | Real-time loop, stick input (a USB radio or gamepad, or a radio receiver behind a flight controller's USB port), and the bridges to Betaflight, ArduPilot and PX4. |
| `crates/godot` | GDExtension exposing a `Drone` node. |
| `godot/` | Godot project: start screen (`menu.gd`, its look in `ui/menu_theme.gd`), map loading, cameras and keys (`main.gd`), flight displays (`osd.gd`), lap timing (`race.gd`), radio (`radio.gd`), two players (`split.gd`, `versus.gd`), replay and recordings (`replay.gd`, `recordings.gd`), the minimap (`minimap.gd`), the map server (`map_server.gd`), the craft's models (`craft_*.gd`). Maps are in `godot/maps/`. |
| `docs/` | The documentation, one file to a subject (the README lists them). `docs/STATUS.md`: what state everything is in, what was checked and how, caveats, things to remember. |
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

`POLOT_DISPLAY=x11` or `wayland` chooses the display driver for the
package, as for `run.sh` (see "The display on Linux" below).

### A build to hand out

    scripts/build-release.sh

first runs `scripts/check.sh` (tests, real Betaflight in process, every map
and craft started headless, the board scripts against pretend devices; some
six minutes; `--no-check` leaves it out), then

writes `dist/POLOT-linux/` and `dist/POLOT-linux.tar.gz`: the game as a
folder that runs on an x86-64 Linux with a Vulkan graphics card, without
Godot, Rust or this repository. In it are the game's own maps, the Bistro
if it has been fetched (which takes the build from 320 MB to nearly 1 GB),
the built-in flight controller, the music in `Music/` if there is any, the
citadel's map tiles for QGroundControl and the minimap in `qgc-tiles/` if
they have been drawn (`scripts/qgc-map.sh`; 750 MB, 14,500 files as PNG up
to 0.12.2, 59 MB as WebP after; the build says so if the folder still holds
PNG tiles), Citadel
v2's own minimap tiles in `minimap-tiles/` if they have (`scripts/qgc-map.sh
minimap`; 25 MB, 3746 files; since 0.13), and a
folder `licences/` (below). Not in it: the
scenery packs from Fab. The Bistro goes in without its sounds, one of which
may not be sold (`scripts/fetch-bistro.sh --silence` takes them out of a
level fetched earlier). The library is linked against
glibc 2.31 (with `cargo zigbuild`), so that it loads on systems older than
the one it was built on; the Steam Runtime "sniper" has that version.

**Licences.** Every build carries, in `licences/` beside the program (on a
Mac inside the app, `POLOT.app/Contents/Resources/licences`), the licences
of everything in it that is other people's work: `Godot-Engine.txt`
(Godot's own and those of the parts built into it, written out by the
engine itself, `godot/licences.gd`), `Rust-crates.txt` (the crates the
library links, with their licence texts, `scripts/rust-licences.py`),
Terrain3D's, the two of the sea, the two typefaces', the Bistro's files on
Linux, and POLOT's own as `POLOT-LICENSE.txt`. The build stops if any of
them is missing or comes out wrong. "Licences" on the start screen shows
the same. The folder `credits/` of earlier builds is gone; its files are
here. Not covered: on Windows, the MinGW runtime that zig links in has no
notice. The Nix package puts the same files in `share/polot/licences`;
that part of the flake has been parsed and not yet built.

**Parts.** GitHub takes files of up to 2 GiB in a release. An archive
larger than 1.9 GiB is cut into `NAME.part-0`, `NAME.part-1` and so on, and
the whole is removed; `NAME.sha256` beside it lists the pieces and the
whole (`sha256sum -c NAME.sha256`). The build prints how to join them:

```sh
cat POLOT-linux.tar.gz.part-* > POLOT-linux.tar.gz        # Linux and Mac
copy /b POLOT-windows.zip.part-0+POLOT-windows.zip.part-1 POLOT-windows.zip   # Windows, in cmd
```

With the tiles inside, all three downloads of 0.12 are expected to come in
two parts (estimated, before the build: Linux about 3.2 GB, Windows and
Mac about 2.7 GB). `POLOT_PART_BYTES` sets another piece size, for trying
it.

**The display on Linux.** Up to 0.12.2 the build runs on X11, on a
Wayland desktop through XWayland, with `POLOT_DISPLAY=wayland ./POLOT.sh`
as the way to Wayland. Since 0.13 it talks to Wayland itself and takes
X11 where Wayland cannot be had; `POLOT_DISPLAY=x11 ./POLOT.sh` (or
`./POLOT.x86_64 --display-driver x11`) asks for X11. The build script sets
the driver in the project for the Linux export only. Wayland has been
tried on one computer (KDE, NVIDIA). Frame times were alike (0.79 ms on
X11, 0.64 ms on Wayland in a 1920x1080 window of the flat map). `run.sh`
and the Nix package talk to Wayland by default; `POLOT_DISPLAY=x11` sends
them through XWayland. With no display to draw on, or with a driver asked
for that cannot be had, the build says what is missing in one line
(`crates/runtime/src/display_check.rs`, off with `POLOT_DISPLAY_CHECK=off`).
On NixOS `./POLOT.sh` takes the X11 libraries nix-ld lacks (libXext,
libXinerama, libXrender) from nixpkgs when X11 is wanted and nix is at
hand; `./POLOT.x86_64` alone says what is missing. Godot 4.7's Wayland driver can hang as it closes
(godotengine/godot#123059); POLOT's library handles that
(`crates/runtime/src/quit_guard.rs`, off with `POLOT_QUIT_GUARD=off`). Drop
it when Godot merges a fix.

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
has. On Windows only the built-in flight controller flies (the firmwares
are Linux programs), gamepads and radios are read through Godot rather
than straight from the system (see [Stick input](controllers.md#stick-input)), and the sim loop runs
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
flight controller flies, and Betaflight on a board of your own. The Bistro
is in the Windows and Mac builds since they come in parts anyway (it was
left out before, to stay under GitHub's 2 GiB a file). It has been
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
in the build handed out, with its licence under `licences/`. zig compiles it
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
