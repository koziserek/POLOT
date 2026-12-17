extends RefCounted
## How the world is drawn: how edges are smoothed, and at what resolution
## the 3D picture is made before it is scaled to the window. Chosen on the
## start screen (kept in `FILE`) or with `--aa=` on the command line, which
## wins. main.gd applies it to the window (and to the fisheye lens's view).

const FILE := "user://picture.cfg"

## What can be chosen, by key, the default first. The figures: the
## graphics card's time a frame on Citadel v2's streets at 3840x2160 on an
## RTX 5090, against 10.1 ms with MSAA 2x + SMAA.
const CHOICES := {
	"fsr2-0.77": "FSR 2 from 77 % resolution: smooth edges and leaves, steady thin lines; 1.1 ms less than MSAA",
	"fsr2": "FSR 2 at full resolution: the sharpest smooth picture; as dear as MSAA",
	"2x": "MSAA 2x + SMAA: each edge sampled twice a pixel; leaves' edges stay rough",
	"fsr2-0.67": "FSR 2 from 67 % resolution: softer; 1.5 ms less than MSAA",
	"smaa": "SMAA only: edges smoothed in the finished picture; thin lines shimmer; 0.9 ms less",
	"4x": "MSAA 4x + SMAA: as 2x, finer, dearer",
	"taa": "TAA at full resolution: leaves ghosts behind edges in motion",
	"off": "None: hard edges",
}
const DEFAULT := "fsr2-0.77"


## The start screen's choice.
static func saved() -> String:
	var file := ConfigFile.new()
	var key := String(file.get_value("picture", "smoothing", DEFAULT)) if file.load(FILE) == OK else DEFAULT
	return key if CHOICES.has(key) else DEFAULT


static func keep(key: String) -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	file.set_value("picture", "smoothing", key)
	file.save(FILE)


## The choice for this flight: `--aa=` if given, else the start screen's.
## `--aa=` also takes any 2x, 4x, 8x, smaa, taa, off, fsr2 and fsr2-<scale>
## (e.g. fsr2-0.59).
static func chosen(args: PackedStringArray) -> String:
	for arg in args:
		if arg.begins_with("--aa="):
			return arg.trim_prefix("--aa=")
	return saved()


## Set a viewport up for smoothing `key`.
static func apply(view: Viewport, key: String) -> void:
	view.msaa_3d = {"2x": Viewport.MSAA_2X, "4x": Viewport.MSAA_4X, "8x": Viewport.MSAA_8X}.get(key, Viewport.MSAA_DISABLED)
	# SMAA over MSAA catches what it leaves (the insides of alpha-tested
	# leaves); the temporal ones need nothing after them.
	view.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if key in ["smaa", "2x", "4x", "8x"] else Viewport.SCREEN_SPACE_AA_DISABLED
	view.use_taa = key == "taa"
	if key.begins_with("fsr2"):
		view.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		view.scaling_3d_scale = clampf(float(key.get_slice("-", 1)), 0.25, 1.0) if "-" in key else 1.0
	else:
		view.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		view.scaling_3d_scale = 1.0
