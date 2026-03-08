extends Node3D
## Minimal first-person sniper rifle visible at the bottom of the camera.
## Also owns the AudioStreamPlayer for gunshot sound.

var _audio: AudioStreamPlayer
var _root:         Node3D          # rifle pivot (animated between hip and aimed poses)
var _scope_lens:   MeshInstance3D = null
var _bolt_handle:  Node3D         = null

# hip pose offset from camera origin
const HIP_POS   := Vector3( 0.13, -0.19, -0.38)
const HIP_ROT   := Vector3(-2.0,   6.0,   0.0)
# aimed pose: scope tube Y offset (0.10) cancels AIM_POS.y (-0.10) → scope at screen centre
const AIM_POS   := Vector3( 0.0, -0.10, -0.20)
const AIM_ROT   := Vector3( 0.0,   0.0,   0.0)

var _target_pos := HIP_POS
var _target_rot := HIP_ROT
const SWAY_SPEED := 10.0

func _ready() -> void:
	_build_geometry()
	_build_audio()

func _process(delta: float) -> void:
	_root.position         = _root.position.lerp(_target_pos, SWAY_SPEED * delta)
	_root.rotation_degrees = _root.rotation_degrees.lerp(_target_rot, SWAY_SPEED * delta)

func set_aiming(aiming: bool) -> void:
	_target_pos = AIM_POS if aiming else HIP_POS
	_target_rot = AIM_ROT if aiming else HIP_ROT
	if aiming:
		_root.rotation_degrees = AIM_ROT   # snap rotation instantly
		_root.position         = AIM_POS   # snap position so disc is immediately on the camera axis
	if _scope_lens:
		_scope_lens.visible = aiming

func get_scope_disc_world() -> Vector3:
	## World-space centre of the scope lens disc (where the scope camera should render from).
	if _scope_lens and is_instance_valid(_scope_lens):
		return _scope_lens.global_position
	return _root.to_global(Vector3(0.0, 0.10, 0.116))

func play_shot() -> void:
	if _audio:
		_audio.play()
	_show_muzzle_flash()
	_play_bolt_cycle()

func _show_muzzle_flash() -> void:
	# Bright emissive sphere at muzzle tip
	var flash := MeshInstance3D.new()
	var sph   := SphereMesh.new()
	sph.radius = 0.07
	sph.height = 0.14
	flash.mesh = sph
	flash.layers = 2
	var mat := StandardMaterial3D.new()
	mat.shading_mode               = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color               = Color(1.0, 0.85, 0.35)
	mat.emission_enabled           = true
	mat.emission                   = Color(1.0, 0.6, 0.1)
	mat.emission_energy_multiplier = 5.0
	flash.material_override = mat
	flash.position = Vector3(0.0, 0.005, -0.92)
	_root.add_child(flash)
	var t := Timer.new()
	flash.add_child(t)
	t.wait_time = 0.055
	t.one_shot  = true
	t.timeout.connect(flash.queue_free)
	t.start()
	_show_smoke()

func _show_smoke() -> void:
	var muzzle_local := Vector3(0.0, 0.005, -0.90)
	for i in 3:
		var puff := MeshInstance3D.new()
		var sph  := SphereMesh.new()
		var r    := 0.030 + i * 0.012
		sph.radius = r
		sph.height = r * 2.0
		puff.mesh   = sph
		puff.layers = 2
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.55, 0.50, 0.44, 0.50)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		puff.material_override = mat
		puff.position = muzzle_local + Vector3(
			randf_range(-0.015, 0.015), float(i) * 0.018, randf_range(-0.01, 0.01)
		)
		_root.add_child(puff)
		var delay := 0.05 + float(i) * 0.05
		var end_pos := puff.position + Vector3(
			randf_range(-0.04, 0.04), 0.10 + float(i) * 0.04, randf_range(-0.02, 0.02)
		)
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(puff, "position", end_pos, 1.3)
		tw.parallel().tween_property(puff, "scale", Vector3.ONE * 3.2, 1.5)
		tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 1.2)
		var cleanup := Timer.new()
		puff.add_child(cleanup)
		cleanup.wait_time = delay + 1.6
		cleanup.one_shot  = true
		cleanup.timeout.connect(puff.queue_free)
		cleanup.start()

func get_barrel_direction() -> Vector3:
	return -_root.global_transform.basis.z

func _play_bolt_cycle() -> void:
	if _bolt_handle == null: return
	var tween := create_tween()
	tween.tween_property(_bolt_handle, "position:z",  0.15, 0.25)   # pull bolt back
	tween.tween_interval(0.18)
	tween.tween_property(_bolt_handle, "position:z",  0.025, 0.30) # push forward

# ── geometry ─────────────────────────────────────────────────
func _build_geometry() -> void:
	_root = Node3D.new()
	add_child(_root)
	_root.position        = HIP_POS
	_root.rotation_degrees = HIP_ROT

	var wood  := Color(0.38, 0.24, 0.13)
	var metal := Color(0.18, 0.18, 0.20)
	var dark  := Color(0.10, 0.10, 0.12)

	# ── stock ────────────────────────────────────────────────
	var stock := _box(Vector3(0.042, 0.055, 0.30), wood)
	_root.add_child(stock)
	stock.position = Vector3(0.0, 0.0, 0.16)

	# ── cheekpiece / comb ────────────────────────────────────
	var comb := _box(Vector3(0.040, 0.035, 0.12), wood)
	_root.add_child(comb)
	comb.position = Vector3(0.0, 0.042, 0.06)

	# ── action / receiver ────────────────────────────────────
	var action := _box(Vector3(0.048, 0.052, 0.18), metal)
	_root.add_child(action)
	action.position = Vector3(0.0, 0.004, -0.04)

	# ── barrel ───────────────────────────────────────────────
	var barrel := _cylinder(0.011, 0.011, 0.70, dark)
	_root.add_child(barrel)
	barrel.position        = Vector3(0.0, 0.005, -0.52)
	barrel.rotation_degrees.x = 90.0

	# ── muzzle brake (cosmetic) ───────────────────────────────
	var brake := _cylinder(0.016, 0.016, 0.045, metal)
	_root.add_child(brake)
	brake.position           = Vector3(0.0, 0.005, -0.90)
	brake.rotation_degrees.x = 90.0

	# ── scope body tube (open-ended so lens disc is visible) ──
	var tube := _cylinder(0.055, 0.055, 0.26, dark)
	_root.add_child(tube)
	tube.position           = Vector3(0.0, 0.10, -0.05)
	tube.rotation_degrees.x = 90.0
	(tube.mesh as CylinderMesh).cap_top    = false   # open player-facing end
	(tube.mesh as CylinderMesh).cap_bottom = false   # open target-facing end

	# scope objective bell (front)
	var obj := _cylinder(0.072, 0.058, 0.06, dark)
	_root.add_child(obj)
	obj.position           = Vector3(0.0, 0.10, -0.19)
	obj.rotation_degrees.x = 90.0
	(obj.mesh as CylinderMesh).cap_top    = false
	(obj.mesh as CylinderMesh).cap_bottom = false

	# scope ocular bell (rear — eye end, open so player sees lens disc)
	var ocular := _cylinder(0.065, 0.055, 0.05, dark)
	_root.add_child(ocular)
	ocular.position           = Vector3(0.0, 0.10, 0.09)
	ocular.rotation_degrees.x = 90.0
	(ocular.mesh as CylinderMesh).cap_top    = false   # open player-facing end
	(ocular.mesh as CylinderMesh).cap_bottom = false   # open into tube

	# scope eye-end rim — solid disc visible to player, creates metal surround for lens
	var rim := _cylinder(0.055, 0.055, 0.004, dark)
	_root.add_child(rim)
	rim.position           = Vector3(0.0, 0.10, 0.113)
	rim.rotation_degrees.x = 90.0
	(rim.mesh as CylinderMesh).cap_top    = true    # solid face toward player
	(rim.mesh as CylinderMesh).cap_bottom = false

	# scope turret caps (elevation and windage)
	var elev_cap := _box(Vector3(0.022, 0.028, 0.022), metal)
	_root.add_child(elev_cap)
	elev_cap.position = Vector3(0.0, 0.167, -0.03)

	var wind_cap := _box(Vector3(0.028, 0.022, 0.022), metal)
	_root.add_child(wind_cap)
	wind_cap.position = Vector3(0.066, 0.10, -0.03)

	# ── bipod legs ────────────────────────────────────────────
	for side in [-1, 1]:
		var leg := _cylinder(0.007, 0.007, 0.22, metal)
		_root.add_child(leg)
		leg.position            = Vector3(float(side) * 0.025, -0.08, -0.62)
		leg.rotation_degrees.z  = float(side) * 18.0

	# ── bolt handle (animates when cycling) ───────────────────
	var bolt_pivot := Node3D.new()
	_root.add_child(bolt_pivot)
	bolt_pivot.position = Vector3(0.028, 0.016, 0.025)
	_bolt_handle = bolt_pivot
	# shaft
	var shaft := _cylinder(0.009, 0.009, 0.068, metal)
	bolt_pivot.add_child(shaft)
	shaft.position           = Vector3(0.034, 0.0, 0.0)
	shaft.rotation_degrees.z = 90.0
	shaft.layers             = 2
	# knob at tip
	var knob    := MeshInstance3D.new()
	var knob_sph := SphereMesh.new()
	knob_sph.radius = 0.020
	knob_sph.height = 0.040
	knob.mesh              = knob_sph
	knob.material_override = _mat(metal)
	knob.layers            = 2
	bolt_pivot.add_child(knob)
	knob.position = Vector3(0.068, 0.0, 0.0)

	# Put all rifle geometry on layer 2 so the scope camera can exclude it
	for child in _root.get_children():
		if child is MeshInstance3D:
			child.layers = 2

# ── audio ─────────────────────────────────────────────────────
func _build_audio() -> void:
	_audio = AudioStreamPlayer.new()
	add_child(_audio)
	_audio.stream       = _make_gunshot_wav()
	_audio.volume_db    = 8.0
	_audio.pitch_scale  = 1.0

func _make_gunshot_wav() -> AudioStreamWAV:
	var mix_rate := 44100
	var duration := 2.2   # long enough for reverb tail + bolt cycle sounds
	var frames   := int(mix_rate * duration)

	var stream      := AudioStreamWAV.new()
	stream.mix_rate  = mix_rate
	stream.stereo    = false
	stream.format    = AudioStreamWAV.FORMAT_16_BITS

	var data := PackedByteArray()
	data.resize(frames * 2)

	for i in frames:
		var t := float(i) / float(mix_rate)
		var s := 0.0

		# ── 1. Firing pin click (< 2 ms) — sharp metallic transient ──
		s += sin(t * TAU * 3600.0) * exp(-t * 6000.0) * 0.28
		s += randf_range(-1.0, 1.0) * exp(-t * 8000.0) * 0.10

		# ── 2. Supersonic crack (0–12 ms) — whip-like, bright ────────
		s += randf_range(-1.0, 1.0) * exp(-t * 550.0) * 1.55
		s += sin(t * TAU * 2600.0) * exp(-t * 480.0) * 0.80
		s += sin(t * TAU * 4100.0) * exp(-t * 620.0) * 0.45

		# ── 3. Muzzle blast (0–80 ms) — chest-punch pressure thump ───
		var benv := exp(-t * 38.0)   # fully decayed by ~80 ms
		s += sin(t * TAU * 88.0) * benv * 0.72
		s += sin(t * TAU * 62.0) * benv * 0.58
		s += randf_range(-1.0, 1.0) * benv * 0.38

		# ── 4. Environmental reverb tail (starts 55 ms) ───────────────
		if t > 0.055:
			var t_rev := t - 0.055
			s += sin(t_rev * TAU * 56.0) * exp(-t_rev * 4.2) * 0.09
			s += sin(t_rev * TAU * 42.0) * exp(-t_rev * 2.8) * 0.07
			s += randf_range(-1.0, 1.0) * exp(-t_rev * 5.0) * 0.05

		# ── 5. Bolt slides back (0.42 s) ─────────────────────────────
		if t >= 0.42 and t < 0.68:
			var tb := t - 0.42
			s += randf_range(-1.0, 1.0) * exp(-tb * 50.0) * 0.08
			s += sin(tb * TAU * 380.0) * exp(-tb * 35.0) * 0.06

		# ── 6. Spent casing hits ground (0.70 s) — brassy tink ───────
		if t >= 0.70 and t < 0.78:
			var tc := t - 0.70
			s += sin(tc * TAU * 3300.0) * exp(-tc * 210.0) * 0.24
			s += sin(tc * TAU * 5500.0) * exp(-tc * 300.0) * 0.14
			s += randf_range(-1.0, 1.0) * exp(-tc * 400.0) * 0.07

		# ── 7. Round chambered (0.90 s) — solid metallic clack ───────
		if t >= 0.90 and t < 0.98:
			var tr2 := t - 0.90
			s += randf_range(-1.0, 1.0) * exp(-tr2 * 130.0) * 0.12
			s += sin(tr2 * TAU * 1700.0) * exp(-tr2 * 170.0) * 0.16

		var s16 := int(clampf(s, -1.0, 1.0) * 32000)
		data[i * 2]     = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	stream.data = data
	return stream

func get_muzzle_global() -> Vector3:
	# Muzzle brake tip in _root local space → world space
	return _root.to_global(Vector3(0.0, 0.005, -0.905))

# ── scope PiP lens ────────────────────────────────────────────
func set_scope_viewport(vp: SubViewport) -> void:
	if _scope_lens:
		_scope_lens.queue_free()
	_scope_lens        = MeshInstance3D.new()
	_scope_lens.layers = 2   # excluded from scope cam cull mask

	# Custom disc mesh with fully explicit UV so UV (0.5, 0.5) is guaranteed
	# to be the disc centre.  CylinderMesh UV atlases its cap into a sub-region
	# of UV space, which offsets the texture and misaligns the reticle.
	# Disc in local XY plane → normal +Z → faces player (camera looks in -Z).
	# U = cos θ·0.5+0.5, V = −sin θ·0.5+0.5  → world-right=U1, world-up=V0.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var R := 0.050
	var N := 64
	for i in N:
		var a0 := float(i)     / float(N) * TAU
		var a1 := float(i + 1) / float(N) * TAU
		st.set_uv(Vector2(0.5, 0.5));                        st.set_normal(Vector3(0,0,1)); st.add_vertex(Vector3(0,0,0))
		st.set_uv(Vector2(cos(a0)*0.5+0.5,-sin(a0)*0.5+0.5)); st.set_normal(Vector3(0,0,1)); st.add_vertex(Vector3(cos(a0)*R,sin(a0)*R,0))
		st.set_uv(Vector2(cos(a1)*0.5+0.5,-sin(a1)*0.5+0.5)); st.set_normal(Vector3(0,0,1)); st.add_vertex(Vector3(cos(a1)*R,sin(a1)*R,0))
	_scope_lens.mesh = st.commit()

	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D scope_texture : source_color;
uniform float digital_zoom : hint_range(1.0, 20.0) = 1.0;
void fragment() {
    vec2 uv = (UV - 0.5) / digital_zoom + 0.5;
    ALBEDO = texture(scope_texture, uv).rgb;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("scope_texture", vp.get_texture())
	mat.set_shader_parameter("digital_zoom", 1.0)
	_scope_lens.material_override = mat
	_root.add_child(_scope_lens)
	# XY-plane disc, +Z normal already faces player — no X rotation needed.
	_scope_lens.position = Vector3(0.0, 0.10, 0.116)
	_scope_lens.visible  = false   # shown only when aiming

func set_digital_zoom(dz: float) -> void:
	if _scope_lens and _scope_lens.material_override is ShaderMaterial:
		(_scope_lens.material_override as ShaderMaterial).set_shader_parameter("digital_zoom", dz)

# ── mesh helpers ──────────────────────────────────────────────
func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mi  := MeshInstance3D.new()
	var bm  := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(color)
	return mi

func _cylinder(r_top: float, r_bot: float, height: float, color: Color) -> MeshInstance3D:
	var mi             := MeshInstance3D.new()
	var cm             := CylinderMesh.new()
	cm.top_radius      = r_top
	cm.bottom_radius   = r_bot
	cm.height          = height
	mi.mesh            = cm
	mi.material_override = _mat(color)
	return mi

func _mat(color: Color) -> StandardMaterial3D:
	var m           := StandardMaterial3D.new()
	m.albedo_color  = color
	m.metallic      = 0.5
	m.roughness     = 0.55
	return m
