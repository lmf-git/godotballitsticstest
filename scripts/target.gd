extends StaticBody3D

# ── configuration (set before adding to tree) ────────────────
var range_m: float   = 100.0
var radius_m: float  = 0.30    # target disc radius
var label_text: String = ""

# ── zone constants (outer → inner) ────────────────────────────
const ZONE_FRAC   := [1.00, 0.76, 0.57, 0.35, 0.12]
const ZONE_NAMES  := ["7",  "8",  "9",  "10", "X"]
const ZONE_POINTS := [7,    8,    9,    10,   10]
const ZONE_COLORS := [
	Color(0.80, 0.80, 0.80),   # 7 — light gray
	Color(0.50, 0.50, 0.50),   # 8 — medium gray
	Color(0.22, 0.22, 0.22),   # 9 — dark gray
	Color(0.08, 0.08, 0.08),   # 10 — near-black
	Color(0.90, 0.75, 0.10),   # X — gold
]
const HIT_COLOR     := Color(1.0, 0.55, 0.0)
const FLASH_SECONDS := 1.0

# ── state ─────────────────────────────────────────────────────
var hit_count: int   = 0
var _zone_mats: Array[StandardMaterial3D] = []
var _flash_timer: float = 0.0

signal target_hit(target: Node, pos: Vector3, vel: Vector3,
		tof: float, energy_j: float)

func _ready() -> void:
	if label_text.is_empty():
		label_text = "%dm" % int(range_m)
	_build()

func _build() -> void:
	collision_layer = 2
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
	pole_mi.position = Vector3(0.0, 0.75, -0.04)   # behind disc back face

	var pole_col := CollisionShape3D.new()
	var pole_cyl := CylinderShape3D.new()
	pole_cyl.radius = 0.025
	pole_cyl.height = 1.5
	pole_col.shape  = pole_cyl
	add_child(pole_col)
	pole_col.position = Vector3(0.0, 0.75, -0.04)

	# ── zone discs (back → front: zone 7 at z=0, X at z=0.016) ──
	# Each inner zone is a smaller disc placed slightly in front of the outer one,
	# producing visible concentric rings without any draw-order tricks.
	for i in ZONE_FRAC.size():
		var disc_mi  := MeshInstance3D.new()
		var disc_msh := CylinderMesh.new()
		disc_msh.top_radius    = radius_m * float(ZONE_FRAC[i])
		disc_msh.bottom_radius = radius_m * float(ZONE_FRAC[i])
		disc_msh.height        = 0.012
		disc_mi.mesh = disc_msh
		var mat := StandardMaterial3D.new()
		mat.albedo_color = ZONE_COLORS[i]
		mat.roughness    = 0.65
		_zone_mats.append(mat)
		disc_mi.material_override = mat
		add_child(disc_mi)
		disc_mi.position         = Vector3(0.0, 1.5, float(i) * 0.004)
		disc_mi.rotation_degrees.x = 90.0

	# ── collision (outermost radius; zone detection is mathematical) ──
	var disc_col  := CollisionShape3D.new()
	var disc_cyl  := CylinderShape3D.new()
	disc_cyl.radius = radius_m
	disc_cyl.height = 0.06
	disc_col.shape  = disc_cyl
	add_child(disc_col)
	disc_col.position.y       = 1.5
	disc_col.rotation_degrees.x = 90.0

	_add_label()

func _add_label() -> void:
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
		for i in _zone_mats.size():
			_zone_mats[i].albedo_color = HIT_COLOR.lerp(ZONE_COLORS[i], 1.0 - t)
			_zone_mats[i].emission_energy_multiplier = t * 4.0
		if _flash_timer <= 0.0:
			for i in _zone_mats.size():
				_zone_mats[i].albedo_color = ZONE_COLORS[i]
				_zone_mats[i].emission_enabled = false

func register_hit(world_pos: Vector3, impact_vel: Vector3,
		impact_tof: float, mass_gr: float) -> Dictionary:
	hit_count += 1

	# Flash all zone discs simultaneously
	for mat in _zone_mats:
		mat.albedo_color = HIT_COLOR
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.45, 0.0)
		mat.emission_energy_multiplier = 4.0
	_flash_timer = FLASH_SECONDS

	# Disc centre in world space (matches _disc_mesh.position.y = 1.5)
	var cx: float    = global_position.x
	var cy: float    = global_position.y + 1.5
	var hit_r: float = Vector2(world_pos.x - cx, world_pos.y - cy).length()

	# Find innermost zone the hit falls within (ZONE_FRAC is outer→inner)
	var zone_idx: int = -1
	for i in ZONE_FRAC.size():
		if hit_r <= radius_m * float(ZONE_FRAC[i]):
			zone_idx = i

	var zone_name: String = ZONE_NAMES[zone_idx]  if zone_idx >= 0 else "MISS"
	var zone_pts:  int    = ZONE_POINTS[zone_idx] if zone_idx >= 0 else 0
	var range_mult: int   = int(range_m / 100.0)
	var score: int        = zone_pts * range_mult

	var energy := Ballistics.ke_joules(impact_vel.length(), mass_gr)
	emit_signal("target_hit", self, world_pos, impact_vel, impact_tof, energy)

	return {
		"zone":       zone_name,
		"zone_pts":   zone_pts,
		"range_mult": range_mult,
		"score":      score,
	}
