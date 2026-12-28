# Command-line options and environment variables

Part of POLOT's documentation: [README](../README.md), contents there.

Options go to the game after `--`: `godot --path godot -- --map=...` from
the source tree, `./run.sh --map=...`, `nix run github:koziserek/POLOT --
--map=...`, or after the program's name in a build (`./POLOT.x86_64 --
--map=...`, `POLOT.exe -- --map=...`). Naming a map skips the start screen.
Options new in 0.12 are marked **(0.12)**.

Since 0.13 a wrong option ends the game with one line beginning `POLOT:`
and exit code 2: a value that does not exist, a misspelt name
(`--mpa=flat`, with the nearest named), a value set apart by a space
(`--map flat`), or a game option before the `--`. Before, a wrong map
crashed a build and other wrong values were passed over.

## The flight

| Option | What |
| --- | --- |
| `--map=res://maps/<name>.tscn` | the map; skips the start screen ([maps](maps.md)). Without it the start screen opens. Since 0.13 the bare name is enough (`--map=flat`). |
| `--drone=<name>` | the airframe: `racer` (the default), `whoop`, `air75`, `kayoumini`, `three`, `longrange`, `heavy`, `hexa`, `x8`, `x12`, `plane`, `wing`, `glider`, `tug`, `aerobat`, `heli` ([craft](craft.md)) |
| `--fc=<name>` | the flight controller: `builtin`, `betaflight` (in process), `betaflight-sitl`, `betaflight-hitl` (a board of your own), `ardupilot-sitl`, `px4-sitl`, `px4-autonomy`, `rotorflight-sitl` (the helicopter only) ([firmware](firmware.md)) |
| `--time=<when>` | time of day: `morning`, `noon`, `golden`, `dusk` |
| `--wind=<km/h>,<from>` | the wind's speed and the compass bearing it blows from, as `--wind=20,270` |
| `--track=<id>` | `first_laps`, `sprint`, `flow`, `figure_eight`, `slalom`, `rollercoaster`, `low_level`, `technical`, `grand_tour`, `gauntlet`, `classic`, or empty for none ([tracks](maps.md#tracks)) |
| `--gates=<size>,<style>` | `training`, `championship` or `standard`; `realistic` or `virtual` |
| `--battery=<mode>` | `emptying` (the default), `sagging`, `infinite` |
| `--battery-mah=<mAh>` | a pack of your own; else the drone's |
| `--gps=ideal` or `realistic` | the GPS the firmware gets ([GPS](autonomy.md#gps-ideal-or-realistic)) |
| `--tow=<tug\|glider\|watch>[,<tug airframe>[,<height>]]` | a tow flight: who you fly, the tug (`tug`, `heavy`, `hexa`, `x8`, `x12`), the height in metres the glider is let go at ([towing](craft.md#towing-a-glider)) |
| `--tow-spot=<x>,<z>` | where the glider's program lands it |

## Two players

| Option | What |
| --- | --- |
| `--two-players` | the split screen ([two players](two-players.md)) |
| `--drone2=<name>` **(0.12)** | player 2's airframe; else the same as player 1's |
| `--versus=race` or `deathmatch` or `chase` **(0.12)** | a match in place of free flight |
| `--laps=<n>` **(0.12)** | a race's laps (3) |
| `--fair=off` **(0.12)** | a race: no head start for the slower model |
| `--ghost=own` or `other` **(0.12)** | a race: fly along with your own best lap of the match, or the other player's |
| `--realism=arcade` or `standard` or `realistic` **(0.12)** | a deathmatch: what a hit and a crash cost (`arcade`) |
| `--kills=<n>` **(0.12)** | a deathmatch won by the first to so many kills (5) |
| `--time-limit=<seconds>` **(0.12)** | a deathmatch won by the most kills when the time is up |
| `--chase-distance=<m>` **(0.12)** | a chase: how near the chaser must keep to score (30) |
| `--chase-seconds=<s>` **(0.12)** | a chase: how long each leads (45) |
| `--chase-turns=<n>` **(0.12)** | a chase: how often each leads (2) |
| `--tow=two[,<tug airframe>[,<height>]]` **(0.12)** | with `--two-players`: a tow for two. Without `--two-players` it now starts the split screen too. |
| `--tow-roles=tug,glider` or `glider,tug` **(0.12)** | a tow for two: who flies which, player 1's craft first (`tug,glider`) |

## The picture and the screen

| Option | What |
| --- | --- |
| `--quality=high` or `medium` or `low` or `air` | the picture quality level ([picture quality](flying.md#picture-quality)) |
| `--quality-set=<key>=<value>,...` | single values of the level, as `--quality-set=ssao=true,max_fps=0` |
| `--aa=<how>` | smoothing: `fsr2[-scale]` (`fsr2-0.77` on High), `2x`, `4x`, `8x`, `smaa`, `taa`, `off` |
| `--full-screen`, `--windowed` | fill the screen, or hold the game in a window |
| `--borderless` | a window without a title bar (`run.sh` adds it with `POLOT_WINDOW`) |
| `--hud=0` to `3` | the flight display: text, analog, digital, glass cockpit |
| `--view=chase` or `ground` | start in the chase view or the view from the ground |
| `--minimap=off` or `small` or `large` **(0.12)** | the minimap ([minimap](flying.md#minimap)) |
| `--minimap-scale=<metres>` **(0.12)** | metres across the minimap; 0 for the whole map |
| `--minimap-heading-up` **(0.12)** | the minimap turned with the craft's heading |
| `--minimap-tiles=<folder>` or `-` **(0.12)** | the minimap's tile folder, or none; for tests |
| `--props=<families>` or `none` | Citadel v2: which families of props are made, as `--props=flags,smoke`; for comparing ([maps](maps.md#citadel-v2)) |
| `--shot=<file>` `[--shot-after=<seconds>]` | save what the screen shows after that long (10 s) and quit |

## Links to other programs

| Option | What |
| --- | --- |
| `--video` or `--video=udp://host:port` or `--video=off` | the on-board camera streamed as H.264 to QGroundControl; `--video` alone sends to 127.0.0.1:5600 ([video](autonomy.md#video-to-qgroundcontrol)) |
| `--video-range=low` or `stock` or `long` | the video link's radios |
| `--map-server` or `--map-server=<port>` **(0.12)** | serve the citadel's map tiles to QGroundControl whatever the start screen's switch says; port 8123 unless told ([missions](autonomy.md#missions-with-qgroundcontrol)) |

## Benchmarks and tools

| Option | What |
| --- | --- |
| `--bench` `[--map=...] [--minutes=<n>]` | a build's own benchmark (`godot/bench_app.gd`) |
| `scripts/bench.sh` and `godot/tools/bench.gd` | their options are under [Benchmark](testing.md#benchmark) |
| `godot --headless -s godot/licences.gd -- --write=<file>` | writes out the engine's licences; the build uses it |

## Environment variables

| Variable | What |
| --- | --- |
| `POLOT_DISPLAY=x11` or `wayland` | the display driver, for `run.sh`, the Nix package and the Linux build's `POLOT.sh` (**0.12** for the last two). `run.sh` and the Nix package take Wayland on a Wayland desktop unless told; the build takes X11 unless told up to 0.12.2, Wayland after ([building](building.md#a-build-to-hand-out)). |
| `POLOT_FREEZE_WATCH=off` | since 0.13: turns off the watch that writes `freezes/freeze-<date>-<time>.txt` in the user-data folder when the picture has stood still for 5 s in flight; a number is another count of seconds |
| `POLOT_DISPLAY_CHECK=off` | since 0.13: leaves out the Linux build's own look for a display before Godot's |
| `POLOT_MINIMAP_TILES=<folder>` | since 0.13: where Citadel v2's minimap tiles are, in place of the build's `minimap-tiles` |
| `POLOT_QUIT_GUARD=off` | turns off the guard that makes sure the program ends on quitting under Wayland (Godot 4.7's Wayland driver can hang as it closes) and, since 0.13, the wait for the engine's background tasks; `say` prints how long that wait took |
| `POLOT_WINDOW=<w>x<h>`, `POLOT_FPS=<n>` | `run.sh`: a window of a set size without a title bar, and a frame cap, for recording |
| `POLOT_MUSIC=<folder>` | the radio's stations, in place of `Music/` |
| `POLOT_QGC_TILES=<folder>` **(0.12)** | where the map server and the minimap look for the citadel's tiles first |
| `POLOT_RECEIVER=off` or `auto` or `<port>` | the radio through a flight controller's receiver: never, as chosen on the start screen, or this port outright ([controllers](controllers.md#the-radio-without-its-cable)) |
| `POLOT_RECEIVER_BIND=1` | put a new receiver into bind mode once |
| `POLOT_HITL_PORT=<port>` | the serial port of the board for "Betaflight on your flight controller", named outright |
| `POLOT_SCHED=loop` or `default` | leave the firmware, or the firmware and the sim's loop, without real-time priority, for comparing |
| `POLOT_PX4_SET=NAME=value,...` | PX4 parameters for a try |
| `POLOT_THIRD_PARTY`, `POLOT_BETAFLIGHT_DIR`, `POLOT_PX4_DIR`, `POLOT_ROTORFLIGHT_DIR` | where the firmwares' builds are looked for |
| `POLOT_NO_KITS=1`, `POLOT_NO_KIT_LOD=1`, `POLOT_NO_IMPOSTORS=1`, `POLOT_NO_WOODWORK=1`, `POLOT_PROPS`, `POLOT_FAR_LODS=1` | parts of the citadel left out or changed, for comparing ([maps](maps.md)) |
| `POLOT_NIGHT_DARK`, `POLOT_NIGHT_FOG`, `POLOT_NIGHT_MOON`, `POLOT_NIGHT_SHADOW`, `POLOT_LANTERN_SHADOWS`, `POLOT_LANTERN_SHADOW_MODE`, `POLOT_LANTERN_WALLS` | the night map's light, for comparing ([maps](maps.md#citadel-v2-by-night)) |
| `POLOT_SEA_COLD=1` | the islands' sea started without its run ahead |
| `POLOT_MACOS_SDK=<folder>` | another copy of the macOS SDK for the Mac build |
| `POLOT_PART_BYTES=<n>` **(0.12)** | `scripts/build-release.sh`: another size for an archive's parts, for trying it |

`POLOT_INPUT`, `POLOT_TEST_STICKS`, `POLOT_HITL`, `POLOT_FC_PORT`,
`POLOT_KEEP_WORKDIR`, `POLOT_CHECK_IN_NIX` and `POLOT_QGC_IN_NIX` are the
tests' and the scripts' own.
