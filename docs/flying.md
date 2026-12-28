# Flying: the start screen, keys, modes and displays

Part of POLOT's documentation: [README](../README.md), contents there.


## The start screen

The sim opens on a start screen (`godot/menu.gd`) to pick the map, the time
of day, the wind, the drone and the flight controller; the choices are
remembered. Any scene put in `godot/maps/` shows up in the list, with the
picture `maps/thumbs/<name>.jpg` if there is one. Esc in flight comes back to
the start screen. Between the two a loading screen (`godot/loading.gd`)
names the map and reads it on a background thread with a bar; the last
seconds, as the map sets itself up on the main thread, the screen stands
still (Citadel v2: about 14 s in all on the RTX 5090).

Since 0.12 it is a light sheet of cards: the map list on the left with the
track under it, the map's picture in the middle as a framed print with the
craft chosen standing on it and turning slowly, and on the right the cards
for the air and the course, the craft, the controls, and the picture and
links. Fly (or Enter) is the one orange button, with Two players beside it;
both stay in sight when the cards scroll.

- **The bar along the top** holds what opens a window of its own:
  Licences, Setups, Controller map, Stick curves and Recordings.
- **The craft on the picture** is the very model the flight draws, lit for
  the time of day chosen; a tow flight shows the tug with the glider on its
  line (`godot/menu_craft.gd`). It hangs in the middle of the picture's top
  left quarter, with no shadow under it. The bar's four buttons are a row as
  wide as the Craft card: Setups begins on the card's left edge.
- **The flying school** is one row in the map list: choosing it unfolds the
  lessons under it, choosing it again folds them.
- **Two players** opens a dialog: free flight, a race, a deathmatch, a
  chase or a tow for two, and player 2's craft and controller
  ([Two players](two-players.md)).
- **Recordings** lists every flight written down, with its path in 3D, and
  replays, copies, exports or removes one
  ([Recordings and replay](recordings.md#recordings-and-replay)).
- **Licences** shows the licences of everything in the game that is other
  people's work: the engine's from the engine itself, the rest from the
  `licences/` folder of a build or the project's own files.
- **Map server for QGroundControl** (a switch under "Picture and links")
  serves the citadel's map tiles to QGroundControl on this computer, and
  goes on while you fly. The address to give QGroundControl stands beside
  the switch while it serves; if it cannot (no tiles, the port taken), the
  reason is written there
  ([Missions with QGroundControl](autonomy.md#missions-with-qgroundcontrol)).
- **The flight-logs row** at the foot of that card says how many flight
  logs there are, how much room they take and where they are, and how many
  are kept ([The flight log](recordings.md#the-flight-log)).
- **A long choice is shown short** (the drone's name up to its colon,
  "Stock, 500 mW" for the video range); the whole sentence is in the opened
  list and in the tooltip.
- **In a window under about 1200 wide** (in the screen's own measure, after
  `(` and `)`) the right column goes under the picture and Two players and
  Fly become a bar along the bottom.

One look serves the start screen and every dialog on it
(`godot/ui/menu_theme.gd`); the panels in flight keep the engine's own. The
typefaces are Barlow Condensed and IBM Plex Sans (SIL Open Font License 1.1,
texts in `godot/ui/fonts/`). There is no dark form of it: a night map has
the same light sheet. Checked by tests and in stills at 1920x1080, 1280x720
and narrower; not gone through by hand with a mouse or a gamepad.

To skip it, name the map on the command line:
`godot --path godot -- --map=res://maps/citadel.tscn`, with `--time=morning`
(or `noon`, `golden`, `dusk`), `--wind=20,270` (km/h, and the compass bearing
it blows from), `--battery=sagging` (or `infinite`, `emptying`),
`--battery-mah=650` (a pack of your own) and `--fc=betaflight` as wanted.
Every option is in [options.md](options.md).

## Picture quality

How much the picture costs is one choice on the start screen ("Quality",
`godot/quality.gd`), `--quality=` on the command line, or F9 in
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
that level unless chosen by itself ("Smoothing", kept in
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

Since 0.12 ambient occlusion is on at High only: Medium, Low and the
MacBook Air level draw without it, on every map (Medium had it until then).
What Medium gains by that has not been measured.

## Controls

| | Gamepad (mode 2) | Radio over USB | Keyboard (until a stick is touched) |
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
arms and disarms with a stick device too. A gamepad or radio is flown with
once a stick on it is moved or a button pressed
([Which controller is flown with](controllers.md#which-controller-is-flown-with)).

Keys added in 0.12:

| Key | What |
| --- | --- |
| `F11` | replay: the flight so far again, from 10 s before now; Esc comes back to the flight, paused ([Recordings and replay](recordings.md#recordings-and-replay)) |
| `'` | the minimap in the corner: off, small, large ([Minimap](#minimap)) |
| `"` | the minimap's scale: 100 m, 250 m, 500 m, 1 km across, the whole map |
| `\` | the minimap north up or heading up |
| `/` | on a plane too: acro, view only, angle, horizon ([Flight modes](#flight-modes)) |
| `Left Ctrl`, `Right Ctrl` | fire in a deathmatch, player 1 and player 2 ([Two players](two-players.md)) |
| `F5`, `F10` | in a tow for two: let the line go; hand your own craft to its program or take it back |

The other keys, as before:

F2 switches flight controller, F3 shows the racing line ([Racing](maps.md#the-racing-line-f3)), `.` marks the moment in the flight log ([recordings](recordings.md)), F6 switches the video link's realism (distance and walls fade it, or it is ideal; see [Video to QGroundControl](autonomy.md#video-to-qgroundcontrol)), F7 the GPS between realistic and ideal (see [GPS](autonomy.md#gps-ideal-or-realistic)), F8 the flight director (under Flight displays, below), / the flight mode (below), J and K tilt the camera down and up by 5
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

F9 goes through the picture quality levels, F4 or `;` shows the sticks on
screen, C is the helicopter's throttle hold, and T sends a plane off its
catapult or a glider up its line. F1 in flight is the full list, and a
replay, a split screen and a tow for two each show their own.

## Flight modes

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
a mission is watched, see [Missions with QGroundControl](autonomy.md#missions-with-qgroundcontrol). The firmwares are told the mode on a radio
channel: Betaflight on AUX2 (angle and horizon are added to its saved
configuration on the next start, over whatever is there), ArduPilot on
channel 5 and PX4 on channel 6. A plane has all four on the built-in
controller (the `/` key and the radio's flight-mode switch; until 0.12 the
game held a plane to acro and view only, though the controller could level
it), and acro and view only on a firmware: ArduPlane's mode switch here is
acro in every position, and PX4's stabilized mode for planes has not been
run. Measured in the tests: from a 60 degree bank with the sticks centred
every plane is level within 0.9 to 1.0 s, in angle and in horizon alike,
losing 2.2 to 2.5 m of height (the trainer, the wing, the tug), 4.7 m (the
glider) or 5.5 m (the aerobat); in horizon full stick still rolls each
right over. On the start screen a
flight controller that does not fly the drone chosen is greyed out
(Betaflight flies the small quads only: racer, 2.5", 3", 7" and the whoops). Not in the
flying school, which sets its own help.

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
  POLOT listens on (see [Armed, as the firmware has it](autonomy.md#armed-as-the-firmware-has-it)), along the leg from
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

## Minimap

A map in the bottom right corner of the flight (`godot/minimap.gd`). `'`
goes round off, small and large; `"` its scale (100 m, 250 m, 500 m or 1 km
across, or the whole map); `\` north up or heading up. It is off unless
asked for, and small in a replay; a replay remembers its own choice, and
leaving it puts the flight's back.

It shows the ground from above, the craft, the line flown coloured by
height, the gates with the next one in magenta, and the start. In a tow it
shows the other craft and the landing spot, on a split screen the other
player, in a replay the whole recorded line with its marks and laps.

| Map | Ground shown |
| --- | --- |
| Citadel v2 and its night map (since 0.13) | tiles of their own, drawn from above: `dist/minimap/citadel_v2` in the source tree (`scripts/qgc-map.sh minimap` makes them), `minimap-tiles` in a build, or the folder in `POLOT_MINIMAP_TILES`; the night map shows them under a night tint; without them as the other citadels |
| the other citadels | the QGroundControl map tiles (WebP since 0.13; an older PNG set is read just the same) read straight from disk, no server needed: `dist/qgc/citadel/tiles` in the source tree, `qgc-tiles` in a build; without them one picture, `godot/maps/minimap/citadel.jpg` (0.7 m to the pixel) |
| valley | `valley.jpg`: 2048 m square round the origin, 1 m to the pixel; beyond it plain ground with a grid |
| islands | `islands.jpg`: the whole simulated sea, 1 m to the pixel |
| flat, the flying school, the Bistro, scenery packs | plain ground with a grid |

- The tiles were drawn from `citadel.tscn`. The six citadels share one
  plan, so the streets line up, but Citadel v2's changes by hand and its
  props are not in them. By night the day's ground is shown, darker and
  bluer.
- It is 220 px across small and 400 px large on a screen 1080 high, and is
  lifted clear of the flight display's rows, the settings lines, a
  deathmatch's life bar and a replay's time bar. Beside the glass cockpit it
  is no wider than the room right of the altitude tape (large is then no
  larger than small), and on half a screen with the glass cockpit there is
  no room: it is not shown, and the `'` key says so.
- On a split screen the keys act on the player the keys are on (Tab).
- `--minimap=off|small|large`, `--minimap-scale=<metres across, 0 for the
  whole map>` and `--minimap-heading-up` set it from the command line. The
  setting remembered from an earlier flight holds only for flights from the
  start screen: a flight started with `--map=` shows the map only with
  `--minimap=`, so a benchmark cannot pick it up by accident.
- The pictures are drawn by `godot --path godot -s
  tools/minimap_pictures.gd`.
- Cost, measured at 3840x2160 on High over Citadel v2's streets at the
  100 m scale: none above the spread from run to run (156 to 167 fps with
  it off, small or large). Tiles are never read on the frame's thread.
  Whether a frame ever stalls for it is not settled: the machine was shared
  while it was measured.
- A reset breaks the line: nothing is drawn across the jump. In a replay of
  two craft it shows both lines, the other craft, and dots where the line
  was let go, a ray hit or a craft went down. In the analog display the
  large map is no higher than the rows between the height and the bottom
  two. The Bistro and the scenery packs were not started with it.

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
- **Stick curves** of the built-in controller (the button in the bar along
  the top): for roll, pitch and yaw the rate of turn round the stick's
  centre, the rate at full stick and the expo, Betaflight's "actual" rates,
  with the curves drawn as they are changed. They are given as the 5-inch
  racer flies them; a bigger airframe turns slower in proportion. A
  firmware (Betaflight, ArduPilot, PX4) keeps its own rates, set in the
  firmware.

Neither applies to lessons 1 to 5 of the flying school, which are flown
level, seen from outside, and judged with the controller's own curves.

The controller and its mapping, and the sticks' calibration, are under
[Controller map](controllers.md#controller-map).

- **Setups** (in the bar along the top): the stick curves, the camera tilt, the controller with its
  mapping and the flight controller, kept under a name and taken back from
  a list. Each is a small text file in `setups/` in the user-data folder
  (`~/.local/share/godot/app_userdata/POLOT/setups/` on Linux): the
  dialog's "Where are these files?" says where and opens the folder. A file
  copied in from elsewhere shows in the list.

## Text size

`(` and `)` make the start screen, and the text written over the flight,
smaller and larger in steps of an eighth, from 75 % to 300 %; the size is
kept for next time. Until it is first changed it follows the screen: 200 %
on a 4K screen. On the start screen everything grows and the picture in the
middle gives way; in flight only the race and settings lines, the flying
school's lessons, the radio's line and the help grow, never the flight
display. The flying school's lesson is written along the bottom, over the
settings lines, and the flight display keeps above both.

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
