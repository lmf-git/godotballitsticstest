extends Node

# ── public state ─────────────────────────────────────────────
var wind_vector: Vector3 = Vector3.ZERO   # world-space m/s
var base_speed:  float   = 5.0            # m/s
var direction_deg: float = 270.0          # meteorological: 270 = from West
var enabled: bool        = true

# ── gust parameters ──────────────────────────────────────────
var gust_amplitude: float = 3.0   # m/s peak gust on top of base
var gust_period:    float = 8.0   # seconds between peak gusts
var _time: float          = 0.0
var _dir_noise: float = 0.0

# optional: turbulence (high-freq noise layered on gusts)
var turbulence_amplitude: float = 0.5

# ── smooth targets (key presses set these; wind_vector lerps toward them) ──
var _smooth_speed: float = 5.0
var _smooth_dir:   float = 270.0

func _process(delta: float) -> void:
	if not enabled:
		wind_vector = Vector3.ZERO
		_smooth_speed = 0.0
		_smooth_dir   = direction_deg
		return

	_time += delta

	# Smoothly track user-set base_speed and direction_deg so key-press changes
	# don't snap the wind vector (and bullets/flags) to new values instantly.
	var rate := minf(1.0, delta * 5.0)   # ~95 % settled in ~0.6 s
	_smooth_speed = lerpf(_smooth_speed, base_speed, rate)
	# Angle lerp with wrap-around
	var dir_diff  := fmod(direction_deg - _smooth_dir + 540.0, 360.0) - 180.0
	_smooth_dir   += dir_diff * rate

	# Low-freq gust envelope (sinusoidal + harmonics)
	var gust := (
		sin(_time * TAU / gust_period) * 0.6
		+ sin(_time * TAU / (gust_period * 0.37)) * 0.3
		+ sin(_time * TAU / (gust_period * 2.13)) * 0.1
	) * gust_amplitude

	# High-freq turbulence (amplitude kept modest to avoid spurious jolts)
	var turb := sin(_time * 7.3) * sin(_time * 11.7) * turbulence_amplitude

	# Slow direction wander (±15° over time)
	_dir_noise = sin(_time * 0.07) * 15.0

	var total_speed := maxf(0.0, _smooth_speed + gust + turb)
	var dir_rad     := deg_to_rad(_smooth_dir + _dir_noise)

	# Meteorological convention: "from" direction
	# 0° = from North → wind blows South = -Z in our world
	# 90° = from East → wind blows West = -X
	# 270° = from West → wind blows East = +X
	wind_vector = Vector3(
		-sin(dir_rad) * total_speed,   # X = East component
		0.0,
		-cos(dir_rad) * total_speed    # Z = -North component
	)

func get_display_string() -> String:
	var spd := wind_vector.length()
	var dir  := direction_deg + _dir_noise
	return "Wind: %.1f m/s from %d°" % [spd, fmod(dir, 360.0)]

func get_crosswind_mps(firing_dir: Vector3) -> float:
	# Component of wind perpendicular to firing direction (horizontal)
	var h_fire  := Vector3(firing_dir.x, 0, firing_dir.z).normalized()
	var h_wind  := Vector3(wind_vector.x, 0, wind_vector.z)
	var cross   := h_wind - h_wind.project(h_fire)
	return cross.length() * sign(cross.cross(h_fire).y)

func get_headwind_mps(firing_dir: Vector3) -> float:
	var h_fire := Vector3(firing_dir.x, 0, firing_dir.z).normalized()
	var h_wind := Vector3(wind_vector.x, 0, wind_vector.z)
	return h_wind.dot(h_fire)  # positive = tailwind, negative = headwind
