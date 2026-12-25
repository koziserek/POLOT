# Controllers

Part of POLOT's documentation: [README](../README.md), contents there.

Gamepads, radios by cable, and a radio through a flight controller's
receiver: how one is picked up, mapped and calibrated.

## Which controller is flown with

A gamepad or a radio is flown with once you move a stick or press a button
on it, or once you have chosen it by name under Controller map on the start
screen. Until then the keyboard flies. So a joystick that is only plugged
in (a wheel, a throttle quadrant, a radio lying switched on) no longer
takes the keyboard away, and of two devices the one you touch is the one
read. Among devices moved together a radio is taken before a gamepad. A
stick counts as moved when an axis goes more than 0.15 of its travel from
where it stood.

With two players each gets the device they move: player 2 leaves a moved
device to player 1 for 0.3 s, and one named for player 2 is taken at once.
The split screen says "NO CONTROLLER: plug one in, or move its sticks"
until then.

On Linux this is done where the devices are read
(`crates/runtime/src/evdev_input.rs`) and is tested with virtual devices. On
a Mac and on Windows the same rule is applied to Godot's joystick input
(`godot/settings.gd`); that path has not been run on either system.

## Controller map

"Controller map", in the bar along the top of the start screen.

- **Controller and its mapping**: which gamepad or radio is flown with,
  by name, or whichever is moved first. A radio receiver on a flight controller's
  USB port is in the list when such a board is plugged in; with it chosen
  no joystick is read, and with a joystick chosen the receiver is not
  flown with. With "my own mapping" on, each of
  throttle, roll, pitch and yaw takes any of the device's axes, either way
  round; arming takes a switch (one that reports as a button, or one on an
  axis: a radio's channel) or a push button; a button can put the craft
  back on its pad; and the sticks can have play round their centre. "Find"
  waits for you to move the stick, flip the switch or press the button and
  takes whichever it was. The dialog shows what the device says and what
  the mapping makes of it as you go. A radio receiver read through a flight
  controller's USB port takes the same mapping, its channels as the axes.
- **Board**: with the receiver chosen, a list of the boards plugged in
  ("Board: name, serial number, port"). Only the board chosen there is
  opened. It is remembered by its serial number, not by its port.
- **Sticks: Calibrate, Reset.** Calibrate, move both sticks through their
  full range, round the edges a few times, then let go of them; a throttle
  stick that does not spring back is left at the bottom. The sticks are
  read once every axis has lain still for 1.5 s; it gives up after 40 s.
  From then on each axis is read by its own ends and rest, before any
  mapping: full one way is -1, the rest 0, full the other way +1, and a
  stick that wobbles at rest gets that much play. It is kept for that
  device by its name, in the settings file, not in a setup. Reset forgets
  it. A device never calibrated is read exactly as it reports. Holding a
  stick still at full deflection for 1.5 s ends the reading early with a
  wrong centre: Reset and calibrate again.
- On a screen too low for it the dialog scrolls, with "Back to the usual"
  and "Done" always in sight.

The stick curves, the camera tilt and setups are under
[Camera tilt and stick curves](flying.md#camera-tilt-and-stick-curves).

## Stick input

On Linux the sim reads a gamepad or USB radio directly, which needs read
access to `/dev/input`. If the HUD says "keyboard" with a stick plugged in, add
yourself to the `input` group and log in again:

```sh
sudo usermod -aG input $USER
```

On NixOS, add `"input"` to your user's `extraGroups` instead.

Elsewhere (Windows, macOS) the game passes on Godot's own joystick input every
frame (`Settings.feed_joypads`, `Drone.feed_joystick`,
`crates/runtime/src/host_input.rs`), mapped the same way: a joystick Godot
does not know as a gamepad, or one named like a radio, is taken as a radio
with its channels as AETR and arming on the channel its layout has (Radio switches on the
start screen: 9, the Boxer's SE, or 5 with the usual one); a gamepad flies mode 2
with A to arm and B to reset; and a mapping of the pilot's own works as on
Linux. The radio's receiver over a flight controller's USB port works there
through a hardware-in-the-loop board only (below). The sticks reach the sim once a frame rather than as each report
arrives.

## The radio without its cable

A flight controller running Betaflight, plugged in by USB with an
ExpressLRS or Crossfire receiver on it, serves as the radio's receiver for
the sim (`crates/runtime/src/crsf_input.rs`). A board that is only plugged in
is left alone. Choose "Radio receiver on a flight controller's USB port"
under Controller map, and the board there (see
[Controller map](#controller-map)). The sim then asks the board's command line which UART the receiver is on,
and gives the command `serialpassthrough`, which joins that UART to the USB
port until the board is next powered up. Then it reads the receiver's own
CRSF stream: channels in AETR order at the receiver's full 11 bits and at
the radio link's packet rate, channel 5 to arm (9 with the Boxer's layout
chosen). When the link is lost for
0.3 s the sticks go to failsafe, as when a cable is pulled.

- Nothing is saved on the board. Unplug it and plug it in again to get
  Betaflight back, for the configurator say.
- While it is bridging, the board is in its command line and will not arm.
- It needs read and write access to the serial port: the `dialout` group.
- The receiver has to be powered from USB (on most boards it is) and bound
  to the radio, and the radio has to be on with that model chosen, sending
  by radio and not as a USB joystick.
- A receiver that has never been bound to the radio: start once with
  `POLOT_RECEIVER_BIND=1`. The sim then tells the receiver to go into
  bind mode (an ExpressLRS receiver blinks twice, pauses, and so on); choose
  Bind in the radio's ExpressLRS script. It is remembered from then on.
- An ExpressLRS receiver that finds no radio within a minute of power-up
  goes into its Wi-Fi mode (its LED blinks fast) and is then deaf to the
  bridge and to the bind command. Switch the radio on first, or unplug the
  board and plug it in again.
- `POLOT_RECEIVER=off` leaves every board alone;
  `POLOT_RECEIVER=/dev/ttyACM1` names the port outright, with nothing chosen
  on the start screen.
- Settings from before 0.12 with the receiver chosen and no board named
  still take whichever board is found, until the Controller map is next
  opened.
- Until 0.12 every Betaflight board plugged in on Linux was put into
  passthrough unasked, and then would not arm until its power was cut.

The HUD names it "radio receiver over USB bridge" with the link quality.

**A board with the hardware-in-the-loop firmware**
([Betaflight on your own flight controller](firmware.md#betaflight-on-your-own-flight-controller-hardware-in-the-loop))
does either, by turns: with "Betaflight on your flight controller" chosen it
flies the craft; with any other flight controller chosen it is only the
radio's receiver. Nothing has to be flashed, set or unplugged to change
over. As a receiver it needs no `serialpassthrough`: the sim asks it for its
channels 500 times a second with frames that also keep it from arming, so
any receiver Betaflight reads will do, on a serial port or not. The sticks
come at a microsecond's resolution, the switches at four. When the board
says that it has lost the radio, the craft disarms.

- On every system choose "Radio receiver on a flight controller's USB
  port" under Controller map. A board that has already flown the craft in
  this run of the game is read afterwards without being chosen, as long as
  no other device is. The game says so in flight if it finds no radio.
- It needs the firmware of 0.9.1 or later, and one program at a time can
  have the port: close Configurator.
- Tested against a board played by a test, and flown with a Flywoo F405S
  AIO from a Mac (before 0.12's rule of choosing the board). The board list
  has not been seen with a real board plugged in.

## Which serial ports are spoken to

"Betaflight on your flight controller" and the receiver speak only to ports
that the system says may be a Betaflight board, decided without opening any
(`crates/runtime/src/usb_ports.rs`):

- **Linux:** a port whose name under `/dev/serial/by-id` contains
  "betaflight", as before.
- **Mac:** a USB device with one of the numbers 0483:5740 (ST's virtual COM
  port, every STM32 board), 2e3c:5740 (Artery AT32) or 314b:5740 (Geehy
  APM32) that also names itself Betaflight. A radio in serial mode and some
  3D printers share 0483:5740, which is why the name is asked for.
- **Windows:** a COM port on a USB device with one of those numbers.
  Windows does not give the device's own name here, so an STM32 printer on
  0483:5740 would still be sent one MSP question.
- A port with no USB description is never tried.
- `POLOT_HITL_PORT=<port>` (`COM5`, `/dev/ttyACM1`) names a port outright.

Until 0.12 every serial port on a Mac and on Windows was tried. The Mac and
Windows code has been compiled for both and never run; the Mac's reading of
`ioreg` is tested against a made-up listing, not a real Mac's. The number
314b:5740 is from memory.
