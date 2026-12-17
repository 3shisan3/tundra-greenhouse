class_name SaveManager
extends RefCounted

const SAVE_VERSION: int = 2
const SAVE_PATH: String = "user://tundra_save.json"
const SAVE_FORMAT: String = "tundra-greenhouse-save"


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func get_save_path() -> String:
	return SAVE_PATH


func save_game(sim: GreenhouseSimulation, kind: String = "manual") -> Dictionary:
	if sim == null:
		return {"ok": false, "reason": "模拟尚未就绪"}
	if sim.game_outcome != "playing":
		return {"ok": false, "reason": "对局已结束，无法存档"}
	var state: Dictionary = sim.export_save_state()
	var state_json := JSON.stringify(state)
	var checksum := state_json.sha256_text()
	var saved_at := Time.get_datetime_string_from_system(false, false)
	var envelope := {
		"format": SAVE_FORMAT,
		"version": SAVE_VERSION,
		"saved_at": saved_at,
		"saved_unix": int(Time.get_unix_time_from_system()),
		"kind": kind,
		"checksum": checksum,
		"summary": {
			"day": sim.day,
			"target_days": sim.target_days,
			"scenario_id": sim.current_scenario_id,
			"materials": sim.materials,
			"food": sim.food,
			"comm_pct": snappedf(sim.comm_repair_pct, 0.1),
			"alive_crew": sim.alive_crew_count,
		},
		"state_json": state_json,
	}
	var text := JSON.stringify(envelope)
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		var err_code := FileAccess.get_open_error()
		return {"ok": false, "reason": "写入存档失败（%s）" % error_string(err_code)}
	f.store_string(text)
	f.flush()
	f.close()
	return {
		"ok": true,
		"kind": kind,
		"day": sim.day,
		"saved_at": saved_at,
		"bytes": text.length(),
		"checksum": checksum,
	}


func validate_save() -> Dictionary:
	if not has_save():
		return {"exists": false, "valid": false, "reason": "尚无存档"}
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return {"exists": true, "valid": false, "reason": "无法读取存档文件"}
	var text := f.get_as_text()
	f.close()
	if text.strip_edges().is_empty():
		return {"exists": true, "valid": false, "reason": "存档损坏：文件为空"}
	var parser := JSON.new()
	if parser.parse(text) != OK or not (parser.data is Dictionary):
		return {"exists": true, "valid": false, "reason": "存档损坏：JSON 解析失败"}
	var env: Dictionary = parser.data
	var ver := int(env.get("version", -1))
	if ver != SAVE_VERSION:
		return {"exists": true, "valid": false, "version": ver, "version_mismatch": true, "reason": "存档版本不兼容（v%d，需 v%d）" % [ver, SAVE_VERSION]}
	var state_json_raw: Variant = env.get("state_json", null)
	if not (state_json_raw is String) or String(state_json_raw).is_empty():
		return {"exists": true, "valid": false, "reason": "存档损坏：缺少状态数据"}
	var state_json := String(state_json_raw)
	var checksum := String(env.get("checksum", ""))
	if checksum.is_empty() or checksum != state_json.sha256_text():
		return {"exists": true, "valid": false, "reason": "存档损坏：校验和不匹配"}
	var state_parser := JSON.new()
	if state_parser.parse(state_json) != OK or not (state_parser.data is Dictionary):
		return {"exists": true, "valid": false, "reason": "存档损坏：状态数据无法解析"}
	var state_raw: Variant = state_parser.data
	var summary_raw: Variant = env.get("summary", {})
	var summary: Dictionary = summary_raw if summary_raw is Dictionary else {}
	return {
		"exists": true,
		"valid": true,
		"reason": "",
		"version": ver,
		"kind": String(env.get("kind", "manual")),
		"saved_at": String(env.get("saved_at", "")),
		"summary": summary,
		"state": state_raw,
	}


func load_game(sim: GreenhouseSimulation) -> Dictionary:
	if sim == null:
		return {"ok": false, "reason": "模拟尚未就绪"}
	var meta := validate_save()
	if not bool(meta.get("exists", false)):
		return {"ok": false, "reason": String(meta.get("reason", "尚无存档"))}
	if not bool(meta.get("valid", false)):
		return {"ok": false, "reason": String(meta.get("reason", "存档无效"))}
	var state: Dictionary = meta["state"]
	var res := sim.import_save_state(state)
	if not bool(res.get("ok", false)):
		return {"ok": false, "reason": String(res.get("reason", "存档无法导入"))}
	return {
		"ok": true,
		"kind": String(meta.get("kind", "manual")),
		"saved_at": String(meta.get("saved_at", "")),
		"day": sim.day,
		"summary": meta.get("summary", {}),
	}


func clear_save() -> bool:
	if not has_save():
		return true
	var err := DirAccess.remove_absolute(SAVE_PATH)
	return err == OK


func peek_meta() -> Dictionary:
	var meta := validate_save()
	var out := {
		"exists": bool(meta.get("exists", false)),
		"valid": bool(meta.get("valid", false)),
		"reason": String(meta.get("reason", "")),
		"version": int(meta.get("version", 0)),
	}
	if bool(meta.get("valid", false)):
		out["kind"] = String(meta.get("kind", "manual"))
		out["saved_at"] = String(meta.get("saved_at", ""))
		out["summary"] = meta.get("summary", {})
	return out
