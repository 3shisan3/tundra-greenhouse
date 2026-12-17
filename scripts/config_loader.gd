class_name ConfigLoader
extends RefCounted

var config: Dictionary = {}
var modules: Dictionary = {}
var module_order: Array[String] = []
var buildable_ids: Array[String] = []
var crops: Dictionary = {}
var crop_order: Array[String] = []
var crew_defs: Array[Dictionary] = []
var events_config: Dictionary = {}
var events: Dictionary = {}
var event_order: Array[String] = []
var hazard_order: Array[String] = []
var decision_order: Array[String] = []
var scenarios: Dictionary = {}
var scenario_order: Array[String] = []
var default_scenario_id: String = ""
var tech_config: Dictionary = {}
var techs: Dictionary = {}
var tech_order: Array[String] = []
var tech_branches: Array[Dictionary] = []
var tech_branch_order: Array[String] = []
var achievements_config: Dictionary = {}
var achievement_defs: Array[Dictionary] = []
var achievement_order: Array[String] = []
var difficulty_config: Dictionary = {}
var difficulty_modes: Dictionary = {}
var difficulty_order: Array[String] = []
var default_difficulty_mode: String = ""
var chains_config: Dictionary = {}
var chains: Dictionary = {}
var chain_order: Array[String] = []
var load_errors: Array[String] = []


func load_all() -> bool:
	load_errors.clear()
	modules.clear()
	module_order.clear()
	buildable_ids.clear()
	crops.clear()
	crop_order.clear()
	crew_defs.clear()
	events_config.clear()
	events.clear()
	event_order.clear()
	hazard_order.clear()
	decision_order.clear()
	scenarios.clear()
	scenario_order.clear()
	default_scenario_id = ""
	tech_config.clear()
	techs.clear()
	tech_order.clear()
	tech_branches.clear()
	tech_branch_order.clear()
	achievements_config.clear()
	achievement_defs.clear()
	achievement_order.clear()
	difficulty_config.clear()
	difficulty_modes.clear()
	difficulty_order.clear()
	default_difficulty_mode = ""
	chains_config.clear()
	chains.clear()
	chain_order.clear()

	config = _read_json_dict("res://data/config.json")
	var modules_doc := _read_json_dict("res://data/modules.json")
	var crops_doc := _read_json_dict("res://data/crops.json")
	var crew_doc := _read_json_dict("res://data/crew.json")
	var events_doc := _read_json_dict("res://data/events.json")
	var scenarios_doc := _read_json_dict("res://data/scenarios.json")
	var tech_doc := _read_json_dict("res://data/tech.json")
	var diff_doc := _read_json_dict("res://data/difficulty.json")
	difficulty_config = diff_doc
	if diff_doc.has("modes") and diff_doc["modes"] is Array:
		default_difficulty_mode = String(diff_doc.get("default_mode", ""))
		for raw_dm in diff_doc["modes"]:
			if not (raw_dm is Dictionary):
				continue
			var dm: Dictionary = raw_dm
			var dmid := String(dm.get("id", ""))
			if dmid.is_empty():
				continue
			difficulty_modes[dmid] = dm
			difficulty_order.append(dmid)
			if default_difficulty_mode.is_empty():
				default_difficulty_mode = dmid
		if not difficulty_modes.has(default_difficulty_mode) and not difficulty_order.is_empty():
			default_difficulty_mode = difficulty_order[0]
	else:
		load_errors.append("difficulty.json 缺少 modes 数组")
	var ch_doc := _read_json_dict("res://data/chains.json")
	chains_config = ch_doc
	if ch_doc.has("chains") and ch_doc["chains"] is Array:
		for raw_ch in ch_doc["chains"]:
			if not (raw_ch is Dictionary):
				continue
			var chdef: Dictionary = raw_ch
			var chid := String(chdef.get("id", ""))
			if chid.is_empty():
				continue
			chains[chid] = chdef
			chain_order.append(chid)
	else:
		load_errors.append("chains.json 缺少 chains 数组")
	var ach_doc := _read_json_dict("res://data/achievements.json")
	achievements_config = ach_doc
	if ach_doc.has("achievements") and ach_doc["achievements"] is Array:
		for raw_ach in ach_doc["achievements"]:
			if not (raw_ach is Dictionary):
				continue
			var adef: Dictionary = raw_ach
			var aid_a := String(adef.get("id", ""))
			if aid_a.is_empty():
				continue
			achievement_defs.append(adef)
			achievement_order.append(aid_a)
	else:
		load_errors.append("achievements.json 缺少 achievements 数组")

	if modules_doc.has("modules") and modules_doc["modules"] is Array:
		for raw_item in modules_doc["modules"]:
			if not (raw_item is Dictionary):
				continue
			var item: Dictionary = raw_item
			var mid := String(item.get("id", ""))
			if mid.is_empty():
				continue
			modules[mid] = item
			module_order.append(mid)
			if bool(item.get("buildable", false)):
				buildable_ids.append(mid)
	else:
		load_errors.append("modules.json 缺少 modules 数组")

	if crops_doc.has("crops") and crops_doc["crops"] is Array:
		for raw_crop in crops_doc["crops"]:
			if not (raw_crop is Dictionary):
				continue
			var citem: Dictionary = raw_crop
			var cid := String(citem.get("id", ""))
			if cid.is_empty():
				continue
			crops[cid] = citem
			crop_order.append(cid)
	else:
		load_errors.append("crops.json 缺少 crops 数组")

	if crew_doc.has("crew") and crew_doc["crew"] is Array:
		for raw_member in crew_doc["crew"]:
			if raw_member is Dictionary:
				crew_defs.append(raw_member)
	else:
		load_errors.append("crew.json 缺少 crew 数组")

	events_config = events_doc
	if events_doc.has("events") and events_doc["events"] is Array:
		for raw_ev in events_doc["events"]:
			if not (raw_ev is Dictionary):
				continue
			var ev: Dictionary = raw_ev
			var eid := String(ev.get("id", ""))
			if eid.is_empty():
				continue
			events[eid] = ev
			event_order.append(eid)
			if is_decision_event(ev):
				decision_order.append(eid)
			else:
				hazard_order.append(eid)
	else:
		load_errors.append("events.json 缺少 events 数组")

	if scenarios_doc.has("scenarios") and scenarios_doc["scenarios"] is Array:
		default_scenario_id = String(scenarios_doc.get("default_scenario", ""))
		for raw_sc in scenarios_doc["scenarios"]:
			if not (raw_sc is Dictionary):
				continue
			var sc: Dictionary = raw_sc
			var sid := String(sc.get("id", ""))
			if sid.is_empty():
				continue
			scenarios[sid] = sc
			scenario_order.append(sid)
			if default_scenario_id.is_empty():
				default_scenario_id = sid
		if not scenarios.has(default_scenario_id) and not scenario_order.is_empty():
			default_scenario_id = scenario_order[0]
	else:
		load_errors.append("scenarios.json 缺少 scenarios 数组")

	tech_config = tech_doc
	if tech_doc.has("branches") and tech_doc["branches"] is Array:
		for raw_br in tech_doc["branches"]:
			if raw_br is Dictionary:
				var br: Dictionary = raw_br
				var bid := String(br.get("id", ""))
				if not bid.is_empty():
					tech_branches.append(br)
					tech_branch_order.append(bid)
	else:
		load_errors.append("tech.json 缺少 branches 数组")
	if tech_doc.has("techs") and tech_doc["techs"] is Array:
		for raw_t in tech_doc["techs"]:
			if not (raw_t is Dictionary):
				continue
			var tdef: Dictionary = raw_t
			var tid := String(tdef.get("id", ""))
			if tid.is_empty():
				continue
			techs[tid] = tdef
			tech_order.append(tid)
	else:
		load_errors.append("tech.json 缺少 techs 数组")

	return load_errors.is_empty() and not config.is_empty()


func is_decision_event(ev: Dictionary) -> bool:
	if String(ev.get("kind", "")) == "decision":
		return true
	return ev.has("options") and ev["options"] is Array and not (ev["options"] as Array).is_empty()


func get_module(module_id: String) -> Dictionary:
	return modules.get(module_id, {})


func get_crop(crop_id: String) -> Dictionary:
	return crops.get(crop_id, {})


func get_event(event_id: String) -> Dictionary:
	return events.get(event_id, {})


func get_scenario(scenario_id: String) -> Dictionary:
	return scenarios.get(scenario_id, {})


func get_tech(tech_id: String) -> Dictionary:
	return techs.get(tech_id, {})


func get_difficulty_mode(mode_id: String) -> Dictionary:
	return difficulty_modes.get(mode_id, {})


func get_chain(chain_id: String) -> Dictionary:
	return chains.get(chain_id, {})


func get_branch_name(branch_id: String) -> String:
	for br in tech_branches:
		if String(br.get("id", "")) == branch_id:
			return String(br.get("name", branch_id))
	return branch_id


func get_branch_techs(branch_id: String) -> Array[String]:
	var out: Array[String] = []
	for tid in tech_order:
		if String((techs[tid] as Dictionary).get("branch", "")) == branch_id:
			out.append(tid)
	return out


func get_effective_config(scenario_id: String = "") -> Dictionary:
	var base: Dictionary = config.duplicate(true)
	if scenario_id.is_empty():
		scenario_id = default_scenario_id
	var sc := get_scenario(scenario_id)
	if sc.is_empty():
		return base
	if sc.has("grid") and sc["grid"] is Dictionary:
		var merged_grid: Dictionary = (base.get("grid", {}) as Dictionary).duplicate(true)
		for k in (sc["grid"] as Dictionary):
			merged_grid[k] = sc["grid"][k]
		base["grid"] = merged_grid
	for key in ["starting_resources", "wall_windows", "wall_airlocks", "fixed_facilities", "starter_modules", "decor_rocks"]:
		if sc.has(key):
			base[key] = (sc[key] as Variant)
	if sc.has("days"):
		var time_cfg: Dictionary = (base.get("time", {}) as Dictionary).duplicate(true)
		time_cfg["target_days"] = int(sc["days"])
		base["time"] = time_cfg
	return base


func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		load_errors.append("配置文件不存在: %s" % path)
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		load_errors.append("JSON 解析失败: %s" % path)
		return {}
	return parsed
