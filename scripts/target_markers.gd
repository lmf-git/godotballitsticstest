extends CanvasLayer
## Draws on-screen labels when targets are visible,
## and edge arrows + distances when they are off-screen.

var camera:        Camera3D = null
var targets:       Array   = []      # array of target StaticBody3D nodes
var scope_overlay: Node    = null    # hide markers while aiming
var player:        Node    = null    # hide markers during bullet-time spectator cam

var _ctrl: Control

const DISC_HEIGHT := 1.5       # world-space height of target centre
const EDGE_MARGIN := 52.0      # pixels from screen edge for arrows
const LABEL_FONT_SIZE := 22

func _ready() -> void:
	layer = 18
	_ctrl = Control.new()
	_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ctrl)
	_ctrl.draw.connect(_draw_markers)

func _process(_delta: float) -> void:
	if camera:
		var aiming: bool       = scope_overlay != null and bool(scope_overlay.get("is_aiming"))
		var bullet_time: bool  = player != null and bool(player.get("bullet_time_active"))
		visible = not aiming and not bullet_time
		if visible:
			_ctrl.queue_redraw()

func _draw_markers() -> void:
	if camera == null:
		return

	var vp   := _ctrl.get_rect().size
	var half := vp * 0.5
	var font := ThemeDB.fallback_font

	for tgt in targets:
		if not is_instance_valid(tgt):
			continue

		var world_pos:  Vector3 = Vector3(tgt.global_position) + Vector3(0, DISC_HEIGHT, 0)
		var cam_to_tgt: Vector3 = world_pos - camera.global_position
		var distance:   float   = cam_to_tgt.length()
		var label:      String  = "%.0f m" % distance
		var behind:     bool    = cam_to_tgt.dot(-camera.global_transform.basis.z) < 0.0

		var sp: Vector2        = camera.unproject_position(world_pos)
		var on_screen: bool    = (
			not behind
			and sp.x >= 0.0 and sp.x <= vp.x
			and sp.y >= 0.0 and sp.y <= vp.y
		)

		var col := Color(1.0, 0.85, 0.15, 0.92)

		if on_screen:
			# ring + distance text above target
			_ctrl.draw_arc(sp, 16.0, 0.0, TAU, 32, col, 2.0)
			_ctrl.draw_string(font, sp + Vector2(-24, -22), label,
				HORIZONTAL_ALIGNMENT_CENTER, 48, LABEL_FONT_SIZE, col)
		else:
			# compute direction from screen centre toward (or away from) target
			var dir: Vector2
			if behind:
				dir = (half - sp).normalized()
				if dir.length_squared() < 0.001:
					dir = Vector2.DOWN
			else:
				dir = (sp - half).normalized()

			var edge := _edge_point(half, dir, half - Vector2(EDGE_MARGIN, EDGE_MARGIN))
			_draw_arrow(_ctrl, edge, dir, 12.0, col)
			_ctrl.draw_string(font, edge + Vector2(-24, dir.y * 18 + 14), label,
				HORIZONTAL_ALIGNMENT_CENTER, 48, LABEL_FONT_SIZE - 1, col)

func _edge_point(center: Vector2, dir: Vector2, half_extent: Vector2) -> Vector2:
	# Find intersection of ray (center, dir) with the rectangle ±half_extent
	var t := INF
	if abs(dir.x) > 1e-4:
		var tx: float = half_extent.x / abs(dir.x)
		t = minf(t, tx)
	if abs(dir.y) > 1e-4:
		var ty: float = half_extent.y / abs(dir.y)
		t = minf(t, ty)
	return center + dir * t

func _draw_arrow(ctrl: Control, pos: Vector2, dir: Vector2, sz: float, col: Color) -> void:
	var perp := Vector2(-dir.y, dir.x)
	var tip  := pos + dir * sz
	var bl   := pos - dir * sz * 0.5 + perp * sz * 0.55
	var br   := pos - dir * sz * 0.5 - perp * sz * 0.55
	ctrl.draw_colored_polygon(PackedVector2Array([tip, bl, br]), col)
	# stem
	ctrl.draw_line(pos - dir * sz * 0.5, pos - dir * sz * 1.2, col, 2.0)
