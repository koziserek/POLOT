"""Talk to a Betaflight board's command line over its USB port.

    python3 fc_cli.py PORT OUTDIR CMD...   each command's output to OUTDIR/<cmd>.txt
    python3 fc_cli.py PORT - CMD...        to standard output

Enters the command line ('#') and gives the commands one by one, each
answered up to the next prompt. Exits with an error naming the commands
the board answered with an error (in a batch, `save` is then refused).
Saves only when told to (`save`): leaving otherwise (`exit`, or `bl`, which
reboots the board into its bootloader) keeps the board's settings as they
were. Used by fc-image.sh; needs pyserial.
"""

import os
import sys
import time

import serial


def read_to_prompt(port, quiet=0.4, limit=60.0):
    """Everything up to the command line's next prompt ("\\r\\n# ")."""
    out = b""
    start = time.time()
    last = time.time()
    while time.time() - start < limit:
        data = port.read(4096)
        if data:
            out += data
            last = time.time()
        elif out.endswith(b"\r\n# ") and time.time() - last > quiet:
            return out
        elif out and time.time() - last > 5.0:
            break
    return out


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    path, outdir, cmds = sys.argv[1], sys.argv[2], sys.argv[3:]
    port = serial.Serial(path, 115200, timeout=0.1)
    port.reset_input_buffer()
    # '#' enters the command line; in it already, it begins a comment,
    # which the line's end closes.
    port.write(b"#")
    time.sleep(0.3)
    port.write(b"\r\n")
    hello = read_to_prompt(port, limit=5.0)
    if b"CLI" not in hello and not hello.endswith(b"# "):
        # A board bridging its receiver (serialpassthrough) streams the
        # receiver's frames instead, until it is next powered up.
        sys.exit(
            "%s did not answer as Betaflight's command line does (bridging its "
            "receiver? unplug it and plug it in again)" % path
        )
    errors = []
    for cmd in cmds:
        port.write(cmd.encode() + b"\r\n")
        if cmd in ("bl", "exit", "save"):
            # The board reboots: no prompt comes back (but `save` refused,
            # as after an error in a batch, answers and stays).
            try:
                text = read_to_prompt(port, limit=1.5).decode(errors="replace")
            except (serial.SerialException, OSError):
                # Gone as it reboots.
                break
        else:
            text = read_to_prompt(port).decode(errors="replace")
        if "###ERROR" in text:
            errors.append(cmd)
        # Less the echoed command and the closing prompt.
        lines = text.replace("\r\n", "\n").split("\n")
        if lines and lines[0].strip() == cmd:
            lines = lines[1:]
        if lines and lines[-1].strip() == "#":
            lines = lines[:-1]
        body = "\n".join(lines).strip("\n") + "\n"
        if outdir == "-":
            sys.stdout.write(body)
        else:
            name = cmd.replace(" ", "_") + ".txt"
            with open(os.path.join(outdir, name), "w") as f:
                f.write(body)
    if errors:
        sys.exit("fc_cli: errors in: %s" % "; ".join(errors))


if __name__ == "__main__":
    main()
