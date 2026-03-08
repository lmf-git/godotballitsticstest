extends CanvasLayer
## Scope state manager.
## The zoomed view is rendered into a SubViewport whose texture is applied
## to a lens disc inside the rifle model's scope tube (PiP on 3D geometry).
## The reticle is drawn inside the SubViewport by player.gd.

# ── wired by player.gd after _ready() ────────────────────────
var scope_cam:      Camera3D    = null   # Camera3D inside scope_viewport
var scope_viewport: SubViewport = null

# ── state ─────────────────────────────────────────────────────
var is_aiming: bool = false

const ZOOM_LEVELS := [16.0, 32.0, 64.0, 96.0, 144.0, 200.0]
var zoom_index: int = 0
var current_zoom: float:
	get: return float(ZOOM_LEVELS[zoom_index])

var elev_mil: float = 0.0
var wind_mil: float = 0.0
const CLICK_MIL := 0.1

func _ready() -> void:
	layer = 10   # keep layer assigned for any future 2D UI

# ── public API ────────────────────────────────────────────────
func set_aiming(aiming: bool) -> void:
	is_aiming = aiming
	if scope_viewport:
		scope_viewport.render_target_update_mode = (
			SubViewport.UPDATE_ALWAYS if aiming else SubViewport.UPDATE_DISABLED
		)

func zoom_in() -> void:
	zoom_index = mini(zoom_index + 1, ZOOM_LEVELS.size() - 1)
	if scope_cam: scope_cam.fov = _zoom_fov()

func zoom_out() -> void:
	zoom_index = maxi(zoom_index - 1, 0)
	if scope_cam: scope_cam.fov = _zoom_fov()

func click_elevation(clicks: int) -> void:
	elev_mil = clampf(elev_mil + float(clicks) * CLICK_MIL, -30.0, 30.0)

func click_windage(clicks: int) -> void:
	wind_mil = clampf(wind_mil + float(clicks) * CLICK_MIL, -30.0, 30.0)

func get_digital_zoom() -> float:
	# Godot Camera3D minimum FOV is 1°, achieved at 61.5× optical zoom.
	# For zoom beyond that, we crop the rendered texture (digital zoom).
	return current_zoom / minf(current_zoom, 61.5)

func _zoom_fov() -> float:
	# disc radius 0.050 m at 0.084 m from camera → angular diameter ≈ 61.5°
	# scope_cam_fov = 61.5 / N gives N× perceived magnification through the disc
	return maxf(1.0, 61.5 / current_zoom)
