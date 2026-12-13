class_name GreenhouseSimulation
extends RefCounted

signal state_changed
signal harvest_happened(cell: Vector2i, crop_name: String, food_gain: int, mat_gain: int)
signal day_changed(new_day: int)
signal toast_message(text: String, is_error: bool)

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

# Telemetry
var avg_indoor_temp: float = 12.0
var min_indoor_temp: float = 12.0
var max_indoor_temp: float = 12.0
var avg_indoor_light: float = 35.0
var active_planters: int = 0
var mature_planters: int = 0
var total_harvested: int = 0
var comm_repair_pct: float = 0.0

# Player crop default
var selected_crop_id: String = "frost_sprout"

# Visual crew patrol agents (foundation for M0-3 needs & M1-4 scheduling)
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

	day = 1
	slot_index = 0
	slot_elapsed = 0.0
	speed_scale = 1.0
	total_sim_seconds = 0.0
	thermal_timer = 0.0
	total_harvested = 0
	comm_repair_pct = 0.0
	if config_loader.crop_order.size() > 0:
		selected_crop_id = config_loader.crop_order[0]

	_init_crew_agents()
	_recompute_power_and_capacity()
	_recompute_light_and_humidity()
	# Warm up initial thermal field a few steps so frame 1 already shows realistic heat distribution
	for _k in range(10):
		_step_thermal(thermal_interval)
	_update_telemetry()
	state_changed.emit()


func _init_crew_agents() -> void:
	crew_agents.clear()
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
			"wait_sec": 0.5 + float(idx_c) * 0.4,
			"speed": 68.0,
			"accent": cdef.get("accent_color", [0.4, 0.8, 1.0]),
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
	speed_scale = clampf(new_speed, 0.0, 2.0)
	state_changed.emit()


func toggle_pause() -> void:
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
	# Immediately re-sow selected crop so the greenhouse loop keeps flowing smoothly
	grid.crop_ids[i] = selected_crop_id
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


func step(delta: float) -> void:
	if speed_scale <= 0.001:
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
			toast_message.emit("进入第 %d 天 · %s" % [day, String(get_current_slot().get("name", "清晨"))], false)

	# 2. Power & battery update
	_recompute_power_and_capacity()
	var prev_eff := power_efficiency
	# Battery energy changes in watt-hours scaled to gameplay speed (1 real sec = 0.35 energy units)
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

	# 3. Thermal field diffusion on fixed interval
	thermal_timer += dt
	while thermal_timer >= thermal_interval:
		thermal_timer -= thermal_interval
		_step_thermal(thermal_interval)

	# 4. Crop growth tick
	_step_crops(dt)

	# 5. Crew patrol motion
	_step_crew(dt)

	_update_telemetry()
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
			if grid.terrain[i] == GreenhouseGrid.TERRAIN_FLOOR:
				grid.light_level[i] = ambient_light
				grid.humidity[i] = 56.0
			else:
				grid.light_level[i] = ambient_light
				grid.humidity[i] = 25.0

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
								grid.humidity[ni] = clampf(grid.humidity[ni] + hum_delta * falloff, 15.0, 95.0)


func _step_thermal(dt: float) -> void:
	var outdoor := get_outdoor_temp()
	var w := grid.width
	var h := grid.height
	var total := w * h

	# Copy current temps to scratch
	for i in range(total):
		grid.temp_scratch[i] = grid.temperature[i]

	# Apply heat sources onto scratch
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
						# Smoothly warm toward source cap (prevents runaway temperatures)
						var add_deg := heat_out * falloff * dt * 0.42
						grid.temp_scratch[ni] += add_deg

	# 4-neighbor diffusion + outdoor cooling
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
		var local_temp := grid.temperature[i]
		var min_t := float(crop.get("min_temp", 4.0))
		if local_temp < min_t:
			if local_temp < 0.0:
				grid.crop_frost_damage[i] = minf(1.0, grid.crop_frost_damage[i] + dt * 0.04)
			continue
		var ideal_min := float(crop.get("ideal_min", 12.0))
		var ideal_max := float(crop.get("ideal_max", 24.0))
		var temp_factor := 1.0
		if local_temp < ideal_min:
			temp_factor = lerpf(0.35, 1.0, clampf((local_temp - min_t) / maxf(ideal_min - min_t, 1.0), 0.0, 1.0))
		elif local_temp > ideal_max:
			temp_factor = lerpf(1.0, 0.45, clampf((local_temp - ideal_max) / 12.0, 0.0, 1.0))

		var min_l := float(crop.get("min_light", 25.0))
		var local_light := grid.light_level[i]
		var light_factor := 0.35
		if local_light >= min_l:
			light_factor = lerpf(0.55, 1.15, clampf((local_light - min_l) / 60.0, 0.0, 1.0))

		var grow_sec := maxf(float(crop.get("growth_days", 1.5)) * day_sec, 10.0)
		var delta_prog := (dt / grow_sec) * temp_factor * light_factor
		grid.crop_progress[i] = minf(1.0, grid.crop_progress[i] + delta_prog)


func _step_crew(dt: float) -> void:
	var r := grid.indoor_rect
	for idx_c in range(crew_agents.size()):
		var agent: Dictionary = crew_agents[idx_c]
		var pos: Vector2 = agent["pos"]
		var target: Vector2 = agent["target"]
		var dist := pos.distance_to(target)
		if dist < 4.0:
			var wsec := float(agent["wait_sec"]) - dt
			if wsec <= 0.0:
				# Pick a gentle indoor patrol destination
				var seed_val: int = int(total_sim_seconds * 13.0) + idx_c * 37 + day * 11
				var tx: int = r.position.x + 1 + (absi(seed_val * 7 + idx_c * 3) % maxi(r.size.x - 2, 1))
				var ty: int = r.position.y + 1 + (absi(seed_val * 5 + idx_c * 5) % maxi(r.size.y - 2, 1))
				agent["target"] = grid.cell_to_world_center(tx, ty)
				agent["wait_sec"] = 1.4 + float(idx_c % 3) * 0.6
			else:
				agent["wait_sec"] = wsec
		else:
			var step_len := float(agent["speed"]) * dt
			agent["pos"] = pos.move_toward(target, step_len)
		crew_agents[idx_c] = agent


func _update_telemetry() -> void:
	var sum_t := 0.0
	var sum_l := 0.0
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
		min_indoor_temp = t_min
		max_indoor_temp = t_max
	active_planters = planters
	mature_planters = mature
