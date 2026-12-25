# Two players

Part of POLOT's documentation: [README](../README.md), contents there.


## Two players

**Two players**, beside Fly on the start screen, splits the screen side by
side: two pilots in one world, each with the drone chosen, the built-in
flight controller, a flight display and a race clock of their own; the two
are written down together, as one flight (see
[The pair log](recordings.md#the-pair-log)). They start next to each other
and see each other's craft, but fly through one another. On the command
line: `-- --two-players --map=...`.

The button opens a dialog: what the two fly ("They fly": free flight, a
race, a deathmatch, a chase, or a tow), player 2's drone, player 2's
controller, and what the kind chosen needs. Start begins it.

Each player needs a gamepad or a radio; player 1's is chosen as in a flight
alone (Controller map), player 2 gets another, in its usual layout. Two of
the same make are told apart. A player without one has the keyboard (player
1, if neither has any). A controller unplugged disarms its craft; the other
flight goes on. Since 0.12 a controller that was not chosen by name is
picked up when its sticks are moved, so each player gets the one they
touch ([Which controller is flown with](controllers.md#which-controller-is-flown-with));
until then that half says "NO CONTROLLER: plug one in, or move its sticks".
Two real controllers at once have not been tried: the tests use virtual
ones.

The keys act on one player, named at the bottom of their half; `Tab`
changes it. `Space` is always the keyboard pilot's. For both: `P` pause,
`Enter` restart the race, `E` richer light, `Esc` then `Q` leave, `F1` keys,
`F11` the flight so far again over both halves
([Recordings and replay](recordings.md#recordings-and-replay)).

Trees, grass and hidden parts follow each player's own view. On Citadel v2
the ground's detail, and by night which lanterns are lit, still follow
player 1. Not in the flying school, and no video to QGroundControl.

## Matches

Three kinds of match can be flown in place of free flight
(`godot/versus.gd`, `godot/versus_hud.gd`): chosen in the Two players
dialog, or with `--versus=race`, `deathmatch` or `chase` on the command
line. `--drone2=<airframe>` gives player 2 a drone of their own. Both fly
the built-in controller. `Enter` starts the match again, craft and all.
Noclip and the jumps to a spawn point do nothing in a match. The match's
clock is the time flown: it stands while the game is paused.

### Race, head to head

Both stand at the start with their motors locked, so nobody jumps it; a
countdown of 3 s lets them go. Each display shows who leads, and by how
long at the last gate both have been through. The first through the finish
after the laps set (3 unless told, `--laps=<n>`) has won, and the winner
and the time stand on both halves.

- **A fair start between different models.** The slower one is let go
  earlier, by what the racing lines shipped for this track say it loses
  over the laps set. A model with no line here (a plane, the helicopter)
  makes it a straight fight, and the notice says so. `--fair=off` lets both
  go together.
- **A ghost.** `--ghost=own` flies each player's own best lap of the match
  along with them, `--ghost=other` the other player's: drawn pale, and seen
  only by the player it is for. There is none until a lap has been flown.
- `R` puts a craft back by the start; the laps flown are kept.

### Deathmatch

Each player fires a ray along the centre line of their on-board camera:
`Left Ctrl` for player 1, `Right Ctrl` for player 2, a gamepad's right
bumper, SF on a radio with the Boxer layout (which then does not reset), or
the button or channel set in the dialog. A ray reaches 300 m and can be
fired every 0.7 s. Whatever is solid stops it.

- **To be hit**, the other craft is a sphere: one and a half times its
  reach (centre to the farthest propeller tip), and no less than 0.4 m, or
  a whoop could not be hit at all.
- **A hit takes 10 points of life.** A craft's life is 100 x the square
  root of (its mass / 0.65 kg), rounded to a whole hit and held between 50
  and 200: the 5" racer has 100, a whoop 50, the 24 kg coaxial hexa 200.
- **At no life** the motors are cut and the craft falls. Three seconds
  later it stands whole at the spawn point farthest from the other, and
  cannot be hurt for 2 s.
- **Won** by the first to the kills set (5 unless told, `--kills=<n>`), or
  by the most kills when the time is up (`--time-limit=<seconds>`; 3
  minutes in the dialog).
- **The beam** is seen for 0.12 s. The one who fired sees it whole; the
  one hit sees it stop 1.5 m short of them, so they see where it came from
  and no blot of light before the lens. A miss is seen whole by both.
- **What a hit and a crash cost besides** (`--realism=`):

  | Level | A hit | A hard crash (6 m/s or more) | `R` |
  | --- | --- | --- | --- |
  | `arcade` (as it comes) | life only | free | upright where you are |
  | `standard` | also 15 % of the thrust for 1 s | 20 points of life | upright where you are |
  | `realistic` | damages one rotor (a quarter of its thrust each time, never below a quarter) or the video link (6 dB of its 20 dB margin) | a kill | the craft is given up: a kill |

### Chase

One leads; the other scores every second flown within the distance set
(30 m, `--chase-distance=<m>`) of them. Nothing is scored on the ground.
They change over after the time set (45 s, `--chase-seconds=<s>`), or when
the leader comes down on the ground, until each has led as often as set
(twice, `--chase-turns=<n>`). The longer time held wins. `R` stands a craft
upright where it is; the leader's reset ends their turn.

## A tow for two

A tow can be flown by two players: one flies the tug, the other the glider,
each with their own controller and half of the screen, on the same line
with the same weak link ([Towing a glider](craft.md#towing-a-glider)).
Choose "Tow: one tows, one is towed" in the Two players dialog, with who
flies which, the tug and the release height; or start with
`--two-players --tow=two[,<tug>[,<height>]]` and
`--tow-roles=tug,glider` or `glider,tug` (player 1's craft first).

| Key | What |
| --- | --- |
| `F5` | let the line go (the keyboard pilot's key, as Space is) |
| the controller's fire button | let the line go: a gamepad's right bumper, SF on a Boxer (which then does not reset) |
| `F10` | hand your own craft to its program, or take it back (the player the keys act on) |
| `Tab` | which player the keys act on; it changes nobody's craft |
| `R` | either player's reset puts both back on the field, disarmed, the line whole |
| `1` to `9` | both to another spawn point |
| `F11` | replay the flight so far, over both halves |

- Both fly the built-in controller; `F2` is refused. There is no match and
  no race course during a tow.
- Open the tug's throttle over half a second or more: slammed open it
  parts the weak link.
- Each half looks from its own craft, and the line is drawn in both. From
  on board the tug its pilot does not see the line, which trails behind.
- The physics is the one-pilot tow's: both craft and the line are stepped
  together. A one-pilot tow flies bit for bit as before whatever a second
  pilot's sticks say, and the weak link breaks at the same load with one
  pilot or two (both by test).
- On the valley a glider kept on the ground runs into the start pad and the
  weak link breaks: lift the glider off early, or fly the flat field.
- A radio's message (flight mode and the like) can lie over the right
  half's tow readout for a few seconds.
- Tested by two scripted pilots (`godot/tests/tow_two_test.gd`) and looked
  at in stills. Not flown by two people, and not with two real controllers:
  a gamepad's bumper as the release is untested, the radio's switch is
  tested with a stand-in.

## What has not been done

Nothing of the matches or the tow for two has been flown by two people.
They are checked by scripts that fly both craft
(`godot/tests/versus_race_test.gd`, `versus_deathmatch_test.gd`,
`versus_chase_test.gd`, `versus_realism_test.gd`, `tow_two_test.gd`), on
Linux only.
