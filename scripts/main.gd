extends Node2D

class StatsChart extends Control:
	var samples: Array = []

	func set_samples(arr: Array) -> void:
		samples = arr
		queue_redraw()

	func _draw() -> void:
		var w := maxf(size.x, 10.0)
		var h := maxf(size.y, 10.0)
		draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.04, 0.08, 0.13, 0.96), true)
		for gy in range(1, 4):
			var gy_y := h * float(gy) / 4.0
			draw_line(Vector2(0.0, gy_y), Vector2(w, gy_y), Color(0.26, 0.42, 0.56, 0.35), 1.0)
		for gx in range(1, 6):
			var gx_x := w * float(gx) / 6.0
			draw_line(Vector2(gx_x, 0.0), Vector2(gx_x, h), Color(0.26, 0.42, 0.56, 0.25), 1.0)
		var n := samples.size()
		if n < 2:
			return
		var max_net := 1.0
		var max_food := 1.0
		var max_fault := 1.0
		for sp in samples:
			if sp is Dictionary:
				max_net = maxf(max_net, absf(float(sp.get("net", 0.0))))
				max_food = maxf(max_food, float(sp.get("food", 0.0)))
				max_fault = maxf(max_fault, float(sp.get("faults", 0.0)))
		for i in range(1, n):
			if not (samples[i - 1] is Dictionary) or not (samples[i] is Dictionary):
				continue
			var a: Dictionary = samples[i - 1]
			var b: Dictionary = samples[i]
			var x0 := w * float(i - 1) / float(n - 1)
			var x1 := w * float(i) / float(n - 1)
			var y0 := h * 0.5 - (float(a.get("net", 0.0)) / max_net) * h * 0.40
			var y1 := h * 0.5 - (float(b.get("net", 0.0)) / max_net) * h * 0.40
			draw_line(Vector2(x0, y0), Vector2(x1, y1), Color(0.32, 0.90, 1.0), 2.0)
			var f0 := h - (float(a.get("food", 0.0)) / max_food) * h * 0.85
			var f1 := h - (float(b.get("food", 0.0)) / max_food) * h * 0.85
			draw_line(Vector2(x0, f0), Vector2(x1, f1), Color(0.42, 0.95, 0.62), 2.0)
			var q0 := h - (float(a.get("faults", 0.0)) / max_fault) * h * 0.85
			var q1 := h - (float(b.get("faults", 0.0)) / max_fault) * h * 0.85
			draw_line(Vector2(x0, q0), Vector2(x1, q1), Color(1.0, 0.60, 0.36), 2.0)

@onready var view: GreenhouseView = $GreenhouseView
@onready var camera: Camera2D = $Camera2D
@onready var hud_layer: CanvasLayer = $HudLayer

var config_loader: ConfigLoader
var sim: GreenhouseSimulation
var sfx: SfxPlayer
var _save_manager: SaveManager
var _achievement_manager: AchievementManager
var _achievement_popup: PanelContainer
var _achievement_popup_icon: TextureRect
var _achievement_popup_title: Label
var _achievement_popup_desc: Label
var _achievement_popup_queue: Array = []
var _achievement_popup_timer: float = 0.0
var _achievement_popup_id: String = ""
var _achievement_popup_name: String = ""
var _achievement_check_timer: float = 0.0
var _save_meta_cache: Dictionary = {"exists": false, "valid": false, "reason": ""}
var _save_loaded_on_start: bool = false
var _last_save_ok: bool = false
var _last_save_message: String = ""

var _panning: bool = false
var _pan_last_mouse: Vector2 = Vector2.ZERO
var _mouse_screen_pos: Vector2 = Vector2(-1000, -1000)
var _hovered_dock_id: String = ""
var _hovered_dock_control: Control = null
var _crew_collapsed: bool = false

var _ui_root: Control
var _top_panel: PanelContainer
var _bot_panel: PanelContainer
var _right_vbox: VBoxContainer

var _top_day_label: Label
var _slot_progress_bar: ProgressBar
var _top_power_label: Label
var _top_temp_label: Label
var _top_res_label: Label
var _top_comm_label: Label
var _top_fault_label: Label
var _comm_progress_bar: ProgressBar

var _btn_pause: Button
var _btn_1x: Button
var _btn_2x: Button
var _btn_schedule: Button
var _btn_heat: Button
var _btn_light: Button
var _btn_hum: Button
var _btn_co2: Button
var _btn_mute: Button
var _btn_save: Button
var _btn_load: Button
var _btn_crop: Button
var _tool_buttons: Dictionary = {}

var _inspector_title: Label
var _inspector_body: Label
var _inspector_status_label: Label
var _inspector_actions_row: HBoxContainer
var _inspector_repair_btn: Button
var _inspector_toggle_btn: Button
var _inspector_crop_btn: Button
var _inspector_kitchen_row: HBoxContainer
var _inspector_cook_btn: Button
var _inspector_cold_btn: Button

var _status_strip: PanelContainer
var _event_icon: TextureRect
var _event_label: Label
var _event_action_btn: Button
var _btn_peak_mode: Button
var _btn_cold_storage: Button
var _btn_quick_cook: Button

var _crew_toggle_btn: Button
var _crew_title_label: Label
var _crew_collapsed_summary: Label
var _crew_list_box: VBoxContainer
var _crew_cards: Array[Dictionary] = []

var _btn_scenario: Button
var _btn_tech: Button
var _btn_stats: Button
var _tech_panel: PanelContainer
var _tech_status_label: Label
var _tech_count_labels: Dictionary = {}
var _tech_buttons: Dictionary = {}
var _stats_panel: PanelContainer
var _stats_summary_label: Label
var _stats_history_label: Label
var _stats_chart: StatsChart
var _scenario_panel: PanelContainer
var _scenario_buttons: Array[Button] = []
var _difficulty_buttons: Array[Button] = []
var _decision_panel: PanelContainer
var _decision_title: Label
var _decision_desc: Label
var _decision_options_box: VBoxContainer
var _decision_hint: Label
var _decision_modal_id: String = ""

var _schedule_panel: PanelContainer
var _schedule_slot_lbl: Label
var _schedule_col_headers: Array[Label] = []
var _schedule_cells: Array = [] # [crew_idx][slot_idx] -> Button

var _legend_panel: PanelContainer
var _legend_title: Label
var _legend_stops_box: HBoxContainer

var _hover_card: PanelContainer
var _hover_card_title: Label
var _hover_card_body: Label
var _hover_card_status: Label
var _last_hover_info: Dictionary = {"visible": false, "blocked": false, "reason": ""}

var _pause_overlay: Control
var _pause_sub_label: Label

var _outcome_overlay: ColorRect
var _outcome_title: Label
var _outcome_body: Label
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_timer: float = 0.0
var _hud_refresh_timer: float = 0.0
var _frame_count: int = 0

# M4-1: master volume controls
var _volume_slider: HSlider
var _vol_label: Label
var _updating_volume_slider: bool = false

# M4-2: interactive 5-step tutorial
const TUTORIAL_PATH := "user://tundra_tutorial.json"
const TUTORIAL_VERSION := 1
const TUTORIAL_TOTAL := 5
const TUTORIAL_STEP_DEFS := [
	{
		"key": "heat",
		"name": "建热源",
		"title": "建造热源",
		"body": "按 3 选择加热器（或按 9 选择地源热泵），在温室内空地左键放置，为舱室提供热量。",
		"hint": "按 3 后在室内空地点击建造加热器",
	},
	{
		"key": "plant",
		"name": "种作物",
		"title": "种下作物",
		"body": "按 1 选择种植架并在室内空地建造（自动播种当前作物），或选中已有种植架按 V 切换品种。",
		"hint": "按 1 建造种植架，或选中种植架按 V 换种",
	},
	{
		"key": "speed",
		"name": "调速观察",
		"title": "调速观察",
		"body": "按底栏倍速按钮或 Space 调整时间倍速（1x/2x/暂停），观察作物生长与队员作业。",
		"hint": "点击 2x 加速或按 Space 暂停/恢复",
	},
	{
		"key": "harvest",
		"name": "收获",
		"title": "收获成熟作物",
		"body": "切回检视模式（Esc/0），左键点击带有金色脉冲框的成熟种植架，收获口粮与建材。",
		"hint": "成熟后左键点击种植架收获",
	},
	{
		"key": "comm",
		"name": "修通讯",
		"title": "修复通讯塔",
		"body": "确保有队员值守通讯班次（按 J 可调整排班），让通讯修复进度继续推进直至接通救援信号。",
		"hint": "让时间流逝，通讯修复进度推进即完成",
	},
]
var _tutorial_panel: PanelContainer
var _tutorial_title: Label
var _tutorial_steps_label: Label
var _tutorial_body: Label
var _tutorial_hint_label: Label
var _tutorial_open_btn: Button
var _tutorial_visible: bool = false
var _tutorial_step: int = 0
var _tutorial_status: String = "pending"
var _tutorial_comm_baseline: float = 0.0

# M4-3: stress / performance telemetry (real rendering FPS + memory)
var _stress_mode: bool = false
var _perf_overlay_visible: bool = false
var _perf_panel: PanelContainer
var _perf_label: Label
var _perf_elapsed: float = 0.0
var _perf_frames: int = 0
var _perf_sec_frames: int = 0
var _perf_sec_timer: float = 0.0
var _perf_min_fps_1s: float = 0.0
var _perf_max_fps_1s: float = 0.0
var _perf_avg_fps: float = 0.0
var _perf_last_fps: float = 0.0
var _perf_samples: Array = []
var _perf_last_sample: Dictionary = {}


func _ready() -> void:
	config_loader = ConfigLoader.new()
	var loaded := config_loader.load_all()
	if not loaded:
		push_error("配置加载失败: " + ", ".join(config_loader.load_errors))

	sim = GreenhouseSimulation.new()
	sim.setup(config_loader)
	_save_manager = SaveManager.new()
	_achievement_manager = AchievementManager.new()
	_achievement_manager.setup(config_loader)
	_achievement_manager.achievement_unlocked.connect(_on_achievement_unlocked)
	var query_has_scenario := false
	if OS.has_feature("web"):
		var qv: Variant = JavaScriptBridge.eval("(new URLSearchParams(window.location.search)).get('scenario') || ''", true)
		if typeof(qv) == TYPE_STRING and not String(qv).is_empty() and config_loader.scenarios.has(String(qv)):
			query_has_scenario = true
			sim.set_scenario(String(qv))
		var qm: Variant = JavaScriptBridge.eval("(new URLSearchParams(window.location.search)).get('mode') || ''", true)
		if typeof(qm) == TYPE_STRING and not String(qm).is_empty() and config_loader.difficulty_modes.has(String(qm)):
			query_has_scenario = true
			sim.set_difficulty_mode(String(qm))
		var qst: Variant = JavaScriptBridge.eval("(new URLSearchParams(window.location.search)).get('stress') || ''", true)
		if typeof(qst) == TYPE_STRING and (String(qst) == "1" or String(qst) == "true"):
			_stress_mode = true
	else:
		for arg in OS.get_cmdline_args():
			if arg == "--stress":
				_stress_mode = true
	if not query_has_scenario:
		var startup_load := _save_manager.load_game(sim)
		_save_loaded_on_start = bool(startup_load.get("ok", false))
		if _save_loaded_on_start:
			_last_save_ok = true
			var startup_kind := "日末自动" if String(startup_load.get("kind", "manual")) == "auto" else "手动"
			_last_save_message = "已恢复上次进度：第 %d 天（%s存档）" % [sim.day, startup_kind]
		elif _save_manager.has_save():
			var bad_meta := _save_manager.peek_meta()
			if not bool(bad_meta.get("valid", false)):
				_last_save_ok = false
				_last_save_message = "存档已损坏已忽略：%s" % String(bad_meta.get("reason", ""))
	_refresh_save_meta()
	sim.state_changed.connect(_on_sim_state_changed)
	sim.crew_morale_changed.connect(_on_crew_morale_changed)
	sim.harvest_happened.connect(_on_harvest_sfx)
	sim.day_changed.connect(_on_day_sfx)
	sim.module_faulted.connect(_on_module_faulted_sfx)
	sim.module_repaired.connect(_on_module_repaired_sfx)
	sim.event_forecasted.connect(_on_event_alert_sfx)
	sim.event_started.connect(_on_event_started_sfx)
	sim.event_resolved.connect(_on_event_resolved_sfx)
	sim.meal_cooked.connect(_on_meal_cooked_sfx)
	sim.food_spoiled.connect(_on_food_spoiled_sfx)
	sim.toast_message.connect(_show_toast)
	sim.outcome_changed.connect(_on_outcome_changed)
	sim.decision_offered.connect(_on_decision_offered_sfx)
	sim.scenario_changed.connect(_on_scenario_changed)

	sfx = SfxPlayer.new()
	add_child(sfx)
	_load_tutorial_state()

	view.setup(sim, _stress_mode)
	_center_camera()
	_build_hud()
	_perf_overlay_visible = _stress_mode
	_build_perf_overlay()
	_refresh_tutorial_ui()
	_select_tool("inspect")
	_refresh_hud()
	if not _last_save_message.is_empty():
		_show_toast(_last_save_message, not _last_save_ok)
	_publish_web_state()


func _center_camera() -> void:
	var map_w := float(sim.grid.width * sim.grid.tile_size)
	var map_h := float(sim.grid.height * sim.grid.tile_size)
	camera.position = Vector2(map_w * 0.5 + 88.0, map_h * 0.5 + 16.0)
	camera.zoom = Vector2(0.76, 0.76)


func _process(delta: float) -> void:
	_frame_count += 1
	_tick_perf(delta)
	_handle_camera_keys(delta)
	sim.step(delta)
	_hud_refresh_timer += delta
	if _hud_refresh_timer >= 0.12:
		_hud_refresh_timer = 0.0
		_refresh_hud()
		_publish_web_state()
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false
	_achievement_check_timer += delta
	if _achievement_check_timer >= 0.5:
		_achievement_check_timer = 0.0
		_check_achievements()
	if _achievement_popup_timer > 0.0:
		_achievement_popup_timer -= delta
		if _achievement_popup_timer <= 0.0:
			_advance_achievement_popup()
	_check_tutorial_progress()


func _check_achievements() -> Array[Dictionary]:
	if _achievement_manager == null or sim == null:
		var empty: Array[Dictionary] = []
		return empty
	var newly := _achievement_manager.evaluate(sim)
	if newly.size() > 0:
		_refresh_hud()
		_publish_web_state()
	return newly


func _on_achievement_unlocked(id: String, name: String, desc: String) -> void:
	_achievement_popup_queue.append({"id": id, "name": name, "desc": desc})
	if _achievement_popup_timer <= 0.0:
		_advance_achievement_popup()


func _advance_achievement_popup() -> void:
	if _achievement_popup == null:
		return
	if _achievement_popup_queue.is_empty():
		_achievement_popup_timer = 0.0
		_achievement_popup_id = ""
		_achievement_popup_name = ""
		_achievement_popup.visible = false
		_publish_web_state()
		return
	var item: Dictionary = _achievement_popup_queue.pop_front()
	_achievement_popup_id = String(item.get("id", ""))
	_achievement_popup_name = String(item.get("name", ""))
	_achievement_popup_title.text = "成就达成 · %s" % _achievement_popup_name
	_achievement_popup_desc.text = String(item.get("desc", ""))
	if _achievement_popup_icon != null and _achievement_manager != null:
		var def: Dictionary = _achievement_manager.defs_by_id.get(_achievement_popup_id, {})
		var ic_path := String(def.get("icon", ""))
		if not ic_path.is_empty() and ResourceLoader.exists(ic_path):
			_achievement_popup_icon.texture = load(ic_path)
	_achievement_popup.visible = true
	_achievement_popup_timer = 3.2
	if sfx != null:
		sfx.play("harvest")
	_refresh_hud()
	_publish_web_state()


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


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_screen_pos = (event as InputEventMouseMotion).position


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
		_refresh_hover_card()
		_publish_web_state()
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
					sfx.play("select")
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
		if sim.has_pending_decision():
			var pick_idx := -1
			if ke.keycode == KEY_1 or ke.keycode == KEY_KP_1:
				pick_idx = 0
			elif ke.keycode == KEY_2 or ke.keycode == KEY_KP_2:
				pick_idx = 1
			elif ke.keycode == KEY_3 or ke.keycode == KEY_KP_3:
				pick_idx = 2
			if pick_idx >= 0:
				_choose_decision(pick_idx)
				get_viewport().set_input_as_handled()
				return
		if _tech_panel != null and _tech_panel.visible:
			if ke.keycode >= KEY_1 and ke.keycode <= KEY_4:
				_unlock_next_in_branch(ke.keycode - KEY_1)
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_KP_1 or ke.keycode == KEY_KP_2 or ke.keycode == KEY_KP_3 or ke.keycode == KEY_KP_4:
				_unlock_next_in_branch(ke.keycode - KEY_KP_1)
				get_viewport().set_input_as_handled()
				return
			if ke.keycode == KEY_Y or ke.keycode == KEY_ESCAPE:
				toggle_tech_panel()
				get_viewport().set_input_as_handled()
				return
			get_viewport().set_input_as_handled()
			return
		if _stats_panel != null and _stats_panel.visible:
			if ke.keycode == KEY_P or ke.keycode == KEY_ESCAPE:
				toggle_stats_panel()
				get_viewport().set_input_as_handled()
				return
			get_viewport().set_input_as_handled()
			return
		if _scenario_panel != null and _scenario_panel.visible:
			var sc_pick := -1
			if ke.keycode == KEY_1 or ke.keycode == KEY_KP_1:
				sc_pick = 0
			elif ke.keycode == KEY_2 or ke.keycode == KEY_KP_2:
				sc_pick = 1
			elif ke.keycode == KEY_3 or ke.keycode == KEY_KP_3:
				sc_pick = 2
			if sc_pick >= 0:
				_select_scenario_by_index(sc_pick)
				get_viewport().set_input_as_handled()
				return
			var dm_pick := -1
			if ke.keycode == KEY_4 or ke.keycode == KEY_KP_4:
				dm_pick = 0
			elif ke.keycode == KEY_5 or ke.keycode == KEY_KP_5:
				dm_pick = 1
			elif ke.keycode == KEY_6 or ke.keycode == KEY_KP_6:
				dm_pick = 2
			if dm_pick >= 0:
				_select_difficulty_by_index(dm_pick)
				get_viewport().set_input_as_handled()
				return
			if ke.keycode != KEY_N and ke.keycode != KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				return
		match ke.keycode:
			KEY_SPACE:
				sim.toggle_pause()
				sfx.play("toggle")
				_notify_tutorial_action("speed", "")
				_refresh_hud()
				_publish_web_state()
				get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				if _tech_panel != null and _tech_panel.visible:
					toggle_tech_panel()
				elif _stats_panel != null and _stats_panel.visible:
					toggle_stats_panel()
				elif _scenario_panel != null and _scenario_panel.visible:
					toggle_scenario_panel()
				elif _schedule_panel != null and _schedule_panel.visible:
					toggle_schedule_panel()
				else:
					_select_tool("inspect")
					sfx.play("select")
					_publish_web_state()
			KEY_N:
				toggle_scenario_panel()
				get_viewport().set_input_as_handled()
			KEY_Y:
				toggle_tech_panel()
				get_viewport().set_input_as_handled()
			KEY_P:
				toggle_stats_panel()
				get_viewport().set_input_as_handled()
			KEY_0:
				_select_tool("inspect")
				sfx.play("select")
				_publish_web_state()
			KEY_1:
				_select_tool("planter")
				sfx.play("select")
				_publish_web_state()
			KEY_2:
				_select_tool("grow_lamp")
				sfx.play("select")
				_publish_web_state()
			KEY_3:
				_select_tool("heater")
				sfx.play("select")
				_publish_web_state()
			KEY_4:
				_select_tool("dehumidifier")
				sfx.play("select")
				_publish_web_state()
			KEY_5:
				_select_tool("battery")
				sfx.play("select")
				_publish_web_state()
			KEY_6:
				_select_tool("rest_pod")
				sfx.play("select")
				_publish_web_state()
			KEY_7:
				_select_tool("water_recycler")
				sfx.play("select")
				_publish_web_state()
			KEY_8:
				_select_tool("co2_generator")
				sfx.play("select")
				_publish_web_state()
			KEY_9:
				_select_tool("heat_pump")
				sfx.play("select")
				_publish_web_state()
			KEY_Q:
				_select_tool("thermal_wall")
				sfx.play("select")
				_publish_web_state()
			KEY_X:
				_select_tool("demolish")
				sfx.play("select")
				_publish_web_state()
			KEY_H:
				toggle_overlay(GreenhouseView.OVERLAY_THERMAL)
			KEY_L:
				toggle_overlay(GreenhouseView.OVERLAY_LIGHT)
			KEY_U:
				toggle_overlay(GreenhouseView.OVERLAY_HUMIDITY)
			KEY_O:
				toggle_overlay(GreenhouseView.OVERLAY_CO2)
			KEY_J:
				toggle_schedule_panel()
			KEY_F:
				_repair_selected_module()
			KEY_E:
				_toggle_selected_module()
			KEY_V:
				_cycle_selected_planter_crop()
			KEY_G:
				_trigger_emergency_action()
			KEY_K:
				_trigger_manual_cook()
			KEY_T:
				_toggle_cold_storage_action()
			KEY_B:
				_cycle_peak_heating_action()
			KEY_TAB:
				toggle_crew_collapsed()
				get_viewport().set_input_as_handled()
			KEY_C:
				var cid := sim.cycle_selected_crop()
				var cname := String(config_loader.get_crop(cid).get("name", cid))
				_show_toast("默认作物切换为：%s" % cname, false)
				sfx.play("click")
				_refresh_hud()
				_publish_web_state()
			KEY_Z:
				manual_save()
				get_viewport().set_input_as_handled()
			KEY_F9:
				manual_load()
				get_viewport().set_input_as_handled()
			KEY_M:
				_toggle_mute()
			KEY_MINUS:
				_change_volume_step(-10)
				get_viewport().set_input_as_handled()
			KEY_KP_SUBTRACT:
				_change_volume_step(-10)
				get_viewport().set_input_as_handled()
			KEY_EQUAL:
				_change_volume_step(10)
				get_viewport().set_input_as_handled()
			KEY_PLUS:
				_change_volume_step(10)
				get_viewport().set_input_as_handled()
			KEY_KP_ADD:
				_change_volume_step(10)
				get_viewport().set_input_as_handled()
			KEY_I:
				_tutorial_toggle_key()
				get_viewport().set_input_as_handled()
			KEY_F3:
				toggle_perf_overlay()
				get_viewport().set_input_as_handled()
			KEY_R:
				_reset_run()
				_show_toast("温室站已重置至第 1 天", false)
				sfx.play("click")
				_refresh_hud()
				_publish_web_state()


func _zoom_camera(factor: float) -> void:
	var z := clampf(camera.zoom.x * factor, 0.55, 1.75)
	camera.zoom = Vector2(z, z)


func _on_grid_left_click(cell: Vector2i) -> void:
	if not sim.grid.in_bounds(cell.x, cell.y):
		return
	var was_selected := (view.selected_cell == cell)
	view.selected_cell = cell
	if view.active_tool == "inspect":
		var info := sim.grid.get_cell_summary(cell.x, cell.y)
		if bool(info.get("faulted", false)) and was_selected:
			var rres := sim.try_repair_module(cell.x, cell.y, false)
			if not bool(rres.get("ok", false)):
				sfx.play("error")
		elif bool(info.get("crop_mature", false)):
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
		var build_ok := bool(res.get("ok", false))
		sfx.play("build" if build_ok else "error")
		if build_ok:
			_notify_tutorial_action("build", view.active_tool)
	_refresh_hud()
	_publish_web_state()


func _select_tool(tool_id: String) -> void:
	view.active_tool = tool_id
	for tid in _tool_buttons:
		var btn: Button = _tool_buttons[tid]
		btn.button_pressed = (tid == tool_id)
	_refresh_hud()


func toggle_overlay(mode: String) -> String:
	var new_mode := view.toggle_overlay_mode(mode)
	match new_mode:
		GreenhouseView.OVERLAY_THERMAL:
			_show_toast("图层切换：温度热力层（快捷键 H）", false)
		GreenhouseView.OVERLAY_LIGHT:
			_show_toast("图层切换：光照分布层（快捷键 L）", false)
		GreenhouseView.OVERLAY_HUMIDITY:
			_show_toast("图层切换：空气湿度层（快捷键 U）", false)
		GreenhouseView.OVERLAY_CO2:
			_show_toast("图层切换：二氧化碳层（快捷键 O）", false)
		_:
			_show_toast("图层切换：常规视图", false)
	sfx.play("toggle")
	_refresh_hud()
	_publish_web_state()
	return new_mode


func toggle_schedule_panel() -> bool:
	if _schedule_panel == null:
		return false
	_schedule_panel.visible = not _schedule_panel.visible
	sfx.play("toggle")
	_refresh_hud()
	_publish_web_state()
	return _schedule_panel.visible


func _repair_selected_module() -> void:
	var cell := view.selected_cell
	if not sim.grid.in_bounds(cell.x, cell.y):
		cell = view.hover_cell
	if not sim.grid.in_bounds(cell.x, cell.y):
		return
	var res := sim.try_repair_module(cell.x, cell.y, false)
	if not bool(res.get("ok", false)):
		sfx.play("error")
	_refresh_hud()
	_publish_web_state()


func _toggle_selected_module() -> void:
	var cell := view.selected_cell
	if not sim.grid.in_bounds(cell.x, cell.y):
		cell = view.hover_cell
	if not sim.grid.in_bounds(cell.x, cell.y):
		return
	var res := sim.toggle_module_enabled(cell.x, cell.y)
	sfx.play("toggle" if bool(res.get("ok", false)) else "error")
	_refresh_hud()
	_publish_web_state()


func _cycle_selected_planter_crop() -> void:
	var cell := view.selected_cell
	if not sim.grid.in_bounds(cell.x, cell.y):
		cell = view.hover_cell
	if not sim.grid.in_bounds(cell.x, cell.y):
		return
	var res := sim.cycle_planter_crop(cell.x, cell.y)
	var crop_ok := bool(res.get("ok", false))
	sfx.play("click" if crop_ok else "error")
	if crop_ok:
		_notify_tutorial_action("plant", "")
	_refresh_hud()
	_publish_web_state()


func _trigger_emergency_action() -> void:
	var res := sim.try_emergency_response()
	sfx.play("repair" if bool(res.get("ok", false)) else "error")
	_refresh_hud()
	_publish_web_state()


func _trigger_manual_cook() -> void:
	var res := sim.try_cook_hot_meal(false)
	if not bool(res.get("ok", false)):
		sfx.play("error")
	_refresh_hud()
	_publish_web_state()


func _toggle_cold_storage_action() -> void:
	var res := sim.toggle_cold_storage()
	sfx.play("toggle" if bool(res.get("ok", false)) else "error")
	_refresh_hud()
	_publish_web_state()


func _cycle_peak_heating_action() -> void:
	sim.cycle_peak_heating_mode()
	sfx.play("toggle")
	_refresh_hud()
	_publish_web_state()


func toggle_crew_collapsed() -> bool:
	_crew_collapsed = not _crew_collapsed
	sfx.play("toggle")
	_refresh_hud()
	_publish_web_state()
	return _crew_collapsed


func _change_sim_speed(value: float) -> void:
	if sim == null:
		return
	sim.set_speed(value)
	sfx.play("toggle")
	_notify_tutorial_action("speed", "")
	_refresh_hud()
	_publish_web_state()


func _on_volume_slider_changed(v: float) -> void:
	if _updating_volume_slider or sfx == null:
		return
	sfx.set_volume_percent(int(round(v)))
	_sync_volume_ui()
	_publish_web_state()


func _sync_volume_ui() -> void:
	if sfx == null:
		return
	var pct := sfx.get_volume_percent()
	_updating_volume_slider = true
	if _volume_slider != null:
		_volume_slider.value = pct
		_volume_slider.tooltip_text = "主音量 %d%%（快捷键 - / = 调节，M 静音）" % pct
	if _vol_label != null:
		_vol_label.text = "%d%%" % pct
	_updating_volume_slider = false


func _change_volume_step(delta_pct: int) -> void:
	if sfx == null:
		return
	var pct := clampi(sfx.get_volume_percent() + delta_pct, 0, 100)
	sfx.set_volume_percent(pct)
	_sync_volume_ui()
	_show_toast("主音量：%d%%%s" % [pct, "（已静音）" if sfx.muted else ""], false)
	if not sfx.muted:
		sfx.play("toggle")
	_publish_web_state()


func _load_tutorial_state() -> void:
	_tutorial_status = "pending"
	_tutorial_step = 0
	if FileAccess.file_exists(TUTORIAL_PATH):
		var f := FileAccess.open(TUTORIAL_PATH, FileAccess.READ)
		if f != null:
			var raw := f.get_as_text()
			f.close()
			var parsed: Variant = JSON.parse_string(raw)
			if parsed is Dictionary and int((parsed as Dictionary).get("version", 0)) == TUTORIAL_VERSION:
				var d := parsed as Dictionary
				var st := String(d.get("status", "pending"))
				if st == "pending" or st == "skipped" or st == "completed":
					_tutorial_status = st
				_tutorial_step = clampi(int(d.get("step", 0)), 0, TUTORIAL_TOTAL - 1)
	_tutorial_visible = (_tutorial_status == "pending")
	_tutorial_comm_baseline = sim.comm_repair_pct if sim != null else 0.0


func _save_tutorial_state() -> bool:
	var f := FileAccess.open(TUTORIAL_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({
		"version": TUTORIAL_VERSION,
		"status": _tutorial_status,
		"step": _tutorial_step,
	}))
	f.close()
	return true


func _build_tutorial_ui() -> void:
	_tutorial_open_btn = _make_action_btn("引导[I]", "res://assets/icons/ico_info.png", false, func(): _tutorial_toggle_key(), 78)
	_tutorial_open_btn.anchor_left = 0.0
	_tutorial_open_btn.anchor_top = 0.0
	_tutorial_open_btn.offset_left = 10
	_tutorial_open_btn.offset_top = 106
	_tutorial_open_btn.offset_right = 88
	_tutorial_open_btn.offset_bottom = 132
	_tutorial_open_btn.custom_minimum_size = Vector2(78, 24)
	_tutorial_open_btn.z_index = 60
	_tutorial_open_btn.tooltip_text = "新手引导：点击或按 I 跳过/重看 5 步交互引导"
	_ui_root.add_child(_tutorial_open_btn)

	_tutorial_panel = PanelContainer.new()
	_tutorial_panel.anchor_left = 0.0
	_tutorial_panel.anchor_right = 0.0
	_tutorial_panel.anchor_top = 1.0
	_tutorial_panel.anchor_bottom = 1.0
	_tutorial_panel.offset_left = 10
	_tutorial_panel.offset_right = 366
	_tutorial_panel.offset_top = -312
	_tutorial_panel.offset_bottom = -96
	_tutorial_panel.z_index = 58
	_tutorial_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.12, 0.20, 0.95), Color(0.42, 0.84, 0.98, 0.92), 9, 12, 9))
	_tutorial_panel.visible = false
	_ui_root.add_child(_tutorial_panel)

	var tvbox := VBoxContainer.new()
	tvbox.add_theme_constant_override("separation", 5)
	_tutorial_panel.add_child(tvbox)

	_tutorial_title = Label.new()
	_tutorial_title.add_theme_font_size_override("font_size", 14)
	_tutorial_title.add_theme_color_override("font_color", Color(0.62, 0.92, 1.0))
	tvbox.add_child(_tutorial_title)

	_tutorial_steps_label = Label.new()
	_tutorial_steps_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_steps_label.add_theme_font_size_override("font_size", 11)
	_tutorial_steps_label.add_theme_color_override("font_color", Color(0.80, 0.90, 0.98))
	tvbox.add_child(_tutorial_steps_label)

	_tutorial_body = Label.new()
	_tutorial_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_body.add_theme_font_size_override("font_size", 12)
	_tutorial_body.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	tvbox.add_child(_tutorial_body)

	_tutorial_hint_label = Label.new()
	_tutorial_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_hint_label.add_theme_font_size_override("font_size", 11)
	_tutorial_hint_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.46))
	tvbox.add_child(_tutorial_hint_label)

	var tbtn_row := HBoxContainer.new()
	tbtn_row.add_theme_constant_override("separation", 6)
	tbtn_row.alignment = BoxContainer.ALIGNMENT_END
	tvbox.add_child(tbtn_row)

	var tbtn_skip := _make_action_btn("跳过", "", false, func(): tutorial_skip(), 62)
	tbtn_skip.custom_minimum_size = Vector2(62, 24)
	tbtn_row.add_child(tbtn_skip)
	var tbtn_replay := _make_action_btn("重看", "", false, func(): tutorial_replay(), 62)
	tbtn_replay.custom_minimum_size = Vector2(62, 24)
	tbtn_row.add_child(tbtn_replay)


func _refresh_tutorial_ui() -> void:
	if _tutorial_panel == null:
		return
	var is_active := (_tutorial_status == "pending") and _tutorial_visible
	_tutorial_panel.visible = is_active
	if _tutorial_open_btn != null:
		_tutorial_open_btn.text = "收起[I]" if is_active else "引导[I]"
	if not is_active:
		return
	var def: Dictionary = TUTORIAL_STEP_DEFS[_tutorial_step]
	var steps_text := ""
	for i in range(TUTORIAL_STEP_DEFS.size()):
		var mark := "·"
		if i < _tutorial_step:
			mark = "★"
		elif i == _tutorial_step:
			mark = "▶"
		if i > 0:
			steps_text += " "
		steps_text += "%s%d.%s" % [mark, i + 1, String((TUTORIAL_STEP_DEFS[i] as Dictionary).get("name", ""))]
	_tutorial_title.text = "新手引导 · 第 %d/%d 步 · %s" % [_tutorial_step + 1, TUTORIAL_TOTAL, String(def.get("title", ""))]
	_tutorial_steps_label.text = steps_text
	_tutorial_body.text = String(def.get("body", ""))
	_tutorial_hint_label.text = "提示：%s" % String(def.get("hint", ""))


func _notify_tutorial_action(kind: String, payload: String = "") -> void:
	if _tutorial_status != "pending" or not _tutorial_visible:
		return
	var key := String((TUTORIAL_STEP_DEFS[_tutorial_step] as Dictionary).get("key", ""))
	var matched := false
	match key:
		"heat":
			matched = kind == "build" and (payload == "heater" or payload == "heat_pump")
		"plant":
			matched = kind == "plant" or (kind == "build" and payload == "planter")
		"speed":
			matched = kind == "speed"
		"harvest":
			matched = kind == "harvest"
	if matched:
		_complete_tutorial_step()


func _complete_tutorial_step() -> void:
	if _tutorial_step >= TUTORIAL_TOTAL - 1:
		_tutorial_status = "completed"
		_tutorial_visible = false
		_save_tutorial_state()
		_refresh_tutorial_ui()
		_show_toast("新手引导完成！按 I 或「引导」可随时重看", false)
		sfx.play("repair")
		_publish_web_state()
		return
	var done_num := _tutorial_step + 1
	_tutorial_step += 1
	var next_def: Dictionary = TUTORIAL_STEP_DEFS[_tutorial_step]
	if String(next_def.get("key", "")) == "comm" and sim != null:
		_tutorial_comm_baseline = sim.comm_repair_pct
	_save_tutorial_state()
	_refresh_tutorial_ui()
	_show_toast("引导第 %d/5 步完成，下一步：%s" % [done_num, String(next_def.get("title", ""))], false)
	sfx.play("click")
	_publish_web_state()


func _check_tutorial_progress() -> void:
	if _tutorial_status != "pending" or not _tutorial_visible or sim == null:
		return
	var key := String((TUTORIAL_STEP_DEFS[_tutorial_step] as Dictionary).get("key", ""))
	if key == "comm" and sim.comm_repair_pct >= minf(100.0, _tutorial_comm_baseline + 0.1):
		_complete_tutorial_step()


func tutorial_skip() -> void:
	_tutorial_status = "skipped"
	_tutorial_visible = false
	_save_tutorial_state()
	_refresh_tutorial_ui()
	_show_toast("已跳过新手引导，按 I 或「引导」按钮可重看", false)
	sfx.play("click")
	_publish_web_state()


func tutorial_replay() -> void:
	_tutorial_status = "pending"
	_tutorial_step = 0
	_tutorial_visible = true
	if sim != null:
		_tutorial_comm_baseline = sim.comm_repair_pct
	_save_tutorial_state()
	_refresh_tutorial_ui()
	_show_toast("新手引导已重新开始（1/5）", false)
	sfx.play("click")
	_publish_web_state()


func _tutorial_toggle_key() -> void:
	if _tutorial_status == "pending" and _tutorial_visible:
		tutorial_skip()
	else:
		tutorial_replay()


func _toggle_mute() -> void:
	var m := sfx.toggle_mute()
	if not m:
		sfx.play("toggle")
	if _btn_mute != null:
		_btn_mute.text = "静音" if m else "音效"
		var ic := "res://assets/icons/ico_audio_off.png" if m else "res://assets/icons/ico_audio_on.png"
		if ResourceLoader.exists(ic):
			_btn_mute.icon = load(ic)
	_show_toast("音频状态：%s" % ("已静音" if m else "音效开启"), false)
	_publish_web_state()


func _focus_crew(crew_idx: int) -> void:
	if sim == null or crew_idx < 0 or crew_idx >= sim.crew_agents.size():
		return
	var ag: Dictionary = sim.crew_agents[crew_idx]
	var pos: Vector2 = ag["pos"]
	camera.position = pos + Vector2(64.0, 0.0)
	_clamp_camera()
	view.selected_cell = sim.grid.world_to_cell(pos)
	sfx.play("click")
	_refresh_hud()


func _on_sim_state_changed() -> void:
	pass


func _on_harvest_sfx(_cell: Vector2i, _crop_name: String, _food_gain: int, _mat_gain: int) -> void:
	sfx.play("harvest")
	_notify_tutorial_action("harvest", "")


func _on_crew_morale_changed(_idx: int, _name: String, new_state: String) -> void:
	if new_state == "breakdown":
		sfx.play("error")
	elif new_state == "encouraged":
		sfx.play("harvest")
	else:
		sfx.play("click")
	_refresh_hud()


func _on_day_sfx(new_day: int) -> void:
	sfx.play("day")
	_auto_save_day_end(new_day)
	if not _last_save_message.is_empty():
		_show_toast(_last_save_message, not _last_save_ok)


func _on_module_faulted_sfx(_cell: Vector2i, _module_name: String, _fault_label: String) -> void:
	sfx.play("fault")


func _on_module_repaired_sfx(_cell: Vector2i, _module_name: String) -> void:
	sfx.play("repair")


func _on_event_alert_sfx(_event_id: String, _title: String, _countdown: float) -> void:
	sfx.play("alert")


func _on_event_started_sfx(_event_id: String, _title: String, _desc: String) -> void:
	if _event_id == "polar_storm":
		sfx.play("storm")
	else:
		sfx.play("fault")


func _on_event_resolved_sfx(_event_id: String, _title: String, _mitigated: bool) -> void:
	sfx.play("day")


func _on_meal_cooked_sfx(_hot_meals_total: int, _raw_used: int) -> void:
	sfx.play("cook")


func _on_food_spoiled_sfx(_crop_name: String, _amount: int) -> void:
	sfx.play("error")


func _on_decision_offered_sfx(_event_id: String, _title: String, _desc: String, _options: Array) -> void:
	sfx.play("alert")


func _on_scenario_changed(_scenario_id: String, _scenario_name: String) -> void:
	_refresh_scenario_panel()
	_refresh_hud()


func toggle_tech_panel() -> bool:
	if _tech_panel == null:
		return false
	_tech_panel.visible = not _tech_panel.visible
	if _tech_panel.visible:
		if _scenario_panel != null:
			_scenario_panel.visible = false
		if _stats_panel != null:
			_stats_panel.visible = false
	sfx.play("toggle")
	_refresh_hud()
	_publish_web_state()
	return _tech_panel.visible


func toggle_stats_panel() -> bool:
	if _stats_panel == null:
		return false
	_stats_panel.visible = not _stats_panel.visible
	if _stats_panel.visible:
		if _scenario_panel != null:
			_scenario_panel.visible = false
		if _tech_panel != null:
			_tech_panel.visible = false
	sfx.play("toggle")
	_refresh_hud()
	_publish_web_state()
	return _stats_panel.visible


func _unlock_tech_action(tech_id: String) -> void:
	var res := sim.unlock_tech(tech_id)
	sfx.play("click" if bool(res.get("ok", false)) else "error")
	_refresh_hud()
	_publish_web_state()


func _unlock_next_in_branch(branch_idx: int) -> void:
	if branch_idx < 0 or branch_idx >= config_loader.tech_branch_order.size():
		return
	var bid := config_loader.tech_branch_order[branch_idx]
	for tid in config_loader.get_branch_techs(bid):
		if sim.is_tech_unlocked(tid):
			continue
		if bool(sim.can_unlock_tech(tid).get("ok", false)):
			_unlock_tech_action(tid)
		else:
			sfx.play("error")
			_show_toast("无法解锁：%s" % String(sim.can_unlock_tech(tid).get("reason", "")), true)
		return
	sfx.play("error")
	_show_toast("%s 分支已全部解锁" % String(config_loader.get_branch_name(bid)), false)


func toggle_scenario_panel() -> bool:
	if _scenario_panel == null:
		return false
	_scenario_panel.visible = not _scenario_panel.visible
	sfx.play("toggle")
	_refresh_hud()
	_publish_web_state()
	return _scenario_panel.visible


func _select_scenario_by_index(idx: int) -> void:
	if idx < 0 or idx >= config_loader.scenario_order.size():
		return
	select_scenario(config_loader.scenario_order[idx])


func select_scenario(scenario_id: String) -> bool:
	if not config_loader.scenarios.has(scenario_id):
		sfx.play("error")
		return false
	var ok := sim.set_scenario(scenario_id)
	if not ok:
		sfx.play("error")
		return false
	if _save_manager != null:
		_save_manager.clear_save()
		_refresh_save_meta()
	view.selected_cell = Vector2i(-1, -1)
	view.hover_cell = Vector2i(-1, -1)
	_select_tool("inspect")
	_center_camera()
	_clamp_camera()
	if _scenario_panel != null:
		_scenario_panel.visible = false
	if _schedule_panel != null:
		_schedule_panel.visible = false
	_decision_modal_id = ""
	sfx.play("click")
	_refresh_scenario_panel()
	_refresh_hud()
	_publish_web_state()
	return true


func _select_difficulty_by_index(idx: int) -> void:
	if idx < 0 or idx >= config_loader.difficulty_order.size():
		return
	select_difficulty_mode(config_loader.difficulty_order[idx])


func select_difficulty_mode(mode_id: String) -> bool:
	if not config_loader.difficulty_modes.has(mode_id):
		sfx.play("error")
		return false
	var ok := sim.set_difficulty_mode(mode_id)
	if not ok:
		sfx.play("error")
		return false
	if _save_manager != null:
		_save_manager.clear_save()
		_refresh_save_meta()
	view.selected_cell = Vector2i(-1, -1)
	view.hover_cell = Vector2i(-1, -1)
	_select_tool("inspect")
	_center_camera()
	_clamp_camera()
	_decision_modal_id = ""
	sfx.play("click")
	_refresh_scenario_panel()
	_refresh_hud()
	_publish_web_state()
	return true


func _choose_decision(option_index: int) -> void:
	var res := sim.choose_decision_option(option_index)
	sfx.play("click" if bool(res.get("ok", false)) else "error")
	_refresh_hud()
	_publish_web_state()


func _refresh_scenario_panel() -> void:
	if _scenario_panel == null:
		return
	for i in range(_scenario_buttons.size()):
		if i >= config_loader.scenario_order.size():
			continue
		var sid := config_loader.scenario_order[i]
		var sc := config_loader.get_scenario(sid)
		var active := (sid == sim.current_scenario_id)
		var mark := "▶ " if active else "  "
		var sc_name := String(sc.get("name", sid))
		var btn := _scenario_buttons[i]
		btn.text = "%s[%d] %s · %d天 · %s\n%s" % [
			mark, i + 1, sc_name, int(sc.get("days", 30)), String(sc.get("difficulty", "标准")),
			String(sc.get("desc", ""))
		]
		btn.disabled = false
	for i in range(_difficulty_buttons.size()):
		if i >= config_loader.difficulty_order.size():
			continue
		var did := config_loader.difficulty_order[i]
		var dm := config_loader.get_difficulty_mode(did)
		var dm_active := (did == sim.difficulty_mode)
		var dm_mark := "▶ " if dm_active else "  "
		var dm_limit := "无尽" if bool(dm.get("endless", false)) else "有期限"
		_difficulty_buttons[i].text = "%s[%d] %s · %s
%s" % [
			dm_mark, i + 4, String(dm.get("name", did)), dm_limit, String(dm.get("desc", ""))
		]


func _on_outcome_changed(outcome: String, reason: String) -> void:
	if _outcome_overlay == null:
		return
	if outcome == "playing":
		_outcome_overlay.visible = false
		return
	_outcome_overlay.visible = true
	if _pause_overlay != null:
		_pause_overlay.visible = false
	if _schedule_panel != null:
		_schedule_panel.visible = false
	if outcome == "victory":
		_outcome_title.text = "求救信号已接通 · 生存胜利"
		_outcome_title.add_theme_color_override("font_color", Color(0.45, 0.96, 0.62))
		sfx.play("victory")
	else:
		_outcome_title.text = "冰原温室站失联 · 本局失败"
		_outcome_title.add_theme_color_override("font_color", Color(1.0, 0.45, 0.40))
		sfx.play("defeat")
	_outcome_body.text = "%s\n\n存活天数：第 %d/%d 天 ｜ 幸存队员：%d/4\n通讯进度：%.0f%% ｜ 累计收获：%d 次 ｜ 检修：%d 次" % [
		reason, sim.day, sim.target_days, sim.alive_crew_count, sim.comm_repair_pct, sim.total_harvested, sim.total_repairs
	]
	_publish_web_state()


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


func _refresh_save_meta() -> void:
	if _save_manager == null:
		_save_meta_cache = {"exists": false, "valid": false, "reason": ""}
		return
	_save_meta_cache = _save_manager.peek_meta()


func _reset_run() -> void:
	if _save_manager != null:
		_save_manager.clear_save()
		_refresh_save_meta()
	sim.reset()


func manual_save() -> Dictionary:
	if _save_manager == null:
		return {"ok": false, "reason": "存档管理器未就绪"}
	var res := _save_manager.save_game(sim, "manual")
	_refresh_save_meta()
	_last_save_ok = bool(res.get("ok", false))
	if _last_save_ok:
		_last_save_message = "手动存档完成：第 %d 天" % sim.day
	else:
		_last_save_message = "存档失败：%s" % String(res.get("reason", ""))
	_show_toast(_last_save_message, not _last_save_ok)
	if sfx != null:
		sfx.play("click" if _last_save_ok else "error")
	_refresh_hud()
	_publish_web_state()
	return res


func manual_load() -> Dictionary:
	if _save_manager == null:
		return {"ok": false, "reason": "存档管理器未就绪"}
	var res := _save_manager.load_game(sim)
	_refresh_save_meta()
	_last_save_ok = bool(res.get("ok", false))
	if _last_save_ok:
		var kind_lbl := "日末自动" if String(res.get("kind", "manual")) == "auto" else "手动"
		_last_save_message = "已读档：第 %d 天（%s存档）" % [sim.day, kind_lbl]
		view.selected_cell = Vector2i(-1, -1)
		view.hover_cell = Vector2i(-1, -1)
		_select_tool("inspect")
		_center_camera()
		_clamp_camera()
		_decision_modal_id = ""
		if sfx != null:
			sfx.play("click")
		_refresh_scenario_panel()
		_show_toast(_last_save_message, false)
		_refresh_hud()
	else:
		_last_save_message = "读档失败：%s" % String(res.get("reason", ""))
		if sfx != null:
			sfx.play("error")
		_show_toast(_last_save_message, true)
	_publish_web_state()
	return res


func _auto_save_day_end(new_day: int) -> void:
	if _save_manager == null or sim == null or sim.game_outcome != "playing":
		return
	var res := _save_manager.save_game(sim, "auto")
	_refresh_save_meta()
	_last_save_ok = bool(res.get("ok", false))
	if _last_save_ok:
		_last_save_message = "第 %d 天日末自动存档完成" % new_day
	else:
		_last_save_message = "自动存档失败：%s" % String(res.get("reason", ""))


func _make_panel_style(bg: Color, border: Color, radius: int = 8, pad_h: int = 10, pad_v: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


func _make_bar_style(col: Color, radius: int = 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	return sb


func _style_button(btn: Button, accent: Color = Color(0.36, 0.78, 0.98, 0.85), pad_h: int = 8, pad_v: int = 4) -> void:
	btn.add_theme_stylebox_override("normal", _make_panel_style(Color(0.10, 0.16, 0.24, 0.92), Color(0.28, 0.44, 0.60, 0.75), 6, pad_h, pad_v))
	btn.add_theme_stylebox_override("hover", _make_panel_style(Color(0.15, 0.24, 0.36, 0.96), accent, 6, pad_h, pad_v))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(Color(0.16, 0.34, 0.48, 0.98), Color(0.98, 0.86, 0.35, 1.0), 6, pad_h, pad_v))
	btn.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.62))
	btn.add_theme_font_size_override("font_size", 12)
	btn.focus_mode = Control.FOCUS_NONE


func _duty_color(duty_id: String) -> Color:
	match duty_id:
		"farm":
			return Color(0.22, 0.62, 0.36)
		"cook":
			return Color(0.76, 0.46, 0.18)
		"repair":
			return Color(0.22, 0.50, 0.78)
		"comm":
			return Color(0.50, 0.38, 0.78)
		_:
			return Color(0.28, 0.42, 0.52)


func _build_hud() -> void:
	_ui_root = Control.new()
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(_ui_root)

	# --- 1. TOP TELEMETRY BAR ---
	_top_panel = PanelContainer.new()
	_top_panel.anchor_left = 0.0
	_top_panel.anchor_right = 1.0
	_top_panel.anchor_top = 0.0
	_top_panel.offset_left = 10
	_top_panel.offset_right = -10
	_top_panel.offset_top = 8
	_top_panel.offset_bottom = 58
	_top_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.93), Color(0.30, 0.56, 0.76, 0.82), 8, 8, 5))
	_ui_root.add_child(_top_panel)

	var top_hbox := HBoxContainer.new()
	top_hbox.add_theme_constant_override("separation", 7)
	top_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_panel.add_child(top_hbox)

	var brand := Label.new()
	brand.text = "冰原暖房"
	brand.add_theme_font_size_override("font_size", 15)
	brand.add_theme_color_override("font_color", Color(0.58, 0.90, 1.0))
	top_hbox.add_child(brand)

	# Day + slot progress bar
	var day_vbox := VBoxContainer.new()
	day_vbox.add_theme_constant_override("separation", 2)
	day_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_day_label = _make_stat_label(Color(0.96, 0.94, 0.76))
	day_vbox.add_child(_top_day_label)
	_slot_progress_bar = ProgressBar.new()
	_slot_progress_bar.min_value = 0.0
	_slot_progress_bar.max_value = 100.0
	_slot_progress_bar.show_percentage = false
	_slot_progress_bar.custom_minimum_size = Vector2(124, 4)
	_slot_progress_bar.add_theme_stylebox_override("background", _make_bar_style(Color(0.12, 0.18, 0.26, 0.95), 2))
	_slot_progress_bar.add_theme_stylebox_override("fill", _make_bar_style(Color(0.94, 0.86, 0.44, 0.95), 2))
	day_vbox.add_child(_slot_progress_bar)
	top_hbox.add_child(day_vbox)

	# Power with icon
	var pwr_box := HBoxContainer.new()
	pwr_box.add_theme_constant_override("separation", 3)
	pwr_box.alignment = BoxContainer.ALIGNMENT_CENTER
	var pwr_ico := _make_icon_rect("res://assets/icons/ico_power.png", 15, Color(0.52, 0.92, 1.0))
	pwr_ico.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pwr_box.add_child(pwr_ico)
	_top_power_label = _make_stat_label(Color(0.52, 0.92, 1.0))
	pwr_box.add_child(_top_power_label)
	top_hbox.add_child(pwr_box)

	_top_temp_label = _make_stat_label(Color(1.0, 0.76, 0.44))
	top_hbox.add_child(_top_temp_label)

	_top_res_label = _make_stat_label(Color(0.60, 0.96, 0.68))
	top_hbox.add_child(_top_res_label)

	_top_fault_label = _make_stat_label(Color(1.0, 0.42, 0.36))
	_top_fault_label.visible = false
	top_hbox.add_child(_top_fault_label)

	# Comm progress block with icon + progress bar
	var comm_box := HBoxContainer.new()
	comm_box.add_theme_constant_override("separation", 4)
	comm_box.alignment = BoxContainer.ALIGNMENT_CENTER
	var sig_ico := _make_icon_rect("res://assets/icons/ico_signal.png", 15, Color(0.84, 0.78, 1.0))
	sig_ico.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	comm_box.add_child(sig_ico)
	var comm_vbox := VBoxContainer.new()
	comm_vbox.add_theme_constant_override("separation", 2)
	comm_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_comm_label = _make_stat_label(Color(0.84, 0.78, 1.0))
	comm_vbox.add_child(_top_comm_label)
	_comm_progress_bar = ProgressBar.new()
	_comm_progress_bar.min_value = 0.0
	_comm_progress_bar.max_value = 100.0
	_comm_progress_bar.show_percentage = false
	_comm_progress_bar.custom_minimum_size = Vector2(78, 5)
	_comm_progress_bar.add_theme_stylebox_override("background", _make_bar_style(Color(0.12, 0.16, 0.28, 0.95), 2))
	_comm_progress_bar.add_theme_stylebox_override("fill", _make_bar_style(Color(0.62, 0.74, 1.0, 0.98), 2))
	comm_vbox.add_child(_comm_progress_bar)
	comm_box.add_child(comm_vbox)
	top_hbox.add_child(comm_box)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_hbox.add_child(spacer)

	_btn_schedule = _make_action_btn("排班[J]", "res://assets/icons/ico_schedule.png", true, func(): toggle_schedule_panel(), 74)
	_btn_schedule.tooltip_text = "打开/关闭 4 名队员分时排班表（快捷键 J）"
	_btn_heat = _make_action_btn("热[H]", "", true, func(): toggle_overlay(GreenhouseView.OVERLAY_THERMAL), 46)
	_btn_light = _make_action_btn("光[L]", "", true, func(): toggle_overlay(GreenhouseView.OVERLAY_LIGHT), 46)
	_btn_hum = _make_action_btn("湿[U]", "", true, func(): toggle_overlay(GreenhouseView.OVERLAY_HUMIDITY), 46)
	_btn_co2 = _make_action_btn("碳[O]", "", true, func(): toggle_overlay(GreenhouseView.OVERLAY_CO2), 46)
	_btn_heat.tooltip_text = "切换温度热力层（快捷键 H）"
	_btn_light.tooltip_text = "切换光照分布层（快捷键 L）"
	_btn_hum.tooltip_text = "切换空气湿度层（快捷键 U）"
	_btn_co2.tooltip_text = "切换二氧化碳浓度层（快捷键 O）"
	_btn_mute = _make_action_btn("音效", "res://assets/icons/ico_audio_on.png", false, func(): _toggle_mute(), 60)
	_btn_save = _make_action_btn("存", "", false, func(): manual_save(), 30)
	_btn_save.tooltip_text = "手动存档到 user://（快捷键 Z）"
	_btn_load = _make_action_btn("读", "", false, func(): manual_load(), 30)
	_btn_load.tooltip_text = "读取存档（快捷键 F9）"
	var vol_box := HBoxContainer.new()
	vol_box.add_theme_constant_override("separation", 2)
	vol_box.tooltip_text = "主音量（快捷键 - / = 调节，M 静音，刷新后保持）"
	var vol_lbl := Label.new()
	vol_lbl.text = "音量"
	vol_lbl.add_theme_font_size_override("font_size", 11)
	vol_lbl.add_theme_color_override("font_color", Color(0.74, 0.88, 1.0))
	vol_box.add_child(vol_lbl)
	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 5.0
	_volume_slider.value = sfx.get_volume_percent() if sfx != null else 80
	_volume_slider.custom_minimum_size = Vector2(64, 16)
	_volume_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_volume_slider.tooltip_text = "主音量 %d%%（快捷键 - / = 调节，M 静音）" % (sfx.get_volume_percent() if sfx != null else 80)
	_volume_slider.value_changed.connect(func(v: float): _on_volume_slider_changed(v))
	vol_box.add_child(_volume_slider)
	_vol_label = Label.new()
	_vol_label.text = "%d%%" % (sfx.get_volume_percent() if sfx != null else 80)
	_vol_label.custom_minimum_size = Vector2(30, 0)
	_vol_label.add_theme_font_size_override("font_size", 11)
	_vol_label.add_theme_color_override("font_color", Color(0.74, 0.88, 1.0))
	vol_box.add_child(_vol_label)
	# volume controls live in the status strip below to keep the top bar from overflowing

	var btn_reset := _make_action_btn("重置", "res://assets/icons/ico_return.png", false, func():
		_reset_run()
		_show_toast("温室站已重置至第 1 天", false)
		sfx.play("click")
		_refresh_hud()
		_publish_web_state()
	, 60)
	for b in [_btn_schedule, _btn_heat, _btn_light, _btn_hum, _btn_co2, _btn_mute, _btn_save, _btn_load, btn_reset]:
		top_hbox.add_child(b)

	# --- 2. RIGHT SIDE STACK (INSPECTOR + COLLAPSIBLE CREW PANEL) ---
	_right_vbox = VBoxContainer.new()
	_right_vbox.anchor_left = 1.0
	_right_vbox.anchor_right = 1.0
	_right_vbox.anchor_top = 0.0
	_right_vbox.offset_left = -268
	_right_vbox.offset_right = -10
	_right_vbox.offset_top = 66
	_right_vbox.offset_bottom = 626
	_right_vbox.add_theme_constant_override("separation", 8)
	_right_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_right_vbox)

	# Inspector Panel
	var insp_panel := PanelContainer.new()
	insp_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.91), Color(0.30, 0.54, 0.74, 0.80)))
	_right_vbox.add_child(insp_panel)

	var insp_vbox := VBoxContainer.new()
	insp_vbox.add_theme_constant_override("separation", 4)
	insp_panel.add_child(insp_vbox)

	_inspector_title = Label.new()
	_inspector_title.text = "温室格检视"
	_inspector_title.add_theme_font_size_override("font_size", 14)
	_inspector_title.add_theme_color_override("font_color", Color(0.66, 0.90, 1.0))
	insp_vbox.add_child(_inspector_title)

	_inspector_body = Label.new()
	_inspector_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_body.add_theme_font_size_override("font_size", 12)
	_inspector_body.add_theme_color_override("font_color", Color(0.86, 0.92, 0.98))
	insp_vbox.add_child(_inspector_body)

	_inspector_status_label = Label.new()
	_inspector_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_status_label.add_theme_font_size_override("font_size", 12)
	_inspector_status_label.visible = false
	insp_vbox.add_child(_inspector_status_label)

	_inspector_actions_row = HBoxContainer.new()
	_inspector_actions_row.add_theme_constant_override("separation", 5)
	_inspector_actions_row.visible = false
	insp_vbox.add_child(_inspector_actions_row)

	_inspector_repair_btn = _make_action_btn("检修[F]", "res://assets/icons/ico_wrench.png", false, func(): _repair_selected_module(), 110)
	_inspector_repair_btn.custom_minimum_size = Vector2(114, 26)
	_inspector_repair_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_actions_row.add_child(_inspector_repair_btn)

	_inspector_toggle_btn = _make_action_btn("停机[E]", "res://assets/icons/ico_gear.png", false, func(): _toggle_selected_module(), 84)
	_inspector_toggle_btn.custom_minimum_size = Vector2(88, 26)
	_inspector_actions_row.add_child(_inspector_toggle_btn)

	_inspector_crop_btn = _make_action_btn("切换本架作物 [V]", "res://assets/icons/ico_wrench.png", false, func(): _cycle_selected_planter_crop(), 160)
	_inspector_crop_btn.custom_minimum_size = Vector2(160, 25)
	_inspector_crop_btn.visible = false
	insp_vbox.add_child(_inspector_crop_btn)

	_inspector_kitchen_row = HBoxContainer.new()
	_inspector_kitchen_row.add_theme_constant_override("separation", 5)
	_inspector_kitchen_row.visible = false
	insp_vbox.add_child(_inspector_kitchen_row)

	_inspector_cook_btn = _make_action_btn("烹热餐[K]", "res://assets/icons/ico_check.png", false, func(): _trigger_manual_cook(), 102)
	_inspector_cook_btn.custom_minimum_size = Vector2(102, 26)
	_inspector_cook_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_kitchen_row.add_child(_inspector_cook_btn)

	_inspector_cold_btn = _make_action_btn("冷储[T]", "res://assets/icons/ico_power.png", true, func(): _toggle_cold_storage_action(), 92)
	_inspector_cold_btn.custom_minimum_size = Vector2(92, 26)
	_inspector_kitchen_row.add_child(_inspector_cold_btn)

	# --- 1B. CLIMATE / EVENT / SUPPLY QUICK STATUS STRIP (TOP-LEFT BELOW TOP BAR) ---
	_status_strip = PanelContainer.new()
	_status_strip.anchor_left = 0.0
	_status_strip.anchor_top = 0.0
	_status_strip.offset_left = 10
	_status_strip.offset_right = 1000
	_status_strip.offset_top = 64
	_status_strip.offset_bottom = 100
	_status_strip.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.90), Color(0.30, 0.56, 0.76, 0.76), 7, 8, 4))
	_ui_root.add_child(_status_strip)

	var strip_hbox := HBoxContainer.new()
	strip_hbox.add_theme_constant_override("separation", 6)
	strip_hbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	_status_strip.add_child(strip_hbox)

	_event_icon = _make_icon_rect("res://assets/icons/ico_alert.png", 16, Color(0.62, 0.88, 1.0))
	_event_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	strip_hbox.add_child(_event_icon)

	_event_label = _make_stat_label(Color(0.84, 0.93, 1.0))
	_event_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip_hbox.add_child(_event_label)

	_event_action_btn = _make_action_btn("应急[G]", "res://assets/icons/ico_warning.png", false, func(): _trigger_emergency_action(), 118)
	_event_action_btn.custom_minimum_size = Vector2(118, 26)
	_event_action_btn.visible = false
	strip_hbox.add_child(_event_action_btn)

	strip_hbox.add_child(VSeparator.new())

	_btn_peak_mode = _make_action_btn("渡峰:智能[B]", "res://assets/icons/ico_power.png", false, func(): _cycle_peak_heating_action(), 108)
	_btn_peak_mode.custom_minimum_size = Vector2(108, 26)
	_btn_peak_mode.tooltip_text = "切换加热器与储能夜间协同渡峰策略（快捷键 B）"
	strip_hbox.add_child(_btn_peak_mode)

	_btn_cold_storage = _make_action_btn("冷储:关[T]", "", true, func(): _toggle_cold_storage_action(), 82)
	_btn_cold_storage.custom_minimum_size = Vector2(82, 26)
	_btn_cold_storage.tooltip_text = "开关储粮冷柜（+2W，降温 10℃ 显著延缓生鲜腐败，快捷键 T）"
	strip_hbox.add_child(_btn_cold_storage)

	_btn_quick_cook = _make_action_btn("烹餐[K]", "", false, func(): _trigger_manual_cook(), 68)
	_btn_quick_cook.custom_minimum_size = Vector2(68, 26)
	_btn_quick_cook.tooltip_text = "灶台消耗 2 份生鲜烹制 1 份热餐（快捷键 K）"
	strip_hbox.add_child(_btn_quick_cook)
	strip_hbox.add_child(VSeparator.new())
	strip_hbox.add_child(vol_box)

	_btn_scenario = _make_action_btn("场景[N]", "res://assets/icons/ico_grid.png", false, func(): toggle_scenario_panel(), 96)
	_btn_scenario.custom_minimum_size = Vector2(96, 26)
	_btn_scenario.tooltip_text = "打开极地场景菜单，切换标准站/寒潮前哨/深冬科研站（快捷键 N）"
	strip_hbox.add_child(_btn_scenario)

	_btn_tech = _make_action_btn("科技[Y]", "res://assets/icons/ico_gear.png", true, func(): toggle_tech_panel(), 76)
	_btn_tech.custom_minimum_size = Vector2(76, 26)
	_btn_tech.tooltip_text = "打开能源/农艺/环控/通讯 4 分支科技升级树（快捷键 Y）"
	strip_hbox.add_child(_btn_tech)

	_btn_stats = _make_action_btn("统计[P]", "res://assets/icons/ico_grid.png", true, func(): toggle_stats_panel(), 76)
	_btn_stats.custom_minimum_size = Vector2(76, 26)
	_btn_stats.tooltip_text = "打开运营统计与趋势面板（快捷键 P）"
	strip_hbox.add_child(_btn_stats)

	# Collapsible Crew Panel
	var crew_panel := PanelContainer.new()
	crew_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.91), Color(0.30, 0.54, 0.74, 0.80)))
	_right_vbox.add_child(crew_panel)

	var crew_vbox := VBoxContainer.new()
	crew_vbox.add_theme_constant_override("separation", 5)
	crew_panel.add_child(crew_vbox)

	var crew_hdr_row := HBoxContainer.new()
	crew_hdr_row.add_theme_constant_override("separation", 5)
	crew_vbox.add_child(crew_hdr_row)

	crew_hdr_row.add_child(_make_icon_rect("res://assets/icons/ico_crew.png", 16, Color(0.66, 0.90, 1.0)))

	_crew_title_label = Label.new()
	_crew_title_label.text = "队员排班 (4/4)"
	_crew_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_crew_title_label.add_theme_font_size_override("font_size", 13)
	_crew_title_label.add_theme_color_override("font_color", Color(0.66, 0.90, 1.0))
	crew_hdr_row.add_child(_crew_title_label)

	var crew_sched_btn := _make_action_btn("排班", "res://assets/icons/ico_schedule.png", false, func(): toggle_schedule_panel(), 54)
	crew_sched_btn.custom_minimum_size = Vector2(54, 24)
	crew_hdr_row.add_child(crew_sched_btn)

	_crew_toggle_btn = _make_action_btn("收起", "res://assets/icons/ico_arrow_up.png", false, func(): toggle_crew_collapsed(), 58)
	_crew_toggle_btn.custom_minimum_size = Vector2(58, 24)
	_crew_toggle_btn.tooltip_text = "折叠或展开队员状态详情（快捷键 Tab）"
	crew_hdr_row.add_child(_crew_toggle_btn)

	_crew_collapsed_summary = Label.new()
	_crew_collapsed_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_crew_collapsed_summary.add_theme_font_size_override("font_size", 12)
	_crew_collapsed_summary.add_theme_color_override("font_color", Color(0.86, 0.94, 1.0))
	_crew_collapsed_summary.visible = false
	crew_vbox.add_child(_crew_collapsed_summary)

	_crew_list_box = VBoxContainer.new()
	_crew_list_box.add_theme_constant_override("separation", 5)
	crew_vbox.add_child(_crew_list_box)

	_crew_cards.clear()
	for i in range(4):
		var cdef: Dictionary = config_loader.crew_defs[i] if i < config_loader.crew_defs.size() else {}
		var card := _build_crew_card(i, cdef)
		_crew_list_box.add_child(card["panel"])
		_crew_cards.append(card)

	# --- 2B. CREW SHIFT SCHEDULE PANEL (M1-4, toggled with J) ---
	_build_schedule_panel()

	# --- 2C. SCENARIO MENU (M2-4, toggled with N) & DECISION EVENT MODAL (M2-3) ---
	_build_scenario_panel()
	_build_decision_panel()
	_build_tech_panel()
	_build_stats_panel()

	# --- 3. OVERLAY LEGEND BAR (BOTTOM-LEFT) ---
	_legend_panel = PanelContainer.new()
	_legend_panel.anchor_left = 0.0
	_legend_panel.anchor_top = 1.0
	_legend_panel.anchor_bottom = 1.0
	_legend_panel.offset_left = 10
	_legend_panel.offset_right = 460
	_legend_panel.offset_top = -128
	_legend_panel.offset_bottom = -92
	_legend_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.92), Color(0.45, 0.78, 0.98, 0.85), 6, 10, 4))
	_legend_panel.visible = false
	_ui_root.add_child(_legend_panel)

	var leg_hbox := HBoxContainer.new()
	leg_hbox.add_theme_constant_override("separation", 8)
	_legend_panel.add_child(leg_hbox)

	_legend_title = Label.new()
	_legend_title.add_theme_font_size_override("font_size", 12)
	_legend_title.add_theme_color_override("font_color", Color(0.95, 0.96, 1.0))
	leg_hbox.add_child(_legend_title)

	_legend_stops_box = HBoxContainer.new()
	_legend_stops_box.add_theme_constant_override("separation", 8)
	_legend_stops_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leg_hbox.add_child(_legend_stops_box)

	var close_leg := _make_action_btn("关", "", false, func(): toggle_overlay(view.overlay_mode), 34)
	close_leg.custom_minimum_size = Vector2(34, 22)
	leg_hbox.add_child(close_leg)

	# --- 4. PAUSE OVERLAY MASK ---
	_pause_overlay = Control.new()
	_pause_overlay.anchor_left = 0.0
	_pause_overlay.anchor_right = 1.0
	_pause_overlay.anchor_top = 0.0
	_pause_overlay.anchor_bottom = 1.0
	_pause_overlay.offset_top = 60
	_pause_overlay.offset_bottom = -88
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.visible = false
	_ui_root.add_child(_pause_overlay)

	var pause_veil := ColorRect.new()
	pause_veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_veil.color = Color(0.02, 0.06, 0.12, 0.36)
	pause_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_overlay.add_child(pause_veil)

	var pause_frame := Panel.new()
	pause_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pframe_sb := StyleBoxFlat.new()
	pframe_sb.bg_color = Color(0, 0, 0, 0)
	pframe_sb.border_color = Color(0.98, 0.84, 0.36, 0.65)
	pframe_sb.set_border_width_all(3)
	pause_frame.add_theme_stylebox_override("panel", pframe_sb)
	_pause_overlay.add_child(pause_frame)

	var pause_card := PanelContainer.new()
	pause_card.anchor_left = 0.5
	pause_card.anchor_right = 0.5
	pause_card.anchor_top = 0.5
	pause_card.anchor_bottom = 0.5
	pause_card.offset_left = -210
	pause_card.offset_right = 120
	pause_card.offset_top = -78
	pause_card.offset_bottom = 78
	pause_card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.12, 0.20, 0.96), Color(0.98, 0.84, 0.36, 0.92), 10, 16, 12))
	_pause_overlay.add_child(pause_card)

	var pvbox := VBoxContainer.new()
	pvbox.add_theme_constant_override("separation", 8)
	pvbox.alignment = BoxContainer.ALIGNMENT_CENTER
	pause_card.add_child(pvbox)

	var ptitle := Label.new()
	ptitle.text = "模拟已暂停"
	ptitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ptitle.add_theme_font_size_override("font_size", 20)
	ptitle.add_theme_color_override("font_color", Color(1.0, 0.90, 0.44))
	pvbox.add_child(ptitle)

	_pause_sub_label = Label.new()
	_pause_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pause_sub_label.add_theme_font_size_override("font_size", 12)
	_pause_sub_label.add_theme_color_override("font_color", Color(0.86, 0.93, 1.0))
	pvbox.add_child(_pause_sub_label)

	var pbtn_row := HBoxContainer.new()
	pbtn_row.add_theme_constant_override("separation", 8)
	pbtn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pvbox.add_child(pbtn_row)

	var btn_resume := _make_action_btn("继续 [Space]", "res://assets/icons/ico_play.png", false, func():
		_change_sim_speed(1.0)
	, 118)
	var btn_fast := _make_action_btn("2x 加速", "res://assets/icons/ico_fast.png", false, func():
		_change_sim_speed(2.0)
	, 88)
	var btn_p_reset := _make_action_btn("重置", "res://assets/icons/ico_return.png", false, func():
		_reset_run()
		sfx.play("click")
		_refresh_hud()
		_publish_web_state()
	, 66)
	for pb in [btn_resume, btn_fast, btn_p_reset]:
		pbtn_row.add_child(pb)

	# --- 5. OUTCOME MODAL OVERLAY ---
	_outcome_overlay = ColorRect.new()
	_outcome_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_outcome_overlay.color = Color(0.02, 0.05, 0.09, 0.76)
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
		_reset_run()
		sfx.play("click")
		_refresh_hud()
		_publish_web_state()
	)
	mvbox.add_child(restart_btn)

	# --- 6. TOAST BANNER ---
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.offset_left = -240
	_toast_panel.offset_right = 240
	_toast_panel.offset_top = 106
	_toast_panel.offset_bottom = 140
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_ui_root.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 13)
	_toast_label.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	_toast_panel.add_child(_toast_label)

	# --- 6B. ACHIEVEMENT UNLOCK POPUP (M3-3) ---
	_achievement_popup = PanelContainer.new()
	_achievement_popup.anchor_left = 0.5
	_achievement_popup.anchor_right = 0.5
	_achievement_popup.anchor_top = 1.0
	_achievement_popup.anchor_bottom = 1.0
	_achievement_popup.offset_left = -230
	_achievement_popup.offset_right = 230
	_achievement_popup.offset_top = -138
	_achievement_popup.offset_bottom = -94
	_achievement_popup.z_index = 70
	_achievement_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_achievement_popup.add_theme_stylebox_override("panel", _make_panel_style(Color(0.14, 0.12, 0.05, 0.96), Color(0.98, 0.84, 0.36, 0.95), 9, 12, 6))
	_achievement_popup.visible = false
	_ui_root.add_child(_achievement_popup)

	var ach_hbox := HBoxContainer.new()
	ach_hbox.add_theme_constant_override("separation", 8)
	ach_hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_achievement_popup.add_child(ach_hbox)

	_achievement_popup_icon = _make_icon_rect("res://assets/icons/ico_check.png", 26, Color(1.0, 0.90, 0.48))
	_achievement_popup_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ach_hbox.add_child(_achievement_popup_icon)

	var ach_vbox := VBoxContainer.new()
	ach_vbox.add_theme_constant_override("separation", 1)
	ach_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ach_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ach_hbox.add_child(ach_vbox)

	_achievement_popup_title = Label.new()
	_achievement_popup_title.text = "成就达成"
	_achievement_popup_title.add_theme_font_size_override("font_size", 14)
	_achievement_popup_title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.48))
	_achievement_popup_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ach_vbox.add_child(_achievement_popup_title)

	_achievement_popup_desc = Label.new()
	_achievement_popup_desc.text = ""
	_achievement_popup_desc.add_theme_font_size_override("font_size", 11)
	_achievement_popup_desc.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	_achievement_popup_desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ach_vbox.add_child(_achievement_popup_desc)

	# --- 7. BOTTOM BUILD & SPEED DOCK ---
	_bot_panel = PanelContainer.new()
	_bot_panel.anchor_left = 0.0
	_bot_panel.anchor_right = 1.0
	_bot_panel.anchor_top = 1.0
	_bot_panel.anchor_bottom = 1.0
	_bot_panel.offset_left = 10
	_bot_panel.offset_right = -10
	_bot_panel.offset_top = -84
	_bot_panel.offset_bottom = -8
	_bot_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.94), Color(0.30, 0.56, 0.76, 0.82), 8, 8, 6))
	_ui_root.add_child(_bot_panel)

	var bot_hbox := HBoxContainer.new()
	bot_hbox.add_theme_constant_override("separation", 4)
	_bot_panel.add_child(bot_hbox)

	var inspect_btn := _make_tool_btn("inspect", "检视\n[Esc]", "res://assets/icons/ico_info.png", 68)
	bot_hbox.add_child(inspect_btn)

	for mid in config_loader.buildable_ids:
		var mod := config_loader.get_module(mid)
		var hk := String(mod.get("hotkey", ""))
		var cost := int(mod.get("cost", 0))
		var p_use := int(round(float(mod.get("power_use", 0.0))))
		var card_txt := "%d材·%dW" % [cost, p_use]
		if p_use <= 0:
			card_txt = "%d材·0W" % cost
		if float(mod.get("battery_cap", 0.0)) > 0.0:
			card_txt = "%d材·+%dWh" % [cost, int(mod.get("battery_cap", 0))]
		var label_txt := "%s[%s]\n%s" % [String(mod.get("short_name", mod.get("name", mid))), hk, card_txt]
		var btn := _make_tool_btn(mid, label_txt, String(mod.get("sprite", "")), 80)
		btn.add_theme_font_size_override("font_size", 11)
		bot_hbox.add_child(btn)

	var demo_btn := _make_tool_btn("demolish", "拆除[X]\n返还75%", "res://assets/icons/ico_trash.png", 72)
	demo_btn.add_theme_font_size_override("font_size", 11)
	bot_hbox.add_child(demo_btn)

	bot_hbox.add_child(VSeparator.new())

	_btn_crop = Button.new()
	_btn_crop.custom_minimum_size = Vector2(92, 56)
	_style_button(_btn_crop, Color(0.42, 0.94, 0.58, 0.9))
	_btn_crop.pressed.connect(func():
		var cid := sim.cycle_selected_crop()
		var cname := String(config_loader.get_crop(cid).get("name", cid))
		_show_toast("默认作物切换为：%s" % cname, false)
		sfx.play("click")
		_refresh_hud()
		_publish_web_state()
	)
	_bind_dock_hover(_btn_crop, "crop_selector")
	bot_hbox.add_child(_btn_crop)

	var bot_spacer := Control.new()
	bot_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot_hbox.add_child(bot_spacer)

	bot_hbox.add_child(VSeparator.new())

	# Speed control group inside bottom dock
	var spd_vbox := VBoxContainer.new()
	spd_vbox.add_theme_constant_override("separation", 3)
	spd_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	var spd_lbl := Label.new()
	spd_lbl.text = "时间倍速 [Space]"
	spd_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	spd_lbl.add_theme_font_size_override("font_size", 11)
	spd_lbl.add_theme_color_override("font_color", Color(0.72, 0.86, 0.98))
	spd_vbox.add_child(spd_lbl)

	var spd_row := HBoxContainer.new()
	spd_row.add_theme_constant_override("separation", 4)
	_btn_pause = _make_action_btn("停", "res://assets/icons/ico_pause.png", true, func():
		_change_sim_speed(0.0)
	, 54)
	_btn_1x = _make_action_btn("1x", "res://assets/icons/ico_play.png", true, func():
		_change_sim_speed(1.0)
	, 54)
	_btn_2x = _make_action_btn("2x", "res://assets/icons/ico_fast.png", true, func():
		_change_sim_speed(2.0)
	, 54)
	for sb_btn in [_btn_pause, _btn_1x, _btn_2x]:
		sb_btn.custom_minimum_size = Vector2(44, 34)
		spd_row.add_child(sb_btn)
	spd_vbox.add_child(spd_row)
	bot_hbox.add_child(spd_vbox)

	# --- 8. FLOATING HOVER COST / BLOCK REASON TOOLTIP CARD ---
	_hover_card = PanelContainer.new()
	_hover_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_card.z_index = 40
	_hover_card.custom_minimum_size = Vector2(236, 0)
	_hover_card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.10, 0.17, 0.96), Color(0.45, 0.82, 0.98, 0.90), 8, 10, 7))
	_hover_card.visible = false
	_ui_root.add_child(_hover_card)

	var hvbox := VBoxContainer.new()
	hvbox.add_theme_constant_override("separation", 3)
	hvbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_card.add_child(hvbox)

	_hover_card_title = Label.new()
	_hover_card_title.add_theme_font_size_override("font_size", 13)
	_hover_card_title.add_theme_color_override("font_color", Color(0.72, 0.92, 1.0))
	hvbox.add_child(_hover_card_title)

	_hover_card_body = Label.new()
	_hover_card_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hover_card_body.custom_minimum_size = Vector2(216, 0)
	_hover_card_body.add_theme_font_size_override("font_size", 11)
	_hover_card_body.add_theme_color_override("font_color", Color(0.86, 0.93, 0.98))
	hvbox.add_child(_hover_card_body)

	_hover_card_status = Label.new()
	_hover_card_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hover_card_status.custom_minimum_size = Vector2(216, 0)
	_hover_card_status.add_theme_font_size_override("font_size", 12)
	hvbox.add_child(_hover_card_status)

	_build_tutorial_ui()


func _build_schedule_panel() -> void:
	_schedule_panel = PanelContainer.new()
	_schedule_panel.anchor_left = 0.5
	_schedule_panel.anchor_right = 0.5
	_schedule_panel.anchor_top = 0.5
	_schedule_panel.anchor_bottom = 0.5
	_schedule_panel.offset_left = -360
	_schedule_panel.offset_right = 240
	_schedule_panel.offset_top = -175
	_schedule_panel.offset_bottom = 170
	_schedule_panel.z_index = 30
	_schedule_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.10, 0.17, 0.97), Color(0.45, 0.82, 0.98, 0.92), 10, 14, 10))
	_schedule_panel.visible = false
	_ui_root.add_child(_schedule_panel)

	var svbox := VBoxContainer.new()
	svbox.add_theme_constant_override("separation", 8)
	_schedule_panel.add_child(svbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	svbox.add_child(hdr)

	hdr.add_child(_make_icon_rect("res://assets/icons/ico_schedule.png", 18, Color(0.58, 0.90, 1.0)))
	var title := Label.new()
	title.text = "队员分时排班系统 [J]"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.68, 0.92, 1.0))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)

	_schedule_slot_lbl = Label.new()
	_schedule_slot_lbl.text = "当前时段：清晨"
	_schedule_slot_lbl.add_theme_font_size_override("font_size", 12)
	_schedule_slot_lbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.44))
	hdr.add_child(_schedule_slot_lbl)

	var close_btn := _make_action_btn("关闭 [J]", "", false, func(): toggle_schedule_panel(), 70)
	close_btn.custom_minimum_size = Vector2(70, 26)
	hdr.add_child(close_btn)

	var grid_box := GridContainer.new()
	grid_box.columns = 5
	grid_box.add_theme_constant_override("h_separation", 8)
	grid_box.add_theme_constant_override("v_separation", 8)
	svbox.add_child(grid_box)

	var h0 := Label.new()
	h0.text = "队员 / 专长"
	h0.custom_minimum_size = Vector2(150, 24)
	h0.add_theme_font_size_override("font_size", 12)
	h0.add_theme_color_override("font_color", Color(0.76, 0.88, 0.98))
	grid_box.add_child(h0)

	_schedule_col_headers.clear()
	var slot_titles := ["清晨", "白昼", "黄昏", "寒夜"]
	for s_i in range(4):
		var sh := Label.new()
		sh.text = slot_titles[s_i]
		sh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sh.custom_minimum_size = Vector2(96, 24)
		sh.add_theme_font_size_override("font_size", 13)
		sh.add_theme_color_override("font_color", Color(0.84, 0.92, 1.0))
		grid_box.add_child(sh)
		_schedule_col_headers.append(sh)

	_schedule_cells.clear()
	for c_i in range(config_loader.crew_defs.size()):
		var cdef: Dictionary = config_loader.crew_defs[c_i]
		var name_box := HBoxContainer.new()
		name_box.add_theme_constant_override("separation", 6)
		name_box.custom_minimum_size = Vector2(150, 38)
		name_box.add_child(_make_icon_rect(String(cdef.get("sprite", "")), 22, Color.WHITE))
		var spec_id := String(cdef.get("specialty", "farm"))
		var nlbl := Label.new()
		nlbl.text = "%s\n专长:%s" % [String(cdef.get("name", "队员")), sim.get_duty_label(spec_id)]
		nlbl.add_theme_font_size_override("font_size", 11)
		nlbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
		name_box.add_child(nlbl)
		grid_box.add_child(name_box)

		var row_btns: Array[Button] = []
		for s_i in range(4):
			var cell_btn := Button.new()
			cell_btn.custom_minimum_size = Vector2(96, 36)
			cell_btn.focus_mode = Control.FOCUS_NONE
			var ci := c_i
			var si := s_i
			cell_btn.pressed.connect(func():
				var new_d := sim.cycle_crew_schedule(ci, si)
				var nm := String(sim.crew_agents[ci].get("name", "队员"))
				_show_toast("%s · %s 班次改为：%s" % [nm, slot_titles[si], sim.get_duty_label(new_d)], false)
				sfx.play("click")
				_refresh_hud()
				_publish_web_state()
			)
			grid_box.add_child(cell_btn)
			row_btns.append(cell_btn)
		_schedule_cells.append(row_btns)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	svbox.add_child(footer)

	var hint := Label.new()
	hint.text = "点击班次切换（农耕/炊事/维修/通讯/休整）· ★专长+35%"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.74, 0.86, 0.96))
	footer.add_child(hint)

	var p_bal := _make_action_btn("均衡默认", "", false, func():
		sim.apply_schedule_preset("balanced")
		sfx.play("click")
		_refresh_hud()
		_publish_web_state()
	, 72)
	var p_rep := _make_action_btn("紧急抢修", "", false, func():
		sim.apply_schedule_preset("emergency_repair")
		sfx.play("click")
		_refresh_hud()
		_publish_web_state()
	, 72)
	var p_com := _make_action_btn("全员通讯", "", false, func():
		sim.apply_schedule_preset("all_comm")
		sfx.play("click")
		_refresh_hud()
		_publish_web_state()
	, 72)
	for pb in [p_bal, p_rep, p_com]:
		pb.custom_minimum_size = Vector2(72, 28)
		footer.add_child(pb)


func _refresh_schedule_panel() -> void:
	if _schedule_panel == null or not _schedule_panel.visible or sim == null:
		return
	var cur_slot := sim.slot_index % maxi(sim.slots.size(), 1)
	var slot_name := String(sim.get_current_slot().get("name", "清晨"))
	_schedule_slot_lbl.text = "当前时段：第%d天 · %s" % [sim.day, slot_name]

	var slot_titles := ["清晨", "白昼", "黄昏", "寒夜"]
	for s_i in range(mini(_schedule_col_headers.size(), 4)):
		var lbl := _schedule_col_headers[s_i]
		if s_i == cur_slot:
			lbl.text = "▶ %s" % slot_titles[s_i]
			lbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.40))
		else:
			lbl.text = slot_titles[s_i]
			lbl.add_theme_color_override("font_color", Color(0.76, 0.86, 0.96))

	for c_i in range(mini(_schedule_cells.size(), sim.crew_agents.size())):
		var row_btns: Array = _schedule_cells[c_i]
		var spec := String(sim.crew_agents[c_i].get("specialty", ""))
		for s_i in range(mini(row_btns.size(), 4)):
			var btn: Button = row_btns[s_i]
			var duty_id := sim.get_crew_schedule(c_i, s_i)
			var d_lbl := sim.get_duty_label(duty_id)
			var star := "★" if duty_id == spec else ""
			btn.text = "%s%s" % [d_lbl, star]
			var base_c := _duty_color(duty_id)
			var bg := Color(base_c.r * 0.45, base_c.g * 0.45, base_c.b * 0.45, 0.94)
			var border := Color(1.0, 0.88, 0.36, 0.98) if s_i == cur_slot else Color(base_c.r, base_c.g, base_c.b, 0.88)
			btn.add_theme_stylebox_override("normal", _make_panel_style(bg, border, 6, 6, 4))
			btn.add_theme_stylebox_override("hover", _make_panel_style(bg.lightened(0.18), Color(1.0, 0.94, 0.58, 1.0), 6, 6, 4))
			btn.add_theme_stylebox_override("pressed", _make_panel_style(bg.lightened(0.28), Color(1.0, 0.94, 0.58, 1.0), 6, 6, 4))
			btn.add_theme_color_override("font_color", Color(0.97, 0.99, 1.0))
			btn.add_theme_font_size_override("font_size", 12)


func _build_scenario_panel() -> void:
	_scenario_panel = PanelContainer.new()
	_scenario_panel.anchor_left = 0.5
	_scenario_panel.anchor_right = 0.5
	_scenario_panel.anchor_top = 0.5
	_scenario_panel.anchor_bottom = 0.5
	_scenario_panel.offset_left = -410
	_scenario_panel.offset_right = 410
	_scenario_panel.offset_top = -272
	_scenario_panel.offset_bottom = 272
	_scenario_panel.z_index = 60
	_scenario_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.12, 0.20, 0.97), Color(0.42, 0.82, 0.98, 0.92), 10, 16, 12))
	_scenario_panel.visible = false
	_ui_root.add_child(_scenario_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_scenario_panel.add_child(vbox)

	var title := Label.new()
	title.text = "选择极地场景 [N]"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.48))
	vbox.add_child(title)

	var sub := Label.new()
	sub.text = "1/2/3 选场景，4/5/6 选挑战模式；切换场景或模式均会重置对局进度，Esc 关闭。"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 12)
	sub.add_theme_color_override("font_color", Color(0.80, 0.90, 0.98))
	vbox.add_child(sub)

	_scenario_buttons.clear()
	for i in range(config_loader.scenario_order.size()):
		var sid := config_loader.scenario_order[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(760, 82)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_style_button(btn, Color(0.45, 0.90, 0.62, 0.95), 12, 10)
		btn.add_theme_font_size_override("font_size", 12)
		var selected_id := sid
		btn.pressed.connect(func(): select_scenario(selected_id))
		vbox.add_child(btn)
		_scenario_buttons.append(btn)

	var diff_title := Label.new()
	diff_title.text = "挑战模式与压力曲线（按 4/5/6 或点击，切换将重置对局）"
	diff_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	diff_title.add_theme_font_size_override("font_size", 13)
	diff_title.add_theme_color_override("font_color", Color(0.68, 0.92, 1.0))
	vbox.add_child(diff_title)

	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	diff_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(diff_row)
	_difficulty_buttons.clear()
	for i in range(config_loader.difficulty_order.size()):
		var did := config_loader.difficulty_order[i]
		var dbtn := Button.new()
		dbtn.custom_minimum_size = Vector2(240, 62)
		dbtn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_style_button(dbtn, Color(0.98, 0.72, 0.36, 0.95), 10, 8)
		dbtn.add_theme_font_size_override("font_size", 11)
		var sel_did := did
		dbtn.pressed.connect(func(): select_difficulty_mode(sel_did))
		diff_row.add_child(dbtn)
		_difficulty_buttons.append(dbtn)

	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(close_row)
	var close_btn := _make_action_btn("关闭 [Esc]", "", false, func(): toggle_scenario_panel(), 120)
	close_row.add_child(close_btn)


func _build_decision_panel() -> void:
	_decision_panel = PanelContainer.new()
	_decision_panel.anchor_left = 0.5
	_decision_panel.anchor_right = 0.5
	_decision_panel.anchor_top = 0.5
	_decision_panel.anchor_bottom = 0.5
	_decision_panel.offset_left = -340
	_decision_panel.offset_right = 340
	_decision_panel.offset_top = -190
	_decision_panel.offset_bottom = 190
	_decision_panel.z_index = 70
	_decision_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.08, 0.11, 0.20, 0.97), Color(1.0, 0.84, 0.36, 0.95), 10, 16, 12))
	_decision_panel.visible = false
	_ui_root.add_child(_decision_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_decision_panel.add_child(vbox)

	_decision_title = Label.new()
	_decision_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_decision_title.add_theme_font_size_override("font_size", 18)
	_decision_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	vbox.add_child(_decision_title)

	_decision_desc = Label.new()
	_decision_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_decision_desc.add_theme_font_size_override("font_size", 12)
	_decision_desc.add_theme_color_override("font_color", Color(0.90, 0.95, 1.0))
	vbox.add_child(_decision_desc)

	_decision_options_box = VBoxContainer.new()
	_decision_options_box.add_theme_constant_override("separation", 6)
	vbox.add_child(_decision_options_box)

	_decision_hint = Label.new()
	_decision_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_decision_hint.text = "按 1/2 或点击按钮抉择 · 决策期间时间继续流动"
	_decision_hint.add_theme_font_size_override("font_size", 11)
	_decision_hint.add_theme_color_override("font_color", Color(0.76, 0.86, 0.96))
	vbox.add_child(_decision_hint)


func _refresh_decision_panel() -> void:
	if _decision_panel == null:
		return
	if not sim.has_pending_decision():
		_decision_panel.visible = false
		_decision_modal_id = ""
		return
	_decision_panel.visible = true
	var summary := sim.get_pending_decision_summary()
	var did := String(summary.get("id", ""))
	if _decision_modal_id != did:
		_decision_modal_id = did
		_decision_title.text = "事件抉择 · %s" % String(summary.get("name", did))
		_decision_desc.text = String(summary.get("desc", ""))
		for ch in _decision_options_box.get_children():
			_decision_options_box.remove_child(ch)
			ch.queue_free()
		var opts: Array = summary.get("options", [])
		for i in range(opts.size()):
			var opt: Dictionary = opts[i]
			var btn := Button.new()
			btn.custom_minimum_size = Vector2(620, 66)
			btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			_style_button(btn, Color(0.98, 0.84, 0.36, 0.95), 10, 8)
			btn.add_theme_font_size_override("font_size", 12)
			var cost_parts: Array[String] = []
			if int(opt.get("cost_materials", 0)) > 0:
				cost_parts.append("-%d建材" % int(opt.get("cost_materials", 0)))
			if int(opt.get("cost_food", 0)) > 0:
				cost_parts.append("-%d生鲜" % int(opt.get("cost_food", 0)))
			var cost_txt := ("  [" + " ".join(cost_parts) + "]") if not cost_parts.is_empty() else ""
			btn.text = "[%d] %s%s\n%s" % [i + 1, String(opt.get("label", "")), cost_txt, String(opt.get("desc", ""))]
			var pick_i := i
			btn.pressed.connect(func(): _choose_decision(pick_i))
			_decision_options_box.add_child(btn)
	var opts2: Array = summary.get("options", [])
	for i in range(mini(opts2.size(), _decision_options_box.get_child_count())):
		var b := _decision_options_box.get_child(i)
		if b is Button:
			(b as Button).disabled = not bool((opts2[i] as Dictionary).get("available", true))


func _build_tech_panel() -> void:
	_tech_panel = PanelContainer.new()
	_tech_panel.anchor_left = 0.5
	_tech_panel.anchor_right = 0.5
	_tech_panel.anchor_top = 0.5
	_tech_panel.anchor_bottom = 0.5
	_tech_panel.offset_left = -450
	_tech_panel.offset_right = 450
	_tech_panel.offset_top = -280
	_tech_panel.offset_bottom = 280
	_tech_panel.z_index = 65
	_tech_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.11, 0.19, 0.97), Color(0.42, 0.82, 0.98, 0.92), 10, 14, 10))
	_tech_panel.visible = false
	_ui_root.add_child(_tech_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_tech_panel.add_child(vbox)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	vbox.add_child(title_row)
	var title := Label.new()
	title.text = "科技升级树 [Y]"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.48))
	title_row.add_child(title)
	_tech_status_label = Label.new()
	_tech_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tech_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_tech_status_label.add_theme_font_size_override("font_size", 12)
	_tech_status_label.add_theme_color_override("font_color", Color(0.72, 0.94, 1.0))
	title_row.add_child(_tech_status_label)

	var hint := Label.new()
	hint.text = "消耗研究点与工时解锁，立即生效；按 1/2/3/4 解锁对应分支下一项，Esc/Y 关闭。"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.76, 0.86, 0.96))
	vbox.add_child(hint)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 8)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(cols)
	_tech_buttons.clear()
	_tech_count_labels.clear()
	for br in config_loader.tech_branches:
		var bid := String(br.get("id", ""))
		var bcol := VBoxContainer.new()
		bcol.add_theme_constant_override("separation", 6)
		bcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.add_child(bcol)
		var bhead := Label.new()
		bhead.text = "%s分支" % String(br.get("name", bid))
		bhead.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bhead.add_theme_font_size_override("font_size", 14)
		var bcol_arr: Array = br.get("color", [0.6, 0.9, 1.0]) as Array
		bhead.add_theme_color_override("font_color", Color(float(bcol_arr[0]), float(bcol_arr[1]), float(bcol_arr[2])))
		bcol.add_child(bhead)
		var bcount := Label.new()
		bcount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bcount.add_theme_font_size_override("font_size", 11)
		bcount.add_theme_color_override("font_color", Color(0.78, 0.88, 0.96))
		bcol.add_child(bcount)
		_tech_count_labels[bid] = bcount
		for tid in config_loader.get_branch_techs(bid):
			var tdef := config_loader.get_tech(tid)
			var btn := Button.new()
			btn.custom_minimum_size = Vector2(198, 128)
			btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.add_theme_font_size_override("font_size", 11)
			_style_button(btn, Color(0.36, 0.78, 0.98, 0.88), 8, 7)
			btn.tooltip_text = "%s（T%d）：%s" % [String(tdef.get("name", tid)), int(tdef.get("tier", 1)), String(tdef.get("desc", ""))]
			var bind_tid := tid
			btn.pressed.connect(func(): _unlock_tech_action(bind_tid))
			bcol.add_child(btn)
			_tech_buttons[tid] = btn

	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(close_row)
	var close_btn := _make_action_btn("关闭 [Esc]", "", false, func(): toggle_tech_panel(), 120)
	close_row.add_child(close_btn)


func _refresh_tech_panel() -> void:
	if _tech_panel == null:
		return
	if _btn_tech != null:
		_btn_tech.button_pressed = _tech_panel.visible
	var ts := sim.get_tech_state()
	_tech_status_label.text = "研究 %.1f (+%.2f/s) ｜ 工时 %.1f (+%.2f/s) ｜ 已解锁 %d/%d" % [
		float(ts.get("research_points", 0.0)), float(ts.get("research_rate", 0.0)),
		float(ts.get("work_hours", 0.0)), float(ts.get("work_rate", 0.0)),
		int(ts.get("unlocked_count", 0)), int(ts.get("tech_count", 0)),
	]
	for br in config_loader.tech_branches:
		var bid := String(br.get("id", ""))
		var b_tids := config_loader.get_branch_techs(bid)
		var done_n := 0
		for tid in b_tids:
			if sim.is_tech_unlocked(tid):
				done_n += 1
		if _tech_count_labels.has(bid):
			(_tech_count_labels[bid] as Label).text = "已解锁 %d/%d" % [done_n, b_tids.size()]
	for item in (ts.get("techs", []) as Array):
		if not (item is Dictionary):
			continue
		var tid := String(item.get("id", ""))
		if not _tech_buttons.has(tid):
			continue
		var btn: Button = _tech_buttons[tid]
		var unlocked := bool(item.get("unlocked", false))
		var available := bool(item.get("available", false))
		var state_txt := "✓ 已解锁" if unlocked else ("★ 可解锁" if available else String(item.get("reason", "未满足")))
		btn.text = "T%d %s\n研%.0f · 工%.0f\n%s\n[%s]" % [
			int(item.get("tier", 1)), String(item.get("name", tid)),
			float(item.get("cost_research", 0.0)), float(item.get("cost_work", 0.0)),
			String(item.get("desc", "")), state_txt,
		]
		btn.disabled = unlocked
		if unlocked:
			btn.modulate = Color(0.62, 1.0, 0.72, 1.0)
		elif available:
			btn.modulate = Color(1.0, 0.96, 0.78, 1.0)
		else:
			btn.modulate = Color(0.72, 0.78, 0.86, 1.0)


func _build_stats_panel() -> void:
	_stats_panel = PanelContainer.new()
	_stats_panel.anchor_left = 0.5
	_stats_panel.anchor_right = 0.5
	_stats_panel.anchor_top = 0.5
	_stats_panel.anchor_bottom = 0.5
	_stats_panel.offset_left = -400
	_stats_panel.offset_right = 400
	_stats_panel.offset_top = -245
	_stats_panel.offset_bottom = 245
	_stats_panel.z_index = 64
	_stats_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.11, 0.19, 0.97), Color(0.42, 0.82, 0.98, 0.92), 10, 14, 10))
	_stats_panel.visible = false
	_ui_root.add_child(_stats_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_stats_panel.add_child(vbox)

	var title := Label.new()
	title.text = "运营统计与趋势 [P]"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.90, 0.48))
	vbox.add_child(title)

	_stats_summary_label = Label.new()
	_stats_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_summary_label.add_theme_font_size_override("font_size", 12)
	_stats_summary_label.add_theme_color_override("font_color", Color(0.88, 0.95, 1.0))
	vbox.add_child(_stats_summary_label)

	var legend := Label.new()
	legend.text = "趋势图（最近 1 秒采样）：蓝线=电力净收支(W)  绿线=生鲜库存(份)  橙线=累计故障"
	legend.add_theme_font_size_override("font_size", 11)
	legend.add_theme_color_override("font_color", Color(0.72, 0.88, 0.98))
	vbox.add_child(legend)

	_stats_chart = StatsChart.new()
	_stats_chart.custom_minimum_size = Vector2(752, 138)
	_stats_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_stats_chart)

	_stats_history_label = Label.new()
	_stats_history_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_history_label.add_theme_font_size_override("font_size", 11)
	_stats_history_label.add_theme_color_override("font_color", Color(0.82, 0.92, 0.98))
	vbox.add_child(_stats_history_label)

	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(close_row)
	var close_btn := _make_action_btn("关闭 [Esc]", "", false, func(): toggle_stats_panel(), 120)
	close_row.add_child(close_btn)


func _count_chains_done() -> int:
	if sim == null or sim.chain_states.is_empty():
		return 0
	var n := 0
	for cid in config_loader.chain_order:
		var cs: Dictionary = sim.chain_states.get(cid, {})
		if String(cs.get("status", "")) == "done":
			n += 1
	return n


func _last_chain_ending() -> String:
	if sim == null or sim.chain_history.is_empty():
		return ""
	var last: Variant = sim.chain_history[sim.chain_history.size() - 1]
	if last is Dictionary:
		return String((last as Dictionary).get("ending", ""))
	return ""


func _refresh_stats_panel() -> void:
	if _stats_panel == null:
		return
	if _btn_stats != null:
		_btn_stats.button_pressed = _stats_panel.visible
	var ss := sim.get_stats_summary()
	var ach_u := _achievement_manager.get_unlocked_count() if _achievement_manager != null else 0
	var ach_t := _achievement_manager.defs.size() if _achievement_manager != null else 0
	var chain_done := _count_chains_done()
	var chain_t := config_loader.chain_order.size() if config_loader != null else 0
	_stats_summary_label.text = "累计发电 %.1f · 累计耗电 %.1f ｜ 粮食产出 %d · 消耗 %d（其中腐败 %d）｜ 收获 %d 次（口粮 %d）｜ 故障 %d · 维修 %d ｜ 烹餐 %d ｜ 采样 %d ｜ 成就 %d/%d ｜ 事件链 %d/%d" % [
		float(ss.get("total_power_generated", 0.0)), float(ss.get("total_power_used", 0.0)),
		int(ss.get("total_food_produced", 0)), int(ss.get("total_food_consumed", 0)), int(ss.get("total_spoiled", 0)),
		int(ss.get("total_harvested", 0)), int(ss.get("total_harvest_food", 0)),
		int(ss.get("total_faults", 0)), int(ss.get("total_repairs", 0)),
		int(ss.get("total_cooked", 0)), int(ss.get("sample_count", 0)),
		ach_u, ach_t, chain_done, chain_t,
	]
	var hist: Array = ss.get("history", [])
	var lines: Array[String] = []
	var start_i := maxi(0, hist.size() - 4)
	for i in range(start_i, hist.size()):
		if not (hist[i] is Dictionary):
			continue
		var e: Dictionary = hist[i]
		lines.append("第%d天：电均 %.0f/%.0fW(净%+.0f) ｜ 粮产 %d 耗 %d ｜ 收获 %d ｜ 故障 %d 维修 %d" % [
			int(e.get("day", 0)), float(e.get("power_gen_avg", 0.0)), float(e.get("power_use_avg", 0.0)),
			float(e.get("net_avg", 0.0)), int(e.get("food_produced", 0)), int(e.get("food_consumed", 0)),
			int(e.get("harvests", 0)), int(e.get("faults", 0)), int(e.get("repairs", 0)),
		])
	if lines.is_empty():
		_stats_history_label.text = "尚无日统计（运行 1 秒后开始采样）"
	else:
		_stats_history_label.text = "\n".join(lines)
	if _stats_chart != null:
		_stats_chart.set_samples(sim.stat_samples)


func _build_crew_card(crew_idx: int, cdef: Dictionary) -> Dictionary:
	var btn := Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(236, 74)
	btn.add_theme_stylebox_override("normal", _make_panel_style(Color(0.08, 0.14, 0.22, 0.85), Color(0.24, 0.42, 0.58, 0.55), 6, 6, 4))
	btn.add_theme_stylebox_override("hover", _make_panel_style(Color(0.12, 0.20, 0.30, 0.95), Color(0.46, 0.82, 0.98, 0.88), 6, 6, 4))
	btn.add_theme_stylebox_override("pressed", _make_panel_style(Color(0.14, 0.26, 0.38, 0.95), Color(0.98, 0.86, 0.36, 0.95), 6, 6, 4))
	btn.pressed.connect(func(): _focus_crew(crew_idx))

	var outer := VBoxContainer.new()
	outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	outer.offset_left = 6
	outer.offset_right = -6
	outer.offset_top = 4
	outer.offset_bottom = -4
	outer.add_theme_constant_override("separation", 2)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(outer)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 5)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(top_row)

	var sprite_path := String(cdef.get("sprite", ""))
	var avatar := _make_icon_rect(sprite_path, 20, Color.WHITE)
	top_row.add_child(avatar)

	var name_lbl := Label.new()
	name_lbl.text = "%s · %s" % [String(cdef.get("name", "队员")), String(cdef.get("role", "值守"))]
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	top_row.add_child(name_lbl)

	var duty_lbl := Label.new()
	duty_lbl.text = "[巡检]"
	duty_lbl.add_theme_font_size_override("font_size", 11)
	duty_lbl.add_theme_color_override("font_color", Color(0.58, 0.90, 1.0))
	top_row.add_child(duty_lbl)

	var detail_lbl := Label.new()
	detail_lbl.text = "班次：维修 · 就位中"
	detail_lbl.add_theme_font_size_override("font_size", 10)
	detail_lbl.add_theme_color_override("font_color", Color(0.74, 0.86, 0.96))
	detail_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(detail_lbl)

	var trait_lbl := Label.new()
	trait_lbl.text = "特质 · 效率"
	trait_lbl.add_theme_font_size_override("font_size", 10)
	trait_lbl.add_theme_color_override("font_color", Color(0.88, 0.80, 0.96))
	trait_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trait_lbl.clip_text = true
	outer.add_child(trait_lbl)

	var bars_row := HBoxContainer.new()
	bars_row.add_theme_constant_override("separation", 6)
	bars_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(bars_row)

	var h_pack := _make_mini_stat_bar("饱", Color(0.42, 0.90, 0.56))
	var w_pack := _make_mini_stat_bar("温", Color(1.0, 0.72, 0.36))
	var m_pack := _make_mini_stat_bar("士", Color(0.68, 0.78, 1.0))
	bars_row.add_child(h_pack["box"])
	bars_row.add_child(w_pack["box"])
	bars_row.add_child(m_pack["box"])

	return {
		"panel": btn,
		"name_lbl": name_lbl,
		"duty_lbl": duty_lbl,
		"detail_lbl": detail_lbl,
		"trait_lbl": trait_lbl,
		"hunger": h_pack,
		"warmth": w_pack,
		"morale": m_pack,
	}


func _make_mini_stat_bar(prefix: String, fill_col: Color) -> Dictionary:
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 1)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var lbl := Label.new()
	lbl.text = "%s 85" % prefix
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", Color(0.84, 0.91, 0.98))
	vbox.add_child(lbl)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 85.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(58, 5)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", _make_bar_style(Color(0.10, 0.15, 0.22, 0.95), 2))
	bar.add_theme_stylebox_override("fill", _make_bar_style(fill_col, 2))
	vbox.add_child(bar)

	return {"box": vbox, "label": lbl, "bar": bar, "prefix": prefix, "base_col": fill_col}


func _make_icon_rect(path: String, size_px: int, tint: Color = Color.WHITE) -> TextureRect:
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(size_px, size_px)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.modulate = tint
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not path.is_empty() and ResourceLoader.exists(path):
		tr.texture = load(path)
	return tr


func _make_stat_label(col: Color) -> Label:
	var lbl := Label.new()
	lbl.add_theme_font_size_override("font_size", 12)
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


func _make_tool_btn(tool_id: String, text: String, icon_path: String, min_w: int = 96) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.toggle_mode = true
	btn.custom_minimum_size = Vector2(min_w, 56)
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		btn.icon = load(icon_path)
		btn.expand_icon = true
	_style_button(btn, Color(0.36, 0.78, 0.98, 0.85), 6, 4)
	btn.pressed.connect(func():
		_select_tool(tool_id)
		sfx.play("select")
		_publish_web_state()
	)
	_bind_dock_hover(btn, tool_id)
	_tool_buttons[tool_id] = btn
	return btn


func _bind_dock_hover(ctrl: Control, dock_id: String) -> void:
	ctrl.mouse_entered.connect(func():
		_hovered_dock_id = dock_id
		_hovered_dock_control = ctrl
		_refresh_hover_card()
	)
	ctrl.mouse_exited.connect(func():
		if _hovered_dock_id == dock_id:
			_hovered_dock_id = ""
			_hovered_dock_control = null
			_refresh_hover_card()
	)


func _refresh_legend() -> void:
	if _legend_panel == null or _legend_stops_box == null:
		return
	var mode := view.overlay_mode
	if mode == GreenhouseView.OVERLAY_NONE:
		_legend_panel.visible = false
		return
	_legend_panel.visible = true
	for child in _legend_stops_box.get_children():
		_legend_stops_box.remove_child(child)
		child.free()

	var stops: Array[Dictionary] = []
	if mode == GreenhouseView.OVERLAY_THERMAL:
		_legend_title.text = "热力层："
		stops = [
			{"label": "≤0℃ 极寒", "col": Color(0.22, 0.56, 0.96)},
			{"label": "10℃ 偏冷", "col": Color(0.20, 0.82, 0.72)},
			{"label": "18℃ 适宜", "col": Color(0.32, 0.88, 0.42)},
			{"label": "≥26℃ 高温", "col": Color(0.98, 0.52, 0.22)},
		]
	elif mode == GreenhouseView.OVERLAY_LIGHT:
		_legend_title.text = "光照层："
		stops = [
			{"label": "0% 暗区", "col": Color(0.14, 0.20, 0.46)},
			{"label": "25% 弱光", "col": Color(0.22, 0.48, 0.62)},
			{"label": "60% 良好", "col": Color(0.80, 0.82, 0.28)},
			{"label": "100% 强光", "col": Color(1.0, 0.92, 0.38)},
		]
	elif mode == GreenhouseView.OVERLAY_HUMIDITY:
		_legend_title.text = "湿度层："
		stops = [
			{"label": "20% 干燥", "col": Color(0.86, 0.58, 0.24)},
			{"label": "45% 适宜", "col": Color(0.32, 0.78, 0.68)},
			{"label": "68% 湿润", "col": Color(0.22, 0.70, 0.94)},
			{"label": "90% 过湿", "col": Color(0.18, 0.32, 0.86)},
		]
	else:
		_legend_title.text = "CO2层："
		stops = [
			{"label": "220 贫碳", "col": Color(0.36, 0.32, 0.56)},
			{"label": "450 正常", "col": Color(0.24, 0.68, 0.58)},
			{"label": "850 富碳", "col": Color(0.56, 0.90, 0.32)},
			{"label": "1300 闷浊", "col": Color(0.96, 0.46, 0.24)},
		]

	for st in stops:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 4)
		var sw := ColorRect.new()
		sw.custom_minimum_size = Vector2(12, 12)
		sw.color = st["col"]
		item.add_child(sw)
		var lbl := Label.new()
		lbl.text = String(st["label"])
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", Color(0.88, 0.94, 1.0))
		item.add_child(lbl)
		_legend_stops_box.add_child(item)


func _is_pointer_over_hud(pos: Vector2) -> bool:
	if _top_panel != null and _top_panel.get_global_rect().has_point(pos):
		return true
	if _status_strip != null and _status_strip.visible and _status_strip.get_global_rect().has_point(pos):
		return true
	if _bot_panel != null and _bot_panel.get_global_rect().has_point(pos):
		return true
	if _right_vbox != null and _right_vbox.get_global_rect().has_point(pos):
		return true
	if _legend_panel != null and _legend_panel.visible and _legend_panel.get_global_rect().has_point(pos):
		return true
	if _schedule_panel != null and _schedule_panel.visible and _schedule_panel.get_global_rect().has_point(pos):
		return true
	return false


func compute_hover_info(cell: Vector2i, tool_id: String) -> Dictionary:
	if sim == null or not sim.grid.in_bounds(cell.x, cell.y):
		return {"visible": false, "blocked": false, "reason": "", "title": "", "body": "", "status": "", "status_col": Color.WHITE}

	var info := sim.grid.get_cell_summary(cell.x, cell.y)
	if tool_id == "demolish":
		var chk := sim.grid.can_demolish(cell.x, cell.y)
		var ok := bool(chk.get("ok", false))
		var reason := String(chk.get("reason", ""))
		var title := "拆除模式 · (%d, %d) %s" % [cell.x, cell.y, String(info["module_name"])]
		var body := "地块：%s ｜ 温度 %.1f℃" % [String(info["terrain_name"]), float(info["temperature"])]
		if ok:
			var refund := int(chk.get("refund", 0))
			return {
				"visible": true, "blocked": false, "reason": "",
				"title": title, "body": body,
				"status": "可拆除：左键拆除并返还 +%d 建材" % refund,
				"status_col": Color(1.0, 0.78, 0.34),
			}
		return {
			"visible": true, "blocked": true, "reason": reason,
			"title": title, "body": body,
			"status": "受阻：%s" % reason,
			"status_col": Color(1.0, 0.44, 0.40),
		}

	if tool_id != "inspect":
		var mod := config_loader.get_module(tool_id)
		var chk := sim.grid.can_build(cell.x, cell.y, tool_id, sim.materials)
		var ok := bool(chk.get("ok", false))
		var reason := String(chk.get("reason", ""))
		var cost := int(mod.get("cost", 0))
		var p_use := int(round(float(mod.get("power_use", 0.0))))
		var bat := int(round(float(mod.get("battery_cap", 0.0))))
		var m_cost := int(mod.get("maint_cost", 0))
		var p_txt := "+%dWh 储能" % bat if bat > 0 else "耗电 %dW" % p_use
		var title := "建造 %s · (%d, %d)" % [String(mod.get("name", tool_id)), cell.x, cell.y]
		var body := "成本：%d 建材（现有 %d）｜ %s ｜ 检修 %d材\n格温：%.1f℃ ｜ 光照 %d%% ｜ 湿度 %d%%" % [
			cost, sim.materials, p_txt, m_cost, float(info["temperature"]), int(round(float(info["light"]))), int(round(float(info["humidity"])))
		]
		if ok:
			return {
				"visible": true, "blocked": false, "reason": "",
				"title": title, "body": body,
				"status": "可建造：左键放置（消耗 %d 建材）" % cost,
				"status_col": Color(0.46, 0.96, 0.62),
			}
		return {
			"visible": true, "blocked": true, "reason": reason,
			"title": title, "body": body,
			"status": "受阻：%s" % reason,
			"status_col": Color(1.0, 0.44, 0.40),
		}

	# Inspect mode: show compact hover card over modules
	var mid := String(info.get("module_id", ""))
	if mid.is_empty():
		return {"visible": false, "blocked": false, "reason": "", "title": "", "body": "", "status": "", "status_col": Color.WHITE}
	var dur := int(round(float(info.get("durability", 100.0))))
	var is_fixed := bool(info.get("fixed", false))
	var ititle := "%s · (%d, %d)" % [String(info["module_name"]), cell.x, cell.y]
	var dur_txt := "固定设施" if is_fixed else "耐久 %d%%" % dur
	var ibody := "温 %.1f℃ ｜ 光 %d%% ｜ 湿 %d%% ｜ %s" % [
		float(info["temperature"]), int(round(float(info["light"]))), int(round(float(info["humidity"]))), dur_txt
	]
	var istatus := String(info.get("module_desc", ""))
	var scol := Color(0.76, 0.90, 1.0)
	if bool(info.get("faulted", false)):
		istatus = "故障（%s）：按 F 或双击抢修（-%d 建材）" % [String(info.get("fault_label", "停机")), sim.get_repair_cost(cell.x, cell.y, false)]
		scol = Color(1.0, 0.42, 0.36)
	elif not bool(info.get("enabled", true)):
		istatus = "已手动停机节能 · 按 E 重新启用"
		scol = Color(0.70, 0.80, 0.92)
	elif not String(info["crop_id"]).is_empty():
		var pct := int(round(float(info["crop_progress"]) * 100.0))
		if bool(info["crop_mature"]):
			istatus = "作物 %s 已成熟，左键点击收获！" % String(info["crop_name"])
			scol = Color(1.0, 0.88, 0.34)
		elif bool(info["crop_frozen"]):
			istatus = "作物 %s 低温休眠（需增温）" % String(info["crop_name"])
			scol = Color(0.54, 0.84, 1.0)
		else:
			var tend_tag := " · 照料+35%" if bool(info.get("tended", false)) else ""
			var tag := String(info.get("crop_effect_tag", ""))
			var cat := String(info.get("crop_category", ""))
			var kind_txt := ("%s · %s · " % [cat, tag]) if not tag.is_empty() else ""
			istatus = "%s作物 %s 生长中 %d%%%s" % [kind_txt, String(info["crop_name"]), pct, tend_tag]
			scol = Color(0.50, 0.94, 0.64)
	return {"visible": true, "blocked": false, "reason": "", "title": ititle, "body": ibody, "status": istatus, "status_col": scol}


func _refresh_hover_card() -> void:
	if _hover_card == null or sim == null:
		return

	# Priority 1: hovering a bottom dock button
	if not _hovered_dock_id.is_empty() and _hovered_dock_control != null:
		var title := ""
		var body := ""
		var status := ""
		var scol := Color(0.76, 0.92, 1.0)
		var border := Color(0.45, 0.82, 0.98, 0.92)
		if _hovered_dock_id == "inspect":
			title = "检视模式 [Esc]"
			body = "查看温室格微气候与模块耐久；选中后可按 F 检修、E 启停、V 换种。"
			status = "左键点击成熟作物收获 · 双击故障模块抢修"
		elif _hovered_dock_id == "demolish":
			title = "拆除模式 [X]"
			body = "拆除已建造的温室模块以腾出空间或缓解电力过载。"
			status = "返还 75% 建材 · 站内固定设施不可拆"
			scol = Color(1.0, 0.78, 0.36)
		elif _hovered_dock_id == "crop_selector":
			var crop := config_loader.get_crop(sim.selected_crop_id)
			title = "默认作物：%s（%s）[C 切换 · 共%d种]" % [String(crop.get("name", sim.selected_crop_id)), String(crop.get("category_label", "作物")), config_loader.crop_order.size()]
			body = "温 %.0f~%.0f℃（底%.0f℃）｜ 光≥%.0f%% ｜ 湿 %.0f~%.0f%%\nCO2 ≥%.0f ｜ 周期 %.1f天 ｜ 产 %d粮+%d材" % [
				float(crop.get("ideal_min", 12.0)),
				float(crop.get("ideal_max", 24.0)),
				float(crop.get("min_temp", 4.0)),
				float(crop.get("min_light", 25.0)),
				float(crop.get("ideal_hum_min", 40.0)),
				float(crop.get("ideal_hum_max", 72.0)),
				float(crop.get("ideal_co2", 500.0)),
				float(crop.get("growth_days", 1.5)),
				int(crop.get("yield_food", 6)),
				int(crop.get("yield_materials", 4)),
			]
			status = "%s · %s" % [String(crop.get("effect_tag", "")), String(crop.get("desc", ""))]
			scol = Color(0.55, 0.96, 0.66)
		else:
			var mod := config_loader.get_module(_hovered_dock_id)
			if not mod.is_empty():
				var cost := int(mod.get("cost", 0))
				var p_use := int(round(float(mod.get("power_use", 0.0))))
				var h_out := float(mod.get("heat_output", 0.0))
				var h_rad := int(mod.get("heat_radius", 0))
				var l_out := float(mod.get("light_output", 0.0))
				var l_rad := int(mod.get("light_radius", 0))
				var bat := int(round(float(mod.get("battery_cap", 0.0))))
				var hum := int(round(float(mod.get("humidity_delta", 0.0))))
				var m_cost := int(mod.get("maint_cost", 0))
				var spec_parts: Array[String] = []
				if p_use > 0:
					spec_parts.append("耗电 %dW" % p_use)
				if bat > 0:
					spec_parts.append("储能 +%dWh" % bat)
				if h_out > 0.0:
					spec_parts.append("产热 +%.1f（半径%d）" % [h_out, h_rad])
				if l_out > 0.0:
					spec_parts.append("光照 +%.0f%%（半径%d）" % [l_out, l_rad])
				if hum != 0:
					spec_parts.append("湿度 %+d%%" % hum)
				var co2_d := float(mod.get("co2_delta", 0.0))
				if co2_d != 0.0 and int(mod.get("co2_radius", 0)) > 0:
					spec_parts.append("CO2 %+dppm（半径%d）" % [int(round(co2_d)), int(mod.get("co2_radius", 0))])
				var w_rec := float(mod.get("water_recover_per_sec", 0.0))
				if w_rec > 0.0:
					spec_parts.append("回水 +%.2f/秒" % w_rec)
				var w_save := float(mod.get("water_save_ratio", 0.0))
				if w_save > 0.0:
					spec_parts.append("全站节水 %d%%" % int(round(w_save * 100.0)))
				var ins_f := float(mod.get("insulation_factor", 0.0))
				if ins_f > 0.0:
					spec_parts.append("阻热 %d%%" % int(round(ins_f * 100.0)))
				if m_cost > 0:
					spec_parts.append("维护 %d材" % m_cost)
				title = "%s [%s] · 成本 %d 建材" % [String(mod.get("name", _hovered_dock_id)), String(mod.get("hotkey", "")), cost]
				body = "%s\n%s" % [" ｜ ".join(spec_parts), String(mod.get("desc", ""))]
				if sim.materials >= cost:
					status = "建材充足（当前 %d，建后余 %d）" % [sim.materials, sim.materials - cost]
					scol = Color(0.46, 0.96, 0.62)
				else:
					status = "建材不足：还差 %d 建材（需要 %d）" % [cost - sim.materials, cost]
					scol = Color(1.0, 0.44, 0.40)
					border = Color(0.96, 0.38, 0.36, 0.92)

		_apply_hover_card(title, body, status, scol, border)
		var grect := _hovered_dock_control.get_global_rect()
		var vp := get_viewport_rect().size
		_hover_card.reset_size()
		var csize := _hover_card.get_combined_minimum_size()
		var px := clampf(grect.position.x, 12.0, vp.x - csize.x - 12.0)
		var py := maxf(64.0, grect.position.y - csize.y - 12.0)
		_hover_card.position = Vector2(px, py)
		_hover_card.visible = true
		_last_hover_info = {"visible": true, "blocked": sim.materials < int(config_loader.get_module(_hovered_dock_id).get("cost", 0)), "reason": status}
		return

	# Priority 2: hovering a grid cell in the play area
	if _is_pointer_over_hud(_mouse_screen_pos) or not sim.grid.in_bounds(view.hover_cell.x, view.hover_cell.y):
		_hover_card.visible = false
		_last_hover_info = {"visible": false, "blocked": false, "reason": ""}
		return

	var hinfo := compute_hover_info(view.hover_cell, view.active_tool)
	_last_hover_info = hinfo
	if not bool(hinfo.get("visible", false)):
		_hover_card.visible = false
		return

	var border_c := Color(0.98, 0.38, 0.36, 0.92) if bool(hinfo["blocked"]) else Color(0.42, 0.84, 0.98, 0.90)
	_apply_hover_card(String(hinfo["title"]), String(hinfo["body"]), String(hinfo["status"]), hinfo["status_col"], border_c)
	var vp2 := get_viewport_rect().size
	_hover_card.reset_size()
	var sz := _hover_card.get_combined_minimum_size()
	var tx := _mouse_screen_pos.x + 18.0
	var ty := _mouse_screen_pos.y + 18.0
	if tx + sz.x > vp2.x - 276.0:
		tx = _mouse_screen_pos.x - sz.x - 16.0
	if ty + sz.y > vp2.y - 96.0:
		ty = _mouse_screen_pos.y - sz.y - 14.0
	_hover_card.position = Vector2(clampf(tx, 10.0, vp2.x - sz.x - 10.0), clampf(ty, 64.0, vp2.y - sz.y - 92.0))
	_hover_card.visible = true


func _apply_hover_card(title: String, body: String, status: String, status_col: Color, border_col: Color) -> void:
	_hover_card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.05, 0.10, 0.17, 0.96), border_col, 8, 10, 7))
	_hover_card_title.text = title
	_hover_card_body.text = body
	_hover_card_body.visible = not body.is_empty()
	_hover_card_status.text = status
	_hover_card_status.visible = not status.is_empty()
	_hover_card_status.add_theme_color_override("font_color", status_col)


func _refresh_hud() -> void:
	if sim == null or _top_day_label == null:
		return
	var slot := sim.get_current_slot()
	var slot_name := String(slot.get("name", "清晨"))
	var outdoor := sim.get_outdoor_temp()
	var diff_info_now := sim.get_difficulty_info()
	var diff_name_now := String(diff_info_now.get("name", "标准"))
	if sim.difficulty_endless:
		_top_day_label.text = "第%d天·无尽·%s %d℃" % [sim.day, slot_name, int(round(outdoor))]
	else:
		_top_day_label.text = "第%d/%d天·%s %d℃" % [sim.day, sim.target_days, slot_name, int(round(outdoor))]
	var sc_info := sim.get_scenario_info()
	if _btn_scenario != null:
		_btn_scenario.text = "场景:%s[N]" % String(sc_info.get("name", "标准站"))
	_slot_progress_bar.value = sim.get_slot_progress() * 100.0

	var net_str := "+%.0f" % sim.net_power if sim.net_power >= 0.0 else "%.0f" % sim.net_power
	var bat_pct := int(round((sim.battery_charge / maxf(sim.battery_capacity, 1.0)) * 100.0))
	var brown_tag := " 过载!" if sim.is_brownout else ""
	_top_power_label.text = "%.0f/%.0fW(%s) 蓄%d%%%s" % [sim.power_use, sim.power_gen, net_str, bat_pct, brown_tag]
	_top_power_label.add_theme_color_override("font_color", Color(1.0, 0.42, 0.36) if sim.is_brownout else Color(0.52, 0.92, 1.0))

	var peak_tag := "·渡峰" if sim.is_peak_heating_active else ""
	_top_temp_label.text = "均%.1f℃%s" % [sim.avg_indoor_temp, peak_tag]
	if sim.avg_indoor_temp < 8.0:
		_top_temp_label.add_theme_color_override("font_color", Color(0.46, 0.84, 1.0))
	elif sim.is_peak_heating_active:
		_top_temp_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.34))
	elif sim.avg_indoor_temp > 26.0:
		_top_temp_label.add_theme_color_override("font_color", Color(1.0, 0.56, 0.34))
	else:
		_top_temp_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.44))

	_top_res_label.text = "材%d 粮%d(%d%%) 热%d 水%d" % [
		sim.materials, sim.food, int(round(sim.min_freshness_pct)), sim.hot_meals, int(round(sim.water))
	]
	if sim.faulted_module_count > 0:
		_top_fault_label.text = "故障%d!" % sim.faulted_module_count
		_top_fault_label.visible = true
	else:
		_top_fault_label.visible = false

	# Refresh Climate / Event / Supply Status Strip (M1-5, M1-6, M1-7)
	if _status_strip != null and _event_label != null:
		var ev := sim.get_event_summary()
		var ev_st := String(ev.get("state", "calm"))
		if ev_st == "forecast":
			var fc_name := String(ev.get("name", "极地事件"))
			var fc_t := int(ceil(float(ev.get("timer", 0.0))))
			var mit_tag := "（已备防）" if bool(ev.get("mitigated", false)) else ""
			_event_label.text = "预警：%s %ds后到达%s" % [fc_name, fc_t, mit_tag]
			_event_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.40))
			_event_icon.modulate = Color(1.0, 0.84, 0.32)
			_status_strip.add_theme_stylebox_override("panel", _make_panel_style(Color(0.16, 0.13, 0.06, 0.94), Color(0.98, 0.78, 0.28, 0.92), 7, 8, 4))
			_event_action_btn.visible = true
			if bool(ev.get("mitigated", false)):
				_event_action_btn.text = "已备防"
				_event_action_btn.disabled = true
			else:
				_event_action_btn.text = "%s[G]-%d材" % [String(ev.get("action_label", "备防")), int(ev.get("action_cost", 7))]
				_event_action_btn.disabled = false
		elif ev_st == "active":
			var ac_name := String(ev.get("name", "极地灾害"))
			var ac_t := int(ceil(float(ev.get("timer", 0.0))))
			var mit_tag2 := "（已稳控）" if bool(ev.get("mitigated", false)) else ""
			_event_label.text = "警报：%s 剩%ds%s" % [ac_name, ac_t, mit_tag2]
			_event_label.add_theme_color_override("font_color", Color(1.0, 0.54, 0.44) if not bool(ev.get("mitigated", false)) else Color(0.56, 0.94, 0.78))
			_event_icon.modulate = Color(1.0, 0.38, 0.32)
			var brd := Color(0.98, 0.34, 0.30, 0.95) if not bool(ev.get("mitigated", false)) else Color(0.40, 0.88, 0.76, 0.88)
			_status_strip.add_theme_stylebox_override("panel", _make_panel_style(Color(0.20, 0.08, 0.10, 0.94), brd, 7, 8, 4))
			_event_action_btn.visible = true
			if bool(ev.get("mitigated", false)):
				_event_action_btn.text = "已应急稳控"
				_event_action_btn.disabled = true
			else:
				_event_action_btn.text = "%s[G]-%d材" % [String(ev.get("action_label", "应急")), int(ev.get("action_cost", 10))]
				_event_action_btn.disabled = false
		else:
			var next_t := int(ceil(float(ev.get("timer", 0.0))))
			var night_tag := " · 寒夜热损加剧" if sim.night_cold_severity >= 0.45 else ""
			var mod_tag := ""
			var mods_sum := sim.get_active_modifier_summaries()
			if mods_sum.size() > 0:
				mod_tag = " · 效果:%s(%.1f天)" % [String(mods_sum[0].get("label", "")), float(mods_sum[0].get("remaining_days", 0.0))]
				if mods_sum.size() > 1:
					mod_tag += "+%d" % (mods_sum.size() - 1)
			var press_tag := " · 寒潮压力%d%%" % int(round(sim.pressure_factor * 100.0)) if sim.pressure_factor > 0.005 else ""
			_event_label.text = "极地平稳·%s · 预警 %ds%s%s%s" % [diff_name_now, next_t, night_tag, mod_tag, press_tag]
			_event_label.add_theme_color_override("font_color", Color(0.78, 0.90, 0.98))
			_event_icon.modulate = Color(0.52, 0.86, 1.0)
			_status_strip.add_theme_stylebox_override("panel", _make_panel_style(Color(0.06, 0.11, 0.18, 0.90), Color(0.30, 0.56, 0.76, 0.76), 7, 8, 4))
			_event_action_btn.visible = false

		var mode_short := "智能" if sim.peak_heating_mode == "auto" else ("强增" if sim.peak_heating_mode == "boost" else "节能")
		_btn_peak_mode.text = "渡峰:%s%s[B]" % [mode_short, "!" if sim.is_peak_heating_active else ""]
		_btn_cold_storage.button_pressed = sim.cold_storage_enabled
		_btn_cold_storage.text = "冷储:%s[T]" % ("开" if sim.cold_storage_enabled else "关")
		var raw_c := int(sim.food_rules.get("cook_raw_cost", 2))
		var max_m := int(sim.crew_rules.get("max_hot_meals", 12))
		_btn_quick_cook.disabled = (sim.food < raw_c or sim.hot_meals >= max_m)

	_top_comm_label.text = "通讯%.0f%%·员%d/4" % [sim.comm_repair_pct, sim.alive_crew_count]
	_comm_progress_bar.value = sim.comm_repair_pct

	# Overlay, schedule & speed buttons
	_btn_schedule.button_pressed = (_schedule_panel != null and _schedule_panel.visible)
	_btn_heat.button_pressed = (view.overlay_mode == GreenhouseView.OVERLAY_THERMAL)
	_btn_light.button_pressed = (view.overlay_mode == GreenhouseView.OVERLAY_LIGHT)
	_btn_hum.button_pressed = (view.overlay_mode == GreenhouseView.OVERLAY_HUMIDITY)
	_btn_co2.button_pressed = (view.overlay_mode == GreenhouseView.OVERLAY_CO2)
	_refresh_legend()
	_refresh_schedule_panel()
	_refresh_decision_panel()
	_refresh_scenario_panel()
	_refresh_tech_panel()
	_refresh_stats_panel()

	var is_paused := sim.speed_scale <= 0.01
	_btn_pause.button_pressed = is_paused
	_btn_1x.button_pressed = sim.speed_scale > 0.01 and sim.speed_scale < 1.5
	_btn_2x.button_pressed = sim.speed_scale >= 1.5

	# Pause overlay visibility & summary
	if _pause_overlay != null:
		var show_pause := is_paused and sim.game_outcome == "playing"
		_pause_overlay.visible = show_pause
		if show_pause and _pause_sub_label != null:
			_pause_sub_label.text = "第 %d/%d 天 · %s（室外 %d℃）｜ 通讯 %.0f%%\n暂停期间仍可检视温室格、排班 [J] 或规划建造" % [
				sim.day, sim.target_days, slot_name, int(round(outdoor)), sim.comm_repair_pct
			]

	# Collapsible Crew Panel
	_crew_title_label.text = "队员排班 (%d/4)" % sim.alive_crew_count
	_crew_list_box.visible = not _crew_collapsed
	_crew_collapsed_summary.visible = _crew_collapsed
	_crew_toggle_btn.text = "展开" if _crew_collapsed else "收起"
	var toggle_ic := "res://assets/icons/ico_arrow_down.png" if _crew_collapsed else "res://assets/icons/ico_arrow_up.png"
	if ResourceLoader.exists(toggle_ic):
		_crew_toggle_btn.icon = load(toggle_ic)

	var sum_h := 0.0
	var sum_w := 0.0
	var sum_m := 0.0
	var warn_cnt := 0
	for i in range(mini(_crew_cards.size(), sim.crew_agents.size())):
		var ag: Dictionary = sim.crew_agents[i]
		var card: Dictionary = _crew_cards[i]
		var alive: bool = bool(ag.get("alive", true))
		var nm := String(ag.get("name", "队员"))
		var role := String(ag.get("role", "值守"))
		var st := String(ag.get("state", "巡检"))
		var sched_lbl := sim.get_duty_label(String(ag.get("scheduled_duty", "farm")))
		var det := String(ag.get("status_detail", ""))
		var hu := float(ag.get("hunger", 0.0))
		var wa := float(ag.get("warmth", 0.0))
		var mo := float(ag.get("morale", 0.0))
		if alive:
			sum_h += hu
			sum_w += wa
			sum_m += mo
			if hu < 35.0 or wa < 35.0 or mo < 35.0:
				warn_cnt += 1
		else:
			warn_cnt += 1

		var name_lbl: Label = card["name_lbl"]
		var duty_lbl: Label = card["duty_lbl"]
		var detail_lbl: Label = card["detail_lbl"]
		name_lbl.text = "%s · %s" % [nm, role]
		duty_lbl.text = "[已倒下]" if not alive else "[%s]" % st
		duty_lbl.add_theme_color_override("font_color", Color(1.0, 0.42, 0.38) if not alive else Color(0.58, 0.90, 1.0))
		detail_lbl.text = "班次:%s · %s" % [sched_lbl, det] if alive else "需要救援 · 已失能"
		var tinfo := sim.get_crew_trait_info(i)
		var pos_arr: Array = tinfo.get("positive", [])
		var neg_arr: Array = tinfo.get("negative", [])
		var pos_txt := "、".join(pos_arr) if pos_arr.size() > 0 else "-"
		var neg_txt := "、".join(neg_arr) if neg_arr.size() > 0 else "-"
		var eff_pct := int(round(float(ag.get("efficiency", 1.0)) * 100.0))
		var mstate := String(ag.get("morale_state", "normal"))
		var mstate_lbl := sim.get_morale_state_label(mstate)
		var trait_lbl: Label = card["trait_lbl"]
		if alive:
			trait_lbl.text = "%s·%s ｜ 效率%d%% %s" % [pos_txt, neg_txt, eff_pct, mstate_lbl]
		else:
			trait_lbl.text = "特质:%s·%s" % [pos_txt, neg_txt]
		if mstate == "breakdown":
			trait_lbl.add_theme_color_override("font_color", Color(1.0, 0.42, 0.38))
		elif mstate == "encouraged":
			trait_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.40))
		else:
			trait_lbl.add_theme_color_override("font_color", Color(0.84, 0.82, 0.96))

		_update_mini_bar(card["hunger"], hu, alive)
		_update_mini_bar(card["warmth"], wa, alive)
		_update_mini_bar(card["morale"], mo, alive)

	if sim.alive_crew_count > 0:
		var div := float(sim.alive_crew_count)
		var warn_str := " ｜ 告警 %d 人" % warn_cnt if warn_cnt > 0 else " ｜ 状态稳定"
		_crew_collapsed_summary.text = "均饱 %.0f · 均温 %.0f · 均士 %.0f%s" % [sum_h / div, sum_w / div, sum_m / div, warn_str]
		_crew_collapsed_summary.add_theme_color_override("font_color", Color(1.0, 0.72, 0.38) if warn_cnt > 0 else Color(0.84, 0.94, 1.0))
	else:
		_crew_collapsed_summary.text = "全体队员已失能"
		_crew_collapsed_summary.add_theme_color_override("font_color", Color(1.0, 0.42, 0.38))

	var sel_crop := config_loader.get_crop(sim.selected_crop_id)
	_btn_crop.text = "种子 [C]\n%s" % String(sel_crop.get("name", sim.selected_crop_id))

	# Inspector Panel content
	var cell := view.hover_cell
	if not sim.grid.in_bounds(cell.x, cell.y) or _is_pointer_over_hud(_mouse_screen_pos):
		cell = view.selected_cell
	if sim.grid.in_bounds(cell.x, cell.y):
		var info := sim.grid.get_cell_summary(cell.x, cell.y)
		_inspector_title.text = "坐标 (%d, %d) · %s" % [cell.x, cell.y, String(info["module_name"])]
		var lines: Array[String] = [
			"温 %.1f℃ · 光 %d%% · 湿 %d%% · CO2 %d" % [
				float(info["temperature"]),
				int(round(float(info["light"]))),
				int(round(float(info["humidity"]))),
				int(round(float(info["co2"]))),
			],
		]
		var mid := String(info["module_id"])
		if not mid.is_empty():
			if not bool(info["fixed"]):
				var dur := int(round(float(info["durability"])))
				var op_str := "故障：%s" % String(info["fault_label"]) if bool(info["faulted"]) else ("停机节能" if not bool(info["enabled"]) else "运行正常")
				lines.append("耐久 %d%% · %s" % [dur, op_str])
				if bool(info["faulted"]):
					lines.append(String(info["fault_desc"]))
				else:
					lines.append(String(info["module_desc"]))
			else:
				lines.append("固定设施 · %s" % String(info["module_desc"]))
				if mid == "kitchen_hub":
					var max_m2 := int(sim.crew_rules.get("max_hot_meals", 12))
					lines.append("生鲜 %d 份（最低保鲜 %d%%）｜ 储温 %.1f℃（腐败 %.2fx）" % [
						sim.food, int(round(sim.min_freshness_pct)), sim.effective_storage_temp, sim.spoil_rate_mult
					])
					lines.append("热餐 %d/%d（+52饱 +18温 +8士）｜ 累计腐败 %d" % [sim.hot_meals, max_m2, sim.total_spoiled_food])
			if mid == "heater" and sim.is_peak_heating_active and not bool(info["faulted"]):
				lines.append("渡峰增热激活：产热 +38% / 耗电 +45%（储能协同）")
		else:
			lines.append("地块：%s" % String(info["terrain_name"]))

		var b_leak := float(info.get("boundary_leak_mult", 1.0))
		if b_leak > 1.3 and int(info["terrain"]) == GreenhouseGrid.TERRAIN_FLOOR:
			var b_tag := "临近气闸门" if bool(info.get("touches_airlock", false)) else ("临近采光窗" if bool(info.get("touches_window", false)) else "临近拐角墙")
			lines.append("边界散热 %.2fx（%s，寒夜热损加剧）" % [b_leak, b_tag])

		if not String(info["crop_id"]).is_empty():
			var pct := int(round(float(info["crop_progress"]) * 100.0))
			var gf := sim.get_cell_growth_rate(cell.x, cell.y)
			var rate_pct := int(round(float(gf.get("total", 0.0)) * 100.0))
			var status := ""
			if bool(gf.get("faulted", false)):
				status = "种植架故障停长（需抢修）"
			elif bool(info["crop_mature"]):
				status = "可收获（左键点击）"
			elif bool(info["crop_frozen"]):
				status = "低温休眠，需增温!"
			else:
				var tend_s := "·照料" if bool(info.get("tended", false)) else ""
				status = "生长 %d%%（效率 %d%%%s）" % [pct, rate_pct, tend_s]
			lines.append("作物：%s · %s" % [String(info["crop_name"]), status])
		_inspector_body.text = "\n".join(lines)

		if view.active_tool != "inspect":
			var hchk := compute_hover_info(cell, view.active_tool)
			_inspector_status_label.text = String(hchk.get("status", ""))
			_inspector_status_label.add_theme_color_override("font_color", hchk.get("status_col", Color.WHITE))
			_inspector_status_label.visible = not _inspector_status_label.text.is_empty()
		else:
			_inspector_status_label.visible = false

		# Action buttons operate on selected_cell
		var sc := view.selected_cell
		if view.active_tool == "inspect" and sim.grid.in_bounds(sc.x, sc.y):
			var sinfo := sim.grid.get_cell_summary(sc.x, sc.y)
			var smid := String(sinfo["module_id"])
			var is_buildable_mod := (not smid.is_empty()) and (not bool(sinfo["fixed"]))
			_inspector_actions_row.visible = is_buildable_mod
			if is_buildable_mod:
				var rcost := sim.get_repair_cost(sc.x, sc.y, false)
				var sfault := bool(sinfo["faulted"])
				var sdur := float(sinfo["durability"])
				if sfault:
					_inspector_repair_btn.text = "抢修[F] -%d材" % rcost
					_inspector_repair_btn.disabled = false
				elif sdur < 98.0:
					_inspector_repair_btn.text = "保养[F] -%d材" % rcost
					_inspector_repair_btn.disabled = false
				else:
					_inspector_repair_btn.text = "完好 100%"
					_inspector_repair_btn.disabled = true
				_inspector_toggle_btn.text = "启用[E]" if not bool(sinfo["enabled"]) else "停机[E]"
				_inspector_toggle_btn.disabled = not bool(sinfo["toggleable"])
			_inspector_crop_btn.visible = (smid == "planter")
			_inspector_kitchen_row.visible = (smid == "kitchen_hub")
			if smid == "kitchen_hub":
				var rcost_k := int(sim.food_rules.get("cook_raw_cost", 2))
				var max_mk := int(sim.crew_rules.get("max_hot_meals", 12))
				_inspector_cook_btn.text = "烹热餐[K] -%d粮" % rcost_k
				_inspector_cook_btn.disabled = (sim.food < rcost_k or sim.hot_meals >= max_mk)
				_inspector_cold_btn.button_pressed = sim.cold_storage_enabled
				_inspector_cold_btn.text = "冷储:开[T]" if sim.cold_storage_enabled else "冷储:关[T]"
		else:
			_inspector_actions_row.visible = false
			_inspector_crop_btn.visible = false
			_inspector_kitchen_row.visible = false
	else:
		_inspector_title.text = "冰原温室站概览"
		_inspector_body.text = "F 检修 · E 启停 · V 换种 · J 排班 · G 应急 · K 烹餐 · T 冷储 · B 渡峰 · N 场景/难度\n1-6 建造 · X 拆除 · H/L/U/O 四层视图 · Space 暂停\nZ 存档 · F9 读档 · Y 科技 · P 统计（日末自动存档）"
		_inspector_status_label.visible = false
		_inspector_actions_row.visible = false
		_inspector_crop_btn.visible = false
		_inspector_kitchen_row.visible = false

	_refresh_hover_card()


func _update_mini_bar(pack: Dictionary, val: float, alive: bool) -> void:
	var lbl: Label = pack["label"]
	var bar: ProgressBar = pack["bar"]
	var prefix: String = pack["prefix"]
	var base_col: Color = pack["base_col"]
	var iv := int(round(val))
	lbl.text = "%s %d" % [prefix, iv] if alive else "%s --" % prefix
	bar.value = val if alive else 0.0
	var col := base_col
	if not alive or val < 25.0:
		col = Color(0.98, 0.36, 0.34)
	elif val < 45.0:
		col = Color(1.0, 0.72, 0.32)
	bar.add_theme_stylebox_override("fill", _make_bar_style(col, 2))


func _count_player_built_modules() -> int:
	if sim == null:
		return 0
	var n := 0
	for i in range(sim.grid.module_ids.size()):
		if not sim.grid.module_ids[i].is_empty() and sim.grid.fixed_flags[i] == 0:
			n += 1
	return n


func _count_crew_morale_state(state_id: String) -> int:
	if sim == null:
		return 0
	var n := 0
	for ag in sim.crew_agents:
		if bool(ag.get("alive", true)) and String(ag.get("morale_state", "normal")) == state_id:
			n += 1
	return n


func get_hud_state() -> Dictionary:
	var hchk := compute_hover_info(view.hover_cell, view.active_tool) if (sim != null and view != null) else {}
	var sel_dur := 100.0
	var sel_fault := false
	var sel_enabled := true
	var sel_crop := ""
	if sim != null and view != null and sim.grid.in_bounds(view.selected_cell.x, view.selected_cell.y):
		var si := sim.grid.idx(view.selected_cell.x, view.selected_cell.y)
		sel_dur = snappedf(sim.grid.module_durability[si], 0.1)
		sel_fault = (sim.grid.module_faulted[si] == 1)
		sel_enabled = (sim.grid.module_enabled[si] == 1)
		if sim.grid.module_ids[si] == "planter":
			sel_crop = sim.grid.crop_ids[si]

	var crew_states: Array = []
	if sim != null:
		var crew_idx_iter := 0
		for ag in sim.crew_agents:
			var tinfo := sim.get_crew_trait_info(crew_idx_iter)
			var t_names: Array = []
			for t_item in (tinfo.get("traits", []) as Array):
				if t_item is Dictionary:
					t_names.append(String((t_item as Dictionary).get("name", "")))
			crew_states.append({
				"id": String(ag.get("id", "")),
				"name": String(ag.get("name", "")),
				"scheduled": String(ag.get("scheduled_duty", "")),
				"active": String(ag.get("active_duty", "")),
				"state": String(ag.get("state", "")),
				"detail": String(ag.get("status_detail", "")),
				"work_progress": snappedf(float(ag.get("work_progress", 0.0)), 0.01),
				"morale": snappedf(float(ag.get("morale", 0.0)), 0.1),
				"morale_state": String(ag.get("morale_state", "normal")),
				"morale_state_label": sim.get_morale_state_label(String(ag.get("morale_state", "normal"))),
				"efficiency": snappedf(float(ag.get("efficiency", 1.0)), 0.01),
				"traits": t_names,
				"trait_positive": tinfo.get("positive", []),
				"trait_negative": tinfo.get("negative", []),
			})
			crew_idx_iter += 1

	return {
		"ready": sim != null and _ui_root != null,
		"frame": _frame_count,
		"stress_mode": _stress_mode,
		"perf_overlay_visible": _perf_overlay_visible,
		"render_particles": int((view.get_render_stats() as Dictionary).get("particle_instances", 0)) if view != null else 0,
		"render_entities": int((view.get_render_stats() as Dictionary).get("rendered_entities_total", 0)) if view != null else 0,
		"render_batch_layers": int((view.get_render_stats() as Dictionary).get("entity_batch_layers", 0)) if view != null else 0,
		"render_batch_instances": int((view.get_render_stats() as Dictionary).get("entity_batch_instances", 0)) if view != null else 0,
		"static_base_builds": int((view.get_render_stats() as Dictionary).get("static_base_builds", 0)) if view != null else 0,
		"perf_avg_fps": snappedf(_perf_avg_fps, 0.01),
		"perf_min_fps_1s": snappedf(_perf_min_fps_1s, 0.01),
		"perf_samples_count": _perf_samples.size(),
		"perf_mem_mb": snappedf(float(_perf_last_sample.get("mem_mb", 0.0)), 0.01),
		"perf_js_heap_mb": snappedf(float(_perf_last_sample.get("js_heap_mb", -1.0)), 0.01),
		"perf_orphans": int(_perf_last_sample.get("orphans", 0)),
		"day": sim.day if sim else 0,
		"slot": String(sim.get_current_slot().get("name", "")) if sim else "",
		"slot_index": sim.slot_index if sim else 0,
		"sim_seconds": snappedf(sim.total_sim_seconds, 0.01) if sim else 0.0,
		"speed": sim.speed_scale if sim else 0.0,
		"paused": sim.speed_scale <= 0.01 if sim else false,
		"pause_overlay_visible": _pause_overlay.visible if _pause_overlay else false,
		"overlay": view.overlay_mode if view else "none",
		"legend_visible": _legend_panel.visible if _legend_panel else false,
		"schedule_open": _schedule_panel.visible if _schedule_panel else false,
		"tool": view.active_tool if view else "inspect",
		"materials": sim.materials if sim else 0,
		"food": sim.food if sim else 0,
		"water": snappedf(sim.water, 0.1) if sim else 0.0,
		"hot_meals": sim.hot_meals if sim else 0,
		"power_use": sim.power_use if sim else 0.0,
		"power_gen": sim.power_gen if sim else 0.0,
		"battery_capacity": sim.battery_capacity if sim else 0.0,
		"faulted_modules": sim.faulted_module_count if sim else 0,
		"worn_modules": sim.worn_module_count if sim else 0,
		"total_repairs": sim.total_repairs if sim else 0,
		"total_cooked": sim.total_cooked_batches if sim else 0,
		"fresh_lots_count": sim.fresh_lots.size() if sim else 0,
		"avg_freshness": snappedf(sim.avg_freshness_pct, 0.1) if sim else 100.0,
		"min_freshness": snappedf(sim.min_freshness_pct, 0.1) if sim else 100.0,
		"total_spoiled": sim.total_spoiled_food if sim else 0,
		"cold_storage": sim.cold_storage_enabled if sim else false,
		"storage_temp": snappedf(sim.effective_storage_temp, 0.1) if sim else 12.0,
		"spoil_rate_mult": snappedf(sim.spoil_rate_mult, 0.01) if sim else 1.0,
		"event_state": sim.event_state if sim else "calm",
		"event_id": sim.current_event_id if sim else "",
		"event_name": String(sim.get_event_summary().get("name", "")) if sim else "",
		"event_timer": snappedf(sim.event_timer, 0.1) if sim else 0.0,
		"event_mitigated": sim.event_mitigated if sim else false,
		"events_triggered": sim.events_triggered_count if sim else 0,
		"events_mitigated": sim.events_mitigated_count if sim else 0,
		"outdoor_temp": snappedf(sim.get_outdoor_temp(), 0.1) if sim else -22.0,
		"night_cold_severity": snappedf(sim.night_cold_severity, 0.01) if sim else 0.0,
		"peak_heating_mode": sim.peak_heating_mode if sim else "auto",
		"peak_heating_active": sim.is_peak_heating_active if sim else false,
		"heat_loss_index": snappedf(sim.current_heat_loss_index, 0.1) if sim else 0.0,
		"avg_temp": snappedf(sim.avg_indoor_temp, 0.1) if sim else 0.0,
		"avg_light": snappedf(sim.avg_indoor_light, 0.1) if sim else 0.0,
		"avg_humidity": snappedf(sim.avg_indoor_humidity, 0.1) if sim else 0.0,
		"avg_co2": snappedf(sim.avg_indoor_co2, 0.1) if sim else 0.0,
		"crop_count": config_loader.crop_order.size() if config_loader else 0,
		"crop_ids": config_loader.crop_order.duplicate() if config_loader else [],
		"module_count": config_loader.buildable_ids.size() if config_loader else 0,
		"buildable_modules": config_loader.buildable_ids.duplicate() if config_loader else [],
		"selected_planter_crop": sel_crop,
		"selected_module_durability": sel_dur,
		"selected_module_faulted": sel_fault,
		"selected_module_enabled": sel_enabled,
		"comm_pct": snappedf(sim.comm_repair_pct, 0.1) if sim else 0.0,
		"crew_alive": sim.alive_crew_count if sim else 0,
		"crew_collapsed": _crew_collapsed,
		"crew_list_visible": _crew_list_box.visible if _crew_list_box else false,
		"crew_schedules": sim.crew_schedules.duplicate(true) if sim else [],
		"crew_states": crew_states,
		"selected_crop": sim.selected_crop_id if sim else "",
		"muted": sfx.muted if sfx else false,
		"sfx_loaded": sfx.get_loaded_count() if sfx else 0,
		"master_volume": snappedf(sfx.volume, 0.01) if sfx else 0.8,
		"master_volume_pct": sfx.get_volume_percent() if sfx else 80,
		"sfx_recent": _recent_sfx_log(),
		"sfx_play_counts": sfx.get_play_counts() if sfx else {},
		"tutorial_visible": _tutorial_panel.visible if _tutorial_panel else false,
		"tutorial_status": _tutorial_status,
		"tutorial_step": _tutorial_step + 1,
		"tutorial_step_index": _tutorial_step,
		"tutorial_total": TUTORIAL_TOTAL,
		"tutorial_step_key": String((TUTORIAL_STEP_DEFS[_tutorial_step] as Dictionary).get("key", "")),
		"tutorial_step_name": String((TUTORIAL_STEP_DEFS[_tutorial_step] as Dictionary).get("name", "")),
		"tutorial_title": String((TUTORIAL_STEP_DEFS[_tutorial_step] as Dictionary).get("title", "")),
		"tutorial_skipped": _tutorial_status == "skipped",
		"tutorial_completed": _tutorial_status == "completed",
		"hover_cell": [view.hover_cell.x, view.hover_cell.y] if view else [-1, -1],
		"hover_blocked": bool(hchk.get("blocked", false)),
		"hover_reason": String(hchk.get("reason", "")),
		"hover_card_visible": _hover_card.visible if _hover_card else false,
		"outcome": sim.game_outcome if sim else "playing",
		"target_days": sim.target_days if sim else 30,
		"event_total": config_loader.event_order.size() if config_loader else 0,
		"hazard_event_count": config_loader.hazard_order.size() if config_loader else 0,
		"decision_event_count": config_loader.decision_order.size() if config_loader else 0,
		"scenario_id": sim.current_scenario_id if sim else "",
		"scenario_name": String(sim.get_scenario_info().get("name", "")) if sim else "",
		"scenario_days": int(sim.get_scenario_info().get("days", 0)) if sim else 0,
		"scenario_difficulty": String(sim.get_scenario_info().get("difficulty", "")) if sim else "",
		"scenario_count": config_loader.scenario_order.size() if config_loader else 0,
		"scenario_ids": config_loader.scenario_order.duplicate() if config_loader else [],
		"scenario_panel_open": _scenario_panel.visible if _scenario_panel else false,
		"grid_width": sim.grid.width if sim else 0,
		"grid_height": sim.grid.height if sim else 0,
		"built_module_count": _count_player_built_modules(),
		"decision_pending": sim.has_pending_decision() if sim else false,
		"decision_id": sim.pending_decision_id if sim else "",
		"decision_name": String(sim.get_pending_decision_summary().get("name", "")) if sim else "",
		"decision_choice_count": sim.decisions_resolved_count if sim else 0,
		"decision_history_count": sim.decision_history.size() if sim else 0,
		"active_modifiers": sim.get_active_modifier_summaries() if sim else [],
		"modifier_count": sim.active_modifiers.size() if sim else 0,
		"scenario_outdoor_delta": sim.scenario_outdoor_temp_delta if sim else 0.0,
		"tech_panel_open": _tech_panel.visible if _tech_panel else false,
		"stats_panel_open": _stats_panel.visible if _stats_panel else false,
		"tech_count": config_loader.tech_order.size() if config_loader else 0,
		"tech_branch_count": config_loader.tech_branch_order.size() if config_loader else 0,
		"tech_unlocked_count": sim.unlocked_tech_ids.size() if sim else 0,
		"tech_unlocked_ids": sim.unlocked_tech_ids.duplicate() if sim else [],
		"research_points": snappedf(sim.research_points, 0.1) if sim else 0.0,
		"work_hours": snappedf(sim.work_hours, 0.1) if sim else 0.0,
		"tech_growth_mult": snappedf(sim.get_tech_mult("growth_mult"), 0.001) if sim else 1.0,
		"tech_battery_cap_mult": snappedf(sim.get_tech_mult("battery_cap_mult"), 0.001) if sim else 1.0,
		"tech_power_gen_mult": snappedf(sim.get_tech_mult("power_gen_mult"), 0.001) if sim else 1.0,
		"tech_leak_mult": snappedf(sim.get_tech_mult("leak_mult"), 0.001) if sim else 1.0,
		"tech_research_rate_mult": snappedf(sim.get_tech_mult("research_rate_mult"), 0.001) if sim else 1.0,
		"total_power_generated": snappedf(sim.total_power_generated, 0.01) if sim else 0.0,
		"total_power_used": snappedf(sim.total_power_used, 0.01) if sim else 0.0,
		"total_food_produced": sim.total_food_produced if sim else 0,
		"total_food_consumed": sim.total_food_consumed if sim else 0,
		"total_food_harvest": sim.total_harvest_food if sim else 0,
		"total_faults": sim.total_faults if sim else 0,
		"stat_samples_count": sim.stat_samples.size() if sim else 0,
		"stat_history_days": sim.stats_history.size() if sim else 0,
		"crew_avg_morale": snappedf(sim.avg_crew_morale, 0.1) if sim else 0.0,
		"crew_breakdown_count": _count_crew_morale_state("breakdown"),
		"crew_encouraged_count": _count_crew_morale_state("encouraged"),
		"save_version": SaveManager.SAVE_VERSION,
		"save_exists": bool(_save_meta_cache.get("exists", false)),
		"save_valid": bool(_save_meta_cache.get("valid", false)),
		"save_reason": String(_save_meta_cache.get("reason", "")),
		"save_kind": String(_save_meta_cache.get("kind", "")),
		"save_saved_at": String(_save_meta_cache.get("saved_at", "")),
		"save_meta_day": int((_save_meta_cache.get("summary", {}) as Dictionary).get("day", 0)) if _save_meta_cache.get("summary", {}) is Dictionary else 0,
		"save_meta_scenario": String((_save_meta_cache.get("summary", {}) as Dictionary).get("scenario_id", "")) if _save_meta_cache.get("summary", {}) is Dictionary else "",
		"save_loaded_on_start": _save_loaded_on_start,
		"save_last_ok": _last_save_ok,
		"save_last_message": _last_save_message,
		"achievements_total": _achievement_manager.defs.size() if _achievement_manager != null else 0,
		"achievements_unlocked_count": _achievement_manager.get_unlocked_count() if _achievement_manager != null else 0,
		"achievements_unlocked_ids": _achievement_manager.unlocked.keys() if _achievement_manager != null else [],
		"achievement_popup_visible": _achievement_popup.visible if _achievement_popup != null else false,
		"achievement_popup_id": _achievement_popup_id,
		"achievement_popup_name": _achievement_popup_name,
		"difficulty_mode": sim.difficulty_mode if sim else "standard",
		"difficulty_name": String(sim.get_difficulty_info().get("name", "标准")) if sim else "标准",
		"difficulty_count": config_loader.difficulty_order.size() if config_loader else 0,
		"difficulty_ids": config_loader.difficulty_order.duplicate() if config_loader else [],
		"is_endless": sim.difficulty_endless if sim else false,
		"pressure_factor": snappedf(sim.pressure_factor, 0.001) if sim else 0.0,
		"pressure_outdoor_delta": snappedf(sim.pressure_outdoor_delta, 0.01) if sim else 0.0,
		"pressure_night_delta": snappedf(sim.pressure_night_delta, 0.01) if sim else 0.0,
		"pressure_wear_mult": snappedf(sim.pressure_wear_mult, 0.001) if sim else 1.0,
		"chain_count": config_loader.chain_order.size() if config_loader else 0,
		"chains_done": _count_chains_done(),
		"chain_history_count": sim.chain_history.size() if sim else 0,
		"chain_last_ending": _last_chain_ending(),
		"chain_summaries": sim.get_chain_summaries() if sim else [],
	}


func _recent_sfx_log() -> Array:
	if sfx == null:
		return []
	var log_arr: Array = sfx.get_play_log()
	if log_arr.size() > 16:
		log_arr = log_arr.slice(log_arr.size() - 16)
	return log_arr


func _build_perf_overlay() -> void:
	_perf_panel = PanelContainer.new()
	_perf_panel.anchor_left = 1.0
	_perf_panel.anchor_right = 1.0
	_perf_panel.anchor_top = 1.0
	_perf_panel.anchor_bottom = 1.0
	_perf_panel.offset_left = -318
	_perf_panel.offset_right = -12
	_perf_panel.offset_top = -200
	_perf_panel.offset_bottom = -78
	_perf_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_perf_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.04, 0.08, 0.13, 0.90), Color(0.32, 0.72, 0.86, 0.75), 6, 6, 4))
	_perf_panel.visible = _perf_overlay_visible
	hud_layer.add_child(_perf_panel)
	_perf_label = Label.new()
	_perf_label.add_theme_font_size_override("font_size", 11)
	_perf_label.add_theme_color_override("font_color", Color(0.72, 0.94, 1.0, 0.96))
	_perf_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_perf_panel.add_child(_perf_label)
	_refresh_perf_overlay()


func toggle_perf_overlay() -> bool:
	_perf_overlay_visible = not _perf_overlay_visible
	if _perf_panel != null:
		_perf_panel.visible = _perf_overlay_visible
	_refresh_perf_overlay()
	_publish_web_state()
	return _perf_overlay_visible


func _tick_perf(delta: float) -> void:
	_perf_elapsed += delta
	_perf_frames += 1
	_perf_sec_frames += 1
	_perf_sec_timer += delta
	if _perf_sec_timer >= 1.0:
		var fps_1s := float(_perf_sec_frames) / _perf_sec_timer
		_perf_last_fps = fps_1s
		if _perf_min_fps_1s <= 0.0:
			_perf_min_fps_1s = fps_1s
			_perf_max_fps_1s = fps_1s
		else:
			_perf_min_fps_1s = minf(_perf_min_fps_1s, fps_1s)
			_perf_max_fps_1s = maxf(_perf_max_fps_1s, fps_1s)
		_perf_avg_fps = float(_perf_frames) / maxf(_perf_elapsed, 0.001)
		_record_perf_sample(fps_1s)
		_perf_sec_frames = 0
		_perf_sec_timer = 0.0


func _record_perf_sample(fps_1s: float) -> void:
	var stats: Dictionary = view.get_render_stats() if view != null else {}
	var mem_static_mb := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
	if mem_static_mb <= 0.0:
		mem_static_mb = OS.get_static_memory_usage() / 1048576.0
	var objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var primitives := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var js_heap_mb := -1.0
	if OS.has_feature("web"):
		var hv: Variant = JavaScriptBridge.eval("(typeof performance !== 'undefined' && performance.memory) ? performance.memory.usedJSHeapSize : -1", true)
		if typeof(hv) == TYPE_FLOAT or typeof(hv) == TYPE_INT:
			js_heap_mb = float(hv) / 1048576.0
	var sample := {
		"t": snappedf(_perf_elapsed, 0.01),
		"fps": snappedf(fps_1s, 0.01),
		"mem_mb": snappedf(mem_static_mb, 0.01),
		"js_heap_mb": snappedf(js_heap_mb, 0.01),
		"objects": objects,
		"orphans": orphans,
		"draw_calls": draw_calls,
		"primitives": primitives,
		"entities": int(stats.get("rendered_entities_total", 0)),
		"particles": int(stats.get("particle_instances", 0)),
		"batch_instances": int(stats.get("entity_batch_instances", 0)),
		"static_base_builds": int(stats.get("static_base_builds", 0)),
	}
	_perf_last_sample = sample
	_perf_samples.append(sample)
	if _perf_samples.size() > 240:
		_perf_samples = _perf_samples.slice(_perf_samples.size() - 240)
	_refresh_perf_overlay()
	_publish_web_perf()


func _refresh_perf_overlay() -> void:
	if _perf_label == null:
		return
	var stats: Dictionary = view.get_render_stats() if view != null else {}
	var s: Dictionary = _perf_last_sample
	var js_txt := "n/a"
	if s.has("js_heap_mb") and float(s.get("js_heap_mb", -1.0)) >= 0.0:
		js_txt = "%.1fMB" % float(s.get("js_heap_mb", 0.0))
	_perf_label.text = "FPS %.1f (1s min %.1f / avg %.1f)\n实体 %d = 粒子 %d + 批次 %d (%d 层)\n静态底图重建 %d 次 · 绘制调用 %d\n内存 静态 %.1fMB / JS %s\n节点 %d · 孤儿 %d" % [
		_perf_last_fps,
		_perf_min_fps_1s,
		_perf_avg_fps,
		int(stats.get("rendered_entities_total", 0)),
		int(stats.get("particle_instances", 0)),
		int(stats.get("entity_batch_instances", 0)),
		int(stats.get("entity_batch_layers", 0)),
		int(stats.get("static_base_builds", 0)),
		int(s.get("draw_calls", 0)),
		float(s.get("mem_mb", 0.0)),
		js_txt,
		int(s.get("objects", 0)),
		int(s.get("orphans", 0)),
	]


func _publish_web_perf() -> void:
	if not OS.has_feature("web"):
		return
	var stats: Dictionary = view.get_render_stats() if view != null else {}
	var payload := {
		"ready": true,
		"stress_mode": _stress_mode,
		"elapsed": snappedf(_perf_elapsed, 0.01),
		"avg_fps": snappedf(_perf_avg_fps, 0.01),
		"min_fps_1s": snappedf(_perf_min_fps_1s, 0.01),
		"max_fps_1s": snappedf(_perf_max_fps_1s, 0.01),
		"last_fps": snappedf(_perf_last_fps, 0.01),
		"last_sample": _perf_last_sample,
		"samples_count": _perf_samples.size(),
		"recent_samples": _perf_samples.slice(maxi(0, _perf_samples.size() - 8)),
		"render": stats,
	}
	JavaScriptBridge.eval("window.__tundraPerf = " + JSON.stringify(payload) + ";", false)


func _publish_web_state() -> void:
	if OS.has_feature("web"):
		var payload := JSON.stringify(get_hud_state())
		JavaScriptBridge.eval("window.__tundraState = " + payload + ";", false)
