extends Node3D

# ── set by spawner ────────────────────────────────────────────
var bc_g7: float        = 0.243
var mass_gr: float      = 175.0
var wind: Vector3       = Vector3.ZERO
var rho: float          = 1.225
var temp_c: float       = 15.0
var latitude_deg: float = 45.0
var sg: float           = 1.5
var rh_twist: bool      = true
var velocity: Vector3   = Vector3.ZERO
var draw_trail: bool    = true

# ── runtime ───────────────────────────────────────────────────
var tof: float      = 0.0
var origin: Vector3 = Vector3.ZERO
var alive: bool     = false

signal hit(pos: Vector3, vel: Vector3, tof: float, normal: Vector3, collider: Object)
signal expired()

const MAX_TOF   := 12.0
const MAX_RANGE := 2500.0
const SUBSTEPS  := 4

# ── trail ─────────────────────────────────────────────────────
const TRAIL_SAMPLE_EVERY := 2           # record a point every N substeps
var _trail_pts: PackedVector3Array = PackedVector3Array()
var _sample_ctr: int    = 0
var _trail_mi: MeshInstance3D = null    # lives in scene root, updated live
var _trail_im: ImmediateMesh  = null

# ── transonic ─────────────────────────────────────────────────
var _prev_mach: float        = 999.0
var _trans_dv_per_step: Vector3 = Vector3.ZERO  # perturbation spread over time
var _trans_steps_left:  int     = 0
const TRANS_SPREAD_STEPS := 60   # substeps over which instability is applied (~0.25 s)

# ──────────────────────────────────────────────────────────────
func _ready() -> void:
	origin = global_position
	alive  = true
	_build_bullet_mesh()
	if draw_trail:
		_build_trail_mesh()
		_trail_pts.append(global_position)

func _build_bullet_mesh() -> void:
	var mi  := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.005
	cap.height = 0.04
	mi.mesh   = cap
	var mat  := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.75, 0.1)
	mat.metallic     = 0.95
	mat.roughness    = 0.05
	mi.material_override = mat
	add_child(mi)
	mi.rotation_degrees.x = 90.0

func _build_trail_mesh() -> void:
	_trail_im = ImmediateMesh.new()
	_trail_mi = MeshInstance3D.new()
	_trail_mi.mesh = _trail_im
	_trail_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.albedo_color  = Color(1.0, 0.75, 0.1, 0.85)
	mat.transparency  = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode  = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_mi.material_override = mat
	# Parent to scene root so it survives after this node is freed
	get_tree().root.add_child(_trail_mi)

func _redraw_trail() -> void:
	if _trail_im == null or _trail_pts.size() < 2:
		return
	_trail_im.clear_surfaces()
	_trail_im.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p in _trail_pts:
		_trail_im.surface_add_vertex(p)
	_trail_im.surface_end()

func _finalise_trail() -> void:
	# Stop updating; schedule auto-removal of the persistent trail
	if _trail_mi == null:
		return
	_redraw_trail()
	var timer := Timer.new()
	_trail_mi.add_child(timer)
	timer.wait_time = 30.0
	timer.one_shot  = true
	timer.timeout.connect(_trail_mi.queue_free)
	timer.start()
	_trail_mi = null   # we no longer own it

# ──────────────────────────────────────────────────────────────
func _physics_process(delta: float) -> void:
	if not alive:
		return

	var dt := delta / float(SUBSTEPS)

	for _s in SUBSTEPS:
		var result  := Ballistics.rk4(
			global_position, velocity, tof, dt,
			bc_g7, wind, rho, temp_c, latitude_deg, sg, rh_twist
		)
		var new_pos: Vector3 = result[0]
		var new_vel: Vector3 = result[1]

		# transonic instability — spread perturbation over TRANS_SPREAD_STEPS substeps
		# so it deflects the bullet gradually rather than jolting in one frame.
		var mach := new_vel.length() / Ballistics.speed_of_sound(temp_c)
		if mach < 1.25 and _prev_mach >= 1.25:
			var total_dv := Ballistics.transonic_perturb(new_vel, bc_g7, temp_c)
			_trans_dv_per_step = total_dv / float(TRANS_SPREAD_STEPS)
			_trans_steps_left  = TRANS_SPREAD_STEPS
		if _trans_steps_left > 0:
			new_vel          += _trans_dv_per_step
			_trans_steps_left -= 1
		_prev_mach = mach

		# raycast
		var space := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(global_position, new_pos, 0xFFFF)
		var hit_info := space.intersect_ray(query)
		if hit_info:
			if draw_trail:
				_trail_pts.append(Vector3(hit_info["position"]))
				_finalise_trail()
			alive = false
			emit_signal("hit",
				hit_info["position"], new_vel, tof,
				hit_info["normal"], hit_info.get("collider", null))
			_spawn_impact(hit_info["position"], hit_info["normal"])
			queue_free()
			return

		global_position = new_pos
		velocity        = new_vel
		tof            += dt

		# record trail point and redraw live
		if draw_trail:
			_sample_ctr += 1
			if _sample_ctr >= TRAIL_SAMPLE_EVERY:
				_sample_ctr = 0
				_trail_pts.append(global_position)
				_redraw_trail()

		if velocity.length_squared() > 1.0:
			var fwd     := velocity.normalized()
			var up_vec  := Vector3.FORWARD if absf(fwd.dot(Vector3.UP)) > 0.95 else Vector3.UP
			look_at(global_position + fwd, up_vec)

	if tof > MAX_TOF or global_position.distance_to(origin) > MAX_RANGE:
		if draw_trail:
			_finalise_trail()
		alive = false
		emit_signal("expired")
		queue_free()

# ── impact ────────────────────────────────────────────────────
func _spawn_impact(pos: Vector3, normal: Vector3) -> void:
	var particles := GPUParticles3D.new()
	get_tree().root.add_child(particles)
	particles.global_position = pos
	var mat := ParticleProcessMaterial.new()
	mat.direction            = normal
	mat.spread               = 70.0
	mat.initial_velocity_min = 2.0
	mat.initial_velocity_max = 8.0
	mat.gravity              = Vector3(0, -9.8, 0)
	mat.color                = Color(1.0, 0.5, 0.0)
	particles.process_material = mat
	particles.amount   = 24
	particles.lifetime = 0.6
	particles.one_shot = true
	particles.emitting = true

	# White cross impact mark
	var mark := Node3D.new()
	get_tree().root.add_child(mark)
	mark.global_position = pos + normal * 0.003
	if normal.length_squared() > 0.5:
		var up_vec := Vector3.FORWARD if abs(normal.dot(Vector3.UP)) > 0.99 else Vector3.UP
		mark.look_at(pos + normal, up_vec)
	for i in 2:
		var bar  := MeshInstance3D.new()
		var bm   := BoxMesh.new()
		bm.size  = Vector3(0.08, 0.008, 0.001) if i == 0 else Vector3(0.008, 0.08, 0.001)
		bar.mesh = bm
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(1.0, 1.0, 1.0)
		bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bar.material_override = bmat
		mark.add_child(bar)
	var mark_t := Timer.new()
	mark.add_child(mark_t)
	mark_t.wait_time = 30.0
	mark_t.one_shot  = true
	mark_t.timeout.connect(mark.queue_free)
	mark_t.start()

	var t := Timer.new()
	particles.add_child(t)
	t.wait_time = 1.5
	t.one_shot  = true
	t.timeout.connect(particles.queue_free)
	t.start()
