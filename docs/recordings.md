# Flight logs, recordings and replay

Part of POLOT's documentation: [README](../README.md), contents there.

Every flight from the start screen is written down as it is flown. The file
is the recording: Recordings on the start screen lists the flights, and a
flight is shown again from its file, with no second recording beside it.
Two formats: the flight log for one craft, the pair log for two.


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
the craft. Some 92 MB an hour of flying since 0.12 (257 bytes a row; it was
77 MB).

**Format 2 (0.12).** Lines that begin with `#` are not rows:

- **The first line** says what was flown, for the game to show the flight
  again: `# POLOT flight log 2; map=res://maps/flat.tscn; craft=racer;
  time=golden; wind=7.0,90.0; track=first_laps; gates=training,realistic;
  tilt=25.0; fov=95; player=0; tow=; versus=`.
- **The second line** is the column names. New columns stand before
  `on_ground,mark,controller`: the attitude whole as a quaternion
  (`qx,qy,qz,qw`) and the control surfaces
  (`aileron,elevator,rudder,airbrake`). The older columns keep their places
  counted from the front, the last three theirs counted from the end.
- **Position** (`east_m,north_m,up_m`) is written to the millimetre; it was
  to the centimetre.
- **Lines in between**, `# race state=... next=... lap=... lap_time=...
  best_lap=...`, note where a race stood each time a gate was passed or the
  race began again.
- **The last line**, `# end; rows=N; marks=M;` and the last note of each
  kind, lets a list of flights be made without reading the files through. A
  log without it (the game went down, or an older log) is counted through.

**A tool that takes line 1 as the column names must now pass over the
lines that begin with `#`.** Logs of 0.11 and before, which begin with the
column names, are still read and replayed: their map and craft are taken
from the file's name, the track is taken to be the map's own, and the
attitude is put together from bank, pitch and heading.

**Which logs are kept.** The newest 200 flights or 500 MB, whichever is
reached first; older ones are deleted each time the start screen opens (on
a thread of its own). The start screen's flight-logs row says how many
there are, how much room they take and where, and offers the rule: the
newest 200 or 500 MB, 50 or 100 MB, 1000 or 2 GB, or keep every log. A
change holds from the next time the start screen opens. Never deleted: the
newest log, a log with a marked moment in it (it counts towards the
limits), a copy kept from Recordings (`flights/kept/`), and any file in the
folder that is not one of the game's logs. Until 0.12 nothing was ever
deleted.

**`.` (full stop) marks a moment**: its row has the mark's number (1, 2, 3...) in its
column, every other row 0, and the file is written out to the disk
at once. The first mark says on screen where the file is.

A flight of two craft (a tow, two players on the split screen) is written
as one pair log in place of a flight log each.

## The pair log

A flight of two craft, a tow or two players on the split screen, is written as one file in place of a flight log each: `flights/<date>_<time>_<map>_pair-<kind>.csv`, with both craft on one clock and what happened between them (`crates/runtime/src/pair_log.rs`). It is listed, replayed, copied, exported and tidied away as one flight, and a marked moment of either pilot protects it. The single flight log is unchanged and is what a flight of one craft is written in; Export writes each craft of a pair as a single log too.

- **First line:** `# POLOT pair log 1; kind=...; key=value; ...`. `kind` is `tow`, `tow2` (two pilots), `free`, `race`, `deathmatch` or `chase`. Then `map`, `time`, `wind`, `track`, `gates` as in a flight log; `craft1` and `craft2` (airframes: in a tow craft 1 is the tug and craft 2 the glider, on a split screen craft N is player N's); `flown1`, `flown2` (`p1`, `p2` or `program`); `tilt`, `fov`; a tow's `tug`, `release`, `fly`; a match's `realism` and its own settings (`laps`, `fair`, `ghost`; `win`, `kills`, `seconds`, `life`, `hit_radius`; `chase_distance`, `chase_seconds`, `chase_turns`); `rotors` and `controller` of each craft.
- **Second line:** the column names, `t_s,craft,` then the flight log's columns without `controller`; `mark` is always last.
- **Rows:** 100 a second for each craft. `t_s` is the pair's clock (seconds flown since the log began; it stands while paused and never starts again), `craft` is 1 or 2, `time_s` that craft's own sim clock (a step back in it, or one of more than a quarter of a second, is a reset). The rest reads as in a flight log: east, north, up in metres from the map's origin; bank, pitch and heading in degrees; the attitude whole as `qx,qy,qz,qw` (body x right, y up, z back, in a world of x east, y up, z south). A craft flown by its program has its sticks at 0.
- **Events:** `# @<t_s> <kind> key=value ...`, on the same clock; values have no spaces (`_` stands for one), places are `east,north,up`, players and craft are numbered 1 and 2. Each says how something stands from that moment on, so a reader takes the last of each kind before the moment it shows:
  - `tow line=attached|released|broken by=p1|p2|program|- active=N flown=<tug>,<glider> phase=<tug>,<glider> blocked=<why or -> length= weak_link= spot= tension=` whenever any of it changes
  - `pull n=<N>` ten times a second while the line holds
  - `race p=N state= next= lap= lap_time= last_lap= best_lap= split= gates_passed= gates_in_lap= pieces_passed=` at every gate
  - `match state=countdown|running|over clock= go=a,b winner=0|1|2|3` plus `passes= finished=` (race), `life= kills= shots= hits= dead= respawn= safe=` and at the realistic level `rotors= video=` (deathmatch), `leader= held= turn= left=` (chase)
  - `shot p=N hit=0|1|2 from= to=`
  - `hit p=N by=M cause=ray|crash life= [rotor= left=] [video=]`
  - `kill p=N by=M cause=ray|crash|given_up respawn=`
  - `respawn p=N at= safe=`
- **Last line:** `# end; rows=N; marks=N; length=<s>` and the last `match`, `race` and `tow` events. A log without it (the game went down) is read up to its last whole row.
- A reader passes over keys, columns, kinds and `#` lines it does not know.

The two craft of a tow are written from the same step. On a split screen each craft has a loop of its own; their clocks stay within a millisecond or two of each other (measured: a tenth of a millisecond as a rule). Some 2.7 to 3 MB a minute, the same as two flight logs.

Measured by the tests: the two craft of a split screen 0.03 to 0.16 ms
apart on the clock as a rule and 1.3 ms at worst; a pair log within 0.2 %
of the size of the two flight logs made from it (a tow, a deathmatch, a
race; a chase was not measured, and notes its standing up to ten times a
second).

## Recordings and replay

**Recordings**, in the bar along the top of the start screen
(`godot/recordings.gd`), lists every flight written down, newest first:
date, map, craft, length, best lap and marks. A tow or a two-player flight
is one line: its kind, both craft and how it ended, as `deathmatch: racer +
whoop   P1 won 2:0   0:15   Flat`.

For the flight chosen it shows the facts, the path in 3D (drag to turn it,
the wheel for distance; coloured by speed or by height; dots for the start,
the end, marks and laps; of a pair both paths, the second dashed) and a
timeline; a click on the timeline picks where the replay begins, and snaps
to marks and laps.

| Button | What |
| --- | --- |
| Replay | loads the flight's map with its time of day, wind, track and craft, and shows the flight; Esc comes back to Recordings, on that flight. A map or a craft that is not there is refused in words. |
| Copy as | writes a copy to `flights/kept/<name>.csv`; copies are never tidied away and do not count towards the limit |
| Export | the CSV and a GPX track (a point a second, placed on the earth at the maps' origin near Zurich) into `Documents/POLOT`, or the game's own `exports` folder where the system names no documents folder; the dialog says where it went. Of a pair: the pair log, a GPX and a flight log for each craft. |
| Remove | deletes the file, once asked again; it says so when the log is marked or a kept copy |

**In flight, `F11`** shows the flight so far again, beginning 10 s before
its end, over the flight itself, which stands still meanwhile. Esc comes
back to the flight, paused (`P` carries on). The log is not cut in two. In
a tow and on the split screen it shows both craft (on the split screen
over both halves, each on its own craft). It is refused in a lesson of the
flying school, and has nothing to show before the first arming or in a
flight started with `--map=` (only flights from the start screen are
written down).

Nothing is simulated in a replay: the craft is put where the log has it,
moment by moment, with its rotors, surfaces, sticks, battery and sound, so
the views, the flight displays and the sticks display show what they showed
(`godot/replay.gd`, `crates/godot/src/recording.rs`). Measured by the test:
position at worst 0.7 mm and attitude 0.08 degrees from the flight.

| Key | In a replay |
| --- | --- |
| `Space` or `P` | pause, carry on (at the end: from the start again) |
| `R` | backwards, forwards |
| `Up` / `Down` | faster, slower: a quarter, half, as flown, twice, four times |
| `Left` / `Right` | paused: a step of 10 ms back or on (hold to scrub); playing: 5 s. With `Shift`: 1 s, 30 s |
| `Home` / `End` | to the start, the end |
| `Tab` / `Shift+Tab` | to the next marked moment, the one before |
| `X` | two craft on one screen: follow the other one |
| `C` or `V` | next view: on board, chase, from the ground, free camera |
| free camera | `W A S D` to move, `Q` / `E` down and up, `Shift` faster, drag to look, the wheel for speed |
| the time bar | click or drag to go to a moment. Yellow: marked moments; white: laps; grey: resets. Of two craft, player 1 (or the tug) above the line and player 2 (the glider) below; green: GO; red: hits and kills; orange: the line let go |
| a gamepad or radio | the arm switch pauses and carries on, the reset button leaves |
| `Esc` | leave the replay |

The screen, camera, sound and radio keys work as in flight (`U`, `Y`, `I`,
`O`, `F4`, `J K`, `H L`, `F`, `B`, `G`, `E`, `F9`, the minimap's three,
`M`, `N`); `F1` lists them. `[` and `]` stay the music's volume: the speed
is on `Up` and `Down` only. The prop sound follows the recorded rotor
speeds at its usual pitch at every speed, and is silent while paused. The
minimap is on, small, in a replay unless told otherwise.

**A replay of two craft** shows both, the tow line hook to hook until it
was let go or broke, the landing spot, a match's rays for 0.12 s and a
flash where one hit, and both players' marks, laps, hits and kills on the
time bar. Gone back over a kill, the craft is whole again.

**What a replay leaves out:**

- Camera changes made during the flight: only the tilt and the field of
  view at its start are recorded.
- The rangefinder, the optical flow, the GPS's fix and the video link: the
  rangefinder's line shows the height over the ground instead.
- The firmware's own status. From the start screen the craft always stands
  on the built-in controller; the settings line names who flew it.
- The flying school's lesson text.
- Of two craft: the other craft's sound (only the one followed, or each
  half's own, is heard); a race's ghost; a match's notices ("motor 2
  damaged..."), the jolt and the mark of where a hit came from, the
  crosshair and the cooldown; on one screen also the damaged video picture
  and the time left in a deathmatch against the clock.
- The sticks of a craft flown by its program (the log has zeros; motors
  and surfaces are real).
- On the split-screen replay: no free camera, no `X`, and `Tab` is the
  replay's, so the player the keys act on cannot be changed meanwhile.
- A tow or a match written by a version before the pair log replays one
  craft alone, and says so.
- There is no going back and flying on from an earlier moment, and no
  video file is made.

Replay keeps what is chosen on the start screen first. The dialog fits
windows down to 960 wide. On the minimap a reset breaks the recorded line.

**Not checked:** by hand, anything with the mouse (the time bar, turning
the path, the free camera's look); a gamepad's or radio's pause and leave;
the prop sound (every run had the sound off); `F11` in real time rather
than stepped by a test; 3840x2160; a replay from Recordings of a
two-pilot tow; `F11` during a split-screen race. Linux only.
