class_name GreenhouseGrid
extends RefCounted

const TERRAIN_SNOW := 0
const TERRAIN_WALL := 1
const TERRAIN_FLOOR := 2

const WALL_INSULATED := 0
const WALL_WINDOW := 1
const WALL_AIRLOCK := 2

var width: int = 22
var height: int = 14
var tile_size: int = 64
var indoor_rect: Rect2i = Rect2i(3, 2, 16, 10)

# Flat arrays: zero per-tile SceneTree nodes
var terrain: PackedInt32Array = PackedInt32Array()
var wall_kind: PackedByteArray = PackedByteArray()
var module_ids: PackedStringArray = PackedStringArray()
var fixed_flags: PackedByteArray = PackedByteArray()
var module_durability: PackedFloat32Array = PackedFloat32Array()
var module_faulted: PackedByteArray = PackedByteArray()
var module_enabled: PackedByteArray = PackedByteArray()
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
var planter_tended_timer: PackedFloat32Array = PackedFloat32Array()
var decor_rocks: PackedInt32Array = PackedInt32Array()

var config_loader: ConfigLoader
var active_config: Dictionary = {}


func setup(loader: ConfigLoader, cfg: Dictionary = {}) -> void:
	config_loader = loader
	active_config = cfg if not cfg.is_empty() else loader.config
	var grid_cfg: Dictionary = active_config.get("grid", {})
	width = int(grid_cfg.get("width", 22))
	height = int(grid_cfg.get("height", 14))
	tile_size = int(grid_cfg.get("tile_size", 64))
	var rect_arr: Array = grid_cfg.get("indoor_rect", [3, 2, 16, 10])
	if rect_arr.size() == 4:
		indoor_rect = Rect2i(int(rect_arr[0]), int(rect_arr[1]), int(rect_arr[2]), int(rect_arr[3]))

	var total := width * height
	terrain.resize(total)
	wall_kind.resize(total)
	wall_kind.fill(WALL_INSULATED)
	module_ids.resize(total)
	fixed_flags.resize(total)
	module_durability.resize(total)
	module_faulted.resize(total)
	module_enabled.resize(total)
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
	planter_tended_timer.resize(total)
	decor_rocks.resize(total)

	var thermal_cfg: Dictionary = active_config.get("thermal", {})
	var base_indoor := float(thermal_cfg.get("base_indoor_temp", 12.0))
	var slots: Array = active_config.get("time", {}).get("slots", [])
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
			module_durability[i] = 100.0
			module_faulted[i] = 0
			module_enabled[i] = 1
			crop_ids[i] = ""
			crop_progress[i] = 0.0
			crop_frost_damage[i] = 0.0
			planter_tended_timer[i] = 0.0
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

	var rocks: Array = active_config.get("decor_rocks", [])
	for r in rocks:
		if r is Array and r.size() >= 3:
			var rx := int(r[0])
			var ry := int(r[1])
			var rv := int(r[2])
			if in_bounds(rx, ry) and terrain[idx(rx, ry)] == TERRAIN_SNOW:
				decor_rocks[idx(rx, ry)] = rv

	var windows: Array = active_config.get("wall_windows", [])
	for wp in windows:
		if wp is Array and wp.size() >= 2:
			var wx := int(wp[0])
			var wy := int(wp[1])
			if in_bounds(wx, wy) and terrain[idx(wx, wy)] == TERRAIN_WALL:
				wall_kind[idx(wx, wy)] = WALL_WINDOW

	var airlocks: Array = active_config.get("wall_airlocks", [])
	for ap in airlocks:
		if ap is Array and ap.size() >= 2:
			var ax := int(ap[0])
			var ay := int(ap[1])
			if in_bounds(ax, ay) and terrain[idx(ax, ay)] == TERRAIN_WALL:
				wall_kind[idx(ax, ay)] = WALL_AIRLOCK

	var fixed_list: Array = active_config.get("fixed_facilities", [])
	for f in fixed_list:
		if f is Dictionary:
			var fx := int(f.get("x", -1))
			var fy := int(f.get("y", -1))
			var fid := String(f.get("id", ""))
			if in_bounds(fx, fy) and not fid.is_empty():
				var fi := idx(fx, fy)
				module_ids[fi] = fid
				fixed_flags[fi] = 1
				module_durability[fi] = 100.0
				module_faulted[fi] = 0
				module_enabled[fi] = 1

	var starters: Array = active_config.get("starter_modules", [])
	for s in starters:
		if s is Dictionary:
			var sx := int(s.get("x", -1))
			var sy := int(s.get("y", -1))
			var sid := String(s.get("id", ""))
			if in_bounds(sx, sy) and terrain[idx(sx, sy)] == TERRAIN_FLOOR and module_ids[idx(sx, sy)].is_empty():
				var si := idx(sx, sy)
				module_ids[si] = sid
				fixed_flags[si] = 0
				module_durability[si] = 100.0
				module_faulted[si] = 0
				module_enabled[si] = 1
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


func is_module_operational(i: int) -> bool:
	return (not module_ids[i].is_empty()) and module_faulted[i] == 0 and module_enabled[i] == 1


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
	module_durability[i] = 100.0
	module_faulted[i] = 0
	module_enabled[i] = 1
	planter_tended_timer[i] = 0.0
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
	module_durability[i] = 100.0
	module_faulted[i] = 0
	module_enabled[i] = 1
	crop_ids[i] = ""
	crop_progress[i] = 0.0
	crop_frost_damage[i] = 0.0
	planter_tended_timer[i] = 0.0


func find_path(start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not in_bounds(start.x, start.y) or not in_bounds(goal.x, goal.y):
		return result
	if start == goal:
		return result

	var total := width * height
	var dist := PackedFloat32Array()
	dist.resize(total)
	dist.fill(1e9)
	var prev := PackedInt32Array()
	prev.resize(total)
	prev.fill(-1)
	var visited := PackedByteArray()
	visited.resize(total)
	visited.fill(0)

	var start_i := idx(start.x, start.y)
	var goal_i := idx(goal.x, goal.y)
	dist[start_i] = 0.0
	var open_list: Array[int] = [start_i]
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	while not open_list.is_empty():
		var best_pos := 0
		var best_u := open_list[0]
		var best_d := dist[best_u]
		for k in range(1, open_list.size()):
			var cand := open_list[k]
			if dist[cand] < best_d:
				best_d = dist[cand]
				best_u = cand
				best_pos = k
		open_list.remove_at(best_pos)
		if visited[best_u] == 1:
			continue
		visited[best_u] = 1
		if best_u == goal_i:
			break

		var ux := best_u % width
		var uy := best_u / width
		for d: Vector2i in dirs:
			var nx: int = ux + d.x
			var ny: int = uy + d.y
			if not in_bounds(nx, ny):
				continue
			var ni := idx(nx, ny)
			if visited[ni] == 1:
				continue
			if terrain[ni] != TERRAIN_FLOOR and ni != goal_i:
				continue
			# Open aisles cost 1.0; stepping across modules costs 3.2; thermal_wall acts as a partition (18.0)
			var step_cost := 1.0
			if ni != goal_i and not module_ids[ni].is_empty():
				step_cost = 18.0 if module_ids[ni] == "thermal_wall" else 3.2
			var nd := best_d + step_cost
			if nd < dist[ni]:
				dist[ni] = nd
				prev[ni] = best_u
				open_list.append(ni)

	if prev[goal_i] == -1:
		result.append(goal)
		return result

	var cur := goal_i
	while cur != -1 and cur != start_i:
		result.append(Vector2i(cur % width, cur / width))
		cur = prev[cur]
	result.reverse()
	return result


func get_terrain_name(t: int) -> String:
	match t:
		TERRAIN_FLOOR:
			return "温室保温地板"
		TERRAIN_WALL:
			return "复合隔热舱壁"
		_:
			return "极地冰原雪地"


func get_wall_kind_name(wk: int) -> String:
	match wk:
		WALL_WINDOW:
			return "采光玻璃舷窗（高热损）"
		WALL_AIRLOCK:
			return "极地气闸门（极高热损）"
		_:
			return "复合隔热舱壁"


func get_tile_insulation(i: int) -> float:
	if i < 0 or i >= module_ids.size():
		return 0.0
	var mid := module_ids[i]
	if mid.is_empty() or config_loader == null:
		return 0.0
	var mod := config_loader.get_module(mid)
	var ins := float(mod.get("insulation_factor", 0.0))
	if ins <= 0.0:
		return 0.0
	if is_module_operational(i):
		return ins
	return ins * 0.22


func get_boundary_exposure(x: int, y: int) -> Dictionary:
	var touches_wall := false
	var touches_window := false
	var touches_airlock := false
	var wall_count := 0
	var shield_count := 0
	var self_ins := 0.0
	if in_bounds(x, y) and terrain[idx(x, y)] == TERRAIN_FLOOR:
		var self_i := idx(x, y)
		self_ins = get_tile_insulation(self_i)
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = x + d.x
			var ny: int = y + d.y
			if not in_bounds(nx, ny):
				continue
			var ni := idx(nx, ny)
			if terrain[ni] == TERRAIN_WALL:
				touches_wall = true
				wall_count += 1
				if wall_kind[ni] == WALL_WINDOW:
					touches_window = true
				elif wall_kind[ni] == WALL_AIRLOCK:
					touches_airlock = true
			elif terrain[ni] == TERRAIN_FLOOR and get_tile_insulation(ni) > 0.3:
				shield_count += 1
	var thermal_cfg: Dictionary = active_config.get("thermal", {}) if not active_config.is_empty() else (config_loader.config.get("thermal", {}) if config_loader else {})
	var win_mult := float(thermal_cfg.get("window_leak_mult", 2.25))
	var air_mult := float(thermal_cfg.get("airlock_leak_mult", 2.65))
	var leak_mult := 1.0
	if touches_airlock:
		leak_mult = air_mult
	elif touches_window:
		leak_mult = win_mult
	elif wall_count >= 2:
		leak_mult = 1.45 # Corner tile loses heat on two sides
	elif touches_wall:
		leak_mult = 1.15
	if self_ins > 0.0:
		leak_mult *= maxf(0.28, 1.0 - self_ins * 0.78)
	elif shield_count > 0:
		leak_mult *= (0.50 if shield_count >= 2 else 0.65)
	return {
		"touches_wall": touches_wall,
		"touches_window": touches_window,
		"touches_airlock": touches_airlock,
		"wall_count": wall_count,
		"shielded": (self_ins > 0.3 or shield_count > 0),
		"leak_mult": leak_mult,
	}


func get_cell_summary(x: int, y: int) -> Dictionary:
	if not in_bounds(x, y):
		return {}
	var i := idx(x, y)
	var mid := module_ids[i]
	var mod := config_loader.get_module(mid) if not mid.is_empty() else {}
	var cid := crop_ids[i]
	var crop := config_loader.get_crop(cid) if not cid.is_empty() else {}
	var t_name := get_wall_kind_name(wall_kind[i]) if terrain[i] == TERRAIN_WALL else get_terrain_name(terrain[i])
	var exp := get_boundary_exposure(x, y)
	return {
		"x": x,
		"y": y,
		"terrain": terrain[i],
		"terrain_name": t_name,
		"wall_kind": wall_kind[i],
		"boundary_leak_mult": float(exp["leak_mult"]),
		"touches_window": bool(exp["touches_window"]),
		"touches_airlock": bool(exp["touches_airlock"]),
		"shielded": bool(exp["shielded"]),
		"module_id": mid,
		"module_name": String(mod.get("name", "空位")),
		"module_desc": String(mod.get("desc", "")),
		"fixed": fixed_flags[i] == 1,
		"toggleable": bool(mod.get("toggleable", false)),
		"durability": module_durability[i],
		"faulted": module_faulted[i] == 1,
		"enabled": module_enabled[i] == 1,
		"maint_cost": int(mod.get("maint_cost", 0)),
		"fault_label": String(mod.get("fault_label", "")),
		"fault_desc": String(mod.get("fault_desc", "")),
		"insulation_factor": get_tile_insulation(i),
		"temperature": temperature[i],
		"light": light_level[i],
		"humidity": humidity[i],
		"co2": co2_level[i],
		"crop_id": cid,
		"crop_name": String(crop.get("name", "")),
		"crop_category": String(crop.get("category_label", "")),
		"crop_effect_tag": String(crop.get("effect_tag", "")),
		"crop_progress": crop_progress[i],
		"crop_mature": (not cid.is_empty()) and crop_progress[i] >= 1.0,
		"crop_frozen": (not cid.is_empty()) and temperature[i] < float(crop.get("min_temp", 4.0)),
		"tended": planter_tended_timer[i] > 0.0,
	}
