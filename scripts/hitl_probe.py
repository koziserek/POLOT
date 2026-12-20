"""Stand in for the simulator against a hardware-in-the-loop board.

    python3 hitl_probe.py PORT [SECONDS] [--roll DEG_S] [--rpm RPM] [--hz N] [--watch]

Sends Betaflight's MSP2_POLOT_HITL (fc/hitl.h in the patched firmware)
--hz times a second (1000): a craft sitting level (gyro zero, accelerometer
+1 g up, four motors at --rpm), rolling at --roll once the board is armed. Then reports what came back:
how many replies and how late (from the frame sent to its reply), the
board's flags and arming-disable reasons, and its motor outputs. Needs
pyserial.
"""

import argparse
import struct
import sys
import time

import serial

CMD = 0x30F0
VERSION = 1

ARMING = [
    "NOGYRO", "FAILSAFE", "RXLOSS", "NOT_DISARMED", "BOXFAILSAFE",
    "RUNAWAY", "CRASH", "THROTTLE", "ANGLE", "BOOTGRACE", "NOPREARM",
    "LOAD", "CALIB", "CLI", "CMS", "BST", "MSP", "PARALYZE", "GPS", "RESC",
    "DSHOT_TELEM", "REBOOT", "DSHOT_BBANG", "ACC_CALIB", "MOTOR_PROTO",
    "CRASHFLIP", "ALTHOLD", "POSHOLD", "AUTOPILOT", "ARMSWITCH",
]


def crc8_dvb_s2(data):
    crc = 0
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = ((crc << 1) ^ 0xD5) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc


def msp2(cmd, payload):
    body = struct.pack("<BHH", 0, cmd, len(payload)) + payload
    return b"$X<" + body + bytes([crc8_dvb_s2(body)])


def frames(buf):
    """Complete MSP v2 replies in buf: (cmd, payload) list, and the rest."""
    out = []
    while True:
        i = buf.find(b"$X")
        if i < 0:
            return out, b""
        buf = buf[i:]
        if len(buf) < 8:
            return out, buf
        _flag, cmd, size = struct.unpack("<BHH", buf[3:8])
        if len(buf) < 9 + size:
            return out, buf
        body = buf[3:8 + size]
        if buf[2:3] in (b">", b"!") and crc8_dvb_s2(body) == buf[8 + size]:
            out.append((cmd, buf[2:3], buf[8:8 + size]))
            buf = buf[9 + size:]
        else:
            buf = buf[1:]


FULL = False


def request(t_us, roll, rpm):
    gyro = (roll, 0.0, 0.0)
    rate = (0.0, 0.0, 0.0)
    acc = (0.0, 0.0, 1.0)
    return msp2(CMD, struct.pack("<BBI", VERSION, 0, t_us & 0xFFFFFFFF)
                + struct.pack("<9f", *gyro, *rate, *acc)
                + struct.pack("<B4f", 4, *([rpm] * 4))
                # Battery; then vibration and noise, all none.
                + (struct.pack("<2f", 16.8, 0.0) + struct.pack("<15f", *([0.0] * 15)) if FULL else b""))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("port")
    ap.add_argument("seconds", type=float, nargs="?", default=3.0)
    ap.add_argument("--roll", type=float, default=0.0)
    ap.add_argument("--rpm", type=float, default=0.0)
    ap.add_argument("--hz", type=float, default=1000.0, help="frames a second")
    ap.add_argument("--full", action="store_true", help="the sim's full frame: battery, vibration and noise too")
    ap.add_argument("--watch", action="store_true", help="print the flags and motors 4 times a second")
    a = ap.parse_args()
    global FULL
    FULL = a.full

    port = serial.Serial(a.port, 115200, timeout=0)
    port.reset_input_buffer()
    # How the board is set up (version 0 changes nothing).
    port.write(msp2(CMD, bytes([0])))
    time.sleep(0.3)
    got, _ = frames(port.read(4096))
    for cmd, kind, p in got:
        if cmd == CMD and kind == b">" and len(p) >= 10:
            dshot, motors, bidir, gyro_hz, pid_hz, poles, reversed_ = struct.unpack("<BBBHHBB", p[1:10])
            print("board: %s, %d motors, bidirectional DShot %s, gyro %d Hz, PID %d Hz, %d poles%s" % (
                "DShot" if dshot else "not DShot", motors, "on" if bidir else "OFF", gyro_hz, pid_hz, poles,
                ", motors reversed" if reversed_ else ""))
    start = time.perf_counter()
    sent = {}
    lags = []
    last = None
    errors = 0
    buf = b""
    n = 0
    shown = start
    rc = ()
    while time.perf_counter() - start < a.seconds:
        if a.watch and last is not None and time.perf_counter() - shown >= 0.25:
            shown = time.perf_counter()
            port.write(b"$M<" + bytes([0, 105, 105]))  # MSP_RC, answered below
            print("%5.1f s  %-8s  thr %4d arm %4d  motors %-24s  blocked by: %s" % (
                shown - start, "ARMED" if last[1] & 1 else "disarmed",
                rc[3] if len(rc) > 4 else 0, rc[8] if len(rc) > 8 else 0,
                " ".join("%4.0f" % m for m in last[4]),
                " ".join(name for bit, name in enumerate(ARMING) if last[3] & (1 << bit)) or "-"),
                flush=True)
        now = time.perf_counter()
        t_us = int((now - start) * 1e6)
        # Level until armed (a craft turning while its accelerometer says it
        # sits still reads as tilted, and arming is refused); --roll after.
        armed = last is not None and last[1] & 1
        port.write(request(t_us, a.roll if armed else 0.0, a.rpm))
        sent[t_us & 0xFFFFFFFF] = now
        n += 1
        # Until the next frame is due, take in replies as they come (by the
        # clock rather than by sleeping).
        while True:
            buf += port.read(4096)
            j = buf.find(b"$M>")
            if j >= 0 and len(buf) >= j + 6 and buf[j + 4] == 105 and len(buf) >= j + 6 + buf[j + 3]:
                size = buf[j + 3]
                rc = struct.unpack("<%dH" % (size // 2), buf[j + 5:j + 5 + size])
                buf = buf[:j] + buf[j + 6 + size:]
            got, buf = frames(buf)
            for cmd, kind, p in got:
                if cmd != CMD or kind == b"!" or len(p) < 15:
                    errors += 1
                    continue
                version, flags, echo, board_us, arming, count = struct.unpack("<BBIIIB", p[:15])
                motors = struct.unpack("<%df" % count, p[15:15 + 4 * count])
                if echo in sent:
                    lags.append(time.perf_counter() - sent.pop(echo))
                last = (version, flags, board_us, arming, motors)
            if time.perf_counter() - now >= 1.0 / a.hz:
                break
    if last is None:
        sys.exit("no reply in %d frames (%d errors): a HITL build?" % (n, errors))
    version, flags, board_us, arming, motors = last
    lags.sort()
    print("sent %d, answered %d (%.0f%%), errors %d" % (n, len(lags), 100.0 * len(lags) / n, errors))
    print("reply after: median %.2f ms, 99%% %.2f ms, worst %.2f ms" % (
        lags[len(lags) // 2] * 1e3, lags[int(len(lags) * 0.99)] * 1e3, lags[-1] * 1e3))
    print("flags: %s%s%s" % ("armed " if flags & 1 else "disarmed ",
                             "simulated" if flags & 2 else "own sensors",
                             ", frames refused" if flags & 4 else ""))
    print("arming disabled by: %s" % (" ".join(
        name for bit, name in enumerate(ARMING) if arming & (1 << bit)) or "nothing"))
    print("motors: %s" % " ".join("%.0f" % m for m in motors))


if __name__ == "__main__":
    main()
