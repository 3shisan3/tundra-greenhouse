class_name GreenhouseGrid
extends RefCounted

const TERRAIN_SNOW := 0
const TERRAIN_WALL := 1
const TERRAIN_FLOOR := 2

var width: int = 22
var height: int = 14
var tile_size: int = 64
var indoor_rect: Rect2i = Rect2i(3, 2, 16, 10)

# Flat arrays: zero per-tile SceneTree nodes
var terrain: PackedInt32Array = PackedInt32Array()
var module_ids: PackedStringArray = PackedStringArray()
var fixed_flags: PackedByteArray = PackedByteArray()
var temperature: PackedFloat32Array = PackedFloat32Array()
var temp_scratch: PackedFloat32Array = PackedFloat32Array()
var light_level: PackedFloat32Array = PackedFloat32Array()
var humidity: PackedFloat32Array = PackedFloat32Array()
var humidity_scratch: PackedFloat32Array = PackedFloat32Array()
var co2_level: PackedFloat32Array = PackedFloat32Array()
var co2_scratch: PackedFloat32Array = PackedFloat32Array()
var crop_ids: PackedStringArray = PackedStringArray()
var crop_progress: PackedFloat32Array = PackedFloat32Array()
var crop_frost_damage: PackedFloat32Array = PackedFloat32Array()
var decor_rocks: PackedInt32Array = PackedInt32Array()

var config_loader: ConfigLoader


func setup(loader: ConfigLoader) -> void:
	config_loader = loader
	var grid_cfg: Dictionary = loader.config.get("grid", {})
	width = int(grid_cfg.get("width", 22))
	height = int(grid_cfg.get("height", 14))
	tile_size = int(grid_cfg.get("tile_size", 64))
	var rect_arr: Array = grid_cfg.get("indoor_rect", [3, 2, 16, 10])
	if rect_arr.size() == 4:
		indoor_rect = Rect2i(int(rect_arr[0]), int(rect_arr[1]), int(rect_arr[2]), int(rect_arr[3]))

	var total := width * height
	terrain.resize(total)
	module_ids.resize(total)
	fixed_flags.resize(total)
	temperature.resize(total)
	temp_scratch.resize(total)
	light_level.resize(total)
	humidity.resize(total)
	humidity_scratch.resize(total)
	co2_level.resize(total)
	co2_scratch.resize(total)
	crop_ids.resize(total)
	crop_progress.resize(total)
	crop_frost_damage.resize(total)
	decor_rocks.resize(total)

	var thermal_cfg: Dictionary = loader.config.get("thermal", {})
	var base_indoor := float(thermal_cfg.get("base_indoor_temp", 12.0))
	var slots: Array = loader.config.get("time", {}).get("slots", [])
	var outdoor_init := -22.0
	if slots.size() > 0 and slots[0] is Dictionary:
		outdoor_init = float((slots[0] as Dictionary).get("outdoor_temp", -22.0))

	var wall_rect := Rect2i(
		indoor_rect.position.x - 1,
		indoor_rect.position.y - 1,
		indoor_rect.size.x + 2,
		indoor_rect.size.y + 2
	)

	for y in range(height):
		for x in range(width):
			var i := idx(x, y)
			var pt := Vector2i(x, y)
			module_ids[i] = ""
			fixed_flags[i] = 0
			crop_ids[i] = ""
			crop_progress[i] = 0.0
			crop_frost_damage[i] = 0.0
			decor_rocks[i] = -1
			light_level[i] = 20.0
			if indoor_rect.has_point(pt):
				terrain[i] = TERRAIN_FLOOR
				temperature[i] = base_indoor
				humidity[i] = 54.0
				co2_level[i] = 520.0
			elif wall_rect.has_point(pt):
				terrain[i] = TERRAIN_WALL
				temperature[i] = (base_indoor + outdoor_init) * 0.35
				humidity[i] = 35.0
				co2_level[i] = 420.0
			else:
				terrain[i] = TERRAIN_SNOW
				temperature[i] = outdoor_init
				humidity[i] = 25.0
				co2_level[i] = 410.0

	var rocks: Array = loader.config.get("decor_rocks", [])
	for r in rocks:
		if r is Array and r.size() >= 3:
			var rx := int(r[0])
			var ry := int(r[1])
			var rv := int(r[2])
			if in_bounds(rx, ry) and terrain[idx(rx, ry)] == TERRAIN_SNOW:
				decor_rocks[idx(rx, ry)] = rv

	var fixed_list: Array = loader.config.get("fixed_facilities", [])
	for f in fixed_list:
		if f is Dictionary:
			var fx := int(f.get("x", -1))
			var fy := int(f.get("y", -1))
			var fid := String(f.get("id", ""))
			if in_bounds(fx, fy) and not fid.is_empty():
				var fi := idx(fx, fy)
				module_ids[fi] = fid
				fixed_flags[fi] = 1

	var starters: Array = loader.config.get("starter_modules", [])
	for s in starters:
		if s is Dictionary:
			var sx := int(s.get("x", -1))
			var sy := int(s.get("y", -1))
			var sid := String(s.get("id", ""))
			if in_bounds(sx, sy) and terrain[idx(sx, sy)] == TERRAIN_FLOOR and module_ids[idx(sx, sy)].is_empty():
				var si := idx(sx, sy)
				module_ids[si] = sid
				fixed_flags[si] = 0
				if sid == "planter":
					crop_ids[si] = String(s.get("crop", "frost_sprout"))
					crop_progress[si] = clampf(float(s.get("progress", 0.0)), 0.0, 1.0)


func idx(x: int, y: int) -> int:
	return y * width + x


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height


func world_to_cell(world_pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(world_pos.x / float(tile_size))), int(floor(world_pos.y / float(tile_size))))


func cell_to_world_center(x: int, y: int) -> Vector2:
	return Vector2((float(x) + 0.5) * float(tile_size), (float(y) + 0.5) * float(tile_size))


func can_build(x: int, y: int, module_id: String, available_materials: int) -> Dictionary:
	if not in_bounds(x, y):
		return {"ok": false, "reason": "超出地图边界"}
	var mod := config_loader.get_module(module_id)
	if mod.is_empty() or not bool(mod.get("buildable", false)):
		return {"ok": false, "reason": "该模块不可建造"}
	var i := idx(x, y)
	if terrain[i] != TERRAIN_FLOOR:
		return {"ok": false, "reason": "只能建在温室保温舱内"}
	if not module_ids[i].is_empty():
		return {"ok": false, "reason": "该格已被模块占用"}
	var cost := int(mod.get("cost", 0))
	if available_materials < cost:
		return {"ok": false, "reason": "建材不足（需要 %d）" % cost}
	return {"ok": true, "reason": "", "cost": cost}


func place_module(x: int, y: int, module_id: String, default_crop: String = "frost_sprout") -> void:
	var i := idx(x, y)
	module_ids[i] = module_id
	fixed_flags[i] = 0
	if module_id == "planter":
		crop_ids[i] = default_crop
		crop_progress[i] = 0.0
		crop_frost_damage[i] = 0.0
	else:
		crop_ids[i] = ""
		crop_progress[i] = 0.0
		crop_frost_damage[i] = 0.0


func can_demolish(x: int, y: int) -> Dictionary:
	if not in_bounds(x, y):
		return {"ok": false, "reason": "超出地图边界", "refund": 0}
	var i := idx(x, y)
	var mid := module_ids[i]
	if mid.is_empty():
		return {"ok": false, "reason": "该格没有可拆除的模块", "refund": 0}
	if fixed_flags[i] == 1:
		return {"ok": false, "reason": "站点固定设施不可拆除", "refund": 0}
	var mod := config_loader.get_module(mid)
	var cost := int(mod.get("cost", 0))
	var ratio := float(mod.get("refund_ratio", 0.75))
	var refund := int(round(float(cost) * ratio))
	return {"ok": true, "reason": "", "refund": refund, "module_id": mid}


func remove_module(x: int, y: int) -> void:
	var i := idx(x, y)
	module_ids[i] = ""
	fixed_flags[i] = 0
	crop_ids[i] = ""
	crop_progress[i] = 0.0
	crop_frost_damage[i] = 0.0


func get_terrain_name(t: int) -> String:
	match t:
		TERRAIN_FLOOR:
			return "温室保温地板"
		TERRAIN_WALL:
			return "复合隔热舱壁"
		_:
			return "极地冰原雪地"


func get_cell_summary(x: int, y: int) -> Dictionary:
	if not in_bounds(x, y):
		return {}
	var i := idx(x, y)
	var mid := module_ids[i]
	var mod := config_loader.get_module(mid) if not mid.is_empty() else {}
	var cid := crop_ids[i]
	var crop := config_loader.get_crop(cid) if not cid.is_empty() else {}
	return {
		"x": x,
		"y": y,
		"terrain": terrain[i],
		"terrain_name": get_terrain_name(terrain[i]),
		"module_id": mid,
		"module_name": String(mod.get("name", "空位")),
		"module_desc": String(mod.get("desc", "")),
		"fixed": fixed_flags[i] == 1,
		"temperature": temperature[i],
		"light": light_level[i],
		"humidity": humidity[i],
		"co2": co2_level[i],
		"crop_id": cid,
		"crop_name": String(crop.get("name", "")),
		"crop_progress": crop_progress[i],
		"crop_mature": (not cid.is_empty()) and crop_progress[i] >= 1.0,
		"crop_frozen": (not cid.is_empty()) and temperature[i] < float(crop.get("min_temp", 4.0)),
	}
