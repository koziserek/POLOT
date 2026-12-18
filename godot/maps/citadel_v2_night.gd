extends "res://maps/citadel_v2.gd"
## Citadel v2 by night, under a full moon (`citadel_v2_night.tscn`, a scene
## inherited from `citadel_v2.tscn`: every change to v2 is here too).
##
## What this does over v2's own script, as the map loads:
## - the scene's "Sun" becomes the moon: cool, weak, from `moon_bearing` at
##   `moon_elevation`, with the sun's shadows (sun_shadow.gd);
## - a night sky (shaders/sky_night.gdshader: moon disc and halo, stars,
##   the Milky Way, thin moonlit clouds) and a night environment: dark
##   ambient light, fixed exposure, stronger glow, blue-black haze, colours
##   a little greyer, as the eye sees them by night. `darkness` picks one of
##   three levels;
## - the house lamps lit (v2's `_lamp_level`), no cloud shadows, and the
##   optical flow sensor told it is dark.
## The environment and sky are copies: v2's own (shared with any v2 loaded
## later in the same session) are left as they are. The time of day on the
## start screen does not apply to it (metadata `fixed_time`).
##
## For trying other looks without changing this file (pictures to compare):
## POLOT_NIGHT_MOON="bearing,elevation" (degrees: bearing clockwise from
## north) and POLOT_NIGHT_DARK=1..3.

const NIGHT_SKY := preload("res://maps/shaders/sky_night.gdshader")
const KitLod := preload("res://maps/kit_lod.gd")
const NightWindows := preload("res://maps/night_windows.gd")
const DitherFade := preload("res://maps/dither_fade.gd")
const NightLights := preload("res://maps/night_lights.gd")
const NightGlints := preload("res://maps/night_glints.gd")
const NightPools := preload("res://maps/night_pools.gd")
## Lantern and lamp glass: how much brighter than by day, and how far off
## the lanterns are still drawn (m; kit_lod.gd leaves small things out at
## 150 m).
const LANTERN_GLASS := ["GK_LanternGlass", "VK_LampGlass"]
const LANTERN_GLOW := 3.0
const LANTERN_REACH := 300.0
## The air's own haze (volumetric fog), and how high the mist lies (m over
## the plain's level).
const FOG_DENSITY := 0.0007
## The moon's shadow: ranges (2 or 4) and reach (m).
const MOON_SHADOW := Vector2(2.0, 400.0)
const MIST_TOP := 22.0
## The fog per tier (shaders/night_fog.gdshader): inner and outer radius,
## floor and top (m: from the tier's floor to the top of the wall that holds
## it), extinction per metre at the floor and its scale height (m). Thick
## in tiers 1 and 2, less in 3, thin in 4 and 5; none above.
const TIER_FOG := [
	[400.0, 470.0, 0.0, 28.0, 0.03, 40.0],
	[335.0, 400.0, 35.56, 45.6, 0.03, 40.0],
	[272.0, 335.0, 71.12, 81.1, 0.015, 40.0],
	[210.0, 272.0, 106.68, 116.7, 0.006, 6.0],
	[150.0, 210.0, 142.24, 152.2, 0.006, 6.0],
]
## Outside the outer wall, each as extinction per metre at the plain's level
## and scale height (m): mist on the ground (in drifts) and haze above it.
const OUTSIDE_MIST := Vector2(0.04, 6.0)
const OUTSIDE_HAZE := Vector2(0.003, 60.0)
## The fog's light, times the haze's colour.
const FOG_LIGHT := 2.4
## The moonlit sky's sheen on the water (water.gdshader `sky_sheen`).
const WATER_SHEEN := Color(0.10, 0.13, 0.19)
## How far one sees across the land by night (m): the haze has all but
## hidden what is this far. Nothing is drawn beyond `VISIBILITY * 1.6`.
const VISIBILITY := 800.0
## The haze low over the land and in the sky at the horizon, at the middle
## darkness level (shaders/sky_night.gdshader `haze_col`, the fog's colour).
const HAZE := Color(0.11, 0.15, 0.23)
## The colour black is lifted to on screen (`_night_environment`).
const SHADE_FLOOR := Color(0.03, 0.036, 0.052)

## What the night changed on meshes shared with v2, to put back as it goes
## ([mesh, surface, material]).
var _restore: Array = []

## Where the moon stands: bearing in degrees clockwise from north (the map's
## -z), and its height over the horizon.
@export var moon_bearing := 180.0
@export var moon_elevation := 30.0
## 1 a bright moonlit night, 2 between, 3 a dark one.
@export_range(1, 3) var darkness := 2

## Per darkness level: the moon's strength, the ambient light's, exposure.
const LEVELS := {
	1: {"moon": 1.5, "ambient": 0.75, "exposure": 1.45},
	2: {"moon": 1.15, "ambient": 0.6, "exposure": 1.35},
	3: {"moon": 0.8, "ambient": 0.42, "exposure": 1.25},
}


func _ready() -> void:
	var moon := OS.get_environment("POLOT_NIGHT_MOON").split_floats(",")
	if moon.size() == 2:
		moon_bearing = moon[0]
		moon_elevation = moon[1]
	if OS.has_environment("POLOT_NIGHT_DARK"):
		darkness = clampi(int(OS.get_environment("POLOT_NIGHT_DARK")), 1, 3)
	set_meta("fixed_time", true)
	set_meta("cloud_shadows", {"default": 0.0})
	set_meta("light_level", 0.12)
	_moon()
	_night_environment()
	# The lit windows and lanterns get their night materials before v2's
	# script sets the kits up (kit_lod.gd), and the far squares are baked
	# with theirs (night_windows.gd): for this load only, a day map loaded
	# later bakes as by day.
	var houses := get_node_or_null("Dressing/Kit_houses")
	if houses:
		print("night: %d window glass meshes lit by household" % NightWindows.apply(houses, _restore))
	var props := get_node_or_null("Dressing/Kit_props")
	var lanterns: Array[MultiMeshInstance3D] = []
	if props:
		lanterns = _light_lanterns(props)
		print("night: %d lantern batches lit" % lanterns.size())
	KitLod.night_glass = true
	super()
	# Hidden in the haze beyond: not drawn (v2 sets 60 km).
	set_meta("view_distance", VISIBILITY * 1.6)
	KitLod.night_glass = false
	_reach_lanterns(lanterns)
	_moon_shadow()
	_night_water()
	# Real light from the nearest lanterns (night_lights.gd).
	if props:
		var lights := NightLights.new()
		lights.name = "Night_lights"
		add_child(lights)
		lights.collect(props, LANTERN_GLASS, ["VK_LampGlass"])
		print("night: %d lanterns and lamps, %d lit at a time" % [lights.count, NightLights.POOL])
		# The lit city from afar (night_glints.gd).
		var glints := NightGlints.new()
		glints.name = "Night_glints"
		add_child(glints)
		if houses:
			glints.add_windows(houses)
		glints.add_lanterns(lights.positions())
		glints.build()
		print("night: %d far lights" % glints.count)
		# Their light on the ground, beyond the real lights (night_pools.gd):
		# coming in as those fade out (the furthest fade from some 40 m).
		var pools := NightPools.new()
		pools.name = "Night_pools"
		add_child(pools)
		var both := lights.places_and_posts()
		pools.lay(both[0], both[1], NightLights.REACH - NightLights.FADE - 10.0, NightLights.FADE + 8.0)
		print("night: %d lantern light volumes" % pools.count)


## The scene's sun as the moon.
func _moon() -> void:
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun == null:
		return
	var b := deg_to_rad(moon_bearing)
	var e := deg_to_rad(moon_elevation)
	# Towards the moon: north is -z, east +x.
	var toward := Vector3(sin(b) * cos(e), sin(e), -cos(b) * cos(e))
	sun.global_transform = Transform3D(Basis.looking_at(-toward, Vector3.UP if absf(toward.y) < 0.99 else Vector3.FORWARD), Vector3.ZERO)
	sun.light_color = Color(0.62, 0.74, 1.0)
	sun.light_energy = LEVELS[darkness]["moon"]
	sun.light_specular = 0.6


func _night_environment() -> void:
	var holder := get_node_or_null("Environment") as WorldEnvironment
	if holder == null or holder.environment == null:
		return
	var env: Environment = holder.environment.duplicate()
	holder.environment = env
	var level: Dictionary = LEVELS[darkness]
	var sky := Sky.new()
	var mat := ShaderMaterial.new()
	mat.shader = NIGHT_SKY
	mat.set_shader_parameter("cloud_noise", load("res://maps/citadel_v2/materials/cloud_noise_3.tres"))
	sky.sky_material = mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	# Light from the sky, mostly a dark blue of its own: the drawn night sky
	# alone would leave shade black.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.2
	env.ambient_light_color = Color(0.13, 0.16, 0.26)
	env.ambient_light_energy = level["ambient"]
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_exposure = level["exposure"]
	# Lamps, lit windows and the moon bloom.
	env.glow_enabled = true
	env.glow_intensity = 1.0
	env.glow_bloom = 0.1
	env.glow_hdr_threshold = 0.8
	# The haze the colour of the sky at the horizon, so that far hills melt
	# into it.
	var haze: Color = HAZE * (float(level["ambient"]) / 0.6)
	haze.a = 1.0
	mat.set_shader_parameter("haze_col", haze)
	env.fog_light_color = haze
	env.fog_sun_scatter = 0.25
	# Some 800 m to see across, by night in the haze (95 % at VISIBILITY).
	env.fog_density = 3.0 / VISIBILITY
	# Far ground goes to the haze's own colour (not the sky's behind it),
	# the colour the sky has at the horizon.
	env.fog_aerial_perspective = 0.0
	env.fog_sky_affect = 0.0
	# The mist and the tiers' fog per pixel (`_fog`); POLOT_NIGHT_FOG=old
	# keeps the mist as it was (a fog volume and height fog), a number
	# scales the fog's densities.
	var old_mist := OS.get_environment("POLOT_NIGHT_FOG") == "old"
	if old_mist:
		# Far off, mist lies in the low ground (height fog).
		env.fog_height = MIST_TOP * 0.5
		env.fog_height_density = 0.04
	else:
		env.fog_height_density = 0.0
	# Near, volumetric fog: thin air the moon shines through (shafts between
	# the houses and towers) and the lanterns glow in (halos), and the mist
	# (`_mist`). main.gd's richer light leaves it as it is (`own_fog`).
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = FOG_DENSITY
	env.volumetric_fog_albedo = Color(0.55, 0.60, 0.70)
	env.volumetric_fog_emission = Color(0.0, 0.0, 0.0)
	env.volumetric_fog_length = 400.0 if old_mist else 200.0
	env.volumetric_fog_anisotropy = 0.6
	# Lit a little by the sky too: in the moon's shadow, mist is not black.
	env.volumetric_fog_ambient_inject = 1.0 if old_mist else 0.5
	# The sky in the same air as the ground: no hard line where they meet.
	env.volumetric_fog_sky_affect = 0.3
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.85
	holder.set_meta("own_fog", true)
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		sun.light_volumetric_fog_energy = 1.0
	_mist(old_mist)
	if not old_mist:
		_fog(haze)
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 0.65
	# The darkest shade lifted a little off black (AgX's toe crushes it),
	# blue as the night: what is in the moon's shadow is dim, not a hole.
	var lift := Gradient.new()
	lift.set_color(0, SHADE_FLOOR)
	lift.set_color(1, Color.WHITE)
	var curve := GradientTexture1D.new()
	curve.gradient = lift
	curve.width = 256
	env.adjustment_color_correction = curve


## The kits' lanterns and lamp posts: their glass brighter (before
## kit_lod.gd sets the kits up, see `_ready`). Their meshes are shared with
## v2 as loaded: what is changed is put back as the map goes
## (`_exit_tree`). Returns the multimeshes that draw them.
func _light_lanterns(props: Node) -> Array[MultiMeshInstance3D]:
	var made := {}
	var out: Array[MultiMeshInstance3D] = []
	for child in props.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var mesh := mmi.multimesh.mesh
		if not made.has(mesh):
			var lit := false
			for s in mesh.get_surface_count():
				var m := mesh.surface_get_material(s)
				if m != null and String(m.resource_name) in LANTERN_GLASS:
					lit = true
					var night := m.duplicate()
					if night is ShaderMaterial:
						var energy: Variant = (night as ShaderMaterial).get_shader_parameter("emission_energy")
						(night as ShaderMaterial).set_shader_parameter("emission_energy", (energy if energy != null else 1.0) * LANTERN_GLOW)
					elif night is BaseMaterial3D:
						(night as BaseMaterial3D).emission_energy_multiplier *= LANTERN_GLOW
					_restore.append([mesh, s, m])
					mesh.surface_set_material(s, night)
			made[mesh] = lit
		if made[mesh]:
			out.append(mmi)
			# Not in the way of their own light's shadows (night_lights.gd).
			mmi.layers = 1 << (NightLights.OWN_LAYER - 1)
	return out


## The lanterns drawn further off than kit_lod.gd leaves small things (its
## fade, dither_fade.gd, moved out: the band, and Godot's range just beyond).
func _reach_lanterns(lanterns: Array[MultiMeshInstance3D]) -> void:
	for mmi in lanterns:
		if not is_instance_valid(mmi) or mmi.visibility_range_end <= 0.0 or mmi.visibility_range_end >= LANTERN_REACH:
			continue
		var band := DitherFade.out_at(LANTERN_REACH, 15.0)
		mmi.set_instance_shader_parameter("dither_band", band)
		mmi.visibility_range_end = band.w + DitherFade.PAD + mmi.get_aabb().size.length()


func _exit_tree() -> void:
	NightWindows.put_back(_restore)


## The moon's shadows: fewer ranges and a shorter reach than the sun's
## (`MOON_SHADOW`: ranges, reach in m), which by night is hard to tell and
## pays for the fog and the lights. POLOT_NIGHT_SHADOW="ranges,reach"
## tries others (2 or 4 ranges).
func _moon_shadow() -> void:
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun == null:
		return
	var pick := MOON_SHADOW
	var asked := OS.get_environment("POLOT_NIGHT_SHADOW").split_floats(",")
	if asked.size() == 2:
		pick = Vector2(asked[0], asked[1])
	sun.directional_shadow_max_distance = pick.y
	if pick.x <= 2.0:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_split_1 = 0.2
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS


## The water by night: near black, so that it shows what it reflects (the
## sky, the moon's glitter) and not its daytime colour lit by the moon.
## Copies, given to each node (v2's materials are shared with a day map).
func _night_water() -> void:
	var made := {}
	for node in find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s)
			if m == null:
				m = mi.material_override if mi.material_override else mi.mesh.surface_get_material(s)
			var sm := m as ShaderMaterial
			if sm == null or sm.shader == null or sm.shader.resource_path.get_file() != "water.gdshader":
				continue
			if not made.has(sm):
				var night := sm.duplicate() as ShaderMaterial
				night.set_shader_parameter("shallow", Color(0.03, 0.045, 0.06))
				night.set_shader_parameter("deep", Color(0.01, 0.018, 0.026))
				night.set_shader_parameter("sky_sheen", WATER_SHEEN)
				made[sm] = night
			if mi.material_override == sm:
				mi.material_override = made[sm]
			else:
				mi.set_surface_override_material(s, made[sm])


## Mist in the low ground: a fog volume over the land round the city whose
## density falls off with height over the plain (shaders/night_mist.gdshader).
func _mist(old: bool) -> void:
	if old:
		var volume := FogVolume.new()
		volume.name = "Mist"
		volume.size = Vector3(6000.0, MIST_TOP * 2.0, 6000.0)
		volume.position = Vector3(0.0, MIST_TOP * 0.5, 0.0)
		volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://maps/shaders/night_mist.gdshader")
		mat.set_shader_parameter("noise_tex", load("res://maps/citadel_v2/materials/noise_tex_1.tres"))
		mat.set_shader_parameter("top", MIST_TOP)
		volume.material = mat
		add_child(volume)
	# The warm haze over the city: the light of its windows and lanterns
	# in the air above the tiers (shaders/night_city_glow.gdshader).
	var glow := FogVolume.new()
	glow.name = "City_glow"
	glow.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	glow.size = Vector3(1150.0, 300.0, 1150.0)
	glow.position = Vector3(0.0, 120.0, 0.0)
	var glow_mat := ShaderMaterial.new()
	glow_mat.shader = preload("res://maps/shaders/night_city_glow.gdshader")
	glow.material = glow_mat
	add_child(glow)
	# The same glow seen from further than the volumetric fog reaches
	# (shaders/night_city_dome.gdshader).
	var dome := MeshInstance3D.new()
	dome.name = "City_glow_far"
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 32
	sphere.rings = 16
	var dome_mat := ShaderMaterial.new()
	dome_mat.shader = preload("res://maps/shaders/night_city_dome.gdshader")
	sphere.material = dome_mat
	dome.mesh = sphere
	dome.position = Vector3(0.0, 110.0, 0.0)
	dome.scale = Vector3(560.0, 170.0, 560.0)
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Light, not a thing: without this the drone would get a solid shell
	# round the city (main.gd makes a collider of every mesh).
	dome.add_to_group("no_collision")
	add_child(dome)


## The mist over the fields and the fog in the tiers, per pixel
## (shaders/night_fog.gdshader): one quad over the screen, drawn after
## everything else.
func _fog(haze: Color) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://maps/shaders/night_fog.gdshader")
	mat.render_priority = Material.RENDER_PRIORITY_MAX
	mat.set_shader_parameter("noise_tex", load("res://maps/citadel_v2/materials/noise_tex_1.tres"))
	mat.set_shader_parameter("fog_colour", Color(haze.r, haze.g, haze.b) * FOG_LIGHT)
	var sun := get_node_or_null("Sun") as DirectionalLight3D
	if sun:
		mat.set_shader_parameter("moon_dir", sun.global_basis.z)
	mat.set_shader_parameter("sky_distance", VISIBILITY * 1.6)
	var scale := 1.0
	if OS.get_environment("POLOT_NIGHT_FOG").is_valid_float():
		scale = float(OS.get_environment("POLOT_NIGHT_FOG"))
	mat.set_shader_parameter("scale", scale)
	mat.set_shader_parameter("outside_mist", OUTSIDE_MIST)
	mat.set_shader_parameter("outside_haze", OUTSIDE_HAZE)
	mat.set_shader_parameter("outside_radius", TIER_FOG[0][1])
	var shapes: Array[Vector4] = []
	var fogs: Array[Vector2] = []
	for t in TIER_FOG:
		shapes.append(Vector4(t[0], t[1], t[2], t[3]))
		fogs.append(Vector2(t[4], t[5]))
	mat.set_shader_parameter("slab_shape", shapes)
	mat.set_shader_parameter("slab_fog", fogs)
	mat.set_shader_parameter("slabs", TIER_FOG.size())
	var quad := MeshInstance3D.new()
	quad.name = "Night_fog"
	quad.mesh = QuadMesh.new()
	quad.material_override = mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Drawn wherever the camera is.
	quad.custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))
	# Air, not a thing (main.gd makes a collider of every mesh).
	quad.add_to_group("no_collision")
	add_child(quad)


## Everything solid is in `drone` now (main.gd): the lanterns' light is
## kept from going through walls (night_pools.gd `occlude`).
## POLOT_LANTERN_WALLS=0 leaves it going through, to compare.
func colliders_ready(drone: Object) -> void:
	var pools := get_node_or_null("Night_pools")
	if pools and OS.get_environment("POLOT_LANTERN_WALLS") != "0":
		pools.occlude(drone)


## The house lamps are lit all night.
func _lamp_level() -> float:
	return 1.0
