// Wind for the laundry family (maps/props/laundry.gd): washing lines, the
// garments on them, cloth on window poles and shop awnings. The rope and
// its garments must swing as one, so both work out the line's swing here
// from the same numbers: the line's own phase and how far along it a point
// is (`weight`, 0 at the walls, 1 in the middle).
//
// `wind` is the air's velocity, m/s, in world axes; laundry.gd's set_wind()
// sets it. (0, 0, 0) is calm, 5 a breeze, 15 a gale. A city-wide global
// (`wind_air`, see the scenery audit) can replace it later.

uniform vec3 wind = vec3(0.0);
/// Share of the instances drawn (quality): the rest fold away to nothing.
uniform float keep : hint_range(0.0, 1.0) = 1.0;

float laundry_hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

/// How far a line is pushed sideways (along `perp`, its horizontal normal),
/// m, at a point `weight` of the way to its middle. A steady push downwind
/// plus a slow swing that grows with the wind; a little even in calm air.
float laundry_line_swing(float weight, float phase, vec3 perp) {
	float speed = length(wind);
	float push = dot(wind, perp);
	float amp = 0.012 + 0.022 * speed;
	float swing = sin(TIME * (0.9 + 0.06 * speed) + phase) * 0.7
			+ sin(TIME * (1.7 + 0.11 * speed) + phase * 1.7) * 0.3;
	return weight * (push * 0.028 + amp * swing);
}
