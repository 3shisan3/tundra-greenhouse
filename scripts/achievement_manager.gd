class_name AchievementManager
extends RefCounted

signal achievement_unlocked(id: String, name: String, desc: String)

const SAVE_PATH: String = "user://tundra_achievements.json"
const STORAGE_VERSION: int = 1

var defs: Array[Dictionary] = []
var order: Array[String] = []
var defs_by_id: Dictionary = {}
var unlocked: Dictionary = {}


func setup(loader: ConfigLoader) -> void:
	defs.clear()
	order.clear()
	defs_by_id.clear()
	for raw in loader.achievement_defs:
		if raw is Dictionary:
			var d: Dictionary = (raw as Dictionary).duplicate(true)
			var aid := String(d.get("id", ""))
			if aid.is_empty():
				continue
			defs.append(d)
			order.append(aid)
			defs_by_id[aid] = d
	load_progress()


func load_progress() -> void:
	unlocked.clear()
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var text := f.get_as_text()
	f.close()
	if text.strip_edges().is_empty():
		return
	var parser := JSON.new()
	if parser.parse(text) != OK or not (parser.data is Dictionary):
		return
	var doc: Dictionary = parser.data
	var u_raw: Variant = doc.get("unlocked", {})
	if u_raw is Dictionary:
		for key in (u_raw as Dictionary):
			var aid := String(key)
			if defs_by_id.is_empty() or defs_by_id.has(aid):
				var v: Variant = (u_raw as Dictionary)[key]
				if v is Dictionary:
					unlocked[aid] = (v as Dictionary).duplicate(true)
				else:
					unlocked[aid] = {"unlocked_at": String(v), "unix": 0}


func save_progress() -> bool:
	var doc := {
		"version": STORAGE_VERSION,
		"unlocked": unlocked.duplicate(true),
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(doc))
	f.flush()
	f.close()
	return true


func clear_progress() -> bool:
	unlocked.clear()
	if FileAccess.file_exists(SAVE_PATH):
		return DirAccess.remove_absolute(SAVE_PATH) == OK
	return true


func is_unlocked(id: String) -> bool:
	return unlocked.has(id)


func get_unlocked_count() -> int:
	return unlocked.size()


func evaluate(sim: GreenhouseSimulation) -> Array[Dictionary]:
	var newly: Array[Dictionary] = []
	if sim == null:
		return newly
	for i in range(defs.size()):
		var d: Dictionary = defs[i]
		var aid := String(d.get("id", ""))
		if aid.is_empty() or unlocked.has(aid):
			continue
		if _all_conditions_met(sim, d):
			unlocked[aid] = {
				"unlocked_at": Time.get_datetime_string_from_system(false, false),
				"unix": int(Time.get_unix_time_from_system()),
			}
			var item := {
				"id": aid,
				"name": String(d.get("name", aid)),
				"desc": String(d.get("desc", "")),
			}
			newly.append(item)
			achievement_unlocked.emit(aid, String(item["name"]), String(item["desc"]))
	if newly.size() > 0:
		save_progress()
	return newly


func _all_conditions_met(sim: GreenhouseSimulation, d: Dictionary) -> bool:
	var conds_raw: Variant = d.get("conditions", [])
	if not (conds_raw is Array) or (conds_raw as Array).is_empty():
		return false
	for c_raw in (conds_raw as Array):
		if not (c_raw is Dictionary):
			return false
		var c: Dictionary = c_raw
		var val := _metric_value(sim, String(c.get("metric", "")))
		var target := float(c.get("value", 0.0))
		var op := String(c.get("op", ">="))
		match op:
			">=":
				if not (val >= target):
					return false
			"<=":
				if not (val <= target):
					return false
			">":
				if not (val > target):
					return false
			"<":
				if not (val < target):
					return false
			"==":
				if absf(val - target) > 0.0001:
					return false
			_:
				return false
	return true


func _metric_value(sim: GreenhouseSimulation, metric: String) -> float:
	match metric:
		"total_harvested":
			return float(sim.total_harvested)
		"total_harvest_food":
			return float(sim.total_harvest_food)
		"total_power_generated":
			return float(sim.total_power_generated)
		"total_food_produced":
			return float(sim.total_food_produced)
		"total_faults":
			return float(sim.total_faults)
		"total_repairs":
			return float(sim.total_repairs)
		"total_cooked_batches":
			return float(sim.total_cooked_batches)
		"events_mitigated":
			return float(sim.events_mitigated_count)
		"decisions_resolved":
			return float(sim.decisions_resolved_count)
		"unlocked_techs":
			return float(sim.unlocked_tech_ids.size())
		"day":
			return float(sim.day)
		"alive_crew":
			return float(sim.alive_crew_count)
		"comm_pct":
			return float(sim.comm_repair_pct)
		"avg_morale":
			return float(sim.avg_crew_morale)
		"encouraged_crew":
			var n := 0
			for ag in sim.crew_agents:
				if bool(ag.get("alive", true)) and String(ag.get("morale_state", "normal")) == "encouraged":
					n += 1
			return float(n)
		"victory":
			return 1.0 if sim.game_outcome == "victory" else 0.0
		"crew_alive_on_victory":
			return float(sim.alive_crew_count) if sim.game_outcome == "victory" else 0.0
		_:
			return 0.0


func get_state() -> Dictionary:
	var items: Array = []
	for d in defs:
		var aid := String(d.get("id", ""))
		var is_u := unlocked.has(aid)
		var meta: Dictionary = unlocked.get(aid, {}) if unlocked.get(aid, {}) is Dictionary else {}
		items.append({
			"id": aid,
			"name": String(d.get("name", aid)),
			"desc": String(d.get("desc", "")),
			"unlocked": is_u,
			"unlocked_at": String(meta.get("unlocked_at", "")),
		})
	return {
		"total": defs.size(),
		"unlocked_count": unlocked.size(),
		"unlocked_ids": unlocked.keys(),
		"achievements": items,
	}
