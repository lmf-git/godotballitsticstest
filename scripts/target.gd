extends StaticBody3D

# ── configuration (set before adding to tree) ────────────────
var range_m: float   = 100.0
var radius_m: float  = 0.30    # target disc radius
var label_text: String = ""

# ── state ─────────────────────────────────────────────────────
var hit_count: int   = 0
var _disc_mesh: MeshInstance3D
var _disc_mat:  StandardMaterial3D
var _flash_timer: float = 0.0

signal target_hit(target: Node, pos: Vector3, vel: Vector3,
	tof: float, energy_j: float)

const PLATE_COLOR   := Color(0.45, 0.45, 0.50)
const HIT_COLOR     := Color(1.0,  0.55, 0.0)
const FLASH_SECONDS := 1.0

func _ready() -> void:
	if label_text.is_empty():
		label_text = "%dm" % int(range_m)
	_build()

func _build() -> void:
	collision_layer = 2   # target layer
	collision_mask  = 0

	# ── pole ─────────────────────────────────────────────────
	var pole_mi   := MeshInstance3D.new()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius    = 0.025
	pole_mesh.bottom_radius = 0.025
	pole_mesh.height        = 1.5
	pole_mi.mesh = pole_mesh
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.3, 0.28, 0.25)
	pole_mi.material_override = pole_mat
	add_child(pole_mi)
	pole_mi.position.y = 0.75

	var pole_col := CollisionShape3D.new()
	var pole_cyl := CylinderShape3D.new()
	pole_cyl.radius = 0.025
	pole_cyl.height = 1.5
	pole_col.shape  = pole_cyl
	add_child(pole_col)
	pole_col.position.y = 0.75

	# ── disc ─────────────────────────────────────────────────
	_disc_mesh = MeshInstance3D.new()
	var disc  := CylinderMesh.new()
	disc.top_radius    = radius_m
	disc.bottom_radius = radius_m
	disc.height        = 0.012
	_disc_mesh.mesh = disc

	_disc_mat = StandardMaterial3D.new()
	_disc_mat.albedo_color = PLATE_COLOR
	_disc_mat.metallic     = 0.8
	_disc_mat.roughness    = 0.4
	_disc_mesh.material_override = _disc_mat
	add_child(_disc_mesh)
	_disc_mesh.position.y = 1.5
	_disc_mesh.rotation_degrees.x = 90.0   # face toward -Z

	var disc_col  := CollisionShape3D.new()
	var disc_cyl  := CylinderShape3D.new()
	disc_cyl.radius = radius_m
	disc_cyl.height = 0.06      # slightly thick for reliable raycast hits
	disc_col.shape  = disc_cyl
	add_child(disc_col)
	disc_col.position.y       = 1.5
	disc_col.rotation_degrees.x = 90.0

	# ── range label (3D text via MeshInstance + surface) ─────
	_add_label()

func _add_label() -> void:
	# Simple floating label above target using a Label3D
	var lbl := Label3D.new()
	lbl.text          = label_text
	lbl.font_size     = 64
	lbl.modulate      = Color.WHITE
	lbl.billboard     = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	add_child(lbl)
	lbl.position.y = 2.2

func _process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		var t := clampf(_flash_timer / FLASH_SECONDS, 0.0, 1.0)
		_disc_mat.albedo_color = HIT_COLOR.lerp(PLATE_COLOR, 1.0 - t)
		_disc_mat.emission_energy_multiplier = t * 4.0
		if _flash_timer <= 0.0:
			_disc_mat.albedo_color = PLATE_COLOR
			_disc_mat.emission_enabled = false

func register_hit(world_pos: Vector3, impact_vel: Vector3,
		impact_tof: float, mass_gr: float) -> void:
	hit_count += 1
	_disc_mat.albedo_color = HIT_COLOR
	_disc_mat.emission_enabled = true
	_disc_mat.emission = Color(1.0, 0.45, 0.0)
	_disc_mat.emission_energy_multiplier = 4.0
	_flash_timer = FLASH_SECONDS
	var energy := Ballistics.ke_joules(impact_vel.length(), mass_gr)
	emit_signal("target_hit", self, world_pos, impact_vel, impact_tof, energy)
