extends Node2D

@onready var view: GreenhouseView = $GreenhouseView
@onready var camera: Camera2D = $Camera2D
@onready var hud_layer: CanvasLayer = $HudLayer

var config_loader: ConfigLoader
var sim: GreenhouseSimulation
var sfx: SfxPlayer

var _panning: bool = false
var _pan_last_mouse: Vector2 = Vector2.ZERO
var _ui_root: Control
var _top_day_label: Label
var _top_power_label: Label
var _top_temp_label: Label
var _top_res_label: Label
var _top_comm_label: Label
var _btn_pause: Button
var _btn_1x: Button
var _btn_2x: Button
var _btn_heat: Button
var _btn_mute: Button
var _btn_crop: Button
var _tool_buttons: Dictionary = {}
var _inspector_title: Label
var _inspector_body: Label
var _crew_rows: Array[Label] = []
var _outcome_overlay: ColorRect
var _outcome_title: Label
var _outcome_body: Label
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_timer: float = 0.0
var _hud_refresh_timer: float = 0.0


func _ready() -> void:
	config_loader = ConfigLoader.new()
	var loaded := config_loader.load_all()
	if not loaded:
		push_error("配置加载失败: " + ", ".join(config_loader.load_errors))

	sim = GreenhouseSimulation.new()
	sim.setup(config_loader)
	sim.state_changed.connect(_on_sim_state_changed)
	sim.harvest_happened.connect(_on_harvest_sfx)
	sim.day_changed.connect(_on_day_sfx)
	sim.toast_message.connect(_show_toast)
	sim.outcome_changed.connect(_on_outcome_changed)

	sfx = SfxPlayer.new()
	add_child(sfx)

	view.setup(sim)
	_center_camera()
	_build_hud()
	_select_tool("inspect")
	_refresh_hud()


func _center_camera() -> void:
	var map_w := float(sim.grid.width * sim.grid.tile_size)
	var map_h := float(sim.grid.height * sim.grid.tile_size)
	camera.position = Vector2(map_w * 0.5 + 88.0, map_h * 0.5 + 16.0)
	camera.zoom = Vector2(0.76, 0.76)


func _process(delta: float) -> void:
	_handle_camera_keys(delta)
	sim.step(delta)
	_hud_refresh_timer += delta
	if _hud_refresh_timer >= 0.15:
		_hud_refresh_timer = 0.0
		_refresh_hud()
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false


func _handle_camera_keys(delta: float) -> void:
	var move := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0
	if move.length_squared() > 0.0:
		camera.position += move.normalized() * (460.0 / camera.zoom.x) * delta
		_clamp_camera()


func _clamp_camera() -> void:
	var map_w := float(sim.grid.width * sim.grid.tile_size)
	var map_h := float(sim.grid.height * sim.grid.tile_size)
	camera.position.x = clampf(camera.position.x, 80.0, map_w - 80.0)
	camera.position.y = clampf(camera.position.y, 80.0, map_h - 80.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			var diff := mm.position - _pan_last_mouse
			_pan_last_mouse = mm.position
			camera.position -= diff / camera.zoom.x
			_clamp_camera()
		var world_pos := get_global_mouse_position()
		view.hover_cell = sim.grid.world_to_cell(world_pos)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_camera(1.12)
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_camera(1.0 / 1.12)
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE or mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if mb.button_index == MOUSE_BUTTON_RIGHT and view.active_tool != "inspect":
					_select_tool("inspect")
					sfx.play("click")
				_panning = true
				_pan_last_mouse = mb.position
			else:
				_panning = false
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var world_pos := get_global_mouse_position()
			var cell := sim.grid.world_to_cell(world_pos)
			_on_grid_left_click(cell)
			return

	if event is InputEventKey and event.pressed and not event.echo:
		var ke := event as InputEventKey
		match ke.keycode:
			KEY_SPACE:
				sim.toggle_pause()
				sfx.play("click")
			KEY_ESCAPE, KEY_0:
				_select_tool("inspect")
				sfx.play("click")
			KEY_1:
				_select_tool("planter")
				sfx.play("click")
			KEY_2:
				_select_tool("grow_lamp")
				sfx.play("click")
			KEY_3:
				_select_tool("heater")
				sfx.play("click")
			KEY_4:
				_select_tool("dehumidifier")
				sfx.play("click")
			KEY_5:
				_select_tool("battery")
				sfx.play("click")
			KEY_6:
				_select_tool("rest_pod")
				sfx.play("click")
			KEY_X:
				_select_tool("demolish")
				sfx.play("click")
			KEY_H:
				_toggle_heatmap()
			KEY_C:
				var cid := sim.cycle_selected_crop()
				var cname := String(config_loader.get_crop(cid).get("name", cid))
				_show_toast("默认作物切换为：%s" % cname, false)
				sfx.play("click")
			KEY_M:
				_toggle_mute()
			KEY_R:
				sim.reset()
				_show_toast("温室站已重置至第 1 天", false)
				sfx.play("click")


func _zoom_camera(factor: float) -> void:
	var z := clampf(camera.zoom.x * factor, 0.55, 1.75)
	camera.zoom = Vector2(z, z)


func _on_grid_left_click(cell: Vector2i) -> void:
	if not sim.grid.in_bounds(cell.x, cell.y):
		return
	view.selected_cell = cell
	if view.active_tool == "inspect":
		var info := sim.grid.get_cell_summary(cell.x, cell.y)
		if bool(info.get("crop_mature", false)):
			var res := sim.try_harvest(cell.x, cell.y)
			if not bool(res.get("ok", false)):
				sfx.play("error")
		else:
			sfx.play("click")
	elif view.active_tool == "demolish":
		var res := sim.try_demolish(cell.x, cell.y)
		sfx.play("demolish" if bool(res.get("ok", false)) else "error")
	else:
		var res := sim.try_build(cell.x, cell.y, view.active_tool)
		sfx.play("build" if bool(res.get("ok", false)) else "error")
	_refresh_hud()


func _select_tool(tool_id: String) -> void:
	view.active_tool = tool_id
	for tid in _tool_buttons:
		var btn: Button = _tool_buttons[tid]
		btn.button_pressed = (tid == tool_id)
	_refresh_hud()


func _toggle_heatmap() -> void:
	view.show_heatmap = not view.show_heatmap
	if _btn_heat != null:
		_btn_heat.button_pressed = view.show_heatmap
	_show_toast("温度热力视图：%s" % ("开启" if view.show_heatmap else "关闭"), false)
	sfx.play("click")


func _toggle_mute() -> void:
	var m := sfx.toggle_mute()
	if _btn_mute != null:
		_btn_mute.text = "静音" if m else "音效"
		var ic := "res://assets/icons/ico_audio_off.png" if m else "res://assets/icons/ico_audio_on.png"
		if ResourceLoader.exists(ic):
			_btn_mute.icon = load(ic)


func _on_sim_state_changed() -> void:
	pass


func _on_harvest_sfx(_cell: Vector2i, _crop_name: String, _food_gain: int, _mat_gain: int) -> void:
	sfx.play("harvest")


func _on_day_sfx(_new_day: int) -> void:
	sfx.play("day")


func _on_outcome_changed(outcome: String, reason: String) -> void:
	if _outcome_overlay == null:
		return
	if outcome == "playing":
		_outcome_overlay.visible = false
		return
	_outcome_overlay.visible = true
	if outcome == "victory":
		_outcome_title.text = "求救信号已接通 · 生存胜利"
		_outcome_title.add_theme_color_override("font_color", Color(0.45, 0.96, 0.62))
		sfx.play("harvest")
	else:
		_outcome_title.text = "冰原温室站失联 · 本局失败"
		_outcome_title.add_theme_color_override("font_color", Color(1.0, 0.45, 0.40))
		sfx.play("error")
	_outcome_body.text = "%s\n\n存活天数：第 %d/%d 天 ｜ 幸存队员：%d/4\n通讯进度：%.0f%% ｜ 累计收获：%d 次" % [
		reason, sim.day, sim.target_days, sim.alive_crew_count, sim.comm_repair_pct, sim.total_harvested
	]


func _show_toast(text: String, is_error: bool) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = text
	var sb := _make_panel_style(
		Color(0.36, 0.12, 0.14, 0.94) if is_error else Color(0.08, 0.22, 0.30, 0.94),
		Color(0.98, 0.45, 0.42, 0.9) if is_error else Color(0.42, 0.84, 0.98, 0.85)
	)
	_toast_panel.add_theme_stylebox_override("panel", sb)
	_toast_panel.visible = true
	_toast_timer = 2.6


func _make_panel_style(bg: Color, border: Color, radius: int = 8) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _style_button(btn: Button, accent: Color = Color(0.36, 0.78, 0.98, 0.85)) -> void:
	btn.add_theme_stylebox_override("normal", _make_panel_style(Color(0.10, 0.16, 0.24, 0.92), Color(0.28, 0.44, 0.60, 0.75), 6))
	btn.add_theme_stylebox_override("hover", _make_panel_style(Color(0.15, 0.24, 0.36, 0.96), accent, 6))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(Color(0.16, 0.34, 0.48, 0.98), Color(0.98, 0.86, 0.35, 1.0), 6))
	btn.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.62))
	btn.add_theme_font_size_override("font_size", 13)
	btn.focus_mode = Control.FOCUS_NONE


func _build_hud() -> void:
	_ui_root = Control.new()
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(_ui_root)

	# --- TOP BAR ---
	var top_panel := PanelContainer.new()
	top_panel.anchor_left = 0.0
	top_panel.anchor_right = 1.0
	top_panel.anchor_top = 0.0
	top_panel.offset_left = 10
	top_panel.offset_right = -10
	top_panel.offset_top = 8
	top_panel.offset_bottom = 56
	top_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.92), Color(0.30, 0.56, 0.76, 0.8)))
	_ui_root.add_child(top_panel)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 9)
	top_panel.add_child(top_hbox)

	var brand := Label.new()
	brand.text = "冰原暖房"
	brand.add_theme_font_size_override("font_size", 16)
	brand.add_theme_color_override("font_color", Color(0.58, 0.90, 1.0))
	top_hbox.add_child(brand)

	_top_day_label = _make_stat_label(Color(0.96, 0.94, 0.76))
	_top_power_label = _make_stat_label(Color(0.52, 0.92, 1.0))
	_top_temp_label = _make_stat_label(Color(1.0, 0.76, 0.44))
	_top_res_label = _make_stat_label(Color(0.60, 0.96, 0.68))
	_top_comm_label = _make_stat_label(Color(0.84, 0.78, 1.0))
	for lbl in [_top_day_label, _top_power_label, _top_temp_label, _top_res_label, _top_comm_label]:
		top_hbox.add_child(lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(spacer)

	_btn_pause = _make_action_btn("停", "res://assets/icons/ico_pause.png", true, func(): sim.set_speed(0.0); sfx.play("click"); _refresh_hud(), 56)
	_btn_1x = _make_action_btn("1x", "res://assets/icons/ico_play.png", true, func(): sim.set_speed(1.0); sfx.play("click"); _refresh_hud(), 56)
	_btn_2x = _make_action_btn("2x", "res://assets/icons/ico_fast.png", true, func(): sim.set_speed(2.0); sfx.play("click"); _refresh_hud(), 56)
	_btn_heat = _make_action_btn("热力", "res://assets/icons/ico_info.png", true, func(): _toggle_heatmap(), 74)
	_btn_mute = _make_action_btn("音效", "res://assets/icons/ico_audio_on.png", false, func(): _toggle_mute(), 74)
	var btn_reset := _make_action_btn("重置", "res://assets/icons/ico_return.png", false, func(): sim.reset(); _show_toast("温室站已重置至第 1 天", false); sfx.play("click"); _refresh_hud(), 74)
	for b in [_btn_pause, _btn_1x, _btn_2x, _btn_heat, _btn_mute, btn_reset]:
		top_hbox.add_child(b)

	# --- RIGHT INSPECTOR CARD ---
	var insp_panel := PanelContainer.new()
	insp_panel.anchor_left = 1.0
	insp_panel.anchor_right = 1.0
	insp_panel.anchor_top = 0.0
	insp_panel.offset_left = -246
	insp_panel.offset_right = -10
	insp_panel.offset_top = 64
	insp_panel.offset_bottom = 248
	insp_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.90), Color(0.30, 0.54, 0.74, 0.78)))
	_ui_root.add_child(insp_panel)

	var insp_vbox := VBoxContainer.new()
	insp_vbox.add_theme_constant_override("separation", 5)
	insp_panel.add_child(insp_vbox)

	_inspector_title = Label.new()
	_inspector_title.text = "温室格检视"
	_inspector_title.add_theme_font_size_override("font_size", 15)
	_inspector_title.add_theme_color_override("font_color", Color(0.66, 0.90, 1.0))
	insp_vbox.add_child(_inspector_title)

	_inspector_body = Label.new()
	_inspector_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_body.add_theme_font_size_override("font_size", 12)
	_inspector_body.add_theme_color_override("font_color", Color(0.86, 0.92, 0.98))
	insp_vbox.add_child(_inspector_body)

	# --- RIGHT CREW STATUS PANEL ---
	var crew_panel := PanelContainer.new()
	crew_panel.anchor_left = 1.0
	crew_panel.anchor_right = 1.0
	crew_panel.anchor_top = 0.0
	crew_panel.offset_left = -246
	crew_panel.offset_right = -10
	crew_panel.offset_top = 256
	crew_panel.offset_bottom = 428
	crew_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.90), Color(0.30, 0.54, 0.74, 0.78)))
	_ui_root.add_child(crew_panel)

	var crew_vbox := VBoxContainer.new()
	crew_vbox.add_theme_constant_override("separation", 4)
	crew_panel.add_child(crew_vbox)

	var crew_hdr := Label.new()
	crew_hdr.text = "队员状态（饱食 / 体温 / 士气）"
	crew_hdr.add_theme_font_size_override("font_size", 13)
	crew_hdr.add_theme_color_override("font_color", Color(0.66, 0.90, 1.0))
	crew_vbox.add_child(crew_hdr)

	_crew_rows.clear()
	for _i in range(4):
		var rl := Label.new()
		rl.add_theme_font_size_override("font_size", 12)
		rl.add_theme_color_override("font_color", Color(0.90, 0.95, 1.0))
		crew_vbox.add_child(rl)
		_crew_rows.append(rl)

	# --- OUTCOME MODAL OVERLAY ---
	_outcome_overlay = ColorRect.new()
	_outcome_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_outcome_overlay.color = Color(0.02, 0.05, 0.09, 0.74)
	_outcome_overlay.visible = false
	_ui_root.add_child(_outcome_overlay)

	var modal := PanelContainer.new()
	modal.anchor_left = 0.5
	modal.anchor_right = 0.5
	modal.anchor_top = 0.5
	modal.anchor_bottom = 0.5
	modal.offset_left = -240
	modal.offset_right = 240
	modal.offset_top = -120
	modal.offset_bottom = 120
	modal.add_theme_stylebox_override("panel", _make_panel_style(Color(0.07, 0.13, 0.21, 0.97), Color(0.45, 0.82, 0.98, 0.92), 12))
	_outcome_overlay.add_child(modal)

	var mvbox := VBoxContainer.new()
	mvbox.add_theme_constant_override("separation", 14)
	mvbox.alignment = BoxContainer.ALIGNMENT_CENTER
	modal.add_child(mvbox)

	_outcome_title = Label.new()
	_outcome_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outcome_title.add_theme_font_size_override("font_size", 22)
	mvbox.add_child(_outcome_title)

	_outcome_body = Label.new()
	_outcome_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outcome_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_outcome_body.add_theme_font_size_override("font_size", 14)
	_outcome_body.add_theme_color_override("font_color", Color(0.90, 0.95, 1.0))
	mvbox.add_child(_outcome_body)

	var restart_btn := Button.new()
	restart_btn.text = "重新开始 [R]"
	restart_btn.custom_minimum_size = Vector2(160, 40)
	restart_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_style_button(restart_btn, Color(0.45, 0.95, 0.65, 1.0))
	restart_btn.pressed.connect(func():
		sim.reset()
		sfx.play("click")
		_refresh_hud()
	)
	mvbox.add_child(restart_btn)

	# --- TOAST BANNER ---
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.offset_left = -220
	_toast_panel.offset_right = 220
	_toast_panel.offset_top = 66
	_toast_panel.offset_bottom = 100
	_toast_panel.visible = false
	_ui_root.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 13)
	_toast_label.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	_toast_panel.add_child(_toast_label)

	# --- BOTTOM BUILD DOCK ---
	var bot_panel := PanelContainer.new()
	bot_panel.anchor_left = 0.0
	bot_panel.anchor_right = 1.0
	bot_panel.anchor_top = 1.0
	bot_panel.anchor_bottom = 1.0
	bot_panel.offset_left = 10
	bot_panel.offset_right = -10
	bot_panel.offset_top = -84
	bot_panel.offset_bottom = -8
	bot_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.94), Color(0.30, 0.56, 0.76, 0.8)))
	_ui_root.add_child(bot_panel)

	var bot_hbox := HBoxContainer.new()
	bot_hbox.add_theme_constant_override("separation", 8)
	bot_panel.add_child(bot_hbox)

	var inspect_btn := _make_tool_btn("inspect", "检视 [Esc]", "res://assets/icons/ico_info.png", "点击查看格子或收获成熟作物")
	bot_hbox.add_child(inspect_btn)

	for mid in config_loader.buildable_ids:
		var mod := config_loader.get_module(mid)
		var hk := String(mod.get("hotkey", ""))
		var cost := int(mod.get("cost", 0))
		var p_use := int(round(float(mod.get("power_use", 0.0))))
		var label_txt := "%s [%s]\n%d材 · %dW" % [String(mod.get("name", mid)), hk, cost, p_use]
		if float(mod.get("battery_cap", 0.0)) > 0.0:
			label_txt = "%s [%s]\n%d材 · +%dWh" % [String(mod.get("name", mid)), hk, cost, int(mod.get("battery_cap", 0))]
		var tip := "%s\n%s" % [String(mod.get("name", mid)), String(mod.get("desc", ""))]
		var btn := _make_tool_btn(mid, label_txt, String(mod.get("sprite", "")), tip)
		bot_hbox.add_child(btn)

	var demo_btn := _make_tool_btn("demolish", "拆除 [X]\n返还75%", "res://assets/icons/ico_trash.png", "拆除自建模块并返还 75% 建材")
	bot_hbox.add_child(demo_btn)

	var vsep := VSeparator.new()
	bot_hbox.add_child(vsep)

	_btn_crop = Button.new()
	_btn_crop.custom_minimum_size = Vector2(128, 56)
	_btn_crop.tooltip_text = "切换新建种植架与重播的默认作物品种（快捷键 C）"
	_style_button(_btn_crop, Color(0.42, 0.94, 0.58, 0.9))
	_btn_crop.pressed.connect(func():
		var cid := sim.cycle_selected_crop()
		var cname := String(config_loader.get_crop(cid).get("name", cid))
		_show_toast("默认作物切换为：%s" % cname, false)
		sfx.play("click")
		_refresh_hud()
	)
	bot_hbox.add_child(_btn_crop)


func _make_stat_label(col: Color) -> Label:
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_action_btn(text: String, icon_path: String, toggle: bool, cb: Callable, min_w: int = 58) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.toggle_mode = toggle
	btn.custom_minimum_size = Vector2(min_w, 32)
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		btn.icon = load(icon_path)
		btn.expand_icon = true
	_style_button(btn)
	btn.pressed.connect(cb)
	return btn


func _make_tool_btn(tool_id: String, text: String, icon_path: String, tip: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.toggle_mode = true
	btn.tooltip_text = tip
	btn.custom_minimum_size = Vector2(106, 56)
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		btn.icon = load(icon_path)
		btn.expand_icon = true
	_style_button(btn)
	btn.pressed.connect(func():
		_select_tool(tool_id)
		sfx.play("click")
	)
	_tool_buttons[tool_id] = btn
	return btn


func _refresh_hud() -> void:
	if sim == null or _top_day_label == null:
		return
	var slot := sim.get_current_slot()
	var slot_name := String(slot.get("name", "清晨"))
	var outdoor := sim.get_outdoor_temp()
	_top_day_label.text = "第%d/%d天·%s %d℃" % [sim.day, sim.target_days, slot_name, int(round(outdoor))]

	var net_str := "+%.0f" % sim.net_power if sim.net_power >= 0.0 else "%.0f" % sim.net_power
	var bat_pct := int(round((sim.battery_charge / maxf(sim.battery_capacity, 1.0)) * 100.0))
	var brown_tag := " 过载!" if sim.is_brownout else ""
	_top_power_label.text = "电 %.0f/%.0fW(%s) 蓄%d%%%s" % [sim.power_use, sim.power_gen, net_str, bat_pct, brown_tag]
	_top_power_label.add_theme_color_override("font_color", Color(1.0, 0.42, 0.36) if sim.is_brownout else Color(0.52, 0.92, 1.0))

	_top_temp_label.text = "均温 %.1f℃" % sim.avg_indoor_temp
	_top_res_label.text = "建材%d · 口粮%d · 作物%d(熟%d)" % [sim.materials, sim.food, sim.active_planters, sim.mature_planters]
	_top_comm_label.text = "通讯%.0f%% · 员%d/4" % [sim.comm_repair_pct, sim.alive_crew_count]

	for i in range(mini(_crew_rows.size(), sim.crew_agents.size())):
		var ag: Dictionary = sim.crew_agents[i]
		var rl := _crew_rows[i]
		var alive: bool = bool(ag.get("alive", true))
		var nm := String(ag.get("name", "队员"))
		var st := String(ag.get("state", "巡检"))
		if not alive:
			rl.text = "%s [倒下] 已失能" % nm
			rl.add_theme_color_override("font_color", Color(0.95, 0.42, 0.38))
		else:
			var hu := int(round(float(ag.get("hunger", 0.0))))
			var wa := int(round(float(ag.get("warmth", 0.0))))
			var mo := int(round(float(ag.get("morale", 0.0))))
			rl.text = "%s[%s] 饱%d 温%d 士%d" % [nm, st, hu, wa, mo]
			var low := (hu < 35 or wa < 35 or mo < 35)
			rl.add_theme_color_override("font_color", Color(1.0, 0.72, 0.38) if low else Color(0.88, 0.94, 1.0))

	_btn_pause.button_pressed = sim.speed_scale <= 0.01
	_btn_1x.button_pressed = sim.speed_scale > 0.01 and sim.speed_scale < 1.5
	_btn_2x.button_pressed = sim.speed_scale >= 1.5

	var sel_crop := config_loader.get_crop(sim.selected_crop_id)
	_btn_crop.text = "种子 [C]\n%s" % String(sel_crop.get("name", sim.selected_crop_id))

	# Inspector content: hovered cell or selected cell
	var cell := view.hover_cell
	if not sim.grid.in_bounds(cell.x, cell.y):
		cell = view.selected_cell
	if sim.grid.in_bounds(cell.x, cell.y):
		var info := sim.grid.get_cell_summary(cell.x, cell.y)
		_inspector_title.text = "坐标 (%d, %d) · %s" % [cell.x, cell.y, String(info["module_name"])]
		var lines: Array[String] = [
			"地块：%s" % String(info["terrain_name"]),
			"温度：%.1f℃ ｜ 光照：%d%% ｜ 湿度：%d%%" % [float(info["temperature"]), int(round(float(info["light"]))), int(round(float(info["humidity"])))],
		]
		if not String(info["module_desc"]).is_empty():
			lines.append(String(info["module_desc"]))
		if not String(info["crop_id"]).is_empty():
			var pct := int(round(float(info["crop_progress"]) * 100.0))
			var status := "可收获（左键点击）" if bool(info["crop_mature"]) else ("低温休眠，需增温!" if bool(info["crop_frozen"]) else "生长中 %d%%" % pct)
			lines.append("作物：%s · %s" % [String(info["crop_name"]), status])
		lines.append("操作：WASD/右键平移 · 滚轮缩放 · 1-6 建造 · X 拆除 · H 热力图")
		_inspector_body.text = "\n".join(lines)
	else:
		_inspector_title.text = "冰原温室站概览"
		_inspector_body.text = "点击或悬停温室格查看温度、光照与作物状态。\n1-6 选择模块建造，X 拆除，H 切换温度热力图，Space 暂停，C 切换种子，左键点击成熟作物收获。"
