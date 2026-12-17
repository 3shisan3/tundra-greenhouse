class_name GreenhouseSimulation
extends RefCounted

signal state_changed
signal harvest_happened(cell: Vector2i, crop_name: String, food_gain: int, mat_gain: int)
signal day_changed(new_day: int)
signal toast_message(text: String, is_error: bool)
signal outcome_changed(outcome: String, reason: String)
signal module_faulted(cell: Vector2i, module_name: String, fault_label: String)
signal module_repaired(cell: Vector2i, module_name: String)
signal event_forecasted(event_id: String, title: String, countdown_sec: float)
signal event_started(event_id: String, title: String, desc: String)
signal event_resolved(event_id: String, title: String, mitigated: bool)
signal food_spoiled(crop_name: String, amount: int)
signal meal_cooked(hot_meals_total: int, raw_used: int)
signal decision_offered(event_id: String, title: String, desc: String, options: Array)
signal decision_resolved(event_id: String, option_label: String, summary: String)
signal scenario_changed(scenario_id: String, scenario_name: String)
signal tech_unlocked(tech_id: String, tech_name: String)
signal crew_morale_changed(crew_idx: int, crew_name: String, new_state: String)
signal chain_progressed(chain_id: String, chain_name: String, summary: String)
signal chain_completed(chain_id: String, chain_name: String, ending_title: String, ending_desc: String)

const DUTY_ORDER: Array[String] = ["farm", "cook", "repair", "comm", "rest"]
const DUTY_NAMES := {
	"farm": "农耕",
	"cook": "炊事",
	"repair": "维修",
	"comm": "通讯",
	"rest": "休整",
}
const SAVE_VERSION: int = 2
const MORALE_STATE_LABELS := {
	"normal": "稳定",
	"encouraged": "鼓舞",
	"breakdown": "崩溃",
}
const MORALE_BREAKDOWN_THRESHOLD: float = 18.0
const MORALE_ENCOURAGED_THRESHOLD: float = 85.0
const PEAK_MODE_ORDER: Array[String] = ["auto", "boost", "eco"]
const PEAK_MODE_NAMES := {
	"auto": "智能渡峰",
	"boost": "强制增热",
	"eco": "节能保温",
}

var config_loader: ConfigLoader
var grid: GreenhouseGrid

# Resources
var materials: int = 180
var food: int = 24
var water: float = 100.0
var hot_meals: int = 2
var battery_charge: float = 65.0
var battery_capacity: float = 100.0
var base_battery_cap: float = 100.0

# Power
var power_gen: float = 0.0
var power_use: float = 0.0
var net_power: float = 0.0
var power_efficiency: float = 1.0
var is_brownout: bool = false

# Time & schedule
var day: int = 1
var target_days: int = 30
var slot_index: int = 0
var slot_elapsed: float = 0.0
var slot_duration: float = 18.0
var speed_scale: float = 1.0
var total_sim_seconds: float = 0.0
var slots: Array[Dictionary] = []

# Thermal parameters & M1-7 night/boundary/peak synergy
var thermal_timer: float = 0.0
var thermal_interval: float = 0.25
var diffusion_rate: float = 0.16
var outdoor_leak_rate: float = 0.018
var wall_leak_rate: float = 0.025
var night_temp_drop: float = 10.0
var night_leak_bonus: float = 0.65
var peak_heater_heat_mult: float = 1.38
var peak_heater_power_mult: float = 1.45
var peak_auto_temp_threshold: float = -30.0
var peak_min_battery_ratio: float = 0.18
var peak_heating_mode: String = "auto" # "auto", "boost", "eco"
var is_peak_heating_active: bool = false
var night_cold_severity: float = 0.0
var current_heat_loss_index: float = 0.0
var min_temp: float = -60.0
var max_temp: float = 42.0

# Crew & food rules
var crew_rules: Dictionary = {}
var food_rules: Dictionary = {}

# M1-6 Fresh produce lots, spoilage & cold storage
var fresh_lots: Array[Dictionary] = []
var cold_storage_enabled: bool = false
var effective_storage_temp: float = 12.0
var spoil_rate_mult: float = 1.0
var avg_freshness_pct: float = 100.0
var min_freshness_pct: float = 100.0
var total_spoiled_food: int = 0
var hot_meal_freshness: float = 100.0

# M1-5 Periodic hazard event system
var event_state: String = "calm" # "calm", "forecast", "active"
var current_event_id: String = ""
var current_event_def: Dictionary = {}
var event_timer: float = 34.0
var event_mitigated: bool = false
var event_cycle_index: int = 0
var events_triggered_count: int = 0
var events_mitigated_count: int = 0
var _event_cycle_cooldown: float = 36.0

# M2-4 Scenario state
var current_scenario_id: String = ""
var scenario_outdoor_temp_delta: float = 0.0
var scenario_night_temp_drop_delta: float = 0.0
var scenario_wall_leak_mult: float = 1.0
var scenario_wear_mult: float = 1.0
var scenario_event_interval_mult: float = 1.0
var scenario_decision_interval_mult: float = 1.0
var scenario_spoil_mult: float = 1.0

# M3-5 Difficulty pressure curve & challenge modes
var difficulty_mode: String = "standard"
var difficulty_endless: bool = false
var difficulty_outdoor_delta: float = 0.0
var difficulty_night_drop_per_day: float = 0.12
var difficulty_outdoor_drop_per_day: float = 0.22
var difficulty_wear_mult: float = 1.0
var difficulty_wear_per_day: float = 0.05
var difficulty_event_mult: float = 1.0
var difficulty_spoil_mult: float = 1.0
var difficulty_max_pressure_days: float = 30.0
var pressure_days: float = 0.0
var pressure_outdoor_delta: float = 0.0
var pressure_night_delta: float = 0.0
var pressure_wear_mult: float = 1.0
var pressure_factor: float = 0.0

# M2-3 Decision events with branch choices & ongoing effects
var decision_timer: float = 30.0
var decision_first_sec: float = 30.0
var decision_interval_sec: float = 40.0
var decision_pending: bool = false
var pending_decision_id: String = ""
var pending_decision_def: Dictionary = {}
var used_decision_ids: Array[String] = []
var decision_history: Array[Dictionary] = []
var chain_states: Dictionary = {}
var chain_history: Array[Dictionary] = []
var active_modifiers: Array[Dictionary] = []
var decision_triggered_count: int = 0
var decisions_resolved_count: int = 0

# M2-5 Tech tree resources & unlocked techs
var research_points: float = 12.0
var work_hours: float = 12.0
var unlocked_tech_ids: Array[String] = []
var research_rate_per_sec: float = 0.0
var work_rate_per_sec: float = 0.0

# M2-6 Operations statistics & trend samples
var total_power_generated: float = 0.0
var total_power_used: float = 0.0
var total_food_produced: int = 0
var total_food_consumed: int = 0
var total_harvest_food: int = 0
var total_faults: int = 0
var stats_history: Array[Dictionary] = []
var stat_samples: Array[Dictionary] = []
var stat_sample_timer: float = 0.0
var day_stat_accum: Dictionary = {}

# Telemetry & outcome
var avg_indoor_temp: float = 12.0
var min_indoor_temp: float = 12.0
var max_indoor_temp: float = 12.0
var avg_indoor_light: float = 35.0
var avg_indoor_humidity: float = 54.0
var avg_indoor_co2: float = 520.0
var active_planters: int = 0
var mature_planters: int = 0
var total_harvested: int = 0
var faulted_module_count: int = 0
var worn_module_count: int = 0
var total_repairs: int = 0
var total_cooked_batches: int = 0
var maintenance_materials_spent: int = 0
var water_recovery_rate: float = 0.0
var water_save_ratio: float = 0.0
var comm_repair_pct: float = 0.0
var alive_crew_count: int = 4
var avg_crew_morale: float = 84.0
var game_outcome: String = "playing" # "playing", "victory", "defeat"
var outcome_reason: String = ""

# Player crop default
var selected_crop_id: String = "frost_sprout"

# Crew agents & shift schedules (M1-4)
var crew_agents: Array[Dictionary] = []
var crew_schedules: Array = [] # Array[Array[String]]: [crew_idx][slot_idx] -> duty_id
var _field_dirty: bool = true


func setup(loader: ConfigLoader) -> void:
	config_loader = loader
	current_scenario_id = loader.default_scenario_id
	grid = GreenhouseGrid.new()
	reset()


func reset() -> void:
	var eff_cfg := config_loader.get_effective_config(current_scenario_id)
	if eff_cfg.is_empty():
		eff_cfg = config_loader.config
	var sc_def := config_loader.get_scenario(current_scenario_id)
	var sc_mods: Dictionary = sc_def.get("modifiers", {}) if not sc_def.is_empty() else {}
	var dmode := config_loader.get_difficulty_mode(difficulty_mode)
	if dmode.is_empty():
		difficulty_mode = config_loader.default_difficulty_mode if not config_loader.difficulty_modes.is_empty() else "standard"
		dmode = config_loader.get_difficulty_mode(difficulty_mode)
	difficulty_endless = bool(dmode.get("endless", false))
	difficulty_outdoor_delta = float(dmode.get("outdoor_temp_delta", 0.0))
	difficulty_night_drop_per_day = float(dmode.get("night_drop_per_day", 0.12))
	difficulty_outdoor_drop_per_day = float(dmode.get("outdoor_drop_per_day", 0.22))
	difficulty_wear_mult = float(dmode.get("wear_mult", 1.0))
	difficulty_wear_per_day = float(dmode.get("wear_per_day", 0.05))
	difficulty_event_mult = float(dmode.get("event_interval_mult", 1.0))
	difficulty_spoil_mult = float(dmode.get("spoil_mult", 1.0))
	difficulty_max_pressure_days = maxf(1.0, float(dmode.get("max_pressure_days", 30.0)))
	scenario_outdoor_temp_delta = float(sc_mods.get("outdoor_temp_delta", 0.0)) + difficulty_outdoor_delta
	scenario_night_temp_drop_delta = float(sc_mods.get("night_temp_drop_delta", 0.0))
	scenario_wall_leak_mult = float(sc_mods.get("wall_leak_mult", 1.0))
	scenario_wear_mult = float(sc_mods.get("wear_mult", 1.0)) * difficulty_wear_mult
	scenario_event_interval_mult = float(sc_mods.get("event_interval_mult", 1.0)) * difficulty_event_mult
	scenario_decision_interval_mult = float(sc_mods.get("decision_interval_mult", 1.0)) * difficulty_event_mult
	scenario_spoil_mult = float(sc_mods.get("spoil_mult", 1.0)) * difficulty_spoil_mult
	grid.setup(config_loader, eff_cfg)
	var start_res: Dictionary = eff_cfg.get("starting_resources", {})
	materials = int(start_res.get("materials", 180))
	food = int(start_res.get("food", 24))
	water = float(start_res.get("water", 100.0))
	hot_meals = 2
	base_battery_cap = float(start_res.get("base_battery_cap", 100.0))
	battery_charge = float(start_res.get("battery_charge", 65.0))

	var time_cfg: Dictionary = eff_cfg.get("time", {})
	target_days = int(time_cfg.get("target_days", 30))
	if difficulty_endless:
		target_days = 0
	slot_duration = float(time_cfg.get("slot_duration_sec", 18.0))
	slots.clear()
	for s in time_cfg.get("slots", []):
		if s is Dictionary:
			slots.append(s)
	if slots.is_empty():
		slots.append({"id": "day", "name": "白昼", "outdoor_temp": -18.0, "ambient_light": 40.0, "tint": [0.9, 0.95, 1.0]})

	var thermal_cfg: Dictionary = eff_cfg.get("thermal", {})
	thermal_interval = float(thermal_cfg.get("step_interval_sec", 0.25))
	diffusion_rate = float(thermal_cfg.get("diffusion_rate", 0.16))
	outdoor_leak_rate = float(thermal_cfg.get("outdoor_leak_rate", 0.018))
	wall_leak_rate = float(thermal_cfg.get("wall_leak_rate", 0.025))
	night_temp_drop = float(thermal_cfg.get("night_temp_drop", 10.0)) + scenario_night_temp_drop_delta
	night_leak_bonus = float(thermal_cfg.get("night_leak_bonus", 0.65))
	peak_heater_heat_mult = float(thermal_cfg.get("peak_heater_heat_mult", 1.38))
	peak_heater_power_mult = float(thermal_cfg.get("peak_heater_power_mult", 1.45))
	peak_auto_temp_threshold = float(thermal_cfg.get("peak_auto_temp_threshold", -30.0))
	peak_min_battery_ratio = float(thermal_cfg.get("peak_min_battery_ratio", 0.18))
	peak_heating_mode = "auto"
	is_peak_heating_active = false
	night_cold_severity = 0.0
	current_heat_loss_index = 0.0
	min_temp = float(thermal_cfg.get("min_temp", -60.0))
	max_temp = float(thermal_cfg.get("max_temp", 42.0))

	crew_rules = eff_cfg.get("crew_rules", {})
	food_rules = eff_cfg.get("food_rules", {})

	# M1-6 Fresh lots initialization (matches starting_resources.food exactly)
	fresh_lots.clear()
	cold_storage_enabled = false
	total_spoiled_food = 0
	hot_meal_freshness = 100.0
	var start_food_total := int(start_res.get("food", 24))
	var potato_part := int(round(float(start_food_total) * 0.58))
	var sprout_part := maxi(0, start_food_total - potato_part)
	if potato_part > 0:
		add_fresh_food("tundra_potato", potato_part)
	if sprout_part > 0:
		add_fresh_food("frost_sprout", sprout_part)

	# M1-5 Event system reset (scaled by scenario difficulty)
	var ev_cfg: Dictionary = config_loader.events_config
	_event_cycle_cooldown = float(ev_cfg.get("cycle_cooldown_sec", 36.0)) * scenario_event_interval_mult
	event_state = "calm"
	current_event_id = ""
	current_event_def = {}
	event_timer = float(ev_cfg.get("first_forecast_sec", 34.0)) * scenario_event_interval_mult
	event_mitigated = false
	event_cycle_index = 0
	events_triggered_count = 0
	events_mitigated_count = 0

	# M2-3 Decision events & ongoing modifiers reset
	decision_first_sec = float(ev_cfg.get("decision_first_sec", 30.0))
	decision_interval_sec = float(ev_cfg.get("decision_interval_sec", 40.0))
	decision_timer = decision_first_sec * scenario_decision_interval_mult
	decision_pending = false
	pending_decision_id = ""
	pending_decision_def = {}
	used_decision_ids.clear()
	decision_history.clear()
	active_modifiers.clear()
	decision_triggered_count = 0
	decisions_resolved_count = 0

	# M3-2 Multi-stage cross-day event chains reset
	chain_states.clear()
	chain_history.clear()
	for cid_init in config_loader.chain_order:
		var ch_init := config_loader.get_chain(cid_init)
		chain_states[cid_init] = {
			"status": "waiting",
			"stage": 0,
			"next_day": maxi(1, int(ch_init.get("trigger_day", 999))),
			"choices": [],
			"ending": "",
			"started_day": 0,
			"completed_day": 0,
		}

	# M2-5 Tech tree reset
	var tech_start: Dictionary = config_loader.tech_config.get("starting_resources", {})
	research_points = float(tech_start.get("research_points", 12.0))
	work_hours = float(tech_start.get("work_hours", 12.0))
	unlocked_tech_ids.clear()
	research_rate_per_sec = 0.0
	work_rate_per_sec = 0.0

	# M2-6 Statistics reset
	total_power_generated = 0.0
	total_power_used = 0.0
	total_food_produced = 0
	total_food_consumed = 0
	total_harvest_food = 0
	total_faults = 0
	stats_history.clear()
	stat_samples.clear()
	stat_sample_timer = 0.0
	day_stat_accum = {"day": 1, "power_gen_sum": 0.0, "power_use_sum": 0.0, "samples": 0, "food_produced": 0, "food_consumed": 0, "harvests": 0, "faults": 0, "repairs": 0}

	day = 1
	slot_index = 0
	slot_elapsed = 0.0
	speed_scale = 1.0
	total_sim_seconds = 0.0
	thermal_timer = 0.0
	total_harvested = 0
	faulted_module_count = 0
	worn_module_count = 0
	total_repairs = 0
	total_cooked_batches = 0
	maintenance_materials_spent = 0
	water_recovery_rate = 0.0
	water_save_ratio = 0.0
	comm_repair_pct = 0.0
	game_outcome = "playing"
	outcome_reason = ""
	if config_loader.crop_order.size() > 0:
		selected_crop_id = config_loader.crop_order[0]

	_update_difficulty_pressure()
	_init_crew_agents()
	_update_peak_heating_state()
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	for _k in range(10):
		_step_thermal(thermal_interval)
		_step_humidity(thermal_interval)
		_step_co2(thermal_interval)
	_update_storage_spoil_telemetry()
	_update_telemetry()
	outcome_changed.emit(game_outcome, outcome_reason)
	state_changed.emit()


func _init_crew_agents() -> void:
	crew_agents.clear()
	crew_schedules.clear()
	var sh := float(crew_rules.get("start_hunger", 84.0))
	var sw := float(crew_rules.get("start_warmth", 86.0))
	var sm := float(crew_rules.get("start_morale", 84.0))
	var slot_cnt := maxi(slots.size(), 4)
	for idx_c in range(config_loader.crew_defs.size()):
		var cdef: Dictionary = config_loader.crew_defs[idx_c]
		var hc: Array = cdef.get("home_cell", [8 + idx_c, 6])
		var cell := Vector2i(int(hc[0]), int(hc[1]))
		var pos := grid.cell_to_world_center(cell.x, cell.y)
		var spec := String(cdef.get("specialty", "repair"))
		var def_sched: Array = cdef.get("default_schedule", [])
		var row: Array[String] = []
		for s_i in range(slot_cnt):
			var d_id := spec
			if s_i < def_sched.size():
				var cand := String(def_sched[s_i])
				if cand in DUTY_ORDER:
					d_id = cand
			row.append(d_id)
		crew_schedules.append(row)

		var init_duty := row[0] if row.size() > 0 else "farm"
		var trait_list: Array = []
		var raw_traits: Variant = cdef.get("traits", [])
		if raw_traits is Array:
			for raw_t in (raw_traits as Array):
				if raw_t is Dictionary:
					trait_list.append((raw_t as Dictionary).duplicate(true))
		var agent_dict := {
			"id": String(cdef.get("id", "crew_%d" % idx_c)),
			"name": String(cdef.get("name", "队员")),
			"role": String(cdef.get("role", "值守")),
			"specialty": spec,
			"sprite": String(cdef.get("sprite", "")),
			"pos": pos,
			"target": pos,
			"target_cell": cell,
			"path": [] as Array[Vector2i],
			"path_goal": cell,
			"wait_sec": 0.3 + float(idx_c) * 0.25,
			"speed": 88.0,
			"accent": cdef.get("accent_color", [0.4, 0.8, 1.0]),
			"hunger": sh,
			"warmth": sw,
			"morale": sm,
			"alive": true,
			"scheduled_duty": init_duty,
			"active_duty": init_duty,
			"work_progress": 0.0,
			"state": get_duty_label(init_duty),
			"status_detail": "就位中",
			"traits": trait_list,
			"morale_state": "normal",
			"efficiency": 1.0,
		}
		agent_dict["morale_state"] = _compute_morale_state(agent_dict, sm)
		crew_agents.append(agent_dict)


func get_duty_label(duty_id: String) -> String:
	return String(DUTY_NAMES.get(duty_id, duty_id))


func get_morale_state_label(state_id: String) -> String:
	return String(MORALE_STATE_LABELS.get(state_id, state_id))


func _trait_sum(agent: Dictionary, key: String) -> float:
	var total := 0.0
	var raw: Variant = agent.get("traits", [])
	if raw is Array:
		for t_raw in (raw as Array):
			if not (t_raw is Dictionary):
				continue
			var eff_raw: Variant = (t_raw as Dictionary).get("effects", {})
			if eff_raw is Dictionary and (eff_raw as Dictionary).has(key):
				total += float((eff_raw as Dictionary)[key])
	return total


func _compute_morale_state(agent: Dictionary, morale_val: float) -> String:
	var breakdown_th := MORALE_BREAKDOWN_THRESHOLD + _trait_sum(agent, "breakdown_threshold_add")
	var encourage_th := MORALE_ENCOURAGED_THRESHOLD + _trait_sum(agent, "encourage_threshold_add")
	if morale_val < breakdown_th:
		return "breakdown"
	if morale_val >= encourage_th:
		return "encouraged"
	return "normal"


func _morale_state_mult(state_id: String) -> float:
	match state_id:
		"breakdown":
			return 0.55
		"encouraged":
			return 1.15
		_:
			return 1.0


func get_crew_trait_info(crew_idx: int) -> Dictionary:
	if crew_idx < 0 or crew_idx >= crew_agents.size():
		return {}
	var ag: Dictionary = crew_agents[crew_idx]
	var pos_names: Array[String] = []
	var neg_names: Array[String] = []
	var items: Array = []
	var raw: Variant = ag.get("traits", [])
	if raw is Array:
		for t_raw in (raw as Array):
			if not (t_raw is Dictionary):
				continue
			var td: Dictionary = t_raw
			var kind := String(td.get("kind", "positive"))
			var nm := String(td.get("name", td.get("id", "")))
			if kind == "negative":
				neg_names.append(nm)
			else:
				pos_names.append(nm)
			items.append({"id": String(td.get("id", "")), "name": nm, "kind": kind, "desc": String(td.get("desc", ""))})
	return {
		"id": String(ag.get("id", "")),
		"name": String(ag.get("name", "")),
		"positive": pos_names,
		"negative": neg_names,
		"traits": items,
		"morale_state": String(ag.get("morale_state", "normal")),
		"morale_state_label": get_morale_state_label(String(ag.get("morale_state", "normal"))),
		"efficiency": float(ag.get("efficiency", 1.0)),
	}


func get_crew_schedule(crew_idx: int, s_idx: int) -> String:
	if crew_idx < 0 or crew_idx >= crew_schedules.size():
		return "farm"
	var row: Array = crew_schedules[crew_idx]
	if s_idx < 0 or s_idx >= row.size():
		return "farm"
	return String(row[s_idx])


func set_crew_schedule(crew_idx: int, s_idx: int, duty_id: String) -> bool:
	if crew_idx < 0 or crew_idx >= crew_schedules.size():
		return false
	if not (duty_id in DUTY_ORDER):
		return false
	var row: Array = crew_schedules[crew_idx]
	if s_idx < 0 or s_idx >= row.size():
		return false
	row[s_idx] = duty_id
	crew_schedules[crew_idx] = row
	if s_idx == (slot_index % maxi(slots.size(), 1)) and crew_idx < crew_agents.size():
		var ag: Dictionary = crew_agents[crew_idx]
		ag["scheduled_duty"] = duty_id
		ag["work_progress"] = 0.0
		ag["path"] = [] as Array[Vector2i]
		crew_agents[crew_idx] = ag
	state_changed.emit()
	return true


func cycle_crew_schedule(crew_idx: int, s_idx: int) -> String:
	var cur := get_crew_schedule(crew_idx, s_idx)
	var pos := DUTY_ORDER.find(cur)
	var nxt := DUTY_ORDER[(pos + 1) % DUTY_ORDER.size()]
	set_crew_schedule(crew_idx, s_idx, nxt)
	return nxt


func apply_schedule_preset(preset_id: String) -> void:
	var slot_cnt := maxi(slots.size(), 4)
	for i in range(crew_schedules.size()):
		var cdef: Dictionary = config_loader.crew_defs[i] if i < config_loader.crew_defs.size() else {}
		var row: Array[String] = []
		if preset_id == "emergency_repair":
			for s_i in range(slot_cnt):
				row.append("repair" if i != 2 else ("cook" if s_i % 2 == 0 else "repair"))
		elif preset_id == "all_comm":
			for s_i in range(slot_cnt):
				if i == 3 or i == 0:
					row.append("comm")
				elif i == 1:
					row.append("farm" if s_i < 3 else "comm")
				else:
					row.append("cook" if s_i == 0 else "comm")
		else:
			var def_sched: Array = cdef.get("default_schedule", [])
			var spec := String(cdef.get("specialty", "farm"))
			for s_i in range(slot_cnt):
				var cand := String(def_sched[s_i]) if s_i < def_sched.size() else spec
				row.append(cand if cand in DUTY_ORDER else spec)
		crew_schedules[i] = row
		if i < crew_agents.size():
			var ag: Dictionary = crew_agents[i]
			ag["scheduled_duty"] = row[slot_index % slot_cnt]
			ag["work_progress"] = 0.0
			ag["path"] = [] as Array[Vector2i]
			crew_agents[i] = ag
	var label := "均衡排班" if preset_id == "balanced" else ("紧急抢修排班" if preset_id == "emergency_repair" else "全员冲刺通讯")
	toast_message.emit("已切换为：%s" % label, false)
	state_changed.emit()


func get_current_slot() -> Dictionary:
	return slots[slot_index % slots.size()]


func get_slot_progress() -> float:
	if slot_duration <= 0.0:
		return 0.0
	return clampf(slot_elapsed / slot_duration, 0.0, 1.0)


func get_night_cold_factor() -> float:
	var cur := slot_index % maxi(slots.size(), 1)
	var p := get_slot_progress()
	match cur:
		0: # dawn: residual night chill fades away
			return lerpf(0.32, 0.0, p)
		1: # day: warmest period
			return 0.0
		2: # dusk: temperature starts plunging
			return lerpf(0.0, 0.45, p)
		_: # night: deep polar plunge peaking mid-night
			return 0.45 + 0.55 * sin(p * PI)


func get_outdoor_temp() -> float:
	var base := float(get_current_slot().get("outdoor_temp", -22.0))
	var night_factor := get_night_cold_factor()
	var day_extra := minf(4.0, float(maxi(day - 1, 0)) * 0.25)
	var plunge := (night_temp_drop + day_extra + pressure_night_delta) * night_factor
	var ev_delta := get_event_outdoor_temp_delta()
	var mod_delta := scenario_outdoor_temp_delta + pressure_outdoor_delta + get_modifier_sum("outdoor_delta")
	return clampf(base - plunge + ev_delta + mod_delta, min_temp, 0.0)


func get_peak_mode_label(mode: String = "") -> String:
	var m := peak_heating_mode if mode.is_empty() else mode
	return String(PEAK_MODE_NAMES.get(m, m))


func set_peak_heating_mode(mode: String) -> String:
	if not (mode in PEAK_MODE_ORDER):
		return peak_heating_mode
	peak_heating_mode = mode
	_update_peak_heating_state()
	_recompute_power_and_capacity()
	state_changed.emit()
	return peak_heating_mode


func cycle_peak_heating_mode() -> String:
	var pos := PEAK_MODE_ORDER.find(peak_heating_mode)
	var nxt := PEAK_MODE_ORDER[(pos + 1) % PEAK_MODE_ORDER.size()]
	set_peak_heating_mode(nxt)
	toast_message.emit("供暖策略切换为：%s" % get_peak_mode_label(nxt), false)
	return nxt


func _update_peak_heating_state() -> void:
	night_cold_severity = get_night_cold_factor()
	var bat_ratio := battery_charge / maxf(battery_capacity, 1.0)
	var outdoor := get_outdoor_temp()
	if peak_heating_mode == "eco":
		is_peak_heating_active = false
	elif peak_heating_mode == "boost":
		is_peak_heating_active = (battery_charge > 1.0) or (power_gen > power_use)
	else:
		# auto: activate when outdoor plunges below threshold and battery has reserve
		var min_ratio := (peak_min_battery_ratio * 0.55) if is_peak_heating_active else peak_min_battery_ratio
		var cold_trigger := (outdoor <= peak_auto_temp_threshold) or (event_state == "active" and current_event_id == "polar_storm")
		is_peak_heating_active = cold_trigger and (bat_ratio >= min_ratio)


# --- M1-5 Periodic Hazard Event System ---

func get_event_outdoor_temp_delta() -> float:
	if event_state != "active" or current_event_def.is_empty():
		return 0.0
	var d := float(current_event_def.get("outdoor_temp_delta", 0.0))
	return d * (0.40 if event_mitigated else 1.0)


func get_event_wall_leak_mult() -> float:
	if event_state != "active" or current_event_def.is_empty():
		return 1.0
	var m := float(current_event_def.get("wall_leak_mult", 1.0))
	return lerpf(m, 1.0, 0.62) if event_mitigated else m


func get_event_wear_mult() -> float:
	if event_state != "active" or current_event_def.is_empty():
		return 1.0
	var m := float(current_event_def.get("wear_mult", 1.0))
	return lerpf(m, 1.0, 0.65) if event_mitigated else m


func get_event_power_use_mult() -> float:
	if event_state != "active" or current_event_def.is_empty():
		return 1.0
	var m := float(current_event_def.get("power_use_mult", 1.0))
	return lerpf(m, 1.0, 0.72) if event_mitigated else m


func get_event_power_gen_delta() -> float:
	if event_state != "active" or current_event_def.is_empty():
		return 0.0
	var d := float(current_event_def.get("power_gen_delta", 0.0))
	return d * (0.28 if event_mitigated else 1.0)


func trigger_event_forecast(event_id: String, lead_sec: float = -1.0) -> Dictionary:
	var ev := config_loader.get_event(event_id)
	if ev.is_empty():
		return {"ok": false, "reason": "未知事件类型"}
	event_state = "forecast"
	current_event_id = event_id
	current_event_def = ev
	event_timer = float(ev.get("forecast_sec", 18.0)) if lead_sec < 0.0 else maxf(1.0, lead_sec)
	event_mitigated = false
	var title := String(ev.get("name", event_id))
	event_forecasted.emit(event_id, title, event_timer)
	toast_message.emit("预警：%s 将在 %.0f 秒后到达！可按 G 提前备防" % [title, event_timer], true)
	state_changed.emit()
	return {"ok": true, "event_id": event_id, "title": title, "countdown": event_timer}


func trigger_event_now(event_id: String) -> Dictionary:
	var ev := config_loader.get_event(event_id)
	if ev.is_empty():
		return {"ok": false, "reason": "未知事件类型"}
	current_event_id = event_id
	current_event_def = ev
	event_mitigated = false
	_activate_current_event()
	return {"ok": true, "event_id": event_id, "state": event_state, "duration": event_timer}


func _activate_current_event() -> void:
	if current_event_def.is_empty():
		return
	event_state = "active"
	var base_dur := float(current_event_def.get("duration_sec", 22.0))
	event_timer = base_dur * (0.65 if event_mitigated else 1.0)
	events_triggered_count += 1
	var title := String(current_event_def.get("name", current_event_id))
	var desc := String(current_event_def.get("active_desc", ""))
	var fault_n := int(current_event_def.get("fault_count_on_start", 0))
	if not event_mitigated and fault_n > 0:
		_fault_operational_modules_for_event(fault_n)
	_field_dirty = true
	_update_peak_heating_state()
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_telemetry()
	event_started.emit(current_event_id, title, desc)
	if event_mitigated:
		toast_message.emit("%s 抵达（提前备防已大幅减轻冲击）" % title, false)
	else:
		toast_message.emit("警报：%s 爆发！按 G 应急处置或抢修故障" % title, true)
	state_changed.emit()


func _fault_operational_modules_for_event(count: int) -> int:
	var candidates: Array[Vector2i] = []
	for y in range(grid.height):
		for x in range(grid.width):
			var i := grid.idx(x, y)
			if not grid.module_ids[i].is_empty() and grid.fixed_flags[i] == 0 and grid.module_faulted[i] == 0:
				candidates.append(Vector2i(x, y))
	if candidates.is_empty():
		return 0
	var faulted := 0
	var seed_idx := absi(day * 17 + events_triggered_count * 13 + slot_index * 7)
	for k in range(mini(count, candidates.size())):
		var pick := (seed_idx + k * 3) % candidates.size()
		var c: Vector2i = candidates[pick]
		candidates.remove_at(pick)
		var res := trigger_module_fault(c.x, c.y)
		if bool(res.get("ok", false)):
			faulted += 1
	return faulted


func try_emergency_response() -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	if event_state == "calm" or current_event_def.is_empty():
		return {"ok": false, "reason": "当前无预警或灾害事件"}
	if event_mitigated:
		return {"ok": false, "reason": "本轮事件已完成应急处置"}
	var is_forecast := (event_state == "forecast")
	var cost := int(current_event_def.get("prepare_cost", 7)) if is_forecast else int(current_event_def.get("emergency_cost", 10))
	var act_label := String(current_event_def.get("prepare_label", "提前备防")) if is_forecast else String(current_event_def.get("emergency_label", "应急处置"))
	if materials < cost:
		var msg := "%s建材不足（需要 %d）" % [act_label, cost]
		toast_message.emit(msg, true)
		return {"ok": false, "reason": msg}

	materials -= cost
	maintenance_materials_spent += cost
	event_mitigated = true
	events_mitigated_count += 1

	var repaired_n := 0
	if not is_forecast:
		if current_event_id == "polar_storm":
			event_timer = maxf(3.0, event_timer * 0.65)
			for i in range(grid.width * grid.height):
				if grid.terrain[i] == GreenhouseGrid.TERRAIN_FLOOR:
					grid.temperature[i] = minf(max_temp, grid.temperature[i] + 3.0)
		elif current_event_id == "power_overload":
			event_timer = maxf(3.0, event_timer * 0.70)
			battery_charge = minf(battery_capacity, battery_charge + 12.0)
		elif current_event_id == "equipment_surge":
			event_timer = maxf(3.0, event_timer * 0.70)
			for y in range(grid.height):
				for x in range(grid.width):
					var idx_m := grid.idx(x, y)
					if not grid.module_ids[idx_m].is_empty() and grid.module_faulted[idx_m] == 1:
						grid.module_faulted[idx_m] = 0
						grid.module_durability[idx_m] = maxf(grid.module_durability[idx_m], 85.0)
						repaired_n += 1
						total_repairs += 1
						var mname := String(config_loader.get_module(grid.module_ids[idx_m]).get("name", grid.module_ids[idx_m]))
						module_repaired.emit(Vector2i(x, y), mname)

	_field_dirty = true
	_update_peak_heating_state()
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_telemetry()
	var ev_name := String(current_event_def.get("name", current_event_id))
	var extra := "，抢修 %d 台设备" % repaired_n if repaired_n > 0 else ""
	toast_message.emit("已执行「%s」（-%d 建材）：%s 影响已大幅压制%s" % [act_label, cost, ev_name, extra], false)
	state_changed.emit()
	return {"ok": true, "cost": cost, "label": act_label, "mitigated": true, "repaired": repaired_n}


func get_event_summary() -> Dictionary:
	if event_state == "calm" or current_event_def.is_empty():
		return {
			"state": "calm",
			"id": "",
			"name": "极地平稳期",
			"timer": snappedf(maxf(0.0, event_timer), 0.1),
			"mitigated": false,
			"action_label": "",
			"action_cost": 0,
			"desc": "气象与电网平稳，下一轮预警倒计时中",
		}
	var is_fc := (event_state == "forecast")
	return {
		"state": event_state,
		"id": current_event_id,
		"name": String(current_event_def.get("name", current_event_id)),
		"timer": snappedf(maxf(0.0, event_timer), 0.1),
		"mitigated": event_mitigated,
		"action_label": String(current_event_def.get("prepare_label", "提前备防")) if is_fc else String(current_event_def.get("emergency_label", "应急处置")),
		"action_cost": int(current_event_def.get("prepare_cost", 7)) if is_fc else int(current_event_def.get("emergency_cost", 10)),
		"desc": String(current_event_def.get("forecast_desc", "")) if is_fc else String(current_event_def.get("active_desc", "")),
	}


func _step_events(dt: float) -> void:
	if config_loader.hazard_order.is_empty():
		return
	event_timer -= dt
	if event_state == "calm":
		if event_timer <= 0.0:
			var eid := config_loader.hazard_order[event_cycle_index % config_loader.hazard_order.size()]
			event_cycle_index += 1
			trigger_event_forecast(eid)
	elif event_state == "forecast":
		if event_timer <= 0.0:
			_activate_current_event()
	elif event_state == "active":
		if event_timer <= 0.0:
			var old_id := current_event_id
			var old_name := String(current_event_def.get("name", old_id))
			var was_mit := event_mitigated
			event_state = "calm"
			current_event_id = ""
			current_event_def = {}
			event_mitigated = false
			event_timer = _event_cycle_cooldown
			_field_dirty = true
			_update_peak_heating_state()
			_recompute_power_and_capacity()
			event_resolved.emit(old_id, old_name, was_mit)
			toast_message.emit("%s 已平息，温室站恢复平稳运行" % old_name, false)

# --- M2-3 Decision Events with Branch Choices & Ongoing Effects ---

func get_day_length_sec() -> float:
	return maxf(slot_duration * float(maxi(slots.size(), 1)), 12.0)


func has_pending_decision() -> bool:
	return decision_pending


func get_pending_decision_summary() -> Dictionary:
	if not decision_pending or pending_decision_def.is_empty():
		return {"pending": false}
	var opts: Array[Dictionary] = []
	var raw_opts: Array = pending_decision_def.get("options", [])
	for i in range(raw_opts.size()):
		if not (raw_opts[i] is Dictionary):
			continue
		var opt: Dictionary = raw_opts[i]
		opts.append({
			"index": opts.size(),
			"id": String(opt.get("id", "")),
			"label": String(opt.get("label", "")),
			"desc": String(opt.get("desc", "")),
			"cost_materials": int(opt.get("cost_materials", 0)),
			"cost_food": int(opt.get("cost_food", 0)),
			"available": is_decision_option_available(opts.size()),
		})
	return {
		"pending": true,
		"id": pending_decision_id,
		"name": String(pending_decision_def.get("name", pending_decision_id)),
		"category": String(pending_decision_def.get("category", "")),
		"desc": String(pending_decision_def.get("desc", "")),
		"options": opts,
	}


func is_decision_option_available(option_index: int) -> bool:
	if not decision_pending or pending_decision_def.is_empty():
		return false
	var options: Array = pending_decision_def.get("options", [])
	if option_index < 0 or option_index >= options.size():
		return false
	if not (options[option_index] is Dictionary):
		return false
	var opt: Dictionary = options[option_index]
	if materials < int(opt.get("cost_materials", 0)):
		return false
	if food < int(opt.get("cost_food", 0)):
		return false
	return true


func trigger_decision_event(event_id: String) -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	if decision_pending:
		return {"ok": false, "reason": "已有待决事件"}
	var ev := config_loader.get_event(event_id)
	if ev.is_empty() or not config_loader.is_decision_event(ev):
		return {"ok": false, "reason": "未知抉择事件"}
	return _open_decision_event(event_id, ev)


func _open_decision_event(event_id: String, ev: Dictionary) -> Dictionary:
	decision_pending = true
	pending_decision_id = event_id
	pending_decision_def = ev
	decision_triggered_count += 1
	var title := String(ev.get("name", event_id))
	var desc := String(ev.get("desc", ""))
	var opts: Array = ev.get("options", [])
	decision_offered.emit(event_id, title, desc, opts)
	toast_message.emit("新事件：%s —— 请按 1/2 或点击按钮做出抉择" % title, true)
	state_changed.emit()
	return {"ok": true, "event_id": event_id, "title": title, "options": opts.size()}


func _step_decisions(dt: float) -> void:
	if decision_pending:
		return
	if config_loader.decision_order.is_empty():
		return
	decision_timer -= dt
	if decision_timer > 0.0:
		return
	var pick_id := ""
	for eid in config_loader.decision_order:
		if not used_decision_ids.has(eid):
			pick_id = eid
			break
	if pick_id.is_empty():
		decision_timer = decision_interval_sec
		return
	var ev := config_loader.get_event(pick_id)
	_open_decision_event(pick_id, ev)


func _step_chains() -> void:
	if game_outcome != "playing" or decision_pending:
		return
	for cid in config_loader.chain_order:
		if not chain_states.has(cid):
			continue
		var st: Dictionary = chain_states[cid]
		if String(st.get("status", "")) != "waiting":
			continue
		if day < int(st.get("next_day", 999)):
			continue
		_open_chain_stage(cid, int(st.get("stage", 0)))
		return


func _resolve_chain_option(raw_opt: Dictionary, prev_choice_id: String) -> Dictionary:
	var o: Dictionary = raw_opt.duplicate(true)
	var eff: Dictionary = {}
	var base_eff: Variant = o.get("effects", {})
	if base_eff is Dictionary:
		for k in (base_eff as Dictionary):
			eff[k] = (base_eff as Dictionary)[k]
	var prev_map: Variant = o.get("prev_effects", {})
	if prev_map is Dictionary and not prev_choice_id.is_empty() and (prev_map as Dictionary).has(prev_choice_id):
		var pe: Variant = (prev_map as Dictionary)[prev_choice_id]
		if pe is Dictionary:
			for k in (pe as Dictionary):
				var add_v: Variant = (pe as Dictionary)[k]
				if eff.has(k) and (eff[k] is int or eff[k] is float) and (add_v is int or add_v is float):
					eff[k] = float(eff[k]) + float(add_v)
				else:
					eff[k] = add_v
	o["effects"] = eff
	o.erase("prev_effects")
	return o


func _build_chain_stage_def(chain_id: String, stage_idx: int, prev_choices: Array) -> Dictionary:
	var ch := config_loader.get_chain(chain_id)
	if ch.is_empty():
		return {}
	var stages_raw: Variant = ch.get("stages", [])
	if not (stages_raw is Array) or stage_idx < 0 or stage_idx >= (stages_raw as Array).size():
		return {}
	var stages: Array = stages_raw
	var st_raw: Variant = stages[stage_idx]
	if not (st_raw is Dictionary):
		return {}
	var st: Dictionary = st_raw
	var prev_id := ""
	if prev_choices.size() > 0:
		prev_id = String(prev_choices[prev_choices.size() - 1])
	var opts_out: Array = []
	var raw_opts: Variant = st.get("options", [])
	if raw_opts is Array:
		for ro in (raw_opts as Array):
			if ro is Dictionary:
				opts_out.append(_resolve_chain_option(ro, prev_id))
	var cname := String(ch.get("name", chain_id))
	var desc := String(st.get("desc", ""))
	return {
		"id": "chain:%s:%d" % [chain_id, stage_idx],
		"name": "%s · %s" % [cname, String(st.get("name", "阶段%d" % (stage_idx + 1)))],
		"kind": "decision",
		"category": String(st.get("category", "事件链")),
		"desc": desc,
		"options": opts_out,
		"chain_id": chain_id,
		"stage_index": stage_idx,
	}


func _open_chain_stage(chain_id: String, stage_idx: int) -> Dictionary:
	if not chain_states.has(chain_id):
		return {"ok": false, "reason": "未知事件链"}
	var st: Dictionary = chain_states[chain_id]
	var def := _build_chain_stage_def(chain_id, stage_idx, st.get("choices", []))
	if def.is_empty():
		return {"ok": false, "reason": "事件链阶段无效"}
	var ev_id := String(def["id"])
	st["status"] = "active"
	st["stage"] = stage_idx
	if int(st.get("started_day", 0)) == 0:
		st["started_day"] = day
	chain_states[chain_id] = st
	decision_pending = true
	pending_decision_id = ev_id
	pending_decision_def = def
	decision_triggered_count += 1
	var title := String(def.get("name", ev_id))
	var desc := String(def.get("desc", ""))
	var opts: Array = def.get("options", [])
	decision_offered.emit(ev_id, title, desc, opts)
	toast_message.emit("事件链：%s —— 请按 1/2 或点击按钮做出抉择" % title, true)
	state_changed.emit()
	return {"ok": true, "event_id": ev_id, "chain_id": chain_id, "stage_index": stage_idx, "title": title, "options": opts.size()}


func _advance_chain(chain_id: String, opt_id: String) -> String:
	var ch := config_loader.get_chain(chain_id)
	if ch.is_empty():
		return ""
	var st: Dictionary = chain_states.get(chain_id, {})
	if st.is_empty():
		return ""
	var choices: Array = st.get("choices", [])
	choices.append(opt_id)
	st["choices"] = choices
	var stages: Array = ch.get("stages", []) if ch.get("stages", []) is Array else []
	var cname := String(ch.get("name", chain_id))
	var stage_idx := int(st.get("stage", 0))
	if stage_idx + 1 < stages.size():
		var next_st: Dictionary = stages[stage_idx + 1] if stages[stage_idx + 1] is Dictionary else {}
		var delay := maxi(1, int(next_st.get("delay_days", 1)))
		st["status"] = "waiting"
		st["stage"] = stage_idx + 1
		st["next_day"] = day + delay
		chain_states[chain_id] = st
		var summary := "事件链「%s」推进：%d 天后进入下一阶段" % [cname, delay]
		chain_progressed.emit(chain_id, cname, summary)
		return summary
	var path_key := ">".join(choices)
	var endings_raw: Variant = ch.get("endings", {})
	var ending: Dictionary = {}
	if endings_raw is Dictionary:
		var endings: Dictionary = endings_raw
		if endings.has(path_key) and endings[path_key] is Dictionary:
			ending = endings[path_key]
		elif endings.has("default") and endings["default"] is Dictionary:
			ending = endings["default"]
	var e_title := String(ending.get("title", "完成"))
	var e_desc := String(ending.get("desc", ""))
	var e_eff: Variant = ending.get("effects", {})
	if e_eff is Dictionary and not (e_eff as Dictionary).is_empty():
		_apply_decision_effects(e_eff)
	st["status"] = "done"
	st["stage"] = stage_idx + 1
	st["ending"] = e_title
	st["completed_day"] = day
	chain_states[chain_id] = st
	chain_history.append({"chain_id": chain_id, "chain_name": cname, "path": path_key, "ending": e_title, "day": day})
	var end_summary := "事件链「%s」完结：%s —— %s" % [cname, e_title, e_desc]
	chain_completed.emit(chain_id, cname, e_title, e_desc)
	return end_summary


func get_chain_summaries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cid in config_loader.chain_order:
		var ch := config_loader.get_chain(cid)
		var st: Dictionary = chain_states.get(cid, {})
		var stages_raw: Variant = ch.get("stages", [])
		var total_st := (stages_raw as Array).size() if stages_raw is Array else 0
		out.append({
			"id": cid,
			"name": String(ch.get("name", cid)),
			"status": String(st.get("status", "waiting")),
			"stage": int(st.get("stage", 0)),
			"total_stages": total_st,
			"next_day": int(st.get("next_day", 0)),
			"choices": (st.get("choices", []) as Array).duplicate(),
			"ending": String(st.get("ending", "")),
			"started_day": int(st.get("started_day", 0)),
			"completed_day": int(st.get("completed_day", 0)),
		})
	return out


func choose_decision_option(option_index: int = 0) -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	if not decision_pending or pending_decision_def.is_empty():
		return {"ok": false, "reason": "当前没有待决事件"}
	var options: Array = pending_decision_def.get("options", [])
	if option_index < 0 or option_index >= options.size() or not (options[option_index] is Dictionary):
		return {"ok": false, "reason": "无效的选项"}
	var opt: Dictionary = options[option_index]
	var cost_m := int(opt.get("cost_materials", 0))
	var cost_f := int(opt.get("cost_food", 0))
	if materials < cost_m:
		var msg_m := "建材不足（需要 %d）" % cost_m
		toast_message.emit(msg_m, true)
		return {"ok": false, "reason": msg_m}
	if food < cost_f:
		var msg_f := "生鲜口粮不足（需要 %d）" % cost_f
		toast_message.emit(msg_f, true)
		return {"ok": false, "reason": msg_f}
	if cost_m > 0:
		materials -= cost_m
	if cost_f > 0:
		consume_fresh_food(cost_f)
	var eff_raw: Variant = opt.get("effects", {})
	_apply_decision_effects(eff_raw if eff_raw is Dictionary else {})
	var ev_id := pending_decision_id
	var ev_name := String(pending_decision_def.get("name", ev_id))
	var opt_id := String(opt.get("id", "opt_%d" % option_index))
	var opt_label := String(opt.get("label", opt_id))
	var ongoing_summary := ""
	var ongoing_raw: Variant = opt.get("ongoing", null)
	if ongoing_raw is Dictionary and not (ongoing_raw as Dictionary).is_empty():
		ongoing_summary = _apply_ongoing_modifier(ev_id, opt_id, ongoing_raw)
	var chain_id_cur := String(pending_decision_def.get("chain_id", ""))
	var chain_summary := ""
	if not chain_id_cur.is_empty():
		chain_summary = _advance_chain(chain_id_cur, opt_id)
	if not used_decision_ids.has(ev_id):
		used_decision_ids.append(ev_id)
	decision_history.append({
		"event_id": ev_id, "event_name": ev_name,
		"option_id": opt_id, "option_label": opt_label,
		"day": day, "ongoing": ongoing_summary, "chain_id": chain_id_cur, "chain_summary": chain_summary,
	})
	decisions_resolved_count += 1
	decision_pending = false
	pending_decision_id = ""
	pending_decision_def = {}
	decision_timer = decision_interval_sec * scenario_decision_interval_mult
	_field_dirty = true
	_update_peak_heating_state()
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_storage_spoil_telemetry()
	_update_telemetry()
	var sum_txt := "抉择「%s」：%s" % [ev_name, opt_label]
	if not ongoing_summary.is_empty():
		sum_txt += "（持续效果：%s）" % ongoing_summary
	if not chain_summary.is_empty():
		sum_txt += " ｜ " + chain_summary
	decision_resolved.emit(ev_id, opt_label, ongoing_summary)
	toast_message.emit(sum_txt, false)
	state_changed.emit()
	return {
		"ok": true, "event_id": ev_id, "option_id": opt_id, "option_label": opt_label,
		"ongoing": ongoing_summary, "active_modifiers": active_modifiers.size(),
	}


func _apply_decision_effects(eff: Dictionary) -> void:
	if eff.is_empty():
		return
	if eff.has("materials"):
		materials = maxi(0, materials + int(eff["materials"]))
	if eff.has("water"):
		water = clampf(water + float(eff["water"]), 0.0, 200.0)
	if eff.has("food"):
		var fd := int(eff["food"])
		if fd > 0:
			add_fresh_food("tundra_potato", fd)
		elif fd < 0:
			consume_fresh_food(-fd)
	if eff.has("hot_meals"):
		var max_meals := int(crew_rules.get("max_hot_meals", 12))
		hot_meals = clampi(hot_meals + int(eff["hot_meals"]), 0, max_meals)
	if eff.has("battery"):
		battery_charge = clampf(battery_charge + float(eff["battery"]), 0.0, battery_capacity)
	if eff.has("comm_pct"):
		comm_repair_pct = clampf(comm_repair_pct + float(eff["comm_pct"]), 0.0, 100.0)
	var cm := float(eff.get("crew_morale", 0.0))
	var cw := float(eff.get("crew_warmth", 0.0))
	var ch := float(eff.get("crew_hunger", 0.0))
	if absf(cm) > 0.001 or absf(cw) > 0.001 or absf(ch) > 0.001:
		for idx_c in range(crew_agents.size()):
			var ag: Dictionary = crew_agents[idx_c]
			if bool(ag.get("alive", true)):
				ag["morale"] = clampf(float(ag["morale"]) + cm, 0.0, 100.0)
				ag["warmth"] = clampf(float(ag["warmth"]) + cw, 0.0, 100.0)
				ag["hunger"] = clampf(float(ag["hunger"]) + ch, 0.0, 100.0)
				crew_agents[idx_c] = ag
	var repair_all := int(eff.get("repair_all", 0))
	if repair_all > 0:
		var fixed_n := 0
		for y in range(grid.height):
			for x in range(grid.width):
				var ii := grid.idx(x, y)
				if not grid.module_ids[ii].is_empty() and grid.fixed_flags[ii] == 0 and (grid.module_faulted[ii] == 1 or grid.module_durability[ii] < 100.0):
					grid.module_faulted[ii] = 0
					grid.module_durability[ii] = 100.0
					fixed_n += 1
					if fixed_n >= repair_all:
						return


func _apply_ongoing_modifier(ev_id: String, opt_id: String, ongoing: Dictionary) -> String:
	var label := String(ongoing.get("label", opt_id))
	var dur_days := float(ongoing.get("duration_days", 1.5))
	var dur_sec := maxf(dur_days * get_day_length_sec(), 1.0)
	var mods_raw: Variant = ongoing.get("mods", {})
	var mods: Dictionary = {}
	if mods_raw is Dictionary:
		for k in (mods_raw as Dictionary):
			mods[String(k)] = float(mods_raw[k])
	if mods.is_empty():
		return ""
	var mod_id := "%s__%s" % [ev_id, opt_id]
	for existing in active_modifiers:
		if String(existing.get("id", "")) == mod_id:
			existing["remaining_sec"] = dur_sec
			existing["duration_sec"] = dur_sec
			existing["label"] = label
			existing["mods"] = mods
			return "%s %.1f天" % [label, dur_days]
	active_modifiers.append({
		"id": mod_id, "event_id": ev_id, "option_id": opt_id,
		"label": label, "duration_sec": dur_sec, "remaining_sec": dur_sec,
		"mods": mods,
	})
	return "%s %.1f天" % [label, dur_days]


func _step_modifiers(dt: float) -> void:
	if active_modifiers.is_empty():
		return
	var kept: Array[Dictionary] = []
	var expired_names: Array[String] = []
	for m in active_modifiers:
		m["remaining_sec"] = float(m.get("remaining_sec", 0.0)) - dt
		if float(m["remaining_sec"]) > 0.0:
			kept.append(m)
		else:
			expired_names.append(String(m.get("label", "效果")))
	active_modifiers = kept
	if expired_names.size() > 0:
		toast_message.emit("持续效果结束：%s" % "、".join(expired_names), false)
		_field_dirty = true


func get_modifier_mult(key: String) -> float:
	var mult := 1.0
	for m in active_modifiers:
		var mods: Dictionary = m.get("mods", {})
		if mods.has(key):
			mult *= float(mods[key])
	return mult


func get_modifier_sum(key: String) -> float:
	var total := 0.0
	for m in active_modifiers:
		var mods: Dictionary = m.get("mods", {})
		if mods.has(key):
			total += float(mods[key])
	return total


func get_active_modifier_summaries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var day_sec := get_day_length_sec()
	for m in active_modifiers:
		out.append({
			"id": String(m.get("id", "")),
			"label": String(m.get("label", "")),
			"remaining_days": snappedf(float(m.get("remaining_sec", 0.0)) / day_sec, 0.01),
			"duration_days": snappedf(float(m.get("duration_sec", 0.0)) / day_sec, 0.01),
			"mods": (m.get("mods", {}) as Dictionary).duplicate(true),
		})
	return out


func get_scenario_info() -> Dictionary:
	var sc := config_loader.get_scenario(current_scenario_id)
	if sc.is_empty():
		return {
			"id": current_scenario_id, "name": current_scenario_id, "days": target_days,
			"difficulty": "标准", "difficulty_rating": 1, "desc": "",
			"grid_width": grid.width if grid != null else 0, "grid_height": grid.height if grid != null else 0,
			"outdoor_temp_delta": scenario_outdoor_temp_delta, "wall_leak_mult": scenario_wall_leak_mult,
			"wear_mult": scenario_wear_mult, "event_interval_mult": scenario_event_interval_mult,
		}
	return {
		"id": current_scenario_id,
		"name": String(sc.get("name", current_scenario_id)),
		"days": int(sc.get("days", target_days)),
		"difficulty": String(sc.get("difficulty", "标准")),
		"difficulty_rating": int(sc.get("difficulty_rating", 1)),
		"desc": String(sc.get("desc", "")),
		"grid_width": grid.width,
		"grid_height": grid.height,
		"outdoor_temp_delta": scenario_outdoor_temp_delta,
		"wall_leak_mult": scenario_wall_leak_mult,
		"wear_mult": scenario_wear_mult,
		"event_interval_mult": scenario_event_interval_mult,
	}


func _update_difficulty_pressure() -> void:
	var pd := clampf(float(maxi(day - 1, 0)), 0.0, difficulty_max_pressure_days)
	pressure_days = pd
	pressure_outdoor_delta = -pd * difficulty_outdoor_drop_per_day
	pressure_night_delta = pd * difficulty_night_drop_per_day
	pressure_wear_mult = 1.0 + pd * difficulty_wear_per_day
	pressure_factor = clampf(pd / maxf(1.0, difficulty_max_pressure_days), 0.0, 1.0)


func get_difficulty_info() -> Dictionary:
	var dm := config_loader.get_difficulty_mode(difficulty_mode)
	return {
		"mode": difficulty_mode,
		"name": String(dm.get("name", difficulty_mode)),
		"desc": String(dm.get("desc", "")),
		"endless": difficulty_endless,
		"pressure_days": pressure_days,
		"pressure_factor": pressure_factor,
		"pressure_outdoor_delta": pressure_outdoor_delta,
		"pressure_night_delta": pressure_night_delta,
		"pressure_wear_mult": pressure_wear_mult,
		"mode_count": config_loader.difficulty_order.size(),
		"mode_ids": config_loader.difficulty_order.duplicate(),
	}


func set_difficulty_mode(mode_id: String) -> bool:
	if not config_loader.difficulty_modes.has(mode_id):
		toast_message.emit("未知挑战模式：%s" % mode_id, true)
		return false
	difficulty_mode = mode_id
	game_outcome = "playing"
	reset()
	var di := get_difficulty_info()
	toast_message.emit("挑战模式切换：%s（对局已重置）" % String(di.get("name", mode_id)), false)
	state_changed.emit()
	return true


func set_scenario(scenario_id: String) -> bool:
	if not config_loader.scenarios.has(scenario_id):
		toast_message.emit("未知场景：%s" % scenario_id, true)
		return false
	current_scenario_id = scenario_id
	game_outcome = "playing"
	reset()
	var sc := get_scenario_info()
	toast_message.emit("场景切换：%s（%d 天 · %s）" % [String(sc["name"]), int(sc["days"]), String(sc["difficulty"])], false)
	scenario_changed.emit(current_scenario_id, String(sc["name"]))
	state_changed.emit()
	return true


# --- M2-5 Tech Tree (4 branches: energy / agronomy / climate / comms) ---

func get_tech_mult(key: String) -> float:
	var mult := 1.0
	for tid in unlocked_tech_ids:
		var tdef: Dictionary = config_loader.get_tech(tid)
		if tdef.is_empty():
			continue
		var eff: Dictionary = tdef.get("effects", {})
		if eff.has(key):
			mult *= float(eff[key])
	return mult


func is_tech_unlocked(tech_id: String) -> bool:
	return unlocked_tech_ids.has(tech_id)


func can_unlock_tech(tech_id: String) -> Dictionary:
	var tdef := config_loader.get_tech(tech_id)
	if tdef.is_empty():
		return {"ok": false, "reason": "未知科技"}
	if unlocked_tech_ids.has(tech_id):
		return {"ok": false, "reason": "已解锁"}
	var req_id := String(tdef.get("requires", ""))
	if not req_id.is_empty() and not unlocked_tech_ids.has(req_id):
		var req_def := config_loader.get_tech(req_id)
		return {"ok": false, "reason": "需先解锁：%s" % String(req_def.get("name", req_id))}
	var cost_r := float(tdef.get("cost_research", 0))
	var cost_w := float(tdef.get("cost_work", 0))
	if research_points + 0.0001 < cost_r:
		return {"ok": false, "reason": "研究点不足（需 %.0f，现有 %.1f）" % [cost_r, research_points]}
	if work_hours + 0.0001 < cost_w:
		return {"ok": false, "reason": "工时不足（需 %.0f，现有 %.1f）" % [cost_w, work_hours]}
	return {"ok": true, "reason": ""}


func unlock_tech(tech_id: String) -> Dictionary:
	var chk := can_unlock_tech(tech_id)
	if not bool(chk.get("ok", false)):
		if game_outcome == "playing":
			toast_message.emit("无法解锁科技：%s" % String(chk.get("reason", "")), true)
		return {"ok": false, "reason": String(chk.get("reason", ""))}
	var tdef := config_loader.get_tech(tech_id)
	var cost_r := float(tdef.get("cost_research", 0))
	var cost_w := float(tdef.get("cost_work", 0))
	research_points = maxf(0.0, research_points - cost_r)
	work_hours = maxf(0.0, work_hours - cost_w)
	unlocked_tech_ids.append(tech_id)
	var tname := String(tdef.get("name", tech_id))
	_field_dirty = true
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_telemetry()
	tech_unlocked.emit(tech_id, tname)
	toast_message.emit("科技解锁：%s（%s）" % [tname, String(config_loader.get_branch_name(String(tdef.get("branch", ""))))], false)
	state_changed.emit()
	return {"ok": true, "tech_id": tech_id, "name": tname, "research_left": research_points, "work_left": work_hours}


func get_tech_state() -> Dictionary:
	var items: Array = []
	for tid in config_loader.tech_order:
		var tdef: Dictionary = config_loader.techs[tid]
		var chk := can_unlock_tech(tid)
		items.append({
			"id": tid,
			"branch": String(tdef.get("branch", "")),
			"branch_name": config_loader.get_branch_name(String(tdef.get("branch", ""))),
			"tier": int(tdef.get("tier", 1)),
			"name": String(tdef.get("name", tid)),
			"desc": String(tdef.get("desc", "")),
			"cost_research": float(tdef.get("cost_research", 0)),
			"cost_work": float(tdef.get("cost_work", 0)),
			"requires": String(tdef.get("requires", "")),
			"unlocked": unlocked_tech_ids.has(tid),
			"available": bool(chk.get("ok", false)),
			"reason": String(chk.get("reason", "")),
		})
	return {
		"research_points": research_points,
		"work_hours": work_hours,
		"research_rate": research_rate_per_sec,
		"work_rate": work_rate_per_sec,
		"unlocked_ids": unlocked_tech_ids.duplicate(),
		"unlocked_count": unlocked_tech_ids.size(),
		"tech_count": config_loader.tech_order.size(),
		"branch_count": config_loader.tech_branch_order.size(),
		"branches": config_loader.tech_branches.duplicate(true),
		"techs": items,
	}


func _step_tech_progress(dt: float) -> void:
	if game_outcome != "playing":
		return
	var tc: Dictionary = config_loader.tech_config
	var comm_n := 0
	var working_n := 0.0
	for ag in crew_agents:
		if not bool(ag.get("alive", true)):
			continue
		var duty := String(ag.get("active_duty", ""))
		if duty == "comm":
			comm_n += 1
		if duty in ["farm", "cook", "repair", "comm"]:
			working_n += 0.5 if String(ag.get("morale_state", "normal")) == "breakdown" else 1.0
	var base_r := float(tc.get("base_research_per_sec", 0.10))
	var per_crew_r := float(tc.get("crew_research_per_sec", 0.10))
	var base_w := float(tc.get("base_work_per_sec", 0.12))
	var per_crew_w := float(tc.get("crew_work_per_sec", 0.22))
	research_rate_per_sec = (base_r + float(comm_n) * per_crew_r) * get_tech_mult("research_rate_mult")
	work_rate_per_sec = (base_w + working_n * per_crew_w) * get_tech_mult("work_rate_mult")
	research_points += research_rate_per_sec * dt
	work_hours += work_rate_per_sec * dt


# --- M2-6 Operations Statistics & Trends ---

func _reset_day_stat_accum() -> void:
	day_stat_accum = {"day": day, "power_gen_sum": 0.0, "power_use_sum": 0.0, "samples": 0, "food_produced": 0, "food_consumed": 0, "harvests": 0, "faults": 0, "repairs": 0}


func _add_day_stat(key: String, amount: int) -> void:
	if day_stat_accum.is_empty() or int(day_stat_accum.get("day", 0)) != day:
		_reset_day_stat_accum()
	day_stat_accum[key] = int(day_stat_accum.get(key, 0)) + amount


func _record_stat_sample() -> void:
	stat_samples.append({
		"day": day,
		"power_gen": snappedf(power_gen, 0.1),
		"power_use": snappedf(power_use, 0.1),
		"net": snappedf(net_power, 0.1),
		"food": food,
		"harvested": total_harvested,
		"faults": total_faults,
		"repairs": total_repairs,
		"research": snappedf(research_points, 0.1),
		"work": snappedf(work_hours, 0.1),
		"comm": snappedf(comm_repair_pct, 0.1),
		"avg_temp": snappedf(avg_indoor_temp, 0.1),
	})
	if stat_samples.size() > 48:
		stat_samples.remove_at(0)
	if day_stat_accum.is_empty() or int(day_stat_accum.get("day", 0)) != day:
		_reset_day_stat_accum()
	day_stat_accum["power_gen_sum"] = float(day_stat_accum.get("power_gen_sum", 0.0)) + power_gen
	day_stat_accum["power_use_sum"] = float(day_stat_accum.get("power_use_sum", 0.0)) + power_use
	day_stat_accum["samples"] = int(day_stat_accum.get("samples", 0)) + 1
	var ns := maxi(int(day_stat_accum["samples"]), 1)
	var entry := {
		"day": day,
		"power_gen_avg": snappedf(float(day_stat_accum["power_gen_sum"]) / float(ns), 0.1),
		"power_use_avg": snappedf(float(day_stat_accum["power_use_sum"]) / float(ns), 0.1),
		"net_avg": snappedf((float(day_stat_accum["power_gen_sum"]) - float(day_stat_accum["power_use_sum"])) / float(ns), 0.1),
		"food_produced": int(day_stat_accum.get("food_produced", 0)),
		"food_consumed": int(day_stat_accum.get("food_consumed", 0)),
		"harvests": int(day_stat_accum.get("harvests", 0)),
		"faults": int(day_stat_accum.get("faults", 0)),
		"repairs": int(day_stat_accum.get("repairs", 0)),
	}
	if stats_history.is_empty() or int(stats_history[stats_history.size() - 1].get("day", 0)) != day:
		stats_history.append(entry)
		if stats_history.size() > 30:
			stats_history.remove_at(0)
	else:
		stats_history[stats_history.size() - 1] = entry


func get_stats_summary() -> Dictionary:
	return {
		"total_power_generated": snappedf(total_power_generated, 0.01),
		"total_power_used": snappedf(total_power_used, 0.01),
		"total_food_produced": total_food_produced,
		"total_food_consumed": total_food_consumed,
		"total_harvest_food": total_harvest_food,
		"total_harvested": total_harvested,
		"total_faults": total_faults,
		"total_repairs": total_repairs,
		"total_spoiled": total_spoiled_food,
		"total_cooked": total_cooked_batches,
		"history": stats_history.duplicate(true),
		"samples": stat_samples.duplicate(true),
		"sample_count": stat_samples.size(),
		"history_days": stats_history.size(),
	}


# --- M2-3/M2-4 Save & Load State (scenario, deadline, decisions, ongoing modifiers, grid) ---

func export_save_state() -> Dictionary:
	var g := grid
	var crew_out: Array = []
	for ag in crew_agents:
		var c: Dictionary = ag.duplicate(true)
		c["pos"] = [float(ag["pos"].x), float(ag["pos"].y)]
		c["target"] = [float(ag["target"].x), float(ag["target"].y)]
		crew_out.append(c)
	return {
		"version": SAVE_VERSION,
		"scenario_id": current_scenario_id,
		"difficulty_mode": difficulty_mode,
		"day": day, "target_days": target_days, "slot_index": slot_index, "slot_elapsed": slot_elapsed,
		"total_sim_seconds": total_sim_seconds,
		"materials": materials, "water": water, "hot_meals": hot_meals, "battery_charge": battery_charge,
		"fresh_lots": fresh_lots.duplicate(true), "total_spoiled_food": total_spoiled_food,
		"hot_meal_freshness": hot_meal_freshness,
		"comm_repair_pct": comm_repair_pct, "total_harvested": total_harvested, "total_repairs": total_repairs,
		"total_cooked_batches": total_cooked_batches,
		"event_state": event_state, "current_event_id": current_event_id, "event_timer": event_timer,
		"event_mitigated": event_mitigated, "event_cycle_index": event_cycle_index,
		"events_triggered_count": events_triggered_count, "events_mitigated_count": events_mitigated_count,
		"event_cycle_cooldown": _event_cycle_cooldown,
		"decision_triggered_count": decision_triggered_count,
		"chain_states": chain_states.duplicate(true),
		"chain_history": chain_history.duplicate(true),
		"day_stat_accum": day_stat_accum.duplicate(true),
		"selected_crop_id": selected_crop_id, "cold_storage_enabled": cold_storage_enabled,
		"peak_heating_mode": peak_heating_mode,
		"active_modifiers": active_modifiers.duplicate(true),
		"used_decision_ids": used_decision_ids.duplicate(),
		"decision_history": decision_history.duplicate(true),
		"decision_pending": decision_pending,
		"pending_decision_id": pending_decision_id,
		"decision_timer": decision_timer,
		"decisions_resolved_count": decisions_resolved_count,
		"research_points": research_points, "work_hours": work_hours,
		"unlocked_tech_ids": unlocked_tech_ids.duplicate(),
		"total_power_generated": total_power_generated, "total_power_used": total_power_used,
		"total_food_produced": total_food_produced, "total_food_consumed": total_food_consumed,
		"total_harvest_food": total_harvest_food, "total_faults": total_faults,
		"stats_history": stats_history.duplicate(true), "stat_samples": stat_samples.duplicate(true),
		"bounds": {"width": g.width, "height": g.height},
		"grid": {
			"terrain": Array(g.terrain),
			"wall_kind": Array(g.wall_kind),
			"module_ids": Array(g.module_ids),
			"fixed_flags": Array(g.fixed_flags),
			"module_durability": Array(g.module_durability),
			"module_faulted": Array(g.module_faulted),
			"module_enabled": Array(g.module_enabled),
			"temperature": Array(g.temperature),
			"light_level": Array(g.light_level),
			"humidity": Array(g.humidity),
			"co2_level": Array(g.co2_level),
			"crop_ids": Array(g.crop_ids),
			"crop_progress": Array(g.crop_progress),
			"crop_frost_damage": Array(g.crop_frost_damage),
			"planter_tended_timer": Array(g.planter_tended_timer),
			"decor_rocks": Array(g.decor_rocks),
		},
		"crew": crew_out,
		"crew_schedules": crew_schedules.duplicate(true),
	}


func import_save_state(data: Dictionary) -> Dictionary:
	var in_ver := int(data.get("version", 0))
	if in_ver != SAVE_VERSION:
		return {"ok": false, "reason": "存档版本不兼容（v%d，需 v%d）" % [in_ver, SAVE_VERSION]}
	var sid := String(data.get("scenario_id", ""))
	if not config_loader.scenarios.has(sid):
		return {"ok": false, "reason": "存档场景未知"}
	var dm_in := String(data.get("difficulty_mode", config_loader.default_difficulty_mode))
	if not config_loader.difficulty_modes.has(dm_in):
		return {"ok": false, "reason": "存档难度模式未知"}
	difficulty_mode = dm_in
	var gd_raw: Variant = data.get("grid", {})
	if not (gd_raw is Dictionary):
		return {"ok": false, "reason": "存档缺少网格数据"}
	var gd: Dictionary = gd_raw
	var sc_cfg := config_loader.get_effective_config(sid)
	var need_w := int((sc_cfg.get("grid", {}) as Dictionary).get("width", 22))
	var need_h := int((sc_cfg.get("grid", {}) as Dictionary).get("height", 14))
	var total := need_w * need_h
	var int_keys := ["terrain", "wall_kind", "fixed_flags", "module_faulted", "module_enabled", "decor_rocks"]
	var str_keys := ["module_ids", "crop_ids"]
	var float_keys := ["module_durability", "temperature", "light_level", "humidity", "co2_level", "crop_progress", "crop_frost_damage", "planter_tended_timer"]
	for key in ["terrain", "wall_kind", "module_ids", "fixed_flags", "module_durability", "module_faulted", "module_enabled", "temperature", "light_level", "humidity", "co2_level", "crop_ids", "crop_progress", "crop_frost_damage", "planter_tended_timer", "decor_rocks"]:
		var arr_raw: Variant = gd.get(key, null)
		if not (arr_raw is Array) or (arr_raw as Array).size() != total:
			return {"ok": false, "reason": "存档网格数据尺寸不符: %s" % key}
		var arr_chk: Array = arr_raw
		if key in str_keys:
			for v in arr_chk:
				if not (v is String):
					return {"ok": false, "reason": "存档网格数据类型错误: %s" % key}
		else:
			for v in arr_chk:
				if not (v is int or v is float):
					return {"ok": false, "reason": "存档网格数据类型错误: %s" % key}
	for key in int_keys:
		for v in (gd[key] as Array):
			if not (v is int or v is float):
				return {"ok": false, "reason": "存档网格数据类型错误: %s" % key}
	for key in float_keys:
		for v in (gd[key] as Array):
			if not (v is int or v is float):
				return {"ok": false, "reason": "存档网格数据类型错误: %s" % key}

	current_scenario_id = sid
	game_outcome = "playing"
	reset()
	var g := grid
	g.terrain = PackedInt32Array(gd["terrain"])
	g.wall_kind = PackedByteArray(gd["wall_kind"])
	g.module_ids = PackedStringArray(gd["module_ids"])
	g.fixed_flags = PackedByteArray(gd["fixed_flags"])
	g.module_durability = PackedFloat32Array(gd["module_durability"])
	g.module_faulted = PackedByteArray(gd["module_faulted"])
	g.module_enabled = PackedByteArray(gd["module_enabled"])
	g.temperature = PackedFloat32Array(gd["temperature"])
	g.light_level = PackedFloat32Array(gd["light_level"])
	g.humidity = PackedFloat32Array(gd["humidity"])
	g.co2_level = PackedFloat32Array(gd["co2_level"])
	g.crop_ids = PackedStringArray(gd["crop_ids"])
	g.crop_progress = PackedFloat32Array(gd["crop_progress"])
	g.crop_frost_damage = PackedFloat32Array(gd["crop_frost_damage"])
	g.planter_tended_timer = PackedFloat32Array(gd["planter_tended_timer"])
	g.decor_rocks = PackedInt32Array(gd["decor_rocks"])

	day = int(data.get("day", 1))
	_update_difficulty_pressure()
	slot_index = int(data.get("slot_index", 0)) % maxi(slots.size(), 1)
	slot_elapsed = float(data.get("slot_elapsed", 0.0))
	total_sim_seconds = float(data.get("total_sim_seconds", 0.0))
	materials = int(data.get("materials", materials))
	water = float(data.get("water", water))
	hot_meals = int(data.get("hot_meals", hot_meals))
	battery_charge = float(data.get("battery_charge", battery_charge))
	cold_storage_enabled = bool(data.get("cold_storage_enabled", false))
	if data.has("peak_heating_mode") and String(data["peak_heating_mode"]) in PEAK_MODE_ORDER:
		peak_heating_mode = String(data["peak_heating_mode"])
	selected_crop_id = String(data.get("selected_crop_id", selected_crop_id))
	if config_loader.crops.has(selected_crop_id) == false:
		selected_crop_id = config_loader.crop_order[0] if config_loader.crop_order.size() > 0 else "frost_sprout"
	comm_repair_pct = float(data.get("comm_repair_pct", 0.0))
	total_harvested = int(data.get("total_harvested", 0))
	total_repairs = int(data.get("total_repairs", 0))
	total_cooked_batches = int(data.get("total_cooked_batches", 0))
	total_spoiled_food = int(data.get("total_spoiled_food", 0))
	hot_meal_freshness = clampf(float(data.get("hot_meal_freshness", 100.0)), 0.0, 100.0)
	# Hazard event state
	event_state = "calm"
	current_event_id = ""
	current_event_def = {}
	event_mitigated = false
	var ev_st_in := String(data.get("event_state", "calm"))
	if ev_st_in == "forecast" or ev_st_in == "active":
		var eid_in := String(data.get("current_event_id", ""))
		var ev_def_in := config_loader.get_event(eid_in)
		if not ev_def_in.is_empty():
			event_state = ev_st_in
			current_event_id = eid_in
			current_event_def = ev_def_in
			event_timer = maxf(0.0, float(data.get("event_timer", 0.0)))
			event_mitigated = bool(data.get("event_mitigated", false))
	event_cycle_index = int(data.get("event_cycle_index", 0))
	events_triggered_count = int(data.get("events_triggered_count", 0))
	events_mitigated_count = int(data.get("events_mitigated_count", 0))
	_event_cycle_cooldown = maxf(0.0, float(data.get("event_cycle_cooldown", _event_cycle_cooldown)))
	decision_triggered_count = int(data.get("decision_triggered_count", decision_triggered_count))
	var dsa_raw: Variant = data.get("day_stat_accum", null)
	if dsa_raw is Dictionary:
		for dk in (dsa_raw as Dictionary):
			day_stat_accum[String(dk)] = (dsa_raw as Dictionary)[dk]

	fresh_lots.clear()
	var lots_raw: Variant = data.get("fresh_lots", [])
	if lots_raw is Array:
		for lot in (lots_raw as Array):
			if lot is Dictionary:
				fresh_lots.append((lot as Dictionary).duplicate(true))
	_sync_food_from_lots()

	active_modifiers.clear()
	var mods_raw: Variant = data.get("active_modifiers", [])
	if mods_raw is Array:
		for m in (mods_raw as Array):
			if m is Dictionary:
				active_modifiers.append((m as Dictionary).duplicate(true))
	used_decision_ids.clear()
	var used_raw: Variant = data.get("used_decision_ids", [])
	if used_raw is Array:
		for uid in (used_raw as Array):
			used_decision_ids.append(String(uid))
	decision_history.clear()
	var hist_raw: Variant = data.get("decision_history", [])
	if hist_raw is Array:
		for h in (hist_raw as Array):
			if h is Dictionary:
				decision_history.append((h as Dictionary).duplicate(true))
	chain_states.clear()
	chain_history.clear()
	for cid_i in config_loader.chain_order:
		var ch_i := config_loader.get_chain(cid_i)
		chain_states[cid_i] = {
			"status": "waiting", "stage": 0,
			"next_day": maxi(1, int(ch_i.get("trigger_day", 999))),
			"choices": [], "ending": "", "started_day": 0, "completed_day": 0,
		}
	var cs_raw: Variant = data.get("chain_states", {})
	if cs_raw is Dictionary:
		for cid_k in (cs_raw as Dictionary):
			var cid_s := String(cid_k)
			if not chain_states.has(cid_s):
				continue
			var src_cs: Variant = (cs_raw as Dictionary)[cid_k]
			if not (src_cs is Dictionary):
				continue
			var dst_cs: Dictionary = chain_states[cid_s]
			var ch_cs := config_loader.get_chain(cid_s)
			var stages_cs: Variant = ch_cs.get("stages", [])
			var max_stages := (stages_cs as Array).size() if stages_cs is Array else 0
			var st_val := String((src_cs as Dictionary).get("status", "waiting"))
			if not (st_val in ["waiting", "active", "done"]):
				st_val = "waiting"
			dst_cs["status"] = st_val
			dst_cs["stage"] = clampi(int((src_cs as Dictionary).get("stage", 0)), 0, max_stages)
			dst_cs["next_day"] = maxi(1, int((src_cs as Dictionary).get("next_day", dst_cs["next_day"])))
			var ch_list: Array = []
			var choices_raw: Variant = (src_cs as Dictionary).get("choices", [])
			if choices_raw is Array:
				for cv in (choices_raw as Array):
					ch_list.append(String(cv))
			dst_cs["choices"] = ch_list
			dst_cs["ending"] = String((src_cs as Dictionary).get("ending", ""))
			dst_cs["started_day"] = int((src_cs as Dictionary).get("started_day", 0))
			dst_cs["completed_day"] = int((src_cs as Dictionary).get("completed_day", 0))
			chain_states[cid_s] = dst_cs
	var chh_raw: Variant = data.get("chain_history", [])
	if chh_raw is Array:
		for hh in (chh_raw as Array):
			if hh is Dictionary:
				chain_history.append((hh as Dictionary).duplicate(true))
	decision_pending = false
	pending_decision_id = ""
	pending_decision_def = {}
	if bool(data.get("decision_pending", false)):
		var pid := String(data.get("pending_decision_id", ""))
		if pid.begins_with("chain:"):
			var parts := pid.split(":")
			if parts.size() >= 3:
				var cid_p := parts[1]
				var stage_p := int(parts[2])
				var cs_p: Dictionary = chain_states.get(cid_p, {})
				if not cs_p.is_empty():
					var cdef_p := _build_chain_stage_def(cid_p, stage_p, cs_p.get("choices", []))
					if not cdef_p.is_empty():
						decision_pending = true
						pending_decision_id = pid
						pending_decision_def = cdef_p
						cs_p["status"] = "active"
						cs_p["stage"] = stage_p
						chain_states[cid_p] = cs_p
		else:
			var pev := config_loader.get_event(pid)
			if not pev.is_empty() and config_loader.is_decision_event(pev):
				decision_pending = true
				pending_decision_id = pid
				pending_decision_def = pev
	decision_timer = float(data.get("decision_timer", decision_interval_sec))
	decisions_resolved_count = int(data.get("decisions_resolved_count", 0))
	decision_triggered_count = decisions_resolved_count + (1 if decision_pending else 0)

	research_points = float(data.get("research_points", research_points))
	work_hours = float(data.get("work_hours", work_hours))
	unlocked_tech_ids.clear()
	var ut_raw: Variant = data.get("unlocked_tech_ids", [])
	if ut_raw is Array:
		for tid_raw in (ut_raw as Array):
			var tid_s := String(tid_raw)
			if config_loader.techs.has(tid_s) and not unlocked_tech_ids.has(tid_s):
				unlocked_tech_ids.append(tid_s)
	total_power_generated = float(data.get("total_power_generated", 0.0))
	total_power_used = float(data.get("total_power_used", 0.0))
	total_food_produced = int(data.get("total_food_produced", 0))
	total_food_consumed = int(data.get("total_food_consumed", 0))
	total_harvest_food = int(data.get("total_harvest_food", 0))
	total_faults = int(data.get("total_faults", 0))
	stats_history.clear()
	var sh_raw: Variant = data.get("stats_history", [])
	if sh_raw is Array:
		for e in (sh_raw as Array):
			if e is Dictionary:
				stats_history.append((e as Dictionary).duplicate(true))
	stat_samples.clear()
	var ss_raw: Variant = data.get("stat_samples", [])
	if ss_raw is Array:
		for e in (ss_raw as Array):
			if e is Dictionary:
				stat_samples.append((e as Dictionary).duplicate(true))
	_reset_day_stat_accum()

	var crew_raw: Variant = data.get("crew", [])
	if crew_raw is Array and (crew_raw as Array).size() == crew_agents.size():
		for i in range(crew_agents.size()):
			var src_raw: Variant = (crew_raw as Array)[i]
			if not (src_raw is Dictionary):
				continue
			var src: Dictionary = src_raw
			var ag: Dictionary = crew_agents[i]
			for key_c in ["hunger", "warmth", "morale", "alive", "scheduled_duty", "active_duty", "work_progress", "state", "status_detail", "target_cell"]:
				if src.has(key_c):
					ag[key_c] = src[key_c]
			if src.has("traits") and src["traits"] is Array and not (src["traits"] as Array).is_empty():
				ag["traits"] = (src["traits"] as Array).duplicate(true)
			ag["morale_state"] = _compute_morale_state(ag, float(ag.get("morale", 0.0)))
			if src.has("efficiency"):
				ag["efficiency"] = float(src["efficiency"])
			if src.has("pos") and src["pos"] is Array and (src["pos"] as Array).size() >= 2:
				ag["pos"] = Vector2(float(src["pos"][0]), float(src["pos"][1]))
			if src.has("target") and src["target"] is Array and (src["target"] as Array).size() >= 2:
				ag["target"] = Vector2(float(src["target"][0]), float(src["target"][1]))
			if src.has("path_goal"):
				ag["path_goal"] = src["path_goal"]
			ag["path"] = [] as Array[Vector2i]
			crew_agents[i] = ag
	var sched_raw: Variant = data.get("crew_schedules", [])
	if sched_raw is Array and (sched_raw as Array).size() == crew_schedules.size():
		for i in range(crew_schedules.size()):
			var row_raw: Variant = (sched_raw as Array)[i]
			if row_raw is Array and (row_raw as Array).size() == (crew_schedules[i] as Array).size():
				for s_i in range((crew_schedules[i] as Array).size()):
					crew_schedules[i][s_i] = String((row_raw as Array)[s_i])

	_field_dirty = true
	_update_peak_heating_state()
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_storage_spoil_telemetry()
	_update_telemetry()
	state_changed.emit()
	return {"ok": true, "scenario_id": sid, "day": day, "target_days": target_days, "modifiers": active_modifiers.size(), "decided": decision_history.size()}



# --- M1-6 Fresh Produce Shelf Life, Cold-Storage & Hot Meal Cooking ---

func _sync_food_from_lots() -> void:
	var total := 0
	var weighted_fresh := 0.0
	var min_f := 100.0
	for lot in fresh_lots:
		var amt := int(lot.get("amount", 0))
		if amt <= 0:
			continue
		var fr := clampf(float(lot.get("freshness", 100.0)), 0.0, 100.0)
		total += amt
		weighted_fresh += fr * float(amt)
		if fr < min_f:
			min_f = fr
	food = total
	if total > 0:
		avg_freshness_pct = weighted_fresh / float(total)
		min_freshness_pct = min_f
	else:
		avg_freshness_pct = 100.0
		min_freshness_pct = 100.0


func _reconcile_external_food_change() -> void:
	var lot_sum := 0
	for lot in fresh_lots:
		lot_sum += int(lot.get("amount", 0))
	if lot_sum == food:
		return
	if food > lot_sum:
		add_fresh_food("tundra_potato", food - lot_sum)
	elif food < lot_sum:
		var diff := lot_sum - maxi(0, food)
		consume_fresh_food(diff)


func add_fresh_food(crop_id: String, amount: int, initial_freshness: float = 100.0) -> void:
	if amount <= 0:
		return
	var crop := config_loader.get_crop(crop_id)
	var cname := String(crop.get("name", crop_id))
	var shelf := float(crop.get("shelf_life_days", 3.0))
	fresh_lots.append({
		"crop_id": crop_id,
		"name": cname,
		"amount": amount,
		"freshness": clampf(initial_freshness, 1.0, 100.0),
		"shelf_life_days": maxf(shelf, 0.5),
	})
	_sync_food_from_lots()


func consume_fresh_food(amount: int) -> int:
	if amount <= 0 or fresh_lots.is_empty():
		return 0
	# FEFO: consume lowest freshness lots first so cooking rescues expiring produce
	fresh_lots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("freshness", 100.0)) < float(b.get("freshness", 100.0))
	)
	var remaining := amount
	var consumed := 0
	var kept: Array[Dictionary] = []
	for lot in fresh_lots:
		var amt := int(lot.get("amount", 0))
		if amt <= 0:
			continue
		if remaining > 0:
			var take := mini(amt, remaining)
			amt -= take
			remaining -= take
			consumed += take
		if amt > 0:
			lot["amount"] = amt
			kept.append(lot)
	fresh_lots = kept
	_sync_food_from_lots()
	return consumed


func compute_spoil_rate_mult(storage_temp: float) -> float:
	if storage_temp <= 2.0:
		return 0.25
	if storage_temp <= 8.0:
		return lerpf(0.25, 0.55, (storage_temp - 2.0) / 6.0)
	if storage_temp <= 18.0:
		return lerpf(0.55, 1.00, (storage_temp - 8.0) / 10.0)
	return lerpf(1.00, 1.85, clampf((storage_temp - 18.0) / 12.0, 0.0, 1.0))


func _update_storage_spoil_telemetry() -> void:
	var kitchen_c := _find_first_module_cell("kitchen_hub")
	var base_t := avg_indoor_temp
	if kitchen_c.x >= 0:
		base_t = grid.temperature[grid.idx(kitchen_c.x, kitchen_c.y)]
	# Pantry compartment sits away from direct stove/reactor burner, blending room & kitchen tile temp
	var pantry_ambient := lerpf(avg_indoor_temp, base_t, 0.35)
	var cold_off := float(food_rules.get("cold_storage_temp_offset", -10.0))
	if cold_storage_enabled and power_efficiency >= 0.45:
		effective_storage_temp = clampf(minf(pantry_ambient + cold_off, 2.5 + maxf(0.0, pantry_ambient - 16.0) * 0.12), -4.0, 8.0)
	else:
		effective_storage_temp = pantry_ambient
	spoil_rate_mult = compute_spoil_rate_mult(effective_storage_temp)


func toggle_cold_storage() -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	cold_storage_enabled = not cold_storage_enabled
	_recompute_power_and_capacity()
	_update_storage_spoil_telemetry()
	var state_txt := "开启（-10℃低温保鲜，+2W）" if cold_storage_enabled else "关闭（常温储粮）"
	toast_message.emit("储粮冷柜已%s" % state_txt, false)
	state_changed.emit()
	return {"ok": true, "cold_storage": cold_storage_enabled, "storage_temp": effective_storage_temp, "spoil_mult": spoil_rate_mult}


func try_cook_hot_meal(by_crew: bool = false) -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	_reconcile_external_food_change()
	var kitchen_c := _find_first_module_cell("kitchen_hub")
	if kitchen_c.x < 0 or not grid.is_module_operational(grid.idx(kitchen_c.x, kitchen_c.y)):
		return {"ok": false, "reason": "储粮炊事舱不可用"}
	var max_meals := int(crew_rules.get("max_hot_meals", 12))
	if hot_meals >= max_meals:
		var m_full := "保温热餐已达上限（%d/%d）" % [hot_meals, max_meals]
		if not by_crew:
			toast_message.emit(m_full, true)
		return {"ok": false, "reason": m_full}
	var raw_cost := int(food_rules.get("cook_raw_cost", 2))
	if food < raw_cost:
		var m_low := "生鲜口粮不足（烹制热餐需 %d 生鲜）" % raw_cost
		if not by_crew:
			toast_message.emit(m_low, true)
		return {"ok": false, "reason": m_low}

	var used := consume_fresh_food(raw_cost)
	if used < raw_cost:
		return {"ok": false, "reason": "生鲜扣减失败"}
	total_food_consumed += used
	_add_day_stat("food_consumed", used)
	hot_meals = mini(max_meals, hot_meals + 1)
	total_cooked_batches += 1
	hot_meal_freshness = minf(100.0, hot_meal_freshness + 30.0)
	meal_cooked.emit(hot_meals, used)
	if not by_crew:
		toast_message.emit("灶台烹制热餐 +1（消耗 %d 生鲜，热餐 %d/%d）" % [used, hot_meals, max_meals], false)
	state_changed.emit()
	return {"ok": true, "hot_meals": hot_meals, "raw_used": used, "food_left": food}


func _step_food_spoilage(dt: float) -> void:
	_reconcile_external_food_change()
	_update_storage_spoil_telemetry()
	var day_sec := maxf(slot_duration * float(slots.size()), 12.0)

	if not fresh_lots.is_empty():
		var kept: Array[Dictionary] = []
		var spoiled_total := 0
		var spoiled_names: Array[String] = []
		for lot in fresh_lots:
			var amt := int(lot.get("amount", 0))
			if amt <= 0:
				continue
			var shelf_days := maxf(float(lot.get("shelf_life_days", 3.0)), 0.5)
			var decay := (dt / (shelf_days * day_sec)) * 100.0 * spoil_rate_mult * scenario_spoil_mult * get_modifier_mult("spoil_mult")
			var nf := float(lot.get("freshness", 100.0)) - decay
			if nf <= 0.0:
				spoiled_total += amt
				total_spoiled_food += amt
				var lname := String(lot.get("name", "生鲜"))
				spoiled_names.append(lname)
				food_spoiled.emit(lname, amt)
			else:
				lot["freshness"] = nf
				kept.append(lot)
		fresh_lots = kept
		_sync_food_from_lots()
		if spoiled_total > 0:
			total_food_consumed += spoiled_total
			_add_day_stat("food_consumed", spoiled_total)
			toast_message.emit("食材腐败：%s 过期损失 %d 份（开启冷储可延缓）" % [spoiled_names[0], spoiled_total], true)

	if hot_meals > 0:
		var meal_shelf := maxf(float(food_rules.get("hot_meal_shelf_life_days", 3.5)), 1.0)
		var meal_mult := 0.65 if power_efficiency >= 0.5 else 1.35
		hot_meal_freshness = maxf(0.0, hot_meal_freshness - (dt / (meal_shelf * day_sec)) * 100.0 * meal_mult * scenario_spoil_mult * get_modifier_mult("spoil_mult"))
		if hot_meal_freshness <= 0.0:
			hot_meals = maxi(0, hot_meals - 1)
			total_spoiled_food += 1
			total_food_consumed += 1
			_add_day_stat("food_consumed", 1)
			hot_meal_freshness = 70.0 if hot_meals > 0 else 100.0
			food_spoiled.emit("保温热餐", 1)
			toast_message.emit("热餐超时变质 -1（注意及时食用）", true)
	else:
		hot_meal_freshness = 100.0


func set_speed(new_speed: float) -> void:
	if game_outcome != "playing":
		speed_scale = 0.0
		state_changed.emit()
		return
	speed_scale = clampf(new_speed, 0.0, 2.0)
	state_changed.emit()


func toggle_pause() -> void:
	if game_outcome != "playing":
		return
	if speed_scale <= 0.01:
		speed_scale = 1.0
	else:
		speed_scale = 0.0
	state_changed.emit()


func set_selected_crop(crop_id: String) -> bool:
	if not config_loader.crops.has(crop_id):
		return false
	selected_crop_id = crop_id
	state_changed.emit()
	return true


func cycle_selected_crop() -> String:
	if config_loader.crop_order.is_empty():
		return selected_crop_id
	var cur := config_loader.crop_order.find(selected_crop_id)
	var nxt := (cur + 1) % config_loader.crop_order.size()
	selected_crop_id = config_loader.crop_order[nxt]
	state_changed.emit()
	return selected_crop_id


func try_build(x: int, y: int, module_id: String) -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	var check := grid.can_build(x, y, module_id, materials)
	if not bool(check.get("ok", false)):
		toast_message.emit(String(check.get("reason", "无法建造")), true)
		return check
	var cost := int(check.get("cost", 0))
	materials -= cost
	grid.place_module(x, y, module_id, selected_crop_id)
	_field_dirty = true
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_telemetry()
	var mod_name := String(config_loader.get_module(module_id).get("name", module_id))
	toast_message.emit("已建造 %s（-%d 建材）" % [mod_name, cost], false)
	state_changed.emit()
	return {"ok": true, "cost": cost}


func try_demolish(x: int, y: int) -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	var check := grid.can_demolish(x, y)
	if not bool(check.get("ok", false)):
		toast_message.emit(String(check.get("reason", "无法拆除")), true)
		return check
	var refund := int(check.get("refund", 0))
	var mid := String(check.get("module_id", ""))
	var mod_name := String(config_loader.get_module(mid).get("name", mid))
	grid.remove_module(x, y)
	materials += refund
	_field_dirty = true
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_telemetry()
	toast_message.emit("已拆除 %s（返还 +%d 建材）" % [mod_name, refund], false)
	state_changed.emit()
	return {"ok": true, "refund": refund}


func trigger_module_fault(x: int, y: int) -> Dictionary:
	if not grid.in_bounds(x, y):
		return {"ok": false, "reason": "超出地图边界"}
	var i := grid.idx(x, y)
	var mid := grid.module_ids[i]
	if mid.is_empty():
		return {"ok": false, "reason": "该格无模块"}
	if grid.fixed_flags[i] == 1:
		return {"ok": false, "reason": "固定设施不会常规停机故障"}
	var mod := config_loader.get_module(mid)
	grid.module_durability[i] = 0.0
	grid.module_faulted[i] = 1
	total_faults += 1
	_add_day_stat("faults", 1)
	_field_dirty = true
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_telemetry()
	var mname := String(mod.get("name", mid))
	var flabel := String(mod.get("fault_label", "运行故障"))
	module_faulted.emit(Vector2i(x, y), mname, flabel)
	toast_message.emit("设备故障：%s (%d,%d) %s！" % [mname, x, y, flabel], true)
	state_changed.emit()
	return {"ok": true, "module_id": mid, "fault_label": flabel}


func get_repair_cost(x: int, y: int, by_crew: bool = false) -> int:
	if not grid.in_bounds(x, y):
		return 0
	var i := grid.idx(x, y)
	var mid := grid.module_ids[i]
	if mid.is_empty() or grid.fixed_flags[i] == 1:
		return 0
	var mod := config_loader.get_module(mid)
	var base_cost := int(mod.get("maint_cost", 4))
	if grid.module_faulted[i] == 1:
		return maxi(1, int(ceil(float(base_cost) * 0.5))) if by_crew else base_cost
	var missing_ratio := clampf((100.0 - grid.module_durability[i]) / 100.0, 0.0, 1.0)
	var scaled := int(ceil(float(base_cost) * missing_ratio))
	if by_crew:
		scaled = int(ceil(float(scaled) * 0.5))
	return maxi(1, scaled)


func try_repair_module(x: int, y: int, by_crew: bool = false) -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	if not grid.in_bounds(x, y):
		return {"ok": false, "reason": "超出地图边界"}
	var i := grid.idx(x, y)
	var mid := grid.module_ids[i]
	if mid.is_empty():
		return {"ok": false, "reason": "该格无模块"}
	if grid.fixed_flags[i] == 1:
		return {"ok": false, "reason": "站内固定设施无需常规维护"}
	var was_faulted := (grid.module_faulted[i] == 1)
	if not was_faulted and grid.module_durability[i] >= 98.0:
		return {"ok": false, "reason": "模块状态完好，无需检修"}
	var cost := get_repair_cost(x, y, by_crew)
	if not by_crew:
		if materials < cost:
			var r_msg := "检修建材不足（需要 %d）" % cost
			toast_message.emit(r_msg, true)
			return {"ok": false, "reason": r_msg}
		materials -= cost
		maintenance_materials_spent += cost
	else:
		var actual_cost := mini(materials, cost)
		materials -= actual_cost
		maintenance_materials_spent += actual_cost
		cost = actual_cost

	grid.module_durability[i] = 100.0
	grid.module_faulted[i] = 0
	total_repairs += 1
	_add_day_stat("repairs", 1)
	_field_dirty = true
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_telemetry()
	var mod := config_loader.get_module(mid)
	var mname := String(mod.get("name", mid))
	module_repaired.emit(Vector2i(x, y), mname)
	var act := "抢修恢复" if was_faulted else "保养完成"
	var who := "维修班" if by_crew else "手动"
	toast_message.emit("%s%s %s（-%d 建材）" % [who, act, mname, cost], false)
	state_changed.emit()
	return {"ok": true, "cost": cost, "was_faulted": was_faulted, "module_name": mname}


func toggle_module_enabled(x: int, y: int) -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	if not grid.in_bounds(x, y):
		return {"ok": false, "reason": "超出地图边界"}
	var i := grid.idx(x, y)
	var mid := grid.module_ids[i]
	if mid.is_empty():
		return {"ok": false, "reason": "该格无模块"}
	var mod := config_loader.get_module(mid)
	if not bool(mod.get("toggleable", false)):
		var msg := "站内固定设施不可停机"
		toast_message.emit(msg, true)
		return {"ok": false, "reason": msg}
	var new_state := 0 if grid.module_enabled[i] == 1 else 1
	grid.module_enabled[i] = new_state
	_field_dirty = true
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	_update_telemetry()
	var mname := String(mod.get("name", mid))
	toast_message.emit("%s (%d,%d) 已%s" % [mname, x, y, "重新启用" if new_state == 1 else "停机节能"], false)
	state_changed.emit()
	return {"ok": true, "enabled": new_state == 1, "module_name": mname}


func try_harvest(x: int, y: int) -> Dictionary:
	if game_outcome != "playing":
		return {"ok": false, "reason": "本局已结束"}
	if not grid.in_bounds(x, y):
		return {"ok": false, "reason": "超出边界"}
	var i := grid.idx(x, y)
	if grid.module_ids[i] != "planter" or grid.crop_ids[i].is_empty():
		return {"ok": false, "reason": "该格无作物"}
	if grid.crop_progress[i] < 1.0:
		return {"ok": false, "reason": "作物尚未成熟（%d%%）" % int(grid.crop_progress[i] * 100.0)}
	var cid := grid.crop_ids[i]
	var crop := config_loader.get_crop(cid)
	var food_gain := maxi(1, int(round(float(int(crop.get("yield_food", 6))) * get_tech_mult("harvest_food_mult"))))
	var mat_gain := int(crop.get("yield_materials", 4))
	total_food_produced += food_gain
	total_harvest_food += food_gain
	_add_day_stat("food_produced", food_gain)
	_add_day_stat("harvests", 1)
	var crop_name := String(crop.get("name", cid))
	add_fresh_food(cid, food_gain, 100.0)
	materials += mat_gain
	total_harvested += 1
	var morale_bonus := float(crop.get("morale_bonus", 0.0))
	var warmth_bonus := float(crop.get("warmth_bonus", 0.0))
	var hunger_bonus := float(crop.get("hunger_bonus", 0.0))
	var water_bonus := float(crop.get("water_bonus", 0.0))
	var hot_meal_bonus := int(crop.get("hot_meal_bonus", 0))
	var repair_bonus := float(crop.get("repair_bonus", 0.0))
	var bonus_tags: Array[String] = []
	if morale_bonus > 0.0 or warmth_bonus > 0.0 or hunger_bonus > 0.0:
		for idx_c in range(crew_agents.size()):
			var ag: Dictionary = crew_agents[idx_c]
			if bool(ag["alive"]):
				if morale_bonus > 0.0:
					ag["morale"] = minf(100.0, float(ag["morale"]) + morale_bonus)
				if warmth_bonus > 0.0:
					ag["warmth"] = minf(100.0, float(ag["warmth"]) + warmth_bonus)
				if hunger_bonus > 0.0:
					ag["hunger"] = minf(100.0, float(ag["hunger"]) + hunger_bonus)
				crew_agents[idx_c] = ag
		if morale_bonus > 0.0:
			bonus_tags.append("士+%.0f" % morale_bonus)
		if warmth_bonus > 0.0:
			bonus_tags.append("温+%.0f" % warmth_bonus)
		if hunger_bonus > 0.0:
			bonus_tags.append("饱+%.0f" % hunger_bonus)
	if water_bonus > 0.0:
		water = minf(200.0, water + water_bonus)
		bonus_tags.append("水+%.0f" % water_bonus)
	var meals_added := 0
	if hot_meal_bonus > 0:
		var max_meals := int(crew_rules.get("max_hot_meals", 12))
		var prev_hm := hot_meals
		hot_meals = mini(max_meals, hot_meals + hot_meal_bonus)
		meals_added = hot_meals - prev_hm
		if meals_added > 0:
			hot_meal_freshness = minf(100.0, hot_meal_freshness + 25.0)
			bonus_tags.append("热餐+%d" % meals_added)
	var repaired_amt := 0.0
	if repair_bonus > 0.0:
		var worst_idx := -1
		var worst_dur := 99.9
		var total_cells := grid.width * grid.height
		for ci_m in range(total_cells):
			if not grid.module_ids[ci_m].is_empty() and grid.fixed_flags[ci_m] == 0 and grid.module_faulted[ci_m] == 0 and grid.module_durability[ci_m] < worst_dur:
				worst_dur = grid.module_durability[ci_m]
				worst_idx = ci_m
		if worst_idx >= 0:
			var prev_d := grid.module_durability[worst_idx]
			grid.module_durability[worst_idx] = minf(100.0, prev_d + repair_bonus)
			repaired_amt = grid.module_durability[worst_idx] - prev_d
			if repaired_amt > 0.1:
				bonus_tags.append("修耐久+%.0f%%" % repaired_amt)
	grid.crop_ids[i] = cid
	grid.crop_progress[i] = 0.0
	grid.crop_frost_damage[i] = 0.0
	_update_telemetry()
	harvest_happened.emit(Vector2i(x, y), crop_name, food_gain, mat_gain)
	var bonus_str := (" · " + " ".join(bonus_tags)) if not bonus_tags.is_empty() else ""
	toast_message.emit("收获 %s：+%d 口粮，+%d 建材%s" % [crop_name, food_gain, mat_gain, bonus_str], false)
	state_changed.emit()
	return {
		"ok": true,
		"food": food_gain,
		"materials": mat_gain,
		"crop_name": crop_name,
		"water_gain": water_bonus,
		"hot_meals_gain": meals_added,
		"repair_gain": repaired_amt,
		"morale_bonus": morale_bonus,
		"warmth_bonus": warmth_bonus,
		"hunger_bonus": hunger_bonus,
	}


func set_planter_crop(x: int, y: int, crop_id: String) -> bool:
	if not grid.in_bounds(x, y):
		return false
	var i := grid.idx(x, y)
	if grid.module_ids[i] != "planter":
		return false
	if not config_loader.crops.has(crop_id):
		return false
	grid.crop_ids[i] = crop_id
	grid.crop_progress[i] = 0.0
	grid.crop_frost_damage[i] = 0.0
	state_changed.emit()
	return true


func cycle_planter_crop(x: int, y: int) -> Dictionary:
	if not grid.in_bounds(x, y):
		return {"ok": false, "reason": "超出地图边界"}
	var i := grid.idx(x, y)
	if grid.module_ids[i] != "planter":
		return {"ok": false, "reason": "该格不是种植架"}
	if config_loader.crop_order.is_empty():
		return {"ok": false, "reason": "无可用作物品种"}
	var cur := config_loader.crop_order.find(grid.crop_ids[i])
	var nxt := (cur + 1) % config_loader.crop_order.size()
	var next_id := config_loader.crop_order[nxt]
	set_planter_crop(x, y, next_id)
	var cname := String(config_loader.get_crop(next_id).get("name", next_id))
	toast_message.emit("种植架 (%d, %d) 改种：%s" % [x, y, cname], false)
	return {"ok": true, "crop_id": next_id, "crop_name": cname}


func step(delta: float) -> void:
	if game_outcome != "playing" or speed_scale <= 0.001:
		return
	var dt := delta * speed_scale
	total_sim_seconds += dt

	# 1. Advance time & day/slot cycle
	slot_elapsed += dt
	var slot_changed := false
	while slot_elapsed >= slot_duration:
		slot_elapsed -= slot_duration
		slot_index += 1
		slot_changed = true
		if slot_index >= slots.size():
			slot_index = 0
			day += 1
			_update_difficulty_pressure()
			day_changed.emit(day)
			if difficulty_endless or day <= target_days:
				toast_message.emit("进入第 %d 天 · %s" % [day, String(get_current_slot().get("name", "清晨"))], false)

	# 1B. Ongoing decision modifiers (M2-3), decision events (M2-3), hazard cycle (M1-5) & night peak-heating synergy (M1-7)
	_step_modifiers(dt)
	_step_chains()
	_step_decisions(dt)
	_step_events(dt)
	_update_peak_heating_state()

	# 2. Power, battery & faulted battery leakage update
	_recompute_power_and_capacity()
	var prev_eff := power_efficiency
	var energy_delta := net_power * dt * 0.35
	var faulted_bats := _count_faulted_modules_of_type("battery")
	if faulted_bats > 0:
		energy_delta -= float(faulted_bats) * 0.35 * dt
	battery_charge = clampf(battery_charge + energy_delta, 0.0, battery_capacity)
	if net_power < 0.0 and battery_charge <= 0.05:
		is_brownout = true
		power_efficiency = clampf(power_gen / maxf(power_use, 1.0), 0.15, 0.85)
	else:
		is_brownout = false
		power_efficiency = 1.0

	# 2B. Power statistics & tech research/work accrual (M2-5 / M2-6)
	total_power_generated += maxf(0.0, power_gen) * dt * 0.35
	total_power_used += maxf(0.0, power_use) * dt * 0.35
	_step_tech_progress(dt)

	# 3. Module wear & fault transition (M1-3 + M1-5 event wear surge)
	_step_module_maintenance(dt)

	if slot_changed or _field_dirty or absf(prev_eff - power_efficiency) > 0.02:
		_recompute_power_and_capacity()
		_recompute_light_and_humidity()
		_field_dirty = false

	# 4. 4D Microclimate diffusion (Thermal, Humidity, CO2) on fixed interval
	thermal_timer += dt
	while thermal_timer >= thermal_interval:
		thermal_timer -= thermal_interval
		_step_thermal(thermal_interval)
		_step_humidity(thermal_interval)
		_step_co2(thermal_interval)

	# 5. Crop growth, water consumption & fresh produce spoilage (M1-6)
	_step_crops(dt)
	_step_food_spoilage(dt)

	# 6. Crew needs, scheduled duties, pathfinding & comm tower repair (M1-4 + M1-6)
	_step_crew(dt)

	# 6B. Trend sampling (M2-6)
	stat_sample_timer += dt
	while stat_sample_timer >= 1.0:
		stat_sample_timer -= 1.0
		_record_stat_sample()

	# 7. Telemetry & Win/Loss evaluation
	_update_telemetry()
	_evaluate_outcome()
	state_changed.emit()


func _count_faulted_modules_of_type(mod_id: String) -> int:
	var n := 0
	var total := grid.width * grid.height
	for i in range(total):
		if grid.module_ids[i] == mod_id and grid.module_faulted[i] == 1:
			n += 1
	return n


func _step_module_maintenance(dt: float) -> void:
	var outdoor := get_outdoor_temp()
	var total := grid.width * grid.height
	for i in range(total):
		if grid.planter_tended_timer[i] > 0.0:
			grid.planter_tended_timer[i] = maxf(0.0, grid.planter_tended_timer[i] - dt)
		var mid := grid.module_ids[i]
		if mid.is_empty() or grid.fixed_flags[i] == 1:
			continue
		if not grid.is_module_operational(i):
			continue
		var mod := config_loader.get_module(mid)
		var base_wear := float(mod.get("wear_per_sec", 0.0))
		if base_wear <= 0.0:
			continue
		var stress := 1.0
		match mid:
			"grow_lamp":
				if grid.humidity[i] > 75.0 or is_brownout:
					stress = 1.35
			"heater":
				if outdoor < -28.0 or grid.humidity[i] > 72.0:
					stress = 1.30
			"dehumidifier":
				if grid.humidity[i] > 70.0:
					stress = 1.35
			"battery":
				if grid.temperature[i] < 4.0:
					stress *= 1.45
				if net_power < 0.0:
					stress *= 1.25
			"rest_pod":
				if _is_cell_occupied_by_crew(i % grid.width, i / grid.width):
					stress = 1.35
			"planter":
				if water < 15.0 or grid.temperature[i] < 4.0:
					stress = 1.25
			"water_recycler":
				if grid.temperature[i] < 4.0:
					stress = 1.40
			"co2_generator":
				if grid.co2_level[i] > 1150.0 or is_brownout:
					stress = 1.35
			"heat_pump":
				if outdoor < -36.0:
					stress = 1.30
			"thermal_wall":
				if event_state == "active" and current_event_id == "polar_storm":
					stress = 1.50

		var ev_wear := get_event_wear_mult() * scenario_wear_mult * pressure_wear_mult * get_modifier_mult("wear_mult") * get_tech_mult("wear_mult")
		var next_dur := maxf(0.0, grid.module_durability[i] - base_wear * stress * ev_wear * dt)
		grid.module_durability[i] = next_dur
		if next_dur <= 0.0 and grid.module_faulted[i] == 0:
			grid.module_faulted[i] = 1
			total_faults += 1
			_add_day_stat("faults", 1)
			_field_dirty = true
			var cx := i % grid.width
			var cy := i / grid.width
			var mname := String(mod.get("name", mid))
			var flabel := String(mod.get("fault_label", "运行故障"))
			module_faulted.emit(Vector2i(cx, cy), mname, flabel)
			toast_message.emit("设备故障：%s (%d,%d) %s！" % [mname, cx, cy, flabel], true)


func _is_cell_occupied_by_crew(x: int, y: int) -> bool:
	for ag in crew_agents:
		if not bool(ag.get("alive", true)):
			continue
		var c := grid.world_to_cell(ag["pos"])
		if c.x == x and c.y == y:
			return true
	return false


func _recompute_power_and_capacity() -> void:
	var gen := 0.0
	var use := 0.0
	var cap := base_battery_cap
	var w_save := 0.0
	var total := grid.width * grid.height
	for i in range(total):
		if not grid.is_module_operational(i):
			continue
		var mid := grid.module_ids[i]
		var mod := config_loader.get_module(mid)
		gen += float(mod.get("power_gen", 0.0))
		var m_use := float(mod.get("power_use", 0.0))
		if mid == "heater" and is_peak_heating_active:
			m_use *= peak_heater_power_mult
		elif mid == "heat_pump" and is_peak_heating_active:
			m_use *= 1.20
		use += m_use
		cap += float(mod.get("battery_cap", 0.0))
		w_save += float(mod.get("water_save_ratio", 0.0))
	if cold_storage_enabled:
		use += float(food_rules.get("cold_storage_power_use", 2.0))
	use *= get_modifier_mult("power_use_mult") * get_tech_mult("power_use_mult")
	gen = maxf(6.0, gen + get_event_power_gen_delta() + get_modifier_sum("power_gen_delta"))
	gen *= get_tech_mult("power_gen_mult")
	use *= get_event_power_use_mult()
	cap *= get_tech_mult("battery_cap_mult")
	power_gen = gen
	power_use = use
	net_power = gen - use
	water_save_ratio = clampf(w_save, 0.0, 0.50)
	battery_capacity = maxf(cap, 10.0)
	battery_charge = clampf(battery_charge, 0.0, battery_capacity)


func _recompute_light_and_humidity() -> void:
	var ambient_light := float(get_current_slot().get("ambient_light", 28.0))
	var w := grid.width
	var h := grid.height
	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			grid.light_level[i] = ambient_light
			if grid.terrain[i] == GreenhouseGrid.TERRAIN_FLOOR and ambient_light > 12.0:
				var exp := grid.get_boundary_exposure(x, y)
				if bool(exp["touches_window"]):
					grid.light_level[i] = clampf(ambient_light + 6.0, 0.0, 100.0)

	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			if not grid.is_module_operational(i):
				continue
			var mid := grid.module_ids[i]
			var mod := config_loader.get_module(mid)
			var l_out := float(mod.get("light_output", 0.0)) * power_efficiency
			var l_rad := int(mod.get("light_radius", 0))
			if l_out > 0.0 and l_rad > 0:
				for dy in range(-l_rad, l_rad + 1):
					for dx in range(-l_rad, l_rad + 1):
						var nx := x + dx
						var ny := y + dy
						if not grid.in_bounds(nx, ny):
							continue
						var dist := sqrt(float(dx * dx + dy * dy))
						if dist <= float(l_rad) + 0.35:
							var ni := grid.idx(nx, ny)
							if grid.terrain[ni] == GreenhouseGrid.TERRAIN_FLOOR:
								var falloff := 1.0 - (dist / (float(l_rad) + 1.0))
								grid.light_level[ni] = clampf(grid.light_level[ni] + l_out * falloff, 0.0, 100.0)
			# Immediate gentle humidity nudge on module build/demolish/toggle for instant feedback
			var hum_delta := float(mod.get("humidity_delta", 0.0)) * power_efficiency
			if absf(hum_delta) > 0.01:
				var h_rad := int(mod.get("humidity_radius", 3 if hum_delta < 0.0 else 1))
				if h_rad <= 0:
					h_rad = 1
				for dy in range(-h_rad, h_rad + 1):
					for dx in range(-h_rad, h_rad + 1):
						var nx := x + dx
						var ny := y + dy
						if not grid.in_bounds(nx, ny):
							continue
						var ni := grid.idx(nx, ny)
						if grid.terrain[ni] == GreenhouseGrid.TERRAIN_FLOOR:
							var dist := sqrt(float(dx * dx + dy * dy))
							if dist <= float(h_rad) + 0.25:
								var falloff := 1.0 - (dist / (float(h_rad) + 1.2))
								grid.humidity[ni] = clampf(grid.humidity[ni] + hum_delta * falloff * 0.40, 15.0, 95.0)


func _step_humidity(dt: float) -> void:
	var w := grid.width
	var h := grid.height
	var total := w * h
	for i in range(total):
		grid.humidity_scratch[i] = grid.humidity[i]

	var water_recovered := 0.0
	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			var mid := grid.module_ids[i]
			if mid.is_empty():
				continue
			# Faulted dehumidifier or water_recycler leaks moisture back into the room
			if (mid == "dehumidifier" or mid == "water_recycler") and grid.module_faulted[i] == 1:
				var c_leak := 10.0 if mid == "dehumidifier" else 5.5
				var n_leak := 5.5 if mid == "dehumidifier" else 2.8
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						var nx := x + dx
						var ny := y + dy
						if grid.in_bounds(nx, ny):
							var ni := grid.idx(nx, ny)
							if grid.terrain[ni] == GreenhouseGrid.TERRAIN_FLOOR:
								var leak_rate := c_leak if (dx == 0 and dy == 0) else n_leak
								grid.humidity_scratch[ni] += leak_rate * dt * 0.45
				continue
			if not grid.is_module_operational(i):
				continue
			var mod := config_loader.get_module(mid)
			var w_rec := float(mod.get("water_recover_per_sec", 0.0))
			if w_rec > 0.0 and power_efficiency > 0.2:
				if mid == "water_recycler":
					water_recovered += w_rec * power_efficiency * dt
				else:
					var hum_scale := clampf(grid.humidity[i] / 52.0, 0.35, 1.65)
					water_recovered += w_rec * hum_scale * power_efficiency * dt
			var hum_delta := float(mod.get("humidity_delta", 0.0)) * power_efficiency
			if absf(hum_delta) <= 0.01:
				continue
			var h_rad := int(mod.get("humidity_radius", 3 if hum_delta < 0.0 else 1))
			if h_rad <= 0:
				h_rad = 1
			for dy in range(-h_rad, h_rad + 1):
				for dx in range(-h_rad, h_rad + 1):
					var nx := x + dx
					var ny := y + dy
					if not grid.in_bounds(nx, ny):
						continue
					var ni := grid.idx(nx, ny)
					if grid.terrain[ni] != GreenhouseGrid.TERRAIN_FLOOR:
						continue
					var dist := sqrt(float(dx * dx + dy * dy))
					if dist <= float(h_rad) + 0.25:
						var falloff := 1.0 - (dist / (float(h_rad) + 1.2))
						grid.humidity_scratch[ni] += hum_delta * falloff * dt * 0.28
	water_recovery_rate = water_recovered / maxf(dt, 0.001)
	if water_recovered > 0.0:
		water = minf(200.0, water + water_recovered)

	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			if grid.terrain[i] != GreenhouseGrid.TERRAIN_FLOOR:
				continue
			var center := grid.humidity_scratch[i]
			var sum_nb := 0.0
			var cnt_nb := 0.0
			for d: Vector2i in dirs:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if grid.in_bounds(nx, ny):
					var ni := grid.idx(nx, ny)
					if grid.terrain[ni] == GreenhouseGrid.TERRAIN_FLOOR:
						sum_nb += grid.humidity_scratch[ni]
						cnt_nb += 1.0
			var diffused := center
			if cnt_nb > 0.0:
				diffused = center + ((sum_nb / cnt_nb) - center) * clampf(0.18 * dt * 3.5, 0.0, 0.4)
			diffused = lerpf(diffused, 54.0, clampf(0.03 * dt, 0.0, 0.15))
			grid.humidity[i] = clampf(diffused, 15.0, 95.0)


func _step_co2(dt: float) -> void:
	var w := grid.width
	var h := grid.height
	var total := w * h
	for i in range(total):
		grid.co2_scratch[i] = grid.co2_level[i]

	# Crew breathing adds CO2 around their current tile
	for ag in crew_agents:
		if not bool(ag.get("alive", true)):
			continue
		var c := grid.world_to_cell(ag["pos"])
		if grid.in_bounds(c.x, c.y):
			var ci := grid.idx(c.x, c.y)
			if grid.terrain[ci] == GreenhouseGrid.TERRAIN_FLOOR:
				grid.co2_scratch[ci] += 36.0 * dt
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = c.x + d.x
				var ny: int = c.y + d.y
				if grid.in_bounds(nx, ny):
					var ni := grid.idx(nx, ny)
					if grid.terrain[ni] == GreenhouseGrid.TERRAIN_FLOOR:
						grid.co2_scratch[ni] += 14.0 * dt

	# Operational modules & growing crops affect local CO2
	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			if not grid.is_module_operational(i):
				continue
			var mid := grid.module_ids[i]
			var mod := config_loader.get_module(mid)
			var co2_d := float(mod.get("co2_delta", 0.0))
			var co2_rad := int(mod.get("co2_radius", 0))
			if mid == "planter":
				if not grid.crop_ids[i].is_empty() and grid.crop_progress[i] < 1.0:
					var photo := clampf(grid.light_level[i] / 50.0, 0.15, 1.4)
					grid.co2_scratch[i] += co2_d * photo * dt
			elif mid == "dehumidifier":
				# Dehumidifier air-circulation gently pulls local CO2 toward healthy 560 ppm
				grid.co2_scratch[i] = lerpf(grid.co2_scratch[i], 560.0, clampf(0.18 * power_efficiency * dt, 0.0, 0.35))
			elif co2_rad > 0 and co2_d > 0.01:
				# Regulated CO2 generator enriches surrounding tiles up toward optimal 980 ppm band
				for dy in range(-co2_rad, co2_rad + 1):
					for dx in range(-co2_rad, co2_rad + 1):
						var nx := x + dx
						var ny := y + dy
						if not grid.in_bounds(nx, ny):
							continue
						var ni := grid.idx(nx, ny)
						if grid.terrain[ni] != GreenhouseGrid.TERRAIN_FLOOR:
							continue
						var dist := sqrt(float(dx * dx + dy * dy))
						if dist <= float(co2_rad) + 0.30:
							var falloff := 1.0 - (dist / (float(co2_rad) + 1.15))
							var headroom := clampf((980.0 - grid.co2_scratch[ni]) / 420.0, 0.05, 1.25)
							grid.co2_scratch[ni] += co2_d * falloff * headroom * power_efficiency * dt
			elif absf(co2_d) > 0.01:
				grid.co2_scratch[i] += co2_d * power_efficiency * dt

	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			if grid.terrain[i] != GreenhouseGrid.TERRAIN_FLOOR:
				continue
			var center := grid.co2_scratch[i]
			var sum_nb := 0.0
			var cnt_nb := 0.0
			for d: Vector2i in dirs:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if grid.in_bounds(nx, ny):
					var ni := grid.idx(nx, ny)
					if grid.terrain[ni] == GreenhouseGrid.TERRAIN_FLOOR:
						sum_nb += grid.co2_scratch[ni]
						cnt_nb += 1.0
			var diffused := center
			if cnt_nb > 0.0:
				diffused = center + ((sum_nb / cnt_nb) - center) * clampf(0.22 * dt * 3.5, 0.0, 0.45)
			diffused = lerpf(diffused, 420.0, clampf(0.025 * dt, 0.0, 0.15))
			grid.co2_level[i] = clampf(diffused, 180.0, 1500.0)


func _step_thermal(dt: float) -> void:
	var outdoor := get_outdoor_temp()
	var night_factor := get_night_cold_factor()
	var night_mult := 1.0 + night_leak_bonus * night_factor
	var ev_leak_mult := get_event_wall_leak_mult()
	var w := grid.width
	var h := grid.height
	var total := w * h

	for i in range(total):
		grid.temp_scratch[i] = grid.temperature[i]

	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			if not grid.is_module_operational(i):
				continue
			var mid := grid.module_ids[i]
			var mod := config_loader.get_module(mid)
			var heat_out := float(mod.get("heat_output", 0.0)) * power_efficiency
			if mid == "heater" and is_peak_heating_active:
				heat_out *= peak_heater_heat_mult
			elif mid == "heat_pump":
				if is_peak_heating_active:
					heat_out *= 1.18
				if outdoor < -38.0:
					heat_out *= 0.88
			if mid == "battery" and net_power < 0.0 and battery_charge > 0.1:
				heat_out *= 1.7
			heat_out *= get_modifier_mult("heat_output_mult") * get_tech_mult("heat_output_mult")
			var heat_rad := int(mod.get("heat_radius", 0))
			if heat_out <= 0.0 or heat_rad <= 0:
				continue
			for dy in range(-heat_rad, heat_rad + 1):
				for dx in range(-heat_rad, heat_rad + 1):
					var nx := x + dx
					var ny := y + dy
					if not grid.in_bounds(nx, ny):
						continue
					var ni := grid.idx(nx, ny)
					if grid.terrain[ni] != GreenhouseGrid.TERRAIN_FLOOR:
						continue
					var dist := sqrt(float(dx * dx + dy * dy))
					if dist <= float(heat_rad) + 0.3:
						var falloff := 1.0 - (dist / (float(heat_rad) + 1.15))
						var add_deg := heat_out * falloff * dt * 0.42
						grid.temp_scratch[ni] += add_deg

	var total_loss := 0.0
	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			var t := grid.terrain[i]
			if t == GreenhouseGrid.TERRAIN_SNOW:
				grid.temperature[i] = lerpf(grid.temp_scratch[i], outdoor, clampf(dt * 1.4, 0.0, 1.0))
				continue
			if t == GreenhouseGrid.TERRAIN_WALL:
				var wk := grid.wall_kind[i]
				var out_w := 0.72 if wk == GreenhouseGrid.WALL_AIRLOCK else (0.66 if wk == GreenhouseGrid.WALL_WINDOW else 0.55)
				grid.temperature[i] = lerpf(grid.temp_scratch[i], outdoor * out_w + avg_indoor_temp * (1.0 - out_w), clampf(dt * 0.45, 0.0, 1.0))
				continue

			var center := grid.temp_scratch[i]
			var self_ins := grid.get_tile_insulation(i)
			var sum_nb := 0.0
			var weight_nb := 0.0
			var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
			for d: Vector2i in dirs:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if not grid.in_bounds(nx, ny):
					continue
				var ni := grid.idx(nx, ny)
				var nt := grid.terrain[ni]
				if nt == GreenhouseGrid.TERRAIN_FLOOR:
					var barrier := maxf(self_ins, grid.get_tile_insulation(ni))
					var cond := clampf(1.0 - barrier, 0.15, 1.0)
					sum_nb += grid.temp_scratch[ni] * cond
					weight_nb += cond
				elif nt == GreenhouseGrid.TERRAIN_WALL:
					var w_pull := 0.44 if grid.wall_kind[ni] != GreenhouseGrid.WALL_INSULATED else 0.28
					var wall_cond := clampf(1.0 - self_ins * 0.78, 0.20, 1.0)
					sum_nb += (grid.temp_scratch[ni] * w_pull + center * (1.0 - w_pull)) * wall_cond
					weight_nb += 0.38 * wall_cond

			var diffused := center
			if weight_nb > 0.0:
				var avg_nb := sum_nb / weight_nb
				diffused = center + (avg_nb - center) * clampf(diffusion_rate * dt * 4.0, 0.0, 0.45)

			var exp := grid.get_boundary_exposure(x, y)
			var touches_wall := bool(exp["touches_wall"])
			var b_mult := float(exp["leak_mult"])
			var leak := outdoor_leak_rate * night_mult + (wall_leak_rate * b_mult * night_mult * ev_leak_mult if touches_wall else 0.0)
			leak *= scenario_wall_leak_mult * get_modifier_mult("leak_mult") * get_tech_mult("leak_mult")
			var after_leak := lerpf(diffused, outdoor, clampf(leak * dt, 0.0, 0.35))
			total_loss += maxf(0.0, diffused - after_leak) / maxf(dt, 0.01)
			grid.temperature[i] = clampf(after_leak, min_temp, max_temp)
	current_heat_loss_index = total_loss


func compute_crop_growth_factors(cell_idx: int) -> Dictionary:
	var cid := grid.crop_ids[cell_idx]
	var crop := config_loader.get_crop(cid)
	if crop.is_empty():
		return {"total": 0.0, "temp": 0.0, "light": 0.0, "humidity": 0.0, "co2": 0.0, "water": 1.0, "tend": 1.0, "frozen": false, "faulted": false}
	if not grid.is_module_operational(cell_idx):
		return {"total": 0.0, "temp": 0.0, "light": 0.0, "humidity": 0.0, "co2": 0.0, "water": 0.0, "tend": 1.0, "frozen": false, "faulted": grid.module_faulted[cell_idx] == 1}

	var local_temp := grid.temperature[cell_idx]
	var min_t := float(crop.get("min_temp", 4.0))
	if local_temp < min_t:
		return {"total": 0.0, "temp": 0.0, "light": 0.0, "humidity": 0.0, "co2": 0.0, "water": 1.0, "tend": 1.0, "frozen": true, "faulted": false}

	var ideal_min := float(crop.get("ideal_min", 12.0))
	var ideal_max := float(crop.get("ideal_max", 24.0))
	var temp_factor := 1.0
	if local_temp < ideal_min:
		temp_factor = lerpf(0.35, 1.0, clampf((local_temp - min_t) / maxf(ideal_min - min_t, 1.0), 0.0, 1.0))
	elif local_temp > ideal_max:
		temp_factor = lerpf(1.0, 0.45, clampf((local_temp - ideal_max) / 12.0, 0.0, 1.0))

	var min_l := float(crop.get("min_light", 25.0))
	var local_light := grid.light_level[cell_idx]
	var light_factor := 0.35
	if local_light >= min_l:
		light_factor = lerpf(0.58, 1.15, clampf((local_light - min_l) / 55.0, 0.0, 1.0))

	var local_hum := grid.humidity[cell_idx]
	var h_min := float(crop.get("ideal_hum_min", 40.0))
	var h_max := float(crop.get("ideal_hum_max", 72.0))
	var hum_factor := 1.0
	if local_hum < h_min:
		hum_factor = lerpf(0.55, 1.0, clampf((local_hum - 15.0) / maxf(h_min - 15.0, 1.0), 0.0, 1.0))
	elif local_hum > h_max:
		hum_factor = lerpf(1.0, 0.55, clampf((local_hum - h_max) / maxf(95.0 - h_max, 1.0), 0.0, 1.0))

	var local_co2 := grid.co2_level[cell_idx]
	var ideal_co2 := float(crop.get("ideal_co2", 520.0))
	var co2_factor := 1.0
	if local_co2 < ideal_co2:
		co2_factor = lerpf(0.50, 1.0, clampf((local_co2 - 200.0) / maxf(ideal_co2 - 200.0, 1.0), 0.0, 1.0))
	elif local_co2 <= 1100.0:
		co2_factor = lerpf(1.0, 1.18, clampf((local_co2 - ideal_co2) / maxf(1100.0 - ideal_co2, 1.0), 0.0, 1.0))
	else:
		co2_factor = lerpf(1.18, 0.82, clampf((local_co2 - 1100.0) / 400.0, 0.0, 1.0))

	var water_factor := 1.0 if water >= 5.0 else (0.70 if water >= 1.0 else 0.42)
	var tend_bonus := float(crew_rules.get("farm_tend_bonus", 0.35))
	var tend_factor := (1.0 + tend_bonus) if grid.planter_tended_timer[cell_idx] > 0.0 else 1.0

	var total_factor := temp_factor * light_factor * hum_factor * co2_factor * water_factor * tend_factor * get_modifier_mult("growth_mult") * get_tech_mult("growth_mult")
	return {
		"total": total_factor,
		"temp": temp_factor,
		"light": light_factor,
		"humidity": hum_factor,
		"co2": co2_factor,
		"water": water_factor,
		"tend": tend_factor,
		"frozen": false,
		"faulted": false,
	}


func get_cell_growth_rate(x: int, y: int) -> Dictionary:
	if not grid.in_bounds(x, y):
		return {"total": 0.0, "temp": 0.0, "light": 0.0, "humidity": 0.0, "co2": 0.0, "water": 1.0, "tend": 1.0, "frozen": false, "faulted": false}
	return compute_crop_growth_factors(grid.idx(x, y))


func _step_crops(dt: float) -> void:
	var day_sec := slot_duration * float(slots.size())
	var planter_mod := config_loader.get_module("planter")
	var water_use_rate := float(planter_mod.get("water_use_per_sec", 0.14))
	var total := grid.width * grid.height
	for i in range(total):
		if grid.module_ids[i] != "planter":
			continue
		if not grid.is_module_operational(i):
			continue
		var cid := grid.crop_ids[i]
		if cid.is_empty():
			grid.crop_ids[i] = selected_crop_id
			cid = selected_crop_id
		if grid.crop_progress[i] >= 1.0:
			continue
		var crop := config_loader.get_crop(cid)
		if crop.is_empty():
			continue
		var factors := compute_crop_growth_factors(i)
		if bool(factors["frozen"]):
			if grid.temperature[i] < 0.0:
				grid.crop_frost_damage[i] = minf(1.0, grid.crop_frost_damage[i] + dt * 0.04)
			continue
		var crop_w_mult := float(crop.get("water_use_mult", 1.0))
		var eff_w_rate := water_use_rate * crop_w_mult * (1.0 - water_save_ratio) * get_modifier_mult("water_use_mult") * get_tech_mult("water_use_mult")
		water = maxf(0.0, water - eff_w_rate * dt)
		var grow_sec := maxf(float(crop.get("growth_days", 1.5)) * day_sec, 10.0)
		var delta_prog := (dt / grow_sec) * float(factors["total"])
		grid.crop_progress[i] = minf(1.0, grid.crop_progress[i] + delta_prog)


func _find_first_module_cell(module_id: String) -> Vector2i:
	for y in range(grid.height):
		for x in range(grid.width):
			if grid.module_ids[grid.idx(x, y)] == module_id:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _find_warm_spot_cell(from_pos: Vector2) -> Vector2i:
	var warm_sources: Array[String] = ["rest_pod", "heater", "heat_pump", "reactor"]
	var best_ok := Vector2i(-1, -1)
	var best_ok_d := 1e12
	var best_any := Vector2i(-1, -1)
	var best_any_t := -999.0
	var best_any_d := 1e12
	for y in range(grid.height):
		for x in range(grid.width):
			var i := grid.idx(x, y)
			var mid := grid.module_ids[i]
			if mid.is_empty() or not (mid in warm_sources):
				continue
			if not grid.is_module_operational(i):
				continue
			var cell_pos := grid.cell_to_world_center(x, y)
			var d := from_pos.distance_squared_to(cell_pos)
			var t := grid.temperature[i]
			if t >= 14.0 and d < best_ok_d:
				best_ok_d = d
				best_ok = Vector2i(x, y)
			if t > best_any_t + 0.01 or (absf(t - best_any_t) <= 0.01 and d < best_any_d):
				best_any_t = t
				best_any_d = d
				best_any = Vector2i(x, y)
	if best_ok.x >= 0:
		return best_ok
	return best_any


func _find_nearest_operational_module_cell(from_pos: Vector2, target_ids: Array[String]) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1e12
	for y in range(grid.height):
		for x in range(grid.width):
			var i := grid.idx(x, y)
			if not grid.is_module_operational(i):
				continue
			if grid.module_ids[i] in target_ids:
				var c := grid.cell_to_world_center(x, y)
				var d := from_pos.distance_squared_to(c)
				if d < best_d:
					best_d = d
					best = Vector2i(x, y)
	return best


func _find_mature_planter_cell(from_pos: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1e12
	for y in range(grid.height):
		for x in range(grid.width):
			var i := grid.idx(x, y)
			if grid.module_ids[i] == "planter" and grid.crop_progress[i] >= 1.0:
				var c := grid.cell_to_world_center(x, y)
				var d := from_pos.distance_squared_to(c)
				if d < best_d:
					best_d = d
					best = Vector2i(x, y)
	return best


func _find_growing_planter_cell(from_pos: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score := 1e12
	for y in range(grid.height):
		for x in range(grid.width):
			var i := grid.idx(x, y)
			if grid.module_ids[i] == "planter" and grid.is_module_operational(i) and grid.crop_progress[i] < 1.0:
				var c := grid.cell_to_world_center(x, y)
				var d := from_pos.distance_to(c)
				# Prefer untended planters first
				var penalty := 400.0 if grid.planter_tended_timer[i] > 1.0 else 0.0
				var score := d + penalty
				if score < best_score:
					best_score = score
					best = Vector2i(x, y)
	return best


func _find_faulted_module_cell(from_pos: Vector2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1e12
	for y in range(grid.height):
		for x in range(grid.width):
			var i := grid.idx(x, y)
			if not grid.module_ids[i].is_empty() and grid.module_faulted[i] == 1:
				var c := grid.cell_to_world_center(x, y)
				var d := from_pos.distance_squared_to(c)
				if d < best_d:
					best_d = d
					best = Vector2i(x, y)
	return best


func _find_worn_module_cell(from_pos: Vector2, threshold: float = 78.0) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score := 1e12
	for y in range(grid.height):
		for x in range(grid.width):
			var i := grid.idx(x, y)
			if not grid.module_ids[i].is_empty() and grid.fixed_flags[i] == 0 and grid.module_faulted[i] == 0 and grid.module_durability[i] < threshold:
				var c := grid.cell_to_world_center(x, y)
				var score := grid.module_durability[i] * 8.0 + from_pos.distance_to(c)
				if score < best_score:
					best_score = score
					best = Vector2i(x, y)
	return best


func _step_crew(dt: float) -> void:
	var hunger_decay := float(crew_rules.get("hunger_decay_per_sec", 0.42))
	var eat_thresh := float(crew_rules.get("eat_threshold", 48.0))
	var eat_cost := int(crew_rules.get("eat_food_cost", 2))
	var cook_raw_cost := int(food_rules.get("cook_raw_cost", 2))
	var hot_hunger := float(food_rules.get("hot_meal_hunger_gain", 52.0))
	var hot_warmth := float(food_rules.get("hot_meal_warmth_gain", 18.0))
	var hot_morale := float(food_rules.get("hot_meal_morale_gain", 8.0))
	var raw_hunger := float(food_rules.get("raw_food_hunger_gain", 36.0))
	var raw_warmth := float(food_rules.get("raw_food_warmth_gain", 2.0))
	var raw_morale := float(food_rules.get("raw_food_morale_gain", 0.0))
	var warm_ok := float(crew_rules.get("warm_comfortable_temp", 14.0))
	var warm_cold := float(crew_rules.get("warm_cold_temp", 6.0))
	var w_gain := float(crew_rules.get("warmth_gain_per_sec", 0.85))
	var w_loss := float(crew_rules.get("warmth_loss_per_sec", 1.15))
	var rest_w_bonus := float(crew_rules.get("rest_pod_warmth_bonus", 1.4))
	var rest_m_bonus := float(crew_rules.get("rest_pod_morale_bonus", 0.55))
	var m_rec := float(crew_rules.get("morale_recovery_per_sec", 0.16))
	var m_cold := float(crew_rules.get("morale_cold_penalty", 0.65))
	var m_hungry := float(crew_rules.get("morale_hungry_penalty", 0.75))
	var repair_rate := float(crew_rules.get("comm_repair_rate_per_sec", 0.24)) * get_tech_mult("comm_rate_mult")
	var mod_repair_rate := float(crew_rules.get("module_repair_rate_per_sec", 28.0)) * get_tech_mult("crew_rate_mult")
	var cook_batch_sec := float(crew_rules.get("cook_batch_sec", 5.5))
	var max_meals := int(crew_rules.get("max_hot_meals", 12))

	var kitchen_cell := _find_first_module_cell("kitchen_hub")
	var comm_cell := _find_first_module_cell("comm_tower")
	var r := grid.indoor_rect
	var cur_slot := slot_index % maxi(slots.size(), 1)

	for idx_c in range(crew_agents.size()):
		var agent: Dictionary = crew_agents[idx_c]
		if not bool(agent["alive"]):
			continue

		var pos: Vector2 = agent["pos"]
		var cell := grid.world_to_cell(pos)
		var local_temp := avg_indoor_temp
		var local_mod := ""
		var local_mod_ok := false
		if grid.in_bounds(cell.x, cell.y):
			var ci := grid.idx(cell.x, cell.y)
			local_temp = grid.temperature[ci]
			local_mod = grid.module_ids[ci]
			local_mod_ok = grid.is_module_operational(ci)

		# 1. Update hunger, warmth, morale (M3-1 traits & morale states)
		var hunger_mult := maxf(0.2, 1.0 + _trait_sum(agent, "hunger_decay_mult"))
		var warmth_loss_mult := maxf(0.2, 1.0 + _trait_sum(agent, "warmth_loss_mult"))
		var rest_morale_mult := maxf(0.1, 1.0 + _trait_sum(agent, "rest_morale_mult"))
		var morale_rec_mult := maxf(0.1, 1.0 + _trait_sum(agent, "morale_recovery_mult"))
		var hunger := clampf(float(agent["hunger"]) - hunger_decay * hunger_mult * dt, 0.0, 100.0)
		var warmth := float(agent["warmth"])
		var morale := float(agent["morale"])

		if local_temp >= warm_ok:
			warmth += w_gain * dt
		elif local_temp <= warm_cold:
			var cold_mult := clampf((warm_cold - local_temp) / 12.0 + 0.5, 0.5, 2.6)
			warmth -= w_loss * cold_mult * warmth_loss_mult * dt
		else:
			warmth -= w_loss * 0.18 * warmth_loss_mult * dt

		# Only operational rest_pod provides warmth & morale bonus (M1-3 fault coupling!)
		var at_rest_pod := (local_mod == "rest_pod" and local_mod_ok)
		if at_rest_pod:
			warmth += rest_w_bonus * power_efficiency * dt
			morale += rest_m_bonus * rest_morale_mult * dt

		if hunger < 25.0:
			morale -= m_hungry * dt
		if warmth < 30.0:
			morale -= m_cold * dt
		if hunger >= 50.0 and warmth >= 50.0 and not is_brownout:
			morale += m_rec * dt * get_modifier_mult("morale_recovery_mult") * morale_rec_mult

		warmth = clampf(warmth, 0.0, 100.0)
		morale = clampf(morale, 0.0, 100.0)

		# M3-1 morale state transitions (breakdown / normal / encouraged)
		var prev_mstate := String(agent.get("morale_state", "normal"))
		var new_mstate := _compute_morale_state(agent, morale)
		if new_mstate != prev_mstate:
			agent["morale_state"] = new_mstate
			crew_morale_changed.emit(idx_c, String(agent.get("name", "队员")), new_mstate)
			if new_mstate == "breakdown":
				toast_message.emit("警告：%s 陷入士气崩溃，作业效率大幅下降！" % String(agent.get("name", "队员")), true)
			elif new_mstate == "encouraged":
				toast_message.emit("%s 进入鼓舞状态：作业效率提升！" % String(agent.get("name", "队员")), false)
			elif prev_mstate == "breakdown":
				toast_message.emit("%s 走出士气崩溃，恢复稳定" % String(agent.get("name", "队员")), false)

		# Collapse check
		if hunger <= 0.0 or warmth <= 0.0:
			agent["hunger"] = hunger
			agent["warmth"] = warmth
			agent["morale"] = morale
			agent["alive"] = false
			agent["state"] = "倒下"
			agent["status_detail"] = "已失能"
			agent["work_progress"] = 0.0
			agent["path"] = [] as Array[Vector2i]
			crew_agents[idx_c] = agent
			var cause := "饥饿" if hunger <= 0.0 else "失温"
			toast_message.emit("警告：%s 因%s倒下！" % [String(agent["name"]), cause], true)
			for j in range(crew_agents.size()):
				var other: Dictionary = crew_agents[j]
				if bool(other["alive"]):
					other["morale"] = maxf(0.0, float(other["morale"]) - 14.0)
					crew_agents[j] = other
			continue

		# 2. Decide active duty (survival override -> scheduled shift)
		var scheduled := get_crew_schedule(idx_c, cur_slot)
		agent["scheduled_duty"] = scheduled
		var active_duty := scheduled
		var duty_label := get_duty_label(scheduled)
		var detail := "就位中"
		var desired_cell: Vector2i = agent.get("target_cell", cell)
		var work_prog := float(agent.get("work_progress", 0.0))
		var spec_mult := 1.35 if String(agent.get("specialty", "")) == scheduled else 1.0
		var trait_duty_mult := 1.0 + _trait_sum(agent, scheduled + "_eff_mult")
		if morale < 35.0:
			trait_duty_mult *= maxf(0.1, 1.0 + _trait_sum(agent, "low_morale_eff_penalty"))
		var state_mult := _morale_state_mult(new_mstate)
		var morale_mult := lerpf(0.50, 1.18, morale / 100.0) * state_mult * trait_duty_mult
		agent["efficiency"] = spec_mult * morale_mult

		var can_eat_now := (hot_meals > 0) or (food >= eat_cost)
		var need_eat := hunger <= eat_thresh and can_eat_now and kitchen_cell.x >= 0
		var was_warming := String(agent.get("active_duty", "")) == "warm"
		var need_warm := (warmth <= 42.0) or (was_warming and warmth < 68.0)

		if need_eat:
			active_duty = "eat"
			duty_label = "进食"
			detail = "前往炊事舱用餐"
			desired_cell = kitchen_cell
		elif need_warm:
			active_duty = "warm"
			duty_label = "取暖"
			detail = "前往热源取暖"
			var warm_spot := _find_warm_spot_cell(pos)
			if warm_spot.x >= 0:
				desired_cell = warm_spot
		else:
			match scheduled:
				"farm":
					var mature_p := _find_mature_planter_cell(pos)
					if mature_p.x >= 0:
						duty_label = "农耕·收获"
						detail = "收获成熟作物"
						desired_cell = mature_p
					else:
						var grow_p := _find_growing_planter_cell(pos)
						if grow_p.x >= 0:
							duty_label = "农耕·照料"
							detail = "照料提速+35%"
							desired_cell = grow_p
						else:
							duty_label = "农耕·待命"
							detail = "无种植架"
				"cook":
					if kitchen_cell.x >= 0:
						desired_cell = kitchen_cell
						if hot_meals < max_meals and food >= cook_raw_cost:
							duty_label = "炊事·备餐"
							detail = "烹制热餐 (%d/%d)" % [hot_meals, max_meals]
						else:
							duty_label = "炊事·保温"
							detail = "热餐就绪 (%d/%d)" % [hot_meals, max_meals]
					else:
						duty_label = "炊事·待命"
						detail = "无炊事舱"
				"repair":
					var fault_c := _find_faulted_module_cell(pos)
					if fault_c.x >= 0:
						duty_label = "维修·抢修"
						var fmod := config_loader.get_module(grid.module_ids[grid.idx(fault_c.x, fault_c.y)])
						detail = "抢修%s" % String(fmod.get("name", "设备"))
						desired_cell = fault_c
					else:
						var worn_c := _find_worn_module_cell(pos, 78.0)
						if worn_c.x >= 0:
							duty_label = "维修·保养"
							var wmod := config_loader.get_module(grid.module_ids[grid.idx(worn_c.x, worn_c.y)])
							detail = "保养%s" % String(wmod.get("name", "设备"))
							desired_cell = worn_c
						else:
							duty_label = "维修·巡检"
							detail = "巡检站内设备"
				"comm":
					if comm_cell.x >= 0 and comm_repair_pct < 100.0:
						duty_label = "通讯·修复"
						detail = "修复通讯 %.0f%%" % comm_repair_pct
						desired_cell = comm_cell
					else:
						duty_label = "通讯·值守"
						detail = "信号待命"
				"rest":
					var pod_c := _find_nearest_operational_module_cell(pos, ["rest_pod", "heater", "heat_pump", "reactor"])
					if pod_c.x >= 0:
						desired_cell = pod_c
					duty_label = "休整"
					detail = "休息舱恢复中"

		# 3. Real grid pathfinding & waypoint movement (M1-4)
		var path: Array = agent.get("path", [])
		var prev_goal: Vector2i = agent.get("path_goal", cell)
		if desired_cell != prev_goal or (cell != desired_cell and path.is_empty()):
			path = grid.find_path(cell, desired_cell)
			prev_goal = desired_cell
			work_prog = 0.0

		var arrived := false
		if path.size() > 0:
			var next_wp: Vector2i = path[0]
			var wp_pos := grid.cell_to_world_center(next_wp.x, next_wp.y)
			var step_len := float(agent["speed"]) * dt
			pos = pos.move_toward(wp_pos, step_len)
			if pos.distance_to(wp_pos) <= 4.5:
				pos = wp_pos
				path.remove_at(0)
				if path.is_empty():
					arrived = true
		else:
			var target_pos := grid.cell_to_world_center(desired_cell.x, desired_cell.y)
			if pos.distance_to(target_pos) > 5.0:
				pos = pos.move_toward(target_pos, float(agent["speed"]) * dt)
			else:
				arrived = true

		# 4. Perform arrival job execution
		if arrived:
			if active_duty == "eat":
				if hot_meals > 0:
					# Hot meal already consumed raw ingredients when cooked — NO double deduction!
					hot_meals -= 1
					hunger = minf(100.0, hunger + hot_hunger)
					warmth = minf(100.0, warmth + hot_warmth)
					morale = minf(100.0, morale + hot_morale)
					detail = "享用热餐"
				elif food >= eat_cost:
					consume_fresh_food(eat_cost)
					total_food_consumed += eat_cost
					_add_day_stat("food_consumed", eat_cost)
					hunger = minf(100.0, hunger + raw_hunger)
					warmth = minf(100.0, warmth + raw_warmth)
					morale = minf(100.0, morale + raw_morale)
					detail = "进食生鲜"
				work_prog = 0.0
			elif active_duty == "warm":
				detail = "取暖恢复 %.0f%%" % warmth
				work_prog = clampf(warmth / 100.0, 0.0, 1.0)
			elif active_duty == "farm":
				if grid.in_bounds(desired_cell.x, desired_cell.y):
					var pi := grid.idx(desired_cell.x, desired_cell.y)
					if grid.module_ids[pi] == "planter" and grid.crop_progress[pi] >= 1.0:
						work_prog += (dt / 0.65) * spec_mult * state_mult * trait_duty_mult
						if work_prog >= 1.0:
							try_harvest(desired_cell.x, desired_cell.y)
							work_prog = 0.0
					elif grid.module_ids[pi] == "planter" and grid.is_module_operational(pi):
						grid.planter_tended_timer[pi] = 4.5
						work_prog += (dt / 3.5) * spec_mult * state_mult * trait_duty_mult
						if work_prog >= 1.0:
							work_prog = 0.0
							# Cycle to next planter or patrol
							var next_p := _find_growing_planter_cell(pos + Vector2(16, 16))
							if next_p.x >= 0:
								desired_cell = next_p
								path = grid.find_path(cell, desired_cell)
								prev_goal = desired_cell
					else:
						desired_cell = _pick_patrol_cell(r, idx_c, agent, dt)
			elif active_duty == "cook":
				if hot_meals < max_meals and food >= cook_raw_cost:
					work_prog += (dt / cook_batch_sec) * spec_mult * morale_mult * maxf(power_efficiency, 0.4)
					if work_prog >= 1.0:
						work_prog = 0.0
						var cook_res := try_cook_hot_meal(true)
						if bool(cook_res.get("ok", false)):
							var team_cook_bonus := _trait_sum(agent, "team_cook_morale_bonus")
							for j in range(crew_agents.size()):
								var mate: Dictionary = crew_agents[j]
								if bool(mate["alive"]):
									mate["morale"] = minf(100.0, float(mate["morale"]) + 1.2 + team_cook_bonus)
									crew_agents[j] = mate
							morale = minf(100.0, morale + 1.2 + team_cook_bonus)
				else:
					work_prog = 1.0
					morale = minf(100.0, morale + 0.12 * dt)
			elif active_duty == "repair":
				if grid.in_bounds(desired_cell.x, desired_cell.y):
					var ri := grid.idx(desired_cell.x, desired_cell.y)
					if not grid.module_ids[ri].is_empty() and grid.module_faulted[ri] == 1:
						work_prog += (dt / 3.2) * spec_mult * morale_mult * get_tech_mult("crew_rate_mult")
						if work_prog >= 1.0:
							try_repair_module(desired_cell.x, desired_cell.y, true)
							work_prog = 0.0
					elif not grid.module_ids[ri].is_empty() and grid.fixed_flags[ri] == 0 and grid.module_durability[ri] < 99.0:
						var add_dur := mod_repair_rate * spec_mult * morale_mult * get_modifier_mult("repair_rate_mult") * get_tech_mult("crew_rate_mult") * dt
						grid.module_durability[ri] = minf(100.0, grid.module_durability[ri] + add_dur)
						work_prog = clampf(grid.module_durability[ri] / 100.0, 0.0, 1.0)
						if grid.module_durability[ri] >= 99.5:
							grid.module_durability[ri] = 100.0
							if materials > 0:
								materials -= 1
								maintenance_materials_spent += 1
							total_repairs += 1
							_add_day_stat("repairs", 1)
							work_prog = 0.0
					else:
						work_prog = 0.0
						desired_cell = _pick_patrol_cell(r, idx_c, agent, dt)
			elif active_duty == "comm":
				if power_efficiency >= 0.45 and comm_repair_pct < 100.0:
					comm_repair_pct = minf(100.0, comm_repair_pct + repair_rate * morale_mult * spec_mult * power_efficiency * get_modifier_mult("comm_rate_mult") * dt)
					work_prog = clampf(comm_repair_pct / 100.0, 0.0, 1.0)
				else:
					detail = "电力不足暂停" if power_efficiency < 0.45 else "通讯已修复"
					work_prog = clampf(comm_repair_pct / 100.0, 0.0, 1.0)
			elif active_duty == "rest":
				warmth = minf(100.0, warmth + 0.55 * dt)
				morale = minf(100.0, morale + 0.35 * rest_morale_mult * dt)
				work_prog = clampf((warmth + morale) * 0.005, 0.0, 1.0)

		agent["pos"] = pos
		agent["target_cell"] = desired_cell
		agent["target"] = grid.cell_to_world_center(desired_cell.x, desired_cell.y)
		agent["path"] = path
		agent["path_goal"] = prev_goal
		agent["hunger"] = hunger
		agent["warmth"] = warmth
		agent["morale"] = morale
		agent["morale_state"] = new_mstate
		agent["active_duty"] = active_duty
		agent["work_progress"] = clampf(work_prog, 0.0, 1.0)
		agent["state"] = duty_label
		agent["status_detail"] = detail
		crew_agents[idx_c] = agent


func _pick_patrol_cell(r: Rect2i, idx_c: int, agent: Dictionary, dt: float) -> Vector2i:
	var wsec := float(agent.get("wait_sec", 0.5)) - dt
	if wsec <= 0.0:
		var seed_val: int = int(total_sim_seconds * 13.0) + idx_c * 37 + day * 11
		var tx: int = r.position.x + 1 + (absi(seed_val * 7 + idx_c * 3) % maxi(r.size.x - 2, 1))
		var ty: int = r.position.y + 1 + (absi(seed_val * 5 + idx_c * 5) % maxi(r.size.y - 2, 1))
		agent["wait_sec"] = 1.6 + float(idx_c % 3) * 0.5
		return Vector2i(tx, ty)
	agent["wait_sec"] = wsec
	return agent.get("target_cell", Vector2i(r.position.x + 2, r.position.y + 2))


func _update_telemetry() -> void:
	var sum_t := 0.0
	var sum_l := 0.0
	var sum_h := 0.0
	var sum_co2 := 0.0
	var cnt := 0
	var t_min := 999.0
	var t_max := -999.0
	var planters := 0
	var mature := 0
	var faulted_n := 0
	var worn_n := 0
	var total := grid.width * grid.height
	for i in range(total):
		if grid.terrain[i] == GreenhouseGrid.TERRAIN_FLOOR:
			var tv := grid.temperature[i]
			sum_t += tv
			sum_l += grid.light_level[i]
			sum_h += grid.humidity[i]
			sum_co2 += grid.co2_level[i]
			cnt += 1
			if tv < t_min:
				t_min = tv
			if tv > t_max:
				t_max = tv
		var mid := grid.module_ids[i]
		if not mid.is_empty():
			if grid.module_faulted[i] == 1:
				faulted_n += 1
			elif grid.fixed_flags[i] == 0 and grid.module_durability[i] < 70.0:
				worn_n += 1
			if mid == "planter":
				planters += 1
				if grid.crop_progress[i] >= 1.0:
					mature += 1
	if cnt > 0:
		avg_indoor_temp = sum_t / float(cnt)
		avg_indoor_light = sum_l / float(cnt)
		avg_indoor_humidity = sum_h / float(cnt)
		avg_indoor_co2 = sum_co2 / float(cnt)
		min_indoor_temp = t_min
		max_indoor_temp = t_max
	active_planters = planters
	mature_planters = mature
	faulted_module_count = faulted_n
	worn_module_count = worn_n

	var alive_n := 0
	var sum_m := 0.0
	for ag in crew_agents:
		if bool(ag["alive"]):
			alive_n += 1
			sum_m += float(ag["morale"])
	alive_crew_count = alive_n
	avg_crew_morale = (sum_m / float(alive_n)) if alive_n > 0 else 0.0


func _evaluate_outcome() -> void:
	if game_outcome != "playing":
		return
	if alive_crew_count <= 0:
		_finish_game("defeat", "四名队员均已冻饿倒下，冰原温室站失联。")
		return
	if avg_crew_morale <= 0.01:
		_finish_game("defeat", "队员士气全面崩溃，站点失去运作能力。")
		return
	if comm_repair_pct >= 100.0 and (difficulty_endless or day <= target_days):
		_finish_game("victory", "第 %d 天成功修复极地通讯塔并接通救援信号！幸存队员 %d/4 名，累计收获 %d 次。" % [day, alive_crew_count, total_harvested])
		return
	if not difficulty_endless and day > target_days and comm_repair_pct < 100.0:
		_finish_game("defeat", "第 %d 天期限已至，极地通讯塔仍未修好（进度 %.0f%%）。" % [target_days, comm_repair_pct])
		return


func _finish_game(outcome: String, reason: String) -> void:
	game_outcome = outcome
	outcome_reason = reason
	speed_scale = 0.0
	outcome_changed.emit(game_outcome, outcome_reason)
