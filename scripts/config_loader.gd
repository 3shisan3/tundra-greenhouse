class_name ConfigLoader
extends RefCounted

var config: Dictionary = {}
var modules: Dictionary = {}
var module_order: Array[String] = []
var buildable_ids: Array[String] = []
var crops: Dictionary = {}
var crop_order: Array[String] = []
var crew_defs: Array[Dictionary] = []
var load_errors: Array[String] = []


func load_all() -> bool:
	load_errors.clear()
	modules.clear()
	module_order.clear()
	buildable_ids.clear()
	crops.clear()
	crop_order.clear()
	crew_defs.clear()

	config = _read_json_dict("res://data/config.json")
	var modules_doc := _read_json_dict("res://data/modules.json")
	var crops_doc := _read_json_dict("res://data/crops.json")
	var crew_doc := _read_json_dict("res://data/crew.json")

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

	return load_errors.is_empty() and not config.is_empty()


func get_module(module_id: String) -> Dictionary:
	return modules.get(module_id, {})


func get_crop(crop_id: String) -> Dictionary:
	return crops.get(crop_id, {})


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
