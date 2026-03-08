extends Node3D
## Main scene builder and game manager.
## Constructs the entire world procedurally — no extra .tscn files needed.

# ── scene references ─────────────────────────────────────────
var _player:          Node
var _wind_system:     Node
var _scope:           CanvasLayer
var _hud:             CanvasLayer
var _bullets:         Node3D
var _targets:         Array = []
var _target_markers:  Node

# ── target layout ─────────────────────────────────────────────
const TARGET_RANGES := [100.0, 200.0, 300.0, 500.0, 800.0, 1000.0]
const TARGET_RADII  := [0.25,  0.25,  0.30,  0.35,  0.40,  0.50]
# Staggered X offsets so targets don't occlude each other
const TARGET_X      := [-7.0,  7.0,  -5.0,  5.0,  -4.0,  4.0]

func _ready() -> void:
	_setup_environment()
	_build_ground()
	_build_range_markers()
	_build_targets()
	_setup_wind()
	_setup_scope()
	_setup_hud()
	_setup_player()
	_setup_target_markers()

# ═══════════════════════════════════════════════════════════════
# ENVIRONMENT
# ═══════════════════════════════════════════════════════════════
func _setup_environment() -> void:
	# Sky / world environment
	var env := WorldEnvironment.new()
	add_child(env)
	var e := Environment.new()
	e.background_mode           = Environment.BG_SKY
	var sky := Sky.new()
	var proc_sky := ProceduralSkyMaterial.new()
	proc_sky.sky_top_color      = Color(0.15, 0.25, 0.55)
	proc_sky.sky_horizon_color  = Color(0.55, 0.65, 0.75)
	proc_sky.ground_horizon_color = Color(0.45, 0.40, 0.35)
	proc_sky.ground_bottom_color  = Color(0.25, 0.22, 0.18)
	proc_sky.sun_angle_max      = 30.0
	sky.sky_material            = proc_sky
	e.sky                       = sky
	e.ambient_light_source      = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy      = 0.6
	e.tonemap_mode              = Environment.TONE_MAPPER_ACES
	e.glow_enabled              = true
	e.glow_intensity            = 0.4
	env.environment             = e

	# Directional light (sun)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-45, 30, 0)
	sun.light_energy     = 1.2
	sun.shadow_enabled   = true

# ═══════════════════════════════════════════════════════════════
# GROUND PLANE
# ═══════════════════════════════════════════════════════════════
func _build_ground() -> void:
	var ground := StaticBody3D.new()
	add_child(ground)
	ground.collision_layer = 1
	ground.collision_mask  = 0

	var mi   := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size           = Vector2(200.0, 1500.0)
	mesh.subdivide_depth = 1
	mesh.subdivide_width = 1
	mi.mesh             = mesh

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.33, 0.28)
	mat.roughness    = 0.95
	# Grid texture via UV tiling (no actual texture, just a slightly varied color)
	mi.material_override = mat
	ground.add_child(mi)
	mi.position = Vector3(0, 0, -600)   # centered under range

	var col   := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(200.0, 0.1, 1500.0)
	col.shape  = shape
	ground.add_child(col)
	col.position = Vector3(0, -0.05, -600)

	# ── grid lines overlay for range estimation ──────────────
	_add_grid_lines(ground)

func _add_grid_lines(parent: Node) -> void:
	# Draw white stripes at each 100m interval along the range
	for d in range(100, 1100, 100):
		var marker_mesh := MeshInstance3D.new()
		var stripe      := BoxMesh.new()
		stripe.size     = Vector3(30.0, 0.001, 0.3)
		marker_mesh.mesh = stripe
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.8, 0.8, 0.7, 0.4)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		marker_mesh.material_override = mat
		parent.add_child(marker_mesh)
		marker_mesh.position = Vector3(0, 0.002, -float(d))

# ═══════════════════════════════════════════════════════════════
# RANGE MARKERS (distance posts)
# ═══════════════════════════════════════════════════════════════
func _build_range_markers() -> void:
	for d in TARGET_RANGES:
		# Small post to the side of range
		var post := _make_post(Color(0.9, 0.8, 0.1))
		add_child(post)
		post.position = Vector3(-12.0, 0.0, -d)

		var lbl := Label3D.new()
		lbl.text        = "%dm" % int(d)
		lbl.font_size   = 80
		lbl.modulate    = Color(1.0, 0.9, 0.0)
		lbl.billboard   = BaseMaterial3D.BILLBOARD_ENABLED
		post.add_child(lbl)
		lbl.position.y  = 1.4

func _make_post(color: Color) -> Node3D:
	var root := Node3D.new()
	var mi   := MeshInstance3D.new()
	var cyl  := CylinderMesh.new()
	cyl.top_radius    = 0.03
	cyl.bottom_radius = 0.03
	cyl.height        = 1.2
	mi.mesh           = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color  = color
	mi.material_override = mat
	root.add_child(mi)
	mi.position.y = 0.6
	return root

# ═══════════════════════════════════════════════════════════════
# TARGETS
# ═══════════════════════════════════════════════════════════════
func _build_targets() -> void:
	var target_script := load("res://scripts/target.gd")

	for i in TARGET_RANGES.size():
		var d: float = TARGET_RANGES[i]
		var r: float = TARGET_RADII[i]

		var t = StaticBody3D.new()    # untyped so script properties are accessible
		t.set_script(target_script)
		t.range_m  = d
		t.radius_m = r
		t.add_to_group("targets")
		add_child(t)
		var x: float = TARGET_X[i]
		t.position = Vector3(x, 0.0, -d)

		t.target_hit.connect(_on_target_hit)
		_targets.append(t)

func _on_target_hit(_target: Node, _pos: Vector3, _vel: Vector3,
		_tof: float, _energy_j: float) -> void:
	pass   # HUD update happens via player's bullet_hit signal

# ═══════════════════════════════════════════════════════════════
# WIND
# ═══════════════════════════════════════════════════════════════
func _setup_wind() -> void:
	var wind_script := load("res://scripts/wind_system.gd")
	_wind_system = Node.new()
	_wind_system.set_script(wind_script)
	add_child(_wind_system)

# ═══════════════════════════════════════════════════════════════
# SCOPE OVERLAY
# ═══════════════════════════════════════════════════════════════
func _setup_scope() -> void:
	var scope_script := load("res://scripts/scope_overlay.gd")
	_scope = CanvasLayer.new()
	_scope.set_script(scope_script)
	add_child(_scope)

# ═══════════════════════════════════════════════════════════════
# HUD
# ═══════════════════════════════════════════════════════════════
func _setup_hud() -> void:
	var hud_script := load("res://scripts/hud.gd")
	_hud = CanvasLayer.new()
	_hud.set_script(hud_script)
	add_child(_hud)

# ═══════════════════════════════════════════════════════════════
# PLAYER
# ═══════════════════════════════════════════════════════════════
func _setup_player() -> void:
	var player_script := load("res://scripts/player.gd")

	_bullets = Node3D.new()
	_bullets.name = "Bullets"
	add_child(_bullets)

	_player = CharacterBody3D.new()
	_player.set_script(player_script)
	_player.scope_overlay  = _scope
	_player.wind_system    = _wind_system
	_player.hud            = _hud
	_player.bullet_parent  = _bullets
	add_child(_player)
	_player.position       = Vector3(0, 0.1, 0)   # small offset above ground to avoid initial interpenetration

	# Wire HUD references
	_hud.wind_system    = _wind_system
	_hud.scope_overlay  = _scope
	_hud.player         = _player

func _setup_target_markers() -> void:
	var script := load("res://scripts/target_markers.gd")
	_target_markers = CanvasLayer.new()
	_target_markers.set_script(script)
	add_child(_target_markers)
	# camera is created inside player._ready(), safe to access after add_child
	_target_markers.camera        = _player.camera
	_target_markers.targets       = _targets
	_target_markers.scope_overlay = _scope
