# Your first flight

From download to a first lap. Everything else is in the
[README](../README.md); what has and has not been checked, in
[STATUS.md](STATUS.md).

## 1. Get the game

Everything is on the
[release page](https://github.com/koziserek/POLOT/releases/latest). You need
a graphics card (or an Apple Silicon Mac) with Vulkan or Metal.

- **Linux.** The game comes in two parts. Join them, unpack and run:

  ```sh
  cat POLOT-linux.tar.gz.part-* > POLOT-linux.tar.gz
  tar xzf POLOT-linux.tar.gz
  ./POLOT-linux/POLOT.x86_64
  ```

  With Nix: `nix run github:koziserek/POLOT`.
- **Mac** (Apple Silicon only), when the release has a `POLOT-macos.zip`.
  Unzip and open `POLOT.app`. The app is not signed with Apple's certificate,
  so macOS blocks it the first time: allow it in System Settings, Privacy &
  Security, and open it again.
- **Windows** 10 or 11, 64-bit. Unzip `POLOT-windows.zip` and run `POLOT.exe`;
  Windows warns that it does not know the program. **Nobody has checked this
  build on a real Windows computer**, only under Wine on Linux: if it does not
  work for you, please open an issue.

## 2. Plug in a radio or a gamepad

Plug it in before you start the game. Nothing at all works too: the keyboard
flies, if roughly.

| | Gamepad | Radio by USB | Keyboard |
| --- | --- | --- | --- |
| Throttle, yaw | left stick | left stick (mode 2) | W / S, A / D |
| Pitch, roll | right stick | right stick | arrow keys |
| Arm | A | its arm switch | Space |
| Back to the start | B | SF on a Boxer, else the R key | R |

- **Radio:** set it to USB joystick mode. The start screen's *Radio switches*
  says which switch arms: a RadioMaster Boxer plugged in by USB is known by
  its name and arms on SE (channel 9); any other radio arms on channel 5. If
  yours does not, set it under *Controller map*.
- **Linux:** if the game says "keyboard" with a stick plugged in, add
  yourself to the `input` group (`sudo usermod -aG input $USER`) and log in
  again.
- Throttle down before you arm.

## 3. Fly

1. On the start screen choose the first lesson of the flying school. It is
   flown with the 5" racer, which levels itself there.
2. When the lessons feel easy, try the *Flat* map, then the *Valley*'s own
   course.
3. `/` changes how the sticks work: *angle* levels the craft when you let go,
   *acro* does not, and is how FPV quads are really flown.

Keys worth knowing: `F1` every key, `R` back to the start, `P` pause, `V`
view from outside, `F3` the racing line, `Esc` then `Q` quit.

## 4. If it is slow

On the start screen choose *Citadel Simple* rather than the other citadels,
or a smaller map (*Flat*, *Valley*), and a lower setting under *Picture:
smoothing*. The frame rate stands in the lines at the bottom left (`O` hides
and shows them).

## Later: your own flight controller

The game can be flown by the real Betaflight on your own board, by USB. This
erases the board's firmware: **take the propellers off**, save your settings
first, and read
[Betaflight on your own flight controller](../README.md#betaflight-on-your-own-flight-controller-hardware-in-the-loop).
The firmware for it is at
[POLOT-HITLfirmwares](https://github.com/koziserek/POLOT-HITLfirmwares).
Three boards have been tried (Flywoo F405S AIO, BetaFPV G473, HDZero AIO15);
the others are built the same way and never run.
