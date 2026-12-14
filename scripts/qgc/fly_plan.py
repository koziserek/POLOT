# Upload a QGroundControl .plan to PX4 over its offboard link (UDP 14540), start it and watch: fly_plan.py <plan> <seconds>
import sys, time, json, math
from pymavlink import mavutil
M = mavutil.mavlink
plan = json.load(open(sys.argv[1]))["mission"]["items"]
limit = float(sys.argv[2])
link = mavutil.mavlink_connection('udpin:127.0.0.1:14540')
t0 = time.time()
def say(*a): print("F %6.1f" % (time.time() - t0), *a, flush=True)
if link.wait_heartbeat(timeout=90) is None:
    say("no heartbeat"); sys.exit(1)
state = {'mode': None, 'armed': False, 'seq': -1, 'reached': -1}
def pump(seconds):
    end = time.time() + seconds
    while time.time() < end:
        m = link.recv_match(blocking=True, timeout=0.05)
        if m is None: continue
        t = m.get_type()
        if t == 'HEARTBEAT' and m.get_srcComponent() == 1:
            mode = ((m.custom_mode >> 16) & 0xff, (m.custom_mode >> 24) & 0xff)
            armed = bool(m.base_mode & M.MAV_MODE_FLAG_SAFETY_ARMED)
            if mode != state['mode'] or armed != state['armed']:
                say("PX4 mode", mode, "armed" if armed else "disarmed")
            state['mode'] = mode; state['armed'] = armed
        elif t == 'STATUSTEXT':
            say("PX4 says:", m.text)
        elif t == 'COMMAND_ACK':
            say("answer to command %d: %s" % (m.command, M.enums['MAV_RESULT'][m.result].name))
        elif t == 'MISSION_CURRENT':
            if m.seq != state['seq'] and m.seq % 10 == 0:
                say("heading for item", m.seq, "of", len(plan))
            state['seq'] = m.seq
        elif t == 'MISSION_ITEM_REACHED':
            state['reached'] = m.seq
def command(cmd, *p):
    p = list(p) + [0] * (7 - len(p))
    link.mav.command_long_send(link.target_system, 1, cmd, 0, *p)
pump(float(sys.argv[3]) if len(sys.argv) > 3 else 14)
link.mav.mission_count_send(link.target_system, 1, len(plan), M.MAV_MISSION_TYPE_MISSION)
sent = 0
while True:
    m = link.recv_match(type=['MISSION_REQUEST_INT', 'MISSION_REQUEST', 'MISSION_ACK'], blocking=True, timeout=3)
    if m is None:
        say("no request for mission items"); break
    if m.get_type() == 'MISSION_ACK':
        say("mission answer:", M.enums['MAV_MISSION_RESULT'][m.type].name); break
    it = plan[m.seq]
    p = [float('nan') if v is None else v for v in it["params"]]
    link.mav.mission_item_int_send(link.target_system, 1, m.seq, it["frame"], it["command"], 0, 1, p[0], p[1], p[2], p[3],
        int(round(p[4] * 1e7)) if it["frame"] == 3 else int(p[4]), int(round(p[5] * 1e7)) if it["frame"] == 3 else int(p[5]), p[6], M.MAV_MISSION_TYPE_MISSION)
    sent += 1
say("items sent:", sent)
pump(2)
command(M.MAV_CMD_DO_SET_MODE, 1, 4, 4)
pump(1)
command(M.MAV_CMD_COMPONENT_ARM_DISARM, 1)
pump(3)
if not state['armed']:
    command(M.MAV_CMD_COMPONENT_ARM_DISARM, 1); pump(3)
command(M.MAV_CMD_MISSION_START)
began = time.time()
flown = False
while time.time() - t0 < limit:
    pump(1)
    flown = flown or state['seq'] > 2
    if flown and state['reached'] >= len(plan) - 2 and state['mode'] != (4, 4):
        break
say("ended: last item reached", state['reached'], "of", len(plan) - 1, "mode", state['mode'], "armed", state['armed'], "after %.0f s of mission" % (time.time() - began))
pump(12)
say("done; armed", state['armed'])
