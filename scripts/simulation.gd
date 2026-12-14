class_name GreenhouseSimulation
extends RefCounted

signal state_changed
signal harvest_happened(cell: Vector2i, crop_name: String, food_gain: int, mat_gain: int)
signal day_changed(new_day: int)
signal toast_message(text: String, is_error: bool)
signal outcome_changed(outcome: String, reason: String)

var config_loader: ConfigLoader
var grid: GreenhouseGrid

# Resources
var materials: int = 180
var food: int = 24
var water: float = 100.0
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

# Thermal parameters
var thermal_timer: float = 0.0
var thermal_interval: float = 0.25
var diffusion_rate: float = 0.16
var outdoor_leak_rate: float = 0.018
var wall_leak_rate: float = 0.025
var min_temp: float = -45.0
var max_temp: float = 42.0

# Crew rules
var crew_rules: Dictionary = {}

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
var comm_repair_pct: float = 0.0
var alive_crew_count: int = 4
var avg_crew_morale: float = 84.0
var game_outcome: String = "playing" # "playing", "victory", "defeat"
var outcome_reason: String = ""

# Player crop default
var selected_crop_id: String = "frost_sprout"

# Crew agents (M0-3 needs + basic duties)
var crew_agents: Array[Dictionary] = []
var _field_dirty: bool = true


func setup(loader: ConfigLoader) -> void:
	config_loader = loader
	grid = GreenhouseGrid.new()
	grid.setup(loader)
	reset()


func reset() -> void:
	grid.setup(config_loader)
	var start_res: Dictionary = config_loader.config.get("starting_resources", {})
	materials = int(start_res.get("materials", 180))
	food = int(start_res.get("food", 24))
	water = float(start_res.get("water", 100.0))
	base_battery_cap = float(start_res.get("base_battery_cap", 100.0))
	battery_charge = float(start_res.get("battery_charge", 65.0))

	var time_cfg: Dictionary = config_loader.config.get("time", {})
	target_days = int(time_cfg.get("target_days", 30))
	slot_duration = float(time_cfg.get("slot_duration_sec", 18.0))
	slots.clear()
	for s in time_cfg.get("slots", []):
		if s is Dictionary:
			slots.append(s)
	if slots.is_empty():
		slots.append({"id": "day", "name": "白昼", "outdoor_temp": -18.0, "ambient_light": 40.0, "tint": [0.9, 0.95, 1.0]})

	var thermal_cfg: Dictionary = config_loader.config.get("thermal", {})
	thermal_interval = float(thermal_cfg.get("step_interval_sec", 0.25))
	diffusion_rate = float(thermal_cfg.get("diffusion_rate", 0.16))
	outdoor_leak_rate = float(thermal_cfg.get("outdoor_leak_rate", 0.018))
	wall_leak_rate = float(thermal_cfg.get("wall_leak_rate", 0.025))
	min_temp = float(thermal_cfg.get("min_temp", -45.0))
	max_temp = float(thermal_cfg.get("max_temp", 42.0))

	crew_rules = config_loader.config.get("crew_rules", {})

	day = 1
	slot_index = 0
	slot_elapsed = 0.0
	speed_scale = 1.0
	total_sim_seconds = 0.0
	thermal_timer = 0.0
	total_harvested = 0
	comm_repair_pct = 0.0
	game_outcome = "playing"
	outcome_reason = ""
	if config_loader.crop_order.size() > 0:
		selected_crop_id = config_loader.crop_order[0]

	_init_crew_agents()
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	for _k in range(10):
		_step_thermal(thermal_interval)
		_step_humidity(thermal_interval)
		_step_co2(thermal_interval)
	_update_telemetry()
	outcome_changed.emit(game_outcome, outcome_reason)
	state_changed.emit()


func _init_crew_agents() -> void:
	crew_agents.clear()
	var sh := float(crew_rules.get("start_hunger", 84.0))
	var sw := float(crew_rules.get("start_warmth", 86.0))
	var sm := float(crew_rules.get("start_morale", 84.0))
	for idx_c in range(config_loader.crew_defs.size()):
		var cdef: Dictionary = config_loader.crew_defs[idx_c]
		var hc: Array = cdef.get("home_cell", [8 + idx_c, 6])
		var cell := Vector2i(int(hc[0]), int(hc[1]))
		var pos := grid.cell_to_world_center(cell.x, cell.y)
		crew_agents.append({
			"id": String(cdef.get("id", "crew_%d" % idx_c)),
			"name": String(cdef.get("name", "队员")),
			"role": String(cdef.get("role", "值守")),
			"sprite": String(cdef.get("sprite", "")),
			"pos": pos,
			"target": pos,
			"target_cell": cell,
			"wait_sec": 0.4 + float(idx_c) * 0.3,
			"speed": 76.0,
			"accent": cdef.get("accent_color", [0.4, 0.8, 1.0]),
			"hunger": sh,
			"warmth": sw,
			"morale": sm,
			"alive": true,
			"state": "巡检",
		})


func get_current_slot() -> Dictionary:
	return slots[slot_index % slots.size()]


func get_outdoor_temp() -> float:
	return float(get_current_slot().get("outdoor_temp", -22.0))


func get_slot_progress() -> float:
	if slot_duration <= 0.0:
		return 0.0
	return clampf(slot_elapsed / slot_duration, 0.0, 1.0)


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
	var food_gain := int(crop.get("yield_food", 6))
	var mat_gain := int(crop.get("yield_materials", 4))
	var crop_name := String(crop.get("name", cid))
	food += food_gain
	materials += mat_gain
	total_harvested += 1
	var morale_bonus := float(crop.get("morale_bonus", 0.0))
	var warmth_bonus := float(crop.get("warmth_bonus", 0.0))
	if morale_bonus > 0.0 or warmth_bonus > 0.0:
		for idx_c in range(crew_agents.size()):
			var ag: Dictionary = crew_agents[idx_c]
			if bool(ag["alive"]):
				if morale_bonus > 0.0:
					ag["morale"] = minf(100.0, float(ag["morale"]) + morale_bonus)
				if warmth_bonus > 0.0:
					ag["warmth"] = minf(100.0, float(ag["warmth"]) + warmth_bonus)
				crew_agents[idx_c] = ag
	grid.crop_ids[i] = cid
	grid.crop_progress[i] = 0.0
	grid.crop_frost_damage[i] = 0.0
	_update_telemetry()
	harvest_happened.emit(Vector2i(x, y), crop_name, food_gain, mat_gain)
	toast_message.emit("收获 %s：+%d 口粮，+%d 建材" % [crop_name, food_gain, mat_gain], false)
	state_changed.emit()
	return {"ok": true, "food": food_gain, "materials": mat_gain, "crop_name": crop_name}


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
			day_changed.emit(day)
			if day <= target_days:
				toast_message.emit("进入第 %d 天 · %s" % [day, String(get_current_slot().get("name", "清晨"))], false)

	# 2. Power & battery update
	_recompute_power_and_capacity()
	var prev_eff := power_efficiency
	var energy_delta := net_power * dt * 0.35
	battery_charge = clampf(battery_charge + energy_delta, 0.0, battery_capacity)
	if net_power < 0.0 and battery_charge <= 0.05:
		is_brownout = true
		power_efficiency = clampf(power_gen / maxf(power_use, 1.0), 0.15, 0.85)
	else:
		is_brownout = false
		power_efficiency = 1.0

	if slot_changed or _field_dirty or absf(prev_eff - power_efficiency) > 0.02:
		_recompute_light_and_humidity()
		_field_dirty = false

	# 3. 4D Microclimate diffusion (Thermal, Humidity, CO2) on fixed interval
	thermal_timer += dt
	while thermal_timer >= thermal_interval:
		thermal_timer -= thermal_interval
		_step_thermal(thermal_interval)
		_step_humidity(thermal_interval)
		_step_co2(thermal_interval)

	# 4. Crop growth tick
	_step_crops(dt)

	# 5. Crew needs, duties & comm tower repair
	_step_crew(dt)

	# 6. Telemetry & Win/Loss evaluation
	_update_telemetry()
	_evaluate_outcome()
	state_changed.emit()


func _recompute_power_and_capacity() -> void:
	var gen := 0.0
	var use := 0.0
	var cap := base_battery_cap
	var total := grid.width * grid.height
	for i in range(total):
		var mid := grid.module_ids[i]
		if mid.is_empty():
			continue
		var mod := config_loader.get_module(mid)
		gen += float(mod.get("power_gen", 0.0))
		use += float(mod.get("power_use", 0.0))
		cap += float(mod.get("battery_cap", 0.0))
	power_gen = gen
	power_use = use
	net_power = gen - use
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

	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			var mid := grid.module_ids[i]
			if mid.is_empty():
				continue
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
			# Immediate gentle humidity nudge on module build/demolish for instant feedback
			var hum_delta := float(mod.get("humidity_delta", 0.0)) * power_efficiency
			if absf(hum_delta) > 0.01:
				var h_rad := 3 if hum_delta < 0.0 else 1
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
								grid.humidity[ni] = clampf(grid.humidity[ni] + hum_delta * falloff * 0.45, 15.0, 95.0)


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
			var mod := config_loader.get_module(mid)
			var hum_delta := float(mod.get("humidity_delta", 0.0)) * power_efficiency
			if absf(hum_delta) <= 0.01:
				continue
			if mid == "dehumidifier" and power_efficiency > 0.2:
				water_recovered += 0.35 * power_efficiency * dt
			var h_rad := 3 if hum_delta < 0.0 else 1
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
			# Gentle equilibration toward indoor baseline 54%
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

	# Modules & growing crops affect local CO2
	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			var mid := grid.module_ids[i]
			if mid.is_empty():
				continue
			if mid == "planter" and not grid.crop_ids[i].is_empty() and grid.crop_progress[i] < 1.0:
				var photo := clampf(grid.light_level[i] / 50.0, 0.15, 1.4)
				grid.co2_scratch[i] -= 14.0 * photo * dt
			elif mid == "kitchen_hub" or mid == "reactor":
				grid.co2_scratch[i] += 12.0 * dt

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
			# Slow ventilation exchange with ambient 420 ppm
			diffused = lerpf(diffused, 420.0, clampf(0.025 * dt, 0.0, 0.15))
			grid.co2_level[i] = clampf(diffused, 180.0, 1500.0)


func _step_thermal(dt: float) -> void:
	var outdoor := get_outdoor_temp()
	var w := grid.width
	var h := grid.height
	var total := w * h

	for i in range(total):
		grid.temp_scratch[i] = grid.temperature[i]

	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			var mid := grid.module_ids[i]
			if mid.is_empty():
				continue
			var mod := config_loader.get_module(mid)
			var heat_out := float(mod.get("heat_output", 0.0)) * power_efficiency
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

	for y in range(h):
		for x in range(w):
			var i := grid.idx(x, y)
			var t := grid.terrain[i]
			if t == GreenhouseGrid.TERRAIN_SNOW:
				grid.temperature[i] = lerpf(grid.temp_scratch[i], outdoor, clampf(dt * 1.4, 0.0, 1.0))
				continue
			if t == GreenhouseGrid.TERRAIN_WALL:
				grid.temperature[i] = lerpf(grid.temp_scratch[i], outdoor * 0.55 + avg_indoor_temp * 0.45, clampf(dt * 0.4, 0.0, 1.0))
				continue

			var center := grid.temp_scratch[i]
			var sum_nb := 0.0
			var weight_nb := 0.0
			var touches_wall := false
			var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
			for d: Vector2i in dirs:
				var nx: int = x + d.x
				var ny: int = y + d.y
				if not grid.in_bounds(nx, ny):
					continue
				var ni := grid.idx(nx, ny)
				var nt := grid.terrain[ni]
				if nt == GreenhouseGrid.TERRAIN_FLOOR:
					sum_nb += grid.temp_scratch[ni]
					weight_nb += 1.0
				elif nt == GreenhouseGrid.TERRAIN_WALL:
					touches_wall = true
					sum_nb += grid.temp_scratch[ni] * 0.28 + center * 0.72
					weight_nb += 0.35

			var diffused := center
			if weight_nb > 0.0:
				var avg_nb := sum_nb / weight_nb
				diffused = center + (avg_nb - center) * clampf(diffusion_rate * dt * 4.0, 0.0, 0.45)

			var leak := outdoor_leak_rate + (wall_leak_rate if touches_wall else 0.0)
			diffused = lerpf(diffused, outdoor, clampf(leak * dt, 0.0, 0.25))
			grid.temperature[i] = clampf(diffused, min_temp, max_temp)


func compute_crop_growth_factors(cell_idx: int) -> Dictionary:
	var cid := grid.crop_ids[cell_idx]
	var crop := config_loader.get_crop(cid)
	if crop.is_empty():
		return {"total": 0.0, "temp": 0.0, "light": 0.0, "humidity": 0.0, "co2": 0.0, "frozen": false}

	var local_temp := grid.temperature[cell_idx]
	var min_t := float(crop.get("min_temp", 4.0))
	if local_temp < min_t:
		return {"total": 0.0, "temp": 0.0, "light": 0.0, "humidity": 0.0, "co2": 0.0, "frozen": true}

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

	return {
		"total": temp_factor * light_factor * hum_factor * co2_factor,
		"temp": temp_factor,
		"light": light_factor,
		"humidity": hum_factor,
		"co2": co2_factor,
		"frozen": false,
	}


func get_cell_growth_rate(x: int, y: int) -> Dictionary:
	if not grid.in_bounds(x, y):
		return {"total": 0.0, "temp": 0.0, "light": 0.0, "humidity": 0.0, "co2": 0.0, "frozen": false}
	return compute_crop_growth_factors(grid.idx(x, y))


func _step_crops(dt: float) -> void:
	var day_sec := slot_duration * float(slots.size())
	var total := grid.width * grid.height
	for i in range(total):
		if grid.module_ids[i] != "planter":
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
		var grow_sec := maxf(float(crop.get("growth_days", 1.5)) * day_sec, 10.0)
		var delta_prog := (dt / grow_sec) * float(factors["total"])
		grid.crop_progress[i] = minf(1.0, grid.crop_progress[i] + delta_prog)


func _find_first_module_cell(module_id: String) -> Vector2i:
	for y in range(grid.height):
		for x in range(grid.width):
			if grid.module_ids[grid.idx(x, y)] == module_id:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _find_nearest_module_cell(from_pos: Vector2, target_ids: Array[String]) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1e12
	for y in range(grid.height):
		for x in range(grid.width):
			var mid := grid.module_ids[grid.idx(x, y)]
			if mid in target_ids:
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


func _step_crew(dt: float) -> void:
	var hunger_decay := float(crew_rules.get("hunger_decay_per_sec", 0.42))
	var eat_thresh := float(crew_rules.get("eat_threshold", 48.0))
	var eat_cost := int(crew_rules.get("eat_food_cost", 2))
	var eat_hunger := float(crew_rules.get("eat_hunger_gain", 42.0))
	var eat_warmth := float(crew_rules.get("eat_warmth_gain", 8.0))
	var eat_morale := float(crew_rules.get("eat_morale_gain", 4.0))
	var warm_ok := float(crew_rules.get("warm_comfortable_temp", 14.0))
	var warm_cold := float(crew_rules.get("warm_cold_temp", 6.0))
	var w_gain := float(crew_rules.get("warmth_gain_per_sec", 0.85))
	var w_loss := float(crew_rules.get("warmth_loss_per_sec", 1.15))
	var rest_w_bonus := float(crew_rules.get("rest_pod_warmth_bonus", 1.4))
	var rest_m_bonus := float(crew_rules.get("rest_pod_morale_bonus", 0.55))
	var m_rec := float(crew_rules.get("morale_recovery_per_sec", 0.16))
	var m_cold := float(crew_rules.get("morale_cold_penalty", 0.65))
	var m_hungry := float(crew_rules.get("morale_hungry_penalty", 0.75))
	var repair_rate := float(crew_rules.get("comm_repair_rate_per_sec", 0.22))

	var kitchen_cell := _find_first_module_cell("kitchen_hub")
	var comm_cell := _find_first_module_cell("comm_tower")
	var r := grid.indoor_rect

	for idx_c in range(crew_agents.size()):
		var agent: Dictionary = crew_agents[idx_c]
		if not bool(agent["alive"]):
			continue

		var pos: Vector2 = agent["pos"]
		var cell := grid.world_to_cell(pos)
		var local_temp := avg_indoor_temp
		var local_mod := ""
		if grid.in_bounds(cell.x, cell.y):
			var ci := grid.idx(cell.x, cell.y)
			local_temp = grid.temperature[ci]
			local_mod = grid.module_ids[ci]

		# 1. Update hunger, warmth, morale
		var hunger := clampf(float(agent["hunger"]) - hunger_decay * dt, 0.0, 100.0)
		var warmth := float(agent["warmth"])
		var morale := float(agent["morale"])

		if local_temp >= warm_ok:
			warmth += w_gain * dt
		elif local_temp <= warm_cold:
			var cold_mult := clampf((warm_cold - local_temp) / 12.0 + 0.5, 0.5, 2.6)
			warmth -= w_loss * cold_mult * dt
		else:
			warmth -= w_loss * 0.18 * dt

		var at_rest_pod := (local_mod == "rest_pod")
		if at_rest_pod:
			warmth += rest_w_bonus * power_efficiency * dt
			morale += rest_m_bonus * dt

		if hunger < 25.0:
			morale -= m_hungry * dt
		if warmth < 30.0:
			morale -= m_cold * dt
		if hunger >= 50.0 and warmth >= 50.0 and not is_brownout:
			morale += m_rec * dt

		warmth = clampf(warmth, 0.0, 100.0)
		morale = clampf(morale, 0.0, 100.0)

		# Collapse check
		if hunger <= 0.0 or warmth <= 0.0:
			agent["hunger"] = hunger
			agent["warmth"] = warmth
			agent["morale"] = morale
			agent["alive"] = false
			agent["state"] = "倒下"
			crew_agents[idx_c] = agent
			var cause := "饥饿" if hunger <= 0.0 else "失温"
			toast_message.emit("警告：%s 因%s倒下！" % [String(agent["name"]), cause], true)
			# Morale shock to surviving crew
			for j in range(crew_agents.size()):
				var other: Dictionary = crew_agents[j]
				if bool(other["alive"]):
					other["morale"] = maxf(0.0, float(other["morale"]) - 14.0)
					crew_agents[j] = other
			continue

		# 2. Decide priority duty & target
		var duty := "巡检"
		var desired_cell: Vector2i = agent.get("target_cell", cell)
		var need_eat := hunger <= eat_thresh and food >= eat_cost and kitchen_cell.x >= 0
		var need_warm := warmth <= 45.0

		if need_eat:
			duty = "进食"
			desired_cell = kitchen_cell
		elif need_warm:
			duty = "取暖"
			var warm_spot := _find_nearest_module_cell(pos, ["rest_pod", "heater", "reactor"])
			if warm_spot.x >= 0:
				desired_cell = warm_spot
		else:
			var cid := String(agent["id"])
			var mature_p := _find_mature_planter_cell(pos)
			if (cid == "su_nuan" or cid == "chen_mo") and mature_p.x >= 0:
				duty = "收获"
				desired_cell = mature_p
			elif cid == "ye_qing" and comm_cell.x >= 0 and comm_repair_pct < 100.0:
				duty = "修通讯"
				desired_cell = comm_cell
			elif cid == "lin_han" and comm_cell.x >= 0 and comm_repair_pct < 100.0 and not is_brownout:
				duty = "修通讯"
				desired_cell = comm_cell
			else:
				duty = "巡检"

		var target_pos := grid.cell_to_world_center(desired_cell.x, desired_cell.y)
		var dist := pos.distance_to(target_pos)
		if dist > 6.0:
			var step_len := float(agent["speed"]) * dt
			pos = pos.move_toward(target_pos, step_len)
		else:
			# Perform arrival action
			if duty == "进食" and food >= eat_cost:
				food -= eat_cost
				hunger = minf(100.0, hunger + eat_hunger)
				warmth = minf(100.0, warmth + eat_warmth)
				morale = minf(100.0, morale + eat_morale)
			elif duty == "收获":
				try_harvest(desired_cell.x, desired_cell.y)
			elif duty == "修通讯" and power_efficiency >= 0.5:
				var morale_mult := lerpf(0.45, 1.15, morale / 100.0)
				var role_mult := 1.35 if String(agent["id"]) == "ye_qing" else 0.75
				comm_repair_pct = minf(100.0, comm_repair_pct + repair_rate * morale_mult * role_mult * power_efficiency * dt)
			elif duty == "巡检":
				var wsec := float(agent["wait_sec"]) - dt
				if wsec <= 0.0:
					var seed_val: int = int(total_sim_seconds * 13.0) + idx_c * 37 + day * 11
					var tx: int = r.position.x + 1 + (absi(seed_val * 7 + idx_c * 3) % maxi(r.size.x - 2, 1))
					var ty: int = r.position.y + 1 + (absi(seed_val * 5 + idx_c * 5) % maxi(r.size.y - 2, 1))
					desired_cell = Vector2i(tx, ty)
					agent["wait_sec"] = 1.6 + float(idx_c % 3) * 0.5
				else:
					agent["wait_sec"] = wsec

		agent["pos"] = pos
		agent["target_cell"] = desired_cell
		agent["target"] = grid.cell_to_world_center(desired_cell.x, desired_cell.y)
		agent["hunger"] = hunger
		agent["warmth"] = warmth
		agent["morale"] = morale
		agent["state"] = duty
		crew_agents[idx_c] = agent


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
		if grid.module_ids[i] == "planter":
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
	if comm_repair_pct >= 100.0 and day <= target_days:
		_finish_game("victory", "第 %d 天成功修复极地通讯塔并接通救援信号！幸存队员 %d/4 名，累计收获 %d 次。" % [day, alive_crew_count, total_harvested])
		return
	if day > target_days and comm_repair_pct < 100.0:
		_finish_game("defeat", "第 %d 天期限已至，极地通讯塔仍未修好（进度 %.0f%%）。" % [target_days, comm_repair_pct])
		return


func _finish_game(outcome: String, reason: String) -> void:
	game_outcome = outcome
	outcome_reason = reason
	speed_scale = 0.0
	outcome_changed.emit(game_outcome, outcome_reason)
