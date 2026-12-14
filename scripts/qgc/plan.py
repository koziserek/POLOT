#!/usr/bin/env python3
"""A QGroundControl plan from a checked route through a POLOT map.

[ACC=<metres>] [SLOW=<name>=<m/s>,...] plan.py <route.json> <out.plan> [speed m/s]

The route is a list of {x, y, z, name}: the map's own metres (x east, y up, z south), y the height to fly at.
Heights go into the plan relative to home, which is the route's first point on the ground (4 m under it)."""
import json, math, os, sys
ACC = float(os.environ.get('ACC', '1.0'))
# SLOW="name=speed,name=speed": from that named point on, this ground speed.
SLOW = {k: float(v) for k, v in (pair.split('=') for pair in os.environ.get('SLOW', '').split(',') if pair)}

HOME_LAT, HOME_LON, HOME_ALT, EARTH = 47.397742, 8.545594, 488.0, 6378137.0
ABOVE = 4.0

def latlon(x, z):
    return (round(HOME_LAT + math.degrees(-z / EARTH), 8),
            round(HOME_LON + math.degrees(x / (EARTH * math.cos(math.radians(HOME_LAT)))), 8))

route = json.load(open(sys.argv[1]))
# Level ground is flown at one height exactly. Where a waypoint and the next differ in height at all,
# PX4 lets itself come to the first at up to its full vertical speed (PositionSmoothing::_getMaxZSpeed),
# and a plan that follows every dip of the paving has it see-sawing about each waypoint as hard as its
# climb rate allows. So a point within half a metre of the last one's height takes that height.
level = route[0]["y"]
for p in route:
    if abs(p["y"] - level) < 0.5:
        p["y"] = level
    else:
        level = p["y"]
speed = float(sys.argv[3]) if len(sys.argv) > 3 else 4.0
home_y = route[0]["y"] - ABOVE
items = []
def item(command, lat, lon, alt, params4, frame=3):
    n = len(items) + 1
    it = {"autoContinue": True, "command": command, "doJumpId": n, "frame": frame, "type": "SimpleItem"}
    if alt is None:
        it["params"] = params4
    else:
        it.update({"AMSLAltAboveTerrain": None, "Altitude": alt, "AltitudeMode": 1})
        it["params"] = params4 + [lat, lon, alt]
    items.append(it)

lat, lon = latlon(route[0]["x"], route[0]["z"])
item(22, lat, lon, ABOVE, [0, 0, 0, None])                    # take off to 4 m
if speed > 0:
    item(178, None, None, None, [1, speed, -1, 0, 0, 0, 0], frame=2)  # ground speed
for p in route[1:-1]:
    lat, lon = latlon(p["x"], p["z"])
    if p["name"] in SLOW:
        item(178, None, None, None, [1, SLOW[p["name"]], -1, 0, 0, 0, 0], frame=2)
    # A named point (a gate, a tunnel's mouth, a turn) is reached within a
    # metre: no cutting of corners there. The others, along a street's curve,
    # within ACC, which lets a fast craft keep its speed through them.
    item(16, lat, lon, round(p["y"] - home_y, 2), [0, 1.0 if p["name"] else ACC, 0, None])
last = route[-1]
lat, lon = latlon(last["x"], last["z"])
item(16, lat, lon, round(last["y"] - home_y, 2), [0, ACC, 0, None])
item(21, lat, lon, round(last["y"] - ABOVE - home_y, 2), [0, 0, 0, None])
hlat, hlon = latlon(route[0]["x"], route[0]["z"])
plan = {
    "fileType": "Plan",
    "geoFence": {"circles": [], "polygons": [], "version": 2},
    "groundStation": "QGroundControl",
    "mission": {
        "cruiseSpeed": 15, "firmwareType": 12, "globalPlanAltitudeMode": 1, "hoverSpeed": speed,
        "items": items, "plannedHomePosition": [hlat, hlon, round(HOME_ALT + home_y, 2)],
        "vehicleType": 2, "version": 2,
    },
    "rallyPoints": {"points": [], "version": 2},
    "version": 1,
}
json.dump(plan, open(sys.argv[2], "w"), indent=1)
print("%d items, home %.6f %.6f at %.1f m; highest %.1f m over home" % (len(items), hlat, hlon, HOME_ALT + home_y, max(p["y"] for p in route) - home_y))
