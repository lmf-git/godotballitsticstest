extends CanvasLayer

# ── references set by main ────────────────────────────────────
var wind_system: Node          = null
var scope_overlay: CanvasLayer = null
var player: Node               = null

var _panel:       PanelContainer
var _label:       RichTextLabel
var _shot_panel:  PanelContainer
var _shot_label:  RichTextLabel
var _notif_label: Label
var _notif_timer: float = 0.0
var _visible_hud: bool  = true

# Last shot data
var last_shot: Dictionary = {}

func _ready() -> void:
	layer = 20
	_build_ui()

func _build_ui() -> void:
	# ── main info panel (top-left) ────────────────────────────
	_panel = PanelContainer.new()
	add_child(_panel)
	_panel.position = Vector2(20, 20)
	_panel.custom_minimum_size = Vector2(360, 0)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color        = Color(0, 0, 0, 0.6)
	panel_style.corner_radius_top_left     = 6
	panel_style.corner_radius_top_right    = 6
	panel_style.corner_radius_bottom_left  = 6
	panel_style.corner_radius_bottom_right = 6
	panel_style.content_margin_left   = 12
	panel_style.content_margin_right  = 12
	panel_style.content_margin_top    = 10
	panel_style.content_margin_bottom = 10
	_panel.add_theme_stylebox_override("panel", panel_style)

	_label = RichTextLabel.new()
	_label.bbcode_enabled         = true
	_label.fit_content            = true
	_label.autowrap_mode          = TextServer.AUTOWRAP_OFF
	_label.custom_minimum_size    = Vector2(380, 0)
	_label.add_theme_font_size_override("normal_font_size", 17)
	_panel.add_child(_label)

	# ── last shot panel (top-right) ───────────────────────────
	_shot_panel = PanelContainer.new()
	add_child(_shot_panel)
	_shot_panel.custom_minimum_size = Vector2(320, 0)
	_shot_panel.add_theme_stylebox_override("panel", panel_style.duplicate())

	_shot_label = RichTextLabel.new()
	_shot_label.bbcode_enabled      = true
	_shot_label.fit_content         = true
	_shot_label.autowrap_mode       = TextServer.AUTOWRAP_OFF
	_shot_label.custom_minimum_size = Vector2(340, 0)
	_shot_label.add_theme_font_size_override("normal_font_size", 17)
	_shot_panel.add_child(_shot_label)
	_shot_panel.hide()

	# anchor shot panel to top-right using explicit anchor + offset properties
	# (set_anchors_preset alone is unreliable for CanvasLayer direct children)
	_shot_panel.anchor_left   = 1.0
	_shot_panel.anchor_top    = 0.0
	_shot_panel.anchor_right  = 1.0
	_shot_panel.anchor_bottom = 0.0
	_shot_panel.offset_left   = -360
	_shot_panel.offset_top    = 20
	_shot_panel.offset_right  = -20
	_shot_panel.offset_bottom = 400

	# ── controls legend (bottom-left) ─────────────────────────
	var legend := Label.new()
	legend.text = (
		"RMB/Alt: Aim (hold/toggle)  |  LMB: Fire  |  Scroll/+−: Zoom\n"
		+ "Q/E: Elev turret  |  [/]: Wind turret\n"
		+ "↑↓: Wind speed  |  ←→: Wind dir  |  I/K: Latitude (Coriolis)\n"
		+ "T: Trail  |  N: Cartridge  |  H: HUD  |  W: Wind on/off"
	)
	legend.add_theme_font_size_override("font_size", 18)
	legend.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8, 0.7))
	add_child(legend)
	legend.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	legend.position = Vector2(20, -80)

	# ── notification label (center-top) ───────────────────────
	_notif_label = Label.new()
	_notif_label.add_theme_font_size_override("font_size", 28)
	_notif_label.add_theme_color_override("font_color", Color(1.0, 1.0, 0.6))
	_notif_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notif_label.visible = false
	add_child(_notif_label)
	_notif_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_notif_label.position = Vector2(-200, 20)
	_notif_label.custom_minimum_size = Vector2(400, 0)

func _process(delta: float) -> void:
	if _notif_timer > 0.0:
		_notif_timer -= delta
		_notif_label.modulate.a = clampf(_notif_timer * 4.0, 0.0, 1.0)
		if _notif_timer <= 0.0:
			_notif_label.visible = false
	if not _visible_hud:
		return
	_update_main_label()

func _update_main_label() -> void:
	if _label == null:
		return

	var cart_name := "—"
	var mv        := 0.0
	var bc        := 0.0
	var zoom_str  := "—"
	var elev_str  := "—"
	var wind_str  := "—"
	var rho_str   := "—"
	var lat_str   := "—"
	var total_score: int = 0

	if player and player.has_method("get_ballistics_state"):
		var s      = player.get_ballistics_state()
		cart_name  = s.get("cart_name", "—")
		mv         = s.get("mv_mps", 0.0)
		bc         = s.get("bc_g7", 0.0)
		lat_str    = "%.1f°" % s.get("latitude_deg", 0.0)
		rho_str    = "%.4f kg/m³" % s.get("rho", 0.0)
		total_score = s.get("total_score", 0) as int

	if scope_overlay:
		zoom_str = "%dx" % int(scope_overlay.current_zoom)
		elev_str = "%.1f↑  %.1f→ MIL" % [scope_overlay.elev_mil, scope_overlay.wind_mil]

	if wind_system and wind_system.has_method("get_display_string"):
		wind_str = wind_system.get_display_string()

	_label.text = ""
	_label.append_text(
		"[color=#aaffaa][b]%s[/b][/color]\n" % cart_name
		+ "[color=#cccccc]MV:[/color] [color=white]%.0f m/s  (%.0f fps)[/color]\n" % [mv, mv * 3.281]
		+ "[color=#cccccc]BC G7:[/color] [color=white]%.3f[/color]\n" % bc
		+ "[color=#cccccc]Zoom:[/color] [color=white]%s[/color]\n" % zoom_str
		+ "[color=#cccccc]Turrets:[/color] [color=yellow]%s[/color]\n" % elev_str
		+ "[color=#cccccc]Air:[/color] [color=white]%s[/color]\n" % rho_str
		+ "[color=#cccccc]Latitude:[/color] [color=white]%s[/color]\n" % lat_str
		+ "[color=#88ccff]%s[/color]\n" % wind_str
		+ ("[color=#ffd700][b]SCORE: %d[/b][/color]" % total_score if total_score > 0 else "")
	)

func show_shot_result(data: Dictionary) -> void:
	last_shot = data
	_shot_panel.show()
	_shot_label.text = ""

	if data.has("zone"):
		var zone: String = data["zone"]
		var zone_col: String = "#ffd700" if zone == "X" else ("#ff8800" if data.get("zone_pts", 0) >= 10 else "#ffffff")
		_shot_label.append_text(
			"[color=%s][b]  ZONE %s  ×%d rng = %d pts[/b][/color]\n" % [
				zone_col, zone, data.get("range_mult", 1), data.get("score", 0)
			]
		)

	_shot_label.append_text(
		"[color=#ffdd88][b]── SHOT DATA ──[/b][/color]\n"
		+ "[color=#cccccc]Range:[/color] [color=white]%.0f m  (%.0f yd)[/color]\n" % [
			data.get("range_m", 0.0), data.get("range_m", 0.0) * 1.094
		]
		+ "[color=#cccccc]TOF:[/color] [color=white]%.3f s[/color]\n" % data.get("tof", 0.0)
		+ "[color=#cccccc]Drop:[/color] [color=orange]%.2f m  (%.2f MIL)[/color]\n" % [
			data.get("drop_m", 0.0), data.get("drop_mil", 0.0)
		]
		+ "[color=#cccccc]Wind drift:[/color] [color=cyan]%.2f m  (%.2f MIL)[/color]\n" % [
			data.get("drift_m", 0.0), data.get("drift_mil", 0.0)
		]
		+ "[color=#cccccc]Impact vel:[/color] [color=white]%.0f m/s  (%.0f fps)[/color]\n" % [
			data.get("impact_vel", 0.0), data.get("impact_vel", 0.0) * 3.281
		]
		+ "[color=#cccccc]Energy:[/color] [color=white]%.0f J  (%.0f ft·lb)[/color]\n" % [
			data.get("energy_j", 0.0), data.get("energy_ftlb", 0.0)
		]
		+ "[color=#cccccc]Mach at impact:[/color] [color=white]%.2f[/color]\n" % data.get("mach_impact", 0.0)
	)

func show_notification(msg: String, duration: float = 2.0) -> void:
	_notif_label.text    = msg
	_notif_label.visible = true
	_notif_label.modulate.a = 1.0
	_notif_timer = duration

func toggle_hud() -> void:
	_visible_hud = not _visible_hud
	_panel.visible      = _visible_hud
	_shot_panel.visible = _visible_hud and not last_shot.is_empty()
