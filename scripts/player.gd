extends CharacterBody3D

# ── references set by main ────────────────────────────────────
var scope_overlay: Node  = null
var wind_system: Node    = null
var hud: Node            = null
var bullet_parent: Node  = null

# ── nodes ─────────────────────────────────────────────────────
var camera: Camera3D
var _rifle: Node           = null
var _spectator_cam: Camera3D = null
var _is_aiming: bool       = false

# ── cartridge ─────────────────────────────────────────────────
var cartridge_keys: Array    = []
var cart_index: int          = 0
var current_cart: Dictionary = {}

# ── environment ───────────────────────────────────────────────
var altitude_m:   float = 0.0
var temp_c:       float = 15.0
var humidity:     float = 0.5
var latitude_deg: float = 45.0

# ── derived ───────────────────────────────────────────────────
var rho: float = 1.225
var sg:  float = 1.5

# ── firing ────────────────────────────────────────────────────
var fire_cooldown: float   = 0.0
const FIRE_COOLDOWN_S      := 1.2
const SCOPE_HEIGHT_M       := 0.038

# ── mouse look ────────────────────────────────────────────────
const MOUSE_SENS_HIP   := 0.002
const MOUSE_SENS_SCOPE := 0.0004
var _yaw:   float = 0.0
var _pitch: float = 0.0

# ── trail toggle ──────────────────────────────────────────────
var show_trails: bool = true

# ── bullet time ───────────────────────────────────────────────
var bullet_time_active: bool = false
var _tracked_bullet: Node    = null   # most recently fired bullet

# ── scope PiP ─────────────────────────────────────────────────
var _scope_cam:          Camera3D = null
var _scope_reticle_ctrl: Control  = null

func _ready() -> void:
	cartridge_keys = Ballistics.CARTRIDGES.keys()
	_set_cartridge(0)

	# Collision capsule
	var col   := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.8
	col.shape    = shape
	add_child(col)
	col.position.y = 0.9

	# Main camera
	camera = Camera3D.new()
	camera.fov  = 70.0
	camera.near = 0.05
	camera.far  = 3000.0
	add_child(camera)
	camera.position = Vector3(0, 1.75, 0)

	# Rifle model (child of camera so it moves with view)
	var rifle_script = load("res://scripts/rifle_model.gd")
	_rifle = Node3D.new()
	_rifle.set_script(rifle_script)
	camera.add_child(_rifle)

	# Scope SubViewport — renders zoomed view onto disc inside rifle scope tube
	var scope_vp := SubViewport.new()
	scope_vp.size = Vector2i(512, 512)
	scope_vp.own_world_3d = false
	scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(scope_vp)   # child of player, not scene root (avoids busy-tree error)

	_scope_cam = Camera3D.new()
	_scope_cam.fov       = 7.6875  # 8× default (61.5 / 8)
	_scope_cam.far       = 3000.0
	_scope_cam.near      = 0.05
	_scope_cam.cull_mask = _scope_cam.cull_mask &~ 2   # exclude layer 2 (rifle model)
	scope_vp.add_child(_scope_cam)

	# Reticle drawn directly in SubViewport (no CanvasLayer intermediary — CanvasLayer
	# does not pass its size to children, causing get_rect().size → (0,0) and blank draw).
	_scope_reticle_ctrl = Control.new()
	_scope_reticle_ctrl.size         = Vector2(512, 512)
	_scope_reticle_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope_reticle_ctrl.draw.connect(_draw_scope_reticle.bind(_scope_reticle_ctrl))
	scope_vp.add_child(_scope_reticle_ctrl)

	# Wire scope SubViewport to scope_overlay and rifle
	if scope_overlay:
		scope_overlay.scope_cam      = _scope_cam
		scope_overlay.scope_viewport = scope_vp
		_scope_cam.fov = maxf(1.0, 61.5 / scope_overlay.current_zoom)
	if _rifle:
		_rifle.set_scope_viewport(scope_vp)

	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_print_controls()

func _print_controls() -> void:
	print("═══════════════════════════════════════════")
	print("  BALLISTICS TEST — CONTROLS")
	print("═══════════════════════════════════════════")
	print("  RMB / Alt        Aim / scope  (hold or toggle)")
	print("  LMB              Fire (bolt-action cooldown)")
	print("  Scroll / = / -   Zoom in / out")
	print("  Q / E            Elevation turret  (0.1 MIL/click)")
	print("  [ / ]            Windage turret    (0.1 MIL/click)")
	print("  ↑ / ↓            Wind speed  ±1 m/s")
	print("  ← / →            Wind direction  ±10°")
	print("  I / K            Latitude  ±5°  (Coriolis)")
	print("  B                Bullet time (slow-motion follow cam)")
	print("  T                Toggle bullet trail")
	print("  N                Next cartridge")
	print("  H                Toggle HUD")
	print("  W                Wind on/off")
	print("  Esc              Toggle mouse capture")
	print("═══════════════════════════════════════════")

func _set_cartridge(idx: int) -> void:
	cart_index   = idx % cartridge_keys.size()
	current_cart = Ballistics.CARTRIDGES[cartridge_keys[cart_index]]
	sg = 1.5

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= 9.8 * delta
	else:
		velocity = Vector3.ZERO
	move_and_slide()

	fire_cooldown = maxf(0.0, fire_cooldown - delta)
	rho = Ballistics.air_density(altitude_m, temp_c, humidity)

func _process(_delta: float) -> void:
	# Scope camera: identical transform to the player camera.
	# Placing it at the camera eye (not at the disc) eliminates any parallax-induced
	# zoom shift — the centre of the scope image is always exactly camera-forward,
	# which is also exactly where the disc centre projects on screen.
	if _is_aiming and _scope_cam:
		_scope_cam.global_transform = camera.global_transform
		if _scope_reticle_ctrl:
			_scope_reticle_ctrl.queue_redraw()

	if not (bullet_time_active and _spectator_cam != null and _spectator_cam.current):
		return
	if _tracked_bullet == null:
		return  # hit timer is running — keep spectator cam alive, don't exit yet
	if not is_instance_valid(_tracked_bullet):
		# bullet expired without hitting anything — exit bullet time immediately
		_tracked_bullet = null
		_set_bullet_time(false)
		return
	# Follow directly behind bullet along its travel vector (no vertical offset)
	var bvel: Vector3 = Vector3(_tracked_bullet.get("velocity"))
	var back_dir: Vector3 = (-bvel.normalized() if bvel.length_squared() > 1.0
		else Vector3(0, 0, 1))
	var cam_pos: Vector3 = _tracked_bullet.global_position + back_dir * 0.8
	_spectator_cam.global_position = cam_pos
	_spectator_cam.look_at(_tracked_bullet.global_position, Vector3.UP)

func _unhandled_input(event: InputEvent) -> void:
	# Lock player look when spectator camera is active in bullet time
	var spectator_active := bullet_time_active and _spectator_cam != null and _spectator_cam.current

	if event is InputEventMouseMotion:
		if spectator_active:
			return
		# Scale scope sensitivity by zoom so fine control at high magnification
		var zoom: float = float(scope_overlay.current_zoom) if (scope_overlay and _is_aiming) else 10.0
		var sens := (MOUSE_SENS_SCOPE * 10.0 / zoom) if _is_aiming else MOUSE_SENS_HIP
		_yaw   -= event.relative.x * sens
		_pitch -= event.relative.y * sens
		_pitch  = clampf(_pitch, deg_to_rad(-85), deg_to_rad(85))
		rotation.y        = _yaw
		camera.rotation.x = _pitch
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_is_aiming = event.pressed
			if scope_overlay: scope_overlay.set_aiming(_is_aiming)
			if _rifle:        _rifle.set_aiming(_is_aiming)

		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_try_fire()

		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			if scope_overlay: scope_overlay.zoom_in()

		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if scope_overlay: scope_overlay.zoom_out()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ALT:
				_is_aiming = not _is_aiming
				if scope_overlay: scope_overlay.set_aiming(_is_aiming)
				if _rifle:        _rifle.set_aiming(_is_aiming)
			KEY_Q:
				if scope_overlay: scope_overlay.click_elevation(1)
			KEY_E:
				if scope_overlay: scope_overlay.click_elevation(-1)
			KEY_BRACKETLEFT:
				if scope_overlay: scope_overlay.click_windage(-1)
			KEY_BRACKETRIGHT:
				if scope_overlay: scope_overlay.click_windage(1)
			KEY_EQUAL:
				if scope_overlay: scope_overlay.zoom_in()
			KEY_MINUS:
				if scope_overlay: scope_overlay.zoom_out()
			KEY_I:
				latitude_deg = clampf(latitude_deg + 5.0, -90.0, 90.0)
				if hud: hud.show_notification("Latitude: %.0f°" % latitude_deg)
			KEY_K:
				latitude_deg = clampf(latitude_deg - 5.0, -90.0, 90.0)
				if hud: hud.show_notification("Latitude: %.0f°" % latitude_deg)
			KEY_UP:
				if wind_system:
					wind_system.base_speed = clampf(wind_system.base_speed + 1.0, 0.0, 30.0)
					if hud: hud.show_notification("Wind: %.0f m/s" % wind_system.base_speed)
			KEY_DOWN:
				if wind_system:
					wind_system.base_speed = clampf(wind_system.base_speed - 1.0, 0.0, 30.0)
					if hud: hud.show_notification("Wind: %.0f m/s" % wind_system.base_speed)
			KEY_LEFT:
				if wind_system:
					wind_system.direction_deg = fmod(wind_system.direction_deg - 10.0 + 360.0, 360.0)
					if hud: hud.show_notification("Wind dir: %.0f°" % wind_system.direction_deg)
			KEY_RIGHT:
				if wind_system:
					wind_system.direction_deg = fmod(wind_system.direction_deg + 10.0, 360.0)
					if hud: hud.show_notification("Wind dir: %.0f°" % wind_system.direction_deg)
			KEY_B:
				_set_bullet_time(not bullet_time_active)
			KEY_T:
				show_trails = not show_trails
				if hud: hud.show_notification("Trail: %s" % ("ON" if show_trails else "OFF"))
			KEY_N:
				_set_cartridge(cart_index + 1)
				if hud: hud.show_notification(current_cart.get("name", ""))
			KEY_H:
				if hud: hud.toggle_hud()
			KEY_W:
				if wind_system:
					wind_system.enabled = not wind_system.enabled
					if hud: hud.show_notification("Wind: %s" % ("ON" if wind_system.enabled else "OFF"))
			KEY_ESCAPE:
				if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
					Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
				else:
					Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

# ── scope reticle (drawn inside SubViewport at scope resolution) ──
func _draw_scope_reticle(ctrl: Control) -> void:
	if not scope_overlay: return
	var vp_size := Vector2(ctrl.get_viewport().size)
	var center  := vp_size * 0.5
	var fov_rad := deg_to_rad(maxf(1.0, 61.5 / float(scope_overlay.current_zoom)))
	var ppm     := (vp_size.y * 0.5) * 0.001 / tan(fov_rad * 0.5)
	var max_r   := vp_size.y * 0.47   # clip marks to viewport

	var col   := Color(0.06, 0.65, 0.06, 0.92)
	var thin  := 1.5
	var thick := 2.5
	var arm   := minf(ppm * 10.0, max_r)
	var gap   := ppm * 1.5

	# Crosshair arms
	ctrl.draw_line(center + Vector2(-arm, 0), center + Vector2(-gap, 0), col, thin)
	ctrl.draw_line(center + Vector2( gap, 0), center + Vector2( arm, 0), col, thin)
	ctrl.draw_line(center + Vector2(0, -arm), center + Vector2(0, -gap), col, thin)
	ctrl.draw_line(center + Vector2(0,  gap), center + Vector2(0,  arm), col, thin)

	# MIL hashes (±10 MIL, clipped to viewport)
	for mil in range(-10, 11):
		if mil == 0: continue
		var px  := float(mil) * ppm
		if absf(px) > max_r: continue
		var big := (mil % 5 == 0)
		var hl  := ppm * (0.6 if big else 0.3)
		var lw  := thick if big else thin
		ctrl.draw_line(center + Vector2(px, -hl), center + Vector2(px,  hl), col, lw)
		ctrl.draw_line(center + Vector2(-hl, px), center + Vector2( hl, px), col, lw)

	# MIL numbers at ±5, ±10
	for mil in [-10, -5, 5, 10]:
		var px := float(mil) * ppm
		if absf(px) > max_r * 0.9: continue
		ctrl.draw_string(ThemeDB.fallback_font,
			center + Vector2(px - 10, -ppm * 1.0),
			str(abs(mil)), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, col)

	# Centre dot
	ctrl.draw_circle(center, 2.5, col)

	# HUD text: elevation, windage, zoom
	var tc := Color(0.85, 0.90, 0.85, 0.85)
	ctrl.draw_string(ThemeDB.fallback_font,
		center + Vector2(-65, vp_size.y * 0.40),
		"%.1f UP  %.1f R" % [scope_overlay.elev_mil, scope_overlay.wind_mil],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 17, tc)
	ctrl.draw_string(ThemeDB.fallback_font,
		Vector2(8, 8), "%dx" % int(scope_overlay.current_zoom),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 24, tc)

# ── bullet time ───────────────────────────────────────────────
func _set_bullet_time(active: bool) -> void:
	bullet_time_active = active

	if active:
		Engine.time_scale = 0.12
		# Create spectator camera if needed
		if _spectator_cam == null:
			_spectator_cam = Camera3D.new()
			_spectator_cam.fov  = 22.0
			_spectator_cam.far  = 3000.0
			_spectator_cam.near = 0.05
			get_tree().root.add_child(_spectator_cam)
		if _tracked_bullet != null and is_instance_valid(_tracked_bullet):
			# Teleport spectator cam directly behind bullet (no lag)
			var bvel: Vector3 = Vector3(_tracked_bullet.get("velocity"))
			var back: Vector3 = (-bvel.normalized() if bvel.length_squared() > 1.0
				else Vector3(0, 0, 1))
			_spectator_cam.global_position = (
				_tracked_bullet.global_position + back * 0.8
			)
			_spectator_cam.look_at(_tracked_bullet.global_position, Vector3.UP)
			_spectator_cam.current = true
			camera.current = false
			if scope_overlay: scope_overlay.set_aiming(false)
			if hud: hud.show_notification("BULLET TIME", 1.0)
		else:
			if hud: hud.show_notification("SLOW MOTION  (fire first)", 1.5)
	else:
		Engine.time_scale = 1.0
		camera.current = true
		if _spectator_cam:
			_spectator_cam.current = false
		if scope_overlay: scope_overlay.set_aiming(_is_aiming)
		if hud: hud.show_notification("Normal speed", 0.8)

# ── firing ────────────────────────────────────────────────────
func _try_fire() -> void:
	if fire_cooldown > 0.0:
		return
	fire_cooldown = FIRE_COOLDOWN_S
	_spawn_bullet()

func _spawn_bullet() -> void:
	var cart  := current_cart
	var bc    := cart["bc_g7"] as float
	var mass  := cart["mass_gr"] as float
	var rh    := cart["rh_twist"] as bool
	var mv_sd := cart["mv_sd_mps"] as float
	var mv    := (cart["mv_mps"] as float) + randfn(0.0, mv_sd)

	var cam_fwd   := -camera.global_transform.basis.z
	var cam_up    :=  camera.global_transform.basis.y
	var cam_right :=  camera.global_transform.basis.x

	var elev_rad := 0.0
	var wind_rad := 0.0
	if scope_overlay:
		elev_rad = scope_overlay.elev_mil * 0.001
		wind_rad = scope_overlay.wind_mil * 0.001

	# Fire along actual barrel direction; with AIM_ROT=0 this equals cam_fwd when aimed,
	# and follows the physical barrel angle when hip-firing.
	var base_dir: Vector3 = _rifle.get_barrel_direction() if _rifle else cam_fwd
	var muzzle_dir := (
		base_dir
		+ cam_up    * tan(elev_rad)
		+ cam_right * tan(wind_rad)
	).normalized()

	var muzzle_pos: Vector3 = _rifle.get_muzzle_global() if _rifle else camera.global_position

	var wind := Vector3.ZERO
	if wind_system:
		wind = wind_system.wind_vector

	var aj_dv := Ballistics.aero_jump_dv(wind, muzzle_dir, bc, mv)

	var bullet = Node3D.new()
	bullet.set_script(load("res://scripts/bullet.gd"))
	bullet.bc_g7        = bc
	bullet.mass_gr      = mass
	bullet.wind         = wind
	bullet.rho          = rho
	bullet.temp_c       = temp_c
	bullet.latitude_deg = latitude_deg
	bullet.sg           = sg
	bullet.rh_twist     = rh
	bullet.velocity     = muzzle_dir * mv + aj_dv
	bullet.draw_trail   = show_trails

	# Set position BEFORE add_child so _ready() records the correct trail start point
	bullet.position = bullet_parent.to_local(muzzle_pos)
	bullet_parent.add_child(bullet)
	bullet.hit.connect(_on_bullet_hit.bind(muzzle_pos, mass))

	_tracked_bullet = bullet

	# Auto-switch to spectator cam if bullet time is already active
	if bullet_time_active:
		if _spectator_cam == null:
			_spectator_cam = Camera3D.new()
			_spectator_cam.fov  = 22.0
			_spectator_cam.far  = 3000.0
			_spectator_cam.near = 0.05
			get_tree().root.add_child(_spectator_cam)
		var bvel: Vector3 = bullet.velocity
		var back: Vector3 = (-bvel.normalized() if bvel.length_squared() > 1.0
			else Vector3(0, 0, 1))
		_spectator_cam.global_position = bullet.global_position + back * 0.8
		_spectator_cam.look_at(bullet.global_position, Vector3.UP)
		_spectator_cam.current = true
		camera.current = false
		if scope_overlay: scope_overlay.set_aiming(false)

	# Gunshot sound
	if _rifle:
		_rifle.play_shot()

func _on_bullet_hit(pos: Vector3, vel: Vector3, tof: float,
		_normal: Vector3, collider: Object,
		muzzle_pos: Vector3, mass_gr: float) -> void:
	var range_m  := muzzle_pos.distance_to(pos)
	var drop_m   := pos.y - muzzle_pos.y
	var right_m  := (pos - muzzle_pos).x
	var speed    := vel.length()
	var energy_j := Ballistics.ke_joules(speed, mass_gr)

	var data := {
		"range_m":     range_m,
		"tof":         tof,
		"drop_m":      drop_m,
		"drop_mil":    Ballistics.meters_to_mil(absf(drop_m), range_m),
		"drift_m":     right_m,
		"drift_mil":   Ballistics.meters_to_mil(right_m, range_m),
		"impact_vel":  speed,
		"energy_j":    energy_j,
		"energy_ftlb": energy_j * Ballistics.J_TO_FTLB,
		"mach_impact": speed / Ballistics.speed_of_sound(temp_c),
	}

	if hud:
		hud.show_shot_result(data)

	if collider and collider.is_in_group("targets"):
		collider.register_hit(pos, vel, tof, mass_gr)

	# Auto-exit bullet time when bullet hits
	if bullet_time_active:
		_tracked_bullet = null   # stop _process() from immediately exiting
		# Hold on impact for ~2 real seconds, then resume normal speed
		var t := get_tree().create_timer(2.0)
		t.timeout.connect(_set_bullet_time.bind(false))

func get_ballistics_state() -> Dictionary:
	return {
		"cart_name":    current_cart.get("name", ""),
		"mv_mps":       current_cart.get("mv_mps", 0.0),
		"bc_g7":        current_cart.get("bc_g7", 0.0),
		"latitude_deg": latitude_deg,
		"rho":          rho,
	}
