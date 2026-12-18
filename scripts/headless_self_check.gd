extends SceneTree

var _passed: int = 0
var _failed: int = 0
var _main_node: Node = null
var _scene_checked: bool = false


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("[FAIL] %s" % msg)


func _initialize() -> void:
	print("=== tundra-greenhouse headless self-check (M0+M1+M2+M3 suite) ===")
	if FileAccess.file_exists("user://tundra_save.json"):
		DirAccess.remove_absolute("user://tundra_save.json")
	if FileAccess.file_exists("user://tundra_achievements.json"):
		DirAccess.remove_absolute("user://tundra_achievements.json")
	if FileAccess.file_exists(SfxPlayer.SETTINGS_PATH):
		DirAccess.remove_absolute(SfxPlayer.SETTINGS_PATH)
	if FileAccess.file_exists("user://tundra_tutorial.json"):
		DirAccess.remove_absolute("user://tundra_tutorial.json")
	var loader := ConfigLoader.new()
	_assert(loader.load_all(), "ConfigLoader.load_all() succeeds")
	_assert(loader.buildable_ids.size() == 10, "10 buildable modules loaded for M2-2 (got %d)" % loader.buildable_ids.size())
	_assert(loader.crops.size() >= 12, "At least 12 crops loaded for M2-1 (got %d)" % loader.crops.size())
	_assert(loader.crew_defs.size() == 4, "4 crew defs loaded")
	_assert(loader.event_order.size() >= 3, "At least 3 hazard events loaded for M1-5 (got %d)" % loader.event_order.size())

	var sim := GreenhouseSimulation.new()
	sim.setup(loader)
	_assert(sim.grid.width == 22 and sim.grid.height == 14, "Grid size is 22x14")
	_assert(sim.grid.terrain.size() == 22 * 14, "Flat terrain array matches grid cells")
	_assert(sim.grid.module_ids[sim.grid.idx(4, 6)] == "reactor", "Fixed reactor placed at (4,6)")
	_assert(sim.grid.module_ids[sim.grid.idx(17, 6)] == "comm_tower", "Fixed comm_tower placed at (17,6)")
	_assert(sim.active_planters == 3, "3 starter planters active")

	# 1. Build & Demolish validation & exact block reasons (M0-1 / M0-4)
	var oob_chk := sim.grid.can_build(-1, 0, "planter", sim.materials)
	_assert(not bool(oob_chk.get("ok", false)) and String(oob_chk.get("reason", "")).contains("边界"), "Out-of-bounds build rejected with reason")
	var out_res := sim.try_build(0, 0, "planter")
	_assert(not bool(out_res.get("ok", false)) and String(out_res.get("reason", "")).contains("保温舱"), "Reject building on outdoor snow with reason")
	var mat_before := sim.materials
	var ok_build := sim.try_build(12, 8, "heater")
	_assert(bool(ok_build.get("ok", false)), "Allow building heater inside greenhouse")
	_assert(sim.materials == mat_before - 35, "Building heater deducts 35 materials")
	var dup_build := sim.try_build(12, 8, "planter")
	_assert(not bool(dup_build.get("ok", false)) and String(dup_build.get("reason", "")).contains("占用"), "Reject building on occupied tile with reason")
	var poor_chk := sim.grid.can_build(13, 8, "rest_pod", 10)
	_assert(not bool(poor_chk.get("ok", false)) and String(poor_chk.get("reason", "")).contains("建材不足"), "Insufficient materials build rejected with reason")
	var empty_demo := sim.grid.can_demolish(13, 8)
	_assert(not bool(empty_demo.get("ok", false)) and String(empty_demo.get("reason", "")).contains("没有可拆除"), "Demolishing empty tile rejected with reason")
	var fixed_demo := sim.try_demolish(4, 6)
	_assert(not bool(fixed_demo.get("ok", false)) and String(fixed_demo.get("reason", "")).contains("固定设施"), "Reject demolishing fixed reactor with reason")
	var ok_demo := sim.try_demolish(12, 8)
	_assert(bool(ok_demo.get("ok", false)), "Allow demolishing built heater")
	_assert(sim.materials == mat_before - 35 + int(round(35.0 * 0.75)), "Demolish refunds 75% materials")
	var summary := sim.grid.get_cell_summary(4, 6)
	_assert(String(summary.get("module_id", "")) == "reactor" and bool(summary.get("fixed", false)), "get_cell_summary reports fixed reactor details")

	# 2. Time progression & pause/speed (M0-2)
	sim.set_speed(0.0)
	var t0 := sim.total_sim_seconds
	sim.step(5.0)
	_assert(absf(sim.total_sim_seconds - t0) < 0.0001, "Pause freezes simulation time")
	sim.set_speed(2.0)
	sim.step(10.0)
	_assert(absf(sim.total_sim_seconds - 20.0) < 0.01, "2x speed advances 20 sim seconds for 10 real seconds")
	_assert(sim.slot_index == 1, "Advancing 20s crosses first 18s slot into slot 1")
	for _k in range(12):
		sim.step(3.0)
	_assert(sim.day >= 2, "Advancing >= 72 sim seconds wraps to Day 2 (day=%d)" % sim.day)

	# 3. Power, Battery & Brownout recovery (M0-2)
	sim.reset()
	var base_use := sim.power_use
	_assert(sim.power_gen >= 40.0 and base_use > 0.0, "Reactor generates power and station consumes power")
	for hx in [12, 13, 14, 15]:
		sim.try_build(hx, 9, "heater")
	_assert(sim.net_power < 0.0, "Adding 4 heaters creates power deficit (net=%.1f)" % sim.net_power)
	var bat_start := sim.battery_charge
	sim.step(4.0)
	_assert(sim.battery_charge < bat_start, "Power deficit drains battery charge")
	sim.battery_charge = 0.0
	sim.step(1.0)
	_assert(sim.is_brownout and sim.power_efficiency < 1.0, "Empty battery under deficit triggers brownout and reduced efficiency")
	for hx in [12, 13, 14, 15]:
		sim.try_demolish(hx, 9)
	sim.step(2.0)
	_assert(not sim.is_brownout and sim.power_efficiency >= 0.99, "Removing excess load clears brownout and restores efficiency")

	# 4. Thermal, Light & Humidity fields (M0-2 / M0-4)
	sim.reset()
	for _s in range(24):
		sim.step(0.5)
	var near_heater := sim.grid.temperature[sim.grid.idx(8, 6)]
	var far_corner := sim.grid.temperature[sim.grid.idx(18, 11)]
	var snow_temp := sim.grid.temperature[sim.grid.idx(0, 0)]
	_assert(near_heater > far_corner + 2.0, "Heater tile (%.1fC) is warmer than far corner (%.1fC)" % [near_heater, far_corner])
	_assert(far_corner > snow_temp + 10.0, "Indoor greenhouse (%.1fC) is warmer than snowfield (%.1fC)" % [far_corner, snow_temp])
	var dark_cell := Vector2i(14, 9)
	var light_before := sim.grid.light_level[sim.grid.idx(dark_cell.x, dark_cell.y)]
	sim.try_build(dark_cell.x, dark_cell.y, "grow_lamp")
	var light_after := sim.grid.light_level[sim.grid.idx(dark_cell.x, dark_cell.y)]
	_assert(light_after > light_before + 30.0, "Grow lamp raises local light level (%.1f -> %.1f)" % [light_before, light_after])
	var hum_cell := Vector2i(12, 9)
	var hum_before := sim.grid.humidity[sim.grid.idx(hum_cell.x, hum_cell.y)]
	sim.try_build(hum_cell.x, hum_cell.y, "dehumidifier")
	for _dh in range(8):
		sim.step(0.5)
	var hum_after := sim.grid.humidity[sim.grid.idx(hum_cell.x, hum_cell.y)]
	_assert(hum_after < hum_before - 3.0, "Dehumidifier lowers local humidity (%.1f -> %.1f)" % [hum_before, hum_after])

	# 4D Microclimate CO2 dynamics & 4-factor crop growth coupling (M1-1)
	var co2_cell := Vector2i(10, 6)
	var co2_i := sim.grid.idx(co2_cell.x, co2_cell.y)
	sim.grid.co2_level[co2_i] = 850.0
	var gf_rich := sim.get_cell_growth_rate(co2_cell.x, co2_cell.y)
	sim.grid.co2_level[co2_i] = 240.0
	var gf_poor := sim.get_cell_growth_rate(co2_cell.x, co2_cell.y)
	_assert(float(gf_rich["co2"]) > float(gf_poor["co2"]) + 0.35, "CO2 level directly impacts crop growth factor (rich=%.2f vs poor=%.2f)" % [float(gf_rich["co2"]), float(gf_poor["co2"])])
	sim.grid.humidity[co2_i] = 55.0
	var gf_hum_ok := sim.get_cell_growth_rate(co2_cell.x, co2_cell.y)
	sim.grid.humidity[co2_i] = 94.0
	var gf_hum_wet := sim.get_cell_growth_rate(co2_cell.x, co2_cell.y)
	_assert(float(gf_hum_ok["humidity"]) > float(gf_hum_wet["humidity"]) + 0.25, "Excess humidity penalizes crop growth factor (ok=%.2f vs wet=%.2f)" % [float(gf_hum_ok["humidity"]), float(gf_hum_wet["humidity"])])
	# Verify crew breathing raises CO2 locally
	var crew_c := sim.grid.world_to_cell(sim.crew_agents[0]["pos"])
	var ci_b := sim.grid.idx(crew_c.x, crew_c.y)
	sim.grid.co2_level[ci_b] = 420.0
	sim._step_co2(1.0)
	_assert(sim.grid.co2_level[ci_b] > 430.0, "Crew breathing raises local CO2 (%.1f ppm)" % sim.grid.co2_level[ci_b])

	# Per-tile crop switching & 6-crop data-driven bonuses (M1-2)
	var orig_p_crop := sim.grid.crop_ids[co2_i]
	var cyc_res := sim.cycle_planter_crop(10, 6)
	_assert(bool(cyc_res.get("ok", false)) and String(cyc_res.get("crop_id", "")) != orig_p_crop, "cycle_planter_crop switches crop on a single planter tile")
	_assert(sim.set_planter_crop(10, 6, "aurora_pepper"), "set_planter_crop supports new M1-2 crop aurora_pepper")
	var ag_w: Dictionary = sim.crew_agents[0]
	ag_w["warmth"] = 60.0
	ag_w["morale"] = 60.0
	sim.crew_agents[0] = ag_w
	sim.grid.crop_progress[sim.grid.idx(10, 6)] = 1.0
	var ap_res := sim.try_harvest(10, 6)
	_assert(bool(ap_res.get("ok", false)) and float(sim.crew_agents[0]["warmth"]) > 64.0 and float(sim.crew_agents[0]["morale"]) > 64.0, "Aurora pepper harvest boosts crew warmth and morale")

	# 5. Crop growth, variety switching & harvest loop (M0-2)
	sim.reset()
	var c0 := sim.selected_crop_id
	var c1 := sim.cycle_selected_crop()
	_assert(c1 != c0, "cycle_selected_crop switches crop variety (%s -> %s)" % [c0, c1])
	var planter_i := sim.grid.idx(10, 6)
	var p_start := sim.grid.crop_progress[planter_i]
	for _g0 in range(8):
		sim.step(0.5)
	_assert(sim.grid.crop_progress[planter_i] > p_start, "Crop progresses under heat & light")
	for _g in range(180):
		sim.step(0.5)
		if sim.total_harvested > 0 or sim.grid.crop_progress[planter_i] >= 1.0:
			break
	_assert(sim.total_harvested > 0 or sim.grid.crop_progress[planter_i] >= 1.0, "Starter planter reaches maturity or is harvested by crew")
	# Frost berry harvest morale boost + food gain + auto re-sow
	_assert(sim.set_planter_crop(10, 6, "frost_berry"), "set_planter_crop sets frost_berry")
	var ag_m: Dictionary = sim.crew_agents[0]
	ag_m["morale"] = 70.0
	sim.crew_agents[0] = ag_m
	sim.grid.crop_progress[planter_i] = 1.0
	var food_before := sim.food
	var hres := sim.try_harvest(10, 6)
	_assert(bool(hres.get("ok", false)), "Harvesting mature planter succeeds")
	_assert(sim.food > food_before, "Harvest adds food (%d -> %d)" % [food_before, sim.food])
	_assert(float(sim.crew_agents[0]["morale"]) > 70.0, "Frost berry harvest boosts crew morale")
	_assert(sim.grid.crop_progress[planter_i] < 0.05, "Harvested planter automatically re-sows")

	# Freezing stalls crop growth
	var cold_cell := Vector2i(18, 2)
	sim.try_build(cold_cell.x, cold_cell.y, "planter")
	var ci := sim.grid.idx(cold_cell.x, cold_cell.y)
	sim.grid.temperature[ci] = -5.0
	sim._step_crops(5.0)
	_assert(sim.grid.crop_progress[ci] == 0.0 and sim.grid.crop_frost_damage[ci] > 0.0, "Sub-zero cell stalls crop growth and accrues frost damage")

	# 6. Crew needs, rest pod, collapse & comm repair (M0-3 + M1-6 anti-double-deduction)
	sim.reset()
	_assert(sim.alive_crew_count == 4 and sim.game_outcome == "playing", "4 crew start alive in playing state")
	var ag0: Dictionary = sim.crew_agents[0]
	ag0["hunger"] = 30.0
	ag0["warmth"] = 55.0
	ag0["pos"] = sim.grid.cell_to_world_center(4, 4)
	sim.crew_agents[0] = ag0
	var f_pre := sim.food
	var hm_pre := sim.hot_meals
	sim.step(0.5)
	_assert(sim.hot_meals == hm_pre - 1 and sim.food == f_pre and float(sim.crew_agents[0]["hunger"]) > 70.0 and float(sim.crew_agents[0]["warmth"]) > 68.0, "Eating hot meal deducts ONLY hot_meals (no double food deduction) and strongly restores hunger & warmth")

	# Raw food consumption when hot_meals == 0
	sim.hot_meals = 0
	var ag0_raw: Dictionary = sim.crew_agents[0]
	ag0_raw["hunger"] = 30.0
	ag0_raw["warmth"] = 55.0
	ag0_raw["pos"] = sim.grid.cell_to_world_center(4, 4)
	sim.crew_agents[0] = ag0_raw
	var f_pre_raw := sim.food
	sim.step(0.5)
	_assert(sim.food == f_pre_raw - 2 and float(sim.crew_agents[0]["hunger"]) > 55.0, "Hungry crew eats raw fresh food when no hot meals exist and deducts 2 food")

	# Rest pod warmth & morale recovery
	var ag1: Dictionary = sim.crew_agents[1]
	ag1["warmth"] = 50.0
	ag1["morale"] = 60.0
	ag1["pos"] = sim.grid.cell_to_world_center(15, 3) # starter rest_pod
	sim.crew_agents[1] = ag1
	sim.step(1.0)
	_assert(float(sim.crew_agents[1]["warmth"]) > 50.5 and float(sim.crew_agents[1]["morale"]) > 60.2, "Rest pod restores crew warmth and morale")

	# Verify comm tower repair advances over time
	var comm_pre := sim.comm_repair_pct
	for _r in range(30):
		sim.step(0.5)
	_assert(sim.comm_repair_pct > comm_pre, "Crew repairs comm tower (%.2f%% -> %.2f%%)" % [comm_pre, sim.comm_repair_pct])

	# 7. Win/Loss outcomes (M0-3)
	sim.comm_repair_pct = 100.0
	sim.step(0.1)
	_assert(sim.game_outcome == "victory", "Reaching 100% comm repair triggers victory")
	sim.reset()
	_assert(sim.game_outcome == "playing" and sim.alive_crew_count == 4, "Reset clears outcome back to playing")

	for k in range(sim.crew_agents.size()):
		var ag: Dictionary = sim.crew_agents[k]
		ag["alive"] = false
		sim.crew_agents[k] = ag
	sim.step(0.1)
	_assert(sim.game_outcome == "defeat", "All crew collapsed triggers defeat")

	sim.reset()
	for k in range(sim.crew_agents.size()):
		var ag: Dictionary = sim.crew_agents[k]
		ag["morale"] = 0.0
		ag["hunger"] = 10.0
		ag["warmth"] = 10.0
		sim.crew_agents[k] = ag
	sim.step(0.1)
	_assert(sim.game_outcome == "defeat", "Morale collapse triggers defeat")

	sim.reset()
	sim.day = 31
	sim.comm_repair_pct = 45.0
	sim.step(0.1)
	_assert(sim.game_outcome == "defeat", "Passing Day 30 with incomplete comm triggers defeat")

	# 7B. M1-3: All 6 buildable modules independent coupling, wear, fault state, toggle & repair
	sim.reset()
	# (a) Natural wear reduces durability and triggers fault at 0%
	var heater_i := sim.grid.idx(8, 6)
	var dur_start := sim.grid.module_durability[heater_i]
	sim.step(4.0)
	_assert(sim.grid.module_durability[heater_i] < dur_start - 0.1, "Operational heater wears down over time (%.1f -> %.1f)" % [dur_start, sim.grid.module_durability[heater_i]])
	# Heater toggle off & fault cut power & heat
	var p_use_before := sim.power_use
	var tog_off := sim.toggle_module_enabled(8, 6)
	_assert(bool(tog_off.get("ok", false)) and not bool(tog_off.get("enabled", true)), "Heater can be toggled off")
	_assert(absf(sim.power_use - (p_use_before - 8.0)) < 0.01, "Toggling heater off saves 8W power")
	var tog_on := sim.toggle_module_enabled(8, 6)
	_assert(bool(tog_on.get("ok", false)) and bool(tog_on.get("enabled", false)), "Heater can be re-enabled")
	var fault_h := sim.trigger_module_fault(8, 6)
	_assert(bool(fault_h.get("ok", false)) and sim.faulted_module_count == 1 and sim.grid.module_faulted[heater_i] == 1, "Heater fault sets faulted state and increments fault counter")
	var mat_pre_rep := sim.materials
	var rep_h := sim.try_repair_module(8, 6, false)
	_assert(bool(rep_h.get("ok", false)) and sim.grid.module_faulted[heater_i] == 0 and sim.grid.module_durability[heater_i] >= 99.9, "Manual repair clears heater fault and restores 100% durability")
	_assert(sim.materials == mat_pre_rep - 7, "Manual repair deducts heater maint_cost (7 materials)")

	# (b) Grow lamp fault drops local light, repair restores it
	var lamp_i := sim.grid.idx(10, 5)
	var light_ok := sim.grid.light_level[lamp_i]
	sim.trigger_module_fault(10, 5)
	var light_fault := sim.grid.light_level[lamp_i]
	_assert(light_fault < light_ok - 25.0, "Faulted grow_lamp drops local light (%.1f -> %.1f)" % [light_ok, light_fault])
	sim.try_repair_module(10, 5, false)
	_assert(sim.grid.light_level[lamp_i] > light_fault + 25.0, "Repairing grow_lamp restores local light")

	# (c) Battery fault drops battery_capacity by 80Wh, repair restores it
	var cap_ok := sim.battery_capacity
	sim.trigger_module_fault(5, 9) # starter battery
	_assert(absf(sim.battery_capacity - (cap_ok - 80.0)) < 0.1, "Faulted battery reduces station battery_capacity by 80Wh (%.0f -> %.0f)" % [cap_ok, sim.battery_capacity])
	sim.try_repair_module(5, 9, false)
	_assert(absf(sim.battery_capacity - cap_ok) < 0.1, "Repairing battery restores 80Wh capacity")

	# (d) Dehumidifier recovers water when operational, leaks humidity & stops recovery when faulted
	sim.try_build(13, 8, "dehumidifier")
	sim.water = 50.0
	var dh_i := sim.grid.idx(13, 8)
	sim.grid.humidity[dh_i] = 75.0
	sim._step_humidity(2.0)
	_assert(sim.water > 50.5, "Operational dehumidifier recovers condensate water (50.0 -> %.2f)" % sim.water)
	var w_pre_fault := sim.water
	sim.trigger_module_fault(13, 8)
	var h_pre_leak := sim.grid.humidity[dh_i]
	sim._step_humidity(2.0)
	_assert(absf(sim.water - w_pre_fault) < 0.01 and sim.grid.humidity[dh_i] > h_pre_leak + 1.0, "Faulted dehumidifier stops water recovery and leaks moisture (%.1f -> %.1f)" % [h_pre_leak, sim.grid.humidity[dh_i]])
	sim.try_repair_module(13, 8, false)

	# (e) Planter consumes water while growing; fault stops crop growth
	var w_crop_pre := sim.water
	sim._step_crops(4.0)
	_assert(sim.water < w_crop_pre, "Growing planters consume station water (%.2f -> %.2f)" % [w_crop_pre, sim.water])
	sim.trigger_module_fault(10, 6)
	var gf_faulted := sim.get_cell_growth_rate(10, 6)
	_assert(bool(gf_faulted.get("faulted", false)) and float(gf_faulted.get("total", 1.0)) == 0.0, "Faulted planter halts crop growth")
	sim.try_repair_module(10, 6, false)

	# (f) Faulted rest_pod stops providing rest bonus
	sim.trigger_module_fault(15, 3) # starter rest_pod
	var ag_rp: Dictionary = sim.crew_agents[1]
	ag_rp["pos"] = sim.grid.cell_to_world_center(15, 3)
	ag_rp["warmth"] = 50.0
	ag_rp["morale"] = 50.0
	sim.grid.temperature[sim.grid.idx(15, 3)] = 10.0 # cool indoor cell
	sim.crew_agents[1] = ag_rp
	sim.step(1.0)
	_assert(float(sim.crew_agents[1]["warmth"]) < 50.1, "Faulted rest_pod provides no warmth recovery bonus")
	sim.try_repair_module(15, 3, false)

	# 7C. M1-4: 4-crew shift schedule, real grid pathfinding & task execution
	sim.reset()
	_assert(sim.crew_schedules.size() == 4, "4 crew shift schedules initialized")
	var orig_s := sim.get_crew_schedule(0, 0)
	var cyc_s := sim.cycle_crew_schedule(0, 0)
	_assert(cyc_s != orig_s, "cycle_crew_schedule updates crew slot duty (%s -> %s)" % [orig_s, cyc_s])
	sim.apply_schedule_preset("emergency_repair")
	_assert(sim.get_crew_schedule(0, 0) == "repair" and sim.get_crew_schedule(3, 0) == "repair", "emergency_repair preset assigns crew to repair")
	sim.apply_schedule_preset("balanced")

	# Pathfinding returns valid indoor path
	var path := sim.grid.find_path(Vector2i(5, 6), Vector2i(16, 6))
	_assert(path.size() >= 10 and path[path.size() - 1] == Vector2i(16, 6), "Grid pathfinder computes valid multi-step path across greenhouse (len=%d)" % path.size())

	# Cook duty produces hot_meals at kitchen_hub
	var meals_pre := sim.hot_meals
	var cooked_pre := sim.total_cooked_batches
	sim.set_crew_schedule(2, 0, "cook") # Chen Mo at dawn
	for _ck in range(30):
		sim.step(0.5)
		if sim.total_cooked_batches > cooked_pre:
			break
	_assert(sim.total_cooked_batches > cooked_pre and sim.hot_meals > meals_pre, "Cook-scheduled crew pathfinds to kitchen and cooks hot meals (%d -> %d)" % [meals_pre, sim.hot_meals])

	# Farm duty tends planter and boosts growth factor
	sim.set_crew_schedule(1, 0, "farm")
	var tend_detected := false
	for _fm in range(24):
		sim.step(0.5)
		for pc in [Vector2i(9, 5), Vector2i(11, 5), Vector2i(10, 6)]:
			if sim.grid.planter_tended_timer[sim.grid.idx(pc.x, pc.y)] > 0.0:
				tend_detected = true
				break
		if tend_detected:
			break
	_assert(tend_detected, "Farm-scheduled crew pathfinds to planter and applies tending boost")

	# Repair duty pathfinds to faulted module and automatically repairs it
	sim.reset()
	sim.set_crew_schedule(0, 0, "repair") # Lin Han
	sim.trigger_module_fault(8, 6) # heater
	var rep_pre := sim.total_repairs
	for _rp in range(40):
		sim.step(0.5)
		if sim.grid.module_faulted[sim.grid.idx(8, 6)] == 0:
			break
	_assert(sim.grid.module_faulted[sim.grid.idx(8, 6)] == 0 and sim.total_repairs > rep_pre, "Repair-scheduled crew pathfinds to faulted heater and restores it")

	# 7D. M1-5: Periodic hazard forecast, trigger & emergency mitigation (polar_storm / power_overload / equipment_surge)
	sim.reset()
	_assert(sim.event_state == "calm", "Simulation starts in calm event state")
	var saw_forecast := false
	var saw_active := false
	for _evk in range(130):
		sim.step(0.5)
		if sim.event_state == "forecast":
			saw_forecast = true
		if sim.event_state == "active":
			saw_active = true
			break
	_assert(saw_forecast and saw_active, "Periodic hazard cycle naturally forecasts and then triggers an active event")

	# Polar storm outdoor drop + wall leak surge + emergency response
	sim.reset()
	var base_out_t := sim.get_outdoor_temp()
	sim.trigger_event_now("polar_storm")
	var storm_out_t := sim.get_outdoor_temp()
	var storm_leak_pre := sim.get_event_wall_leak_mult()
	_assert(storm_out_t <= base_out_t - 10.0 and storm_leak_pre > 1.4, "Polar storm drops outdoor temp (%.1f -> %.1f) and raises wall leak (%.2fx)" % [base_out_t, storm_out_t, storm_leak_pre])
	var mat_ev0 := sim.materials
	var dur_ev0 := sim.event_timer
	var resp_storm := sim.try_emergency_response()
	_assert(bool(resp_storm.get("ok", false)) and sim.event_mitigated and sim.materials == mat_ev0 - 10, "Storm emergency response deducts 10 materials and marks mitigated")
	_assert(sim.get_event_wall_leak_mult() < storm_leak_pre - 0.25 and sim.event_timer < dur_ev0, "Storm mitigation cuts wall heat-loss penalty and trims duration")

	# Power overload lowers power_gen & raises power_use; emergency stabilizes & adds battery
	sim.reset()
	var gen_norm := sim.power_gen
	var use_norm := sim.power_use
	sim.trigger_event_now("power_overload")
	_assert(sim.power_gen < gen_norm - 5.0 and sim.power_use > use_norm + 3.0, "Power overload reduces generation (%.0f->%.0fW) and surges load (%.0f->%.0fW)" % [gen_norm, sim.power_gen, use_norm, sim.power_use])
	var bat_pre_ov := sim.battery_charge
	var resp_ov := sim.try_emergency_response()
	_assert(bool(resp_ov.get("ok", false)) and sim.battery_charge > bat_pre_ov + 5.0, "Power overload emergency stabilizes grid and recovers battery reserve")

	# Equipment surge triggers fault; emergency repairs all faulted modules
	sim.reset()
	sim.trigger_event_now("equipment_surge")
	_assert(sim.faulted_module_count >= 1 and sim.get_event_wear_mult() > 2.0, "Equipment surge faults a module on onset and increases wear mult")
	var resp_eq := sim.try_emergency_response()
	_assert(bool(resp_eq.get("ok", false)) and sim.faulted_module_count == 0 and int(resp_eq.get("repaired", 0)) >= 1, "Equipment surge emergency overhaul clears faulted modules immediately")

	# Pre-mitigation during forecast suppresses onset fault
	sim.reset()
	sim.trigger_event_forecast("equipment_surge", 2.0)
	var prep_res := sim.try_emergency_response()
	_assert(bool(prep_res.get("ok", false)) and sim.event_mitigated, "Pre-mitigation during forecast succeeds")
	for _pf in range(8):
		sim.step(0.5)
	_assert(sim.event_state == "active" and sim.faulted_module_count == 0, "Pre-mitigated equipment surge triggers with zero onset faults")

	# 7E. M1-6: Fresh produce shelf life, cold-storage slowdown & FEFO hot meal cooking
	sim.reset()
	var lots_pre := sim.fresh_lots.size()
	sim.grid.crop_progress[sim.grid.idx(10, 6)] = 1.0
	sim.try_harvest(10, 6)
	_assert(sim.fresh_lots.size() == lots_pre + 1, "Harvesting appends a fresh produce lot with shelf life")
	# Warm vs cold storage spoilage rate comparison
	var warm_mult := sim.compute_spoil_rate_mult(22.0)
	var cold_mult := sim.compute_spoil_rate_mult(0.0)
	_assert(cold_mult <= 0.30 and warm_mult > cold_mult * 3.5, "Cold storage dramatically slows spoilage (0C=%.2fx vs 22C=%.2fx)" % [cold_mult, warm_mult])
	var kc := sim._find_first_module_cell("kitchen_hub")
	sim.grid.temperature[sim.grid.idx(kc.x, kc.y)] = 14.0
	var sp_warm_before := sim.spoil_rate_mult
	var cold_tog := sim.toggle_cold_storage()
	_assert(bool(cold_tog.get("ok", false)) and sim.cold_storage_enabled and sim.spoil_rate_mult < sp_warm_before * 0.65, "Toggling cold storage drops effective storage temp and cuts spoil_rate_mult (%.2f -> %.2f)" % [sp_warm_before, sim.spoil_rate_mult])
	sim.toggle_cold_storage()
	# Spoilage expiration removes rotten lot and tracks total_spoiled_food
	sim.fresh_lots.append({"crop_id": "frost_berry", "name": "霜莓", "amount": 5, "freshness": 1.0, "shelf_life_days": 1.0})
	sim._sync_food_from_lots()
	var food_with_rot := sim.food
	sim._step_food_spoilage(12.0)
	_assert(sim.total_spoiled_food >= 5 and sim.food <= food_with_rot - 5, "Expired fresh lot spoils accurately and updates inventory (spoiled=%d)" % sim.total_spoiled_food)
	# Manual cooking uses FEFO & deducts 2 fresh -> +1 hot meal with zero double deduction
	sim.reset()
	sim.fresh_lots.append({"crop_id": "frost_berry", "name": "霜莓", "amount": 2, "freshness": 18.0, "shelf_life_days": 1.8})
	sim._sync_food_from_lots()
	var f_cook_pre := sim.food
	var hm_cook_pre := sim.hot_meals
	var ck_res := sim.try_cook_hot_meal(false)
	_assert(bool(ck_res.get("ok", false)) and sim.food == f_cook_pre - 2 and sim.hot_meals == hm_cook_pre + 1 and sim.min_freshness_pct > 90.0, "Cooking consumes 2 lowest-freshness FEFO produce and produces +1 hot meal")

	# 7F. M1-7: Nighttime plunge, window/airlock boundary heat loss & heater-battery peak synergy
	sim.reset()
	sim.slot_index = 1 # day
	sim.slot_elapsed = 9.0
	var t_day_out := sim.get_outdoor_temp()
	sim.slot_index = 3 # night peak
	sim.slot_elapsed = 9.0
	var t_night_out := sim.get_outdoor_temp()
	_assert(t_night_out <= t_day_out - 22.0 and t_night_out <= -40.0, "Deep night outdoor temp plunges sharply vs day (day=%.1fC, night=%.1fC)" % [t_day_out, t_night_out])
	var exp_airlock := sim.grid.get_boundary_exposure(3, 6) # adjacent to (2,6) airlock
	var exp_window := sim.grid.get_boundary_exposure(7, 2) # adjacent to (7,1) window
	var exp_center := sim.grid.get_boundary_exposure(10, 6) # interior floor
	_assert(bool(exp_airlock["touches_airlock"]) and float(exp_airlock["leak_mult"]) >= 2.5, "Airlock-adjacent tile has high boundary leak multiplier (%.2fx)" % float(exp_airlock["leak_mult"]))
	_assert(bool(exp_window["touches_window"]) and float(exp_window["leak_mult"]) >= 2.0, "Window-adjacent tile has elevated boundary leak multiplier (%.2fx)" % float(exp_window["leak_mult"]))
	_assert(float(exp_center["leak_mult"]) == 1.0, "Interior floor tile has baseline 1.0x leak multiplier")
	# Thermal cooling comparison: airlock-edge tile cools faster than interior tile without heater
	sim.grid.temperature[sim.grid.idx(18, 6)] = 16.0 # adjacent to (19,6) airlock
	sim.grid.temperature[sim.grid.idx(13, 6)] = 16.0 # interior far from wall
	for _thn in range(16):
		sim._step_thermal(0.25)
	_assert(sim.grid.temperature[sim.grid.idx(18, 6)] < sim.grid.temperature[sim.grid.idx(13, 6)] - 1.0, "Airlock boundary tile loses heat noticeably faster at night (edge=%.1fC vs center=%.1fC)" % [sim.grid.temperature[sim.grid.idx(18, 6)], sim.grid.temperature[sim.grid.idx(13, 6)]])

	# Heater + Battery peak synergy: auto-boost activates at peak night, discharges battery under heavy heater load, holds higher indoor temp than eco
	sim.reset()
	sim.try_build(12, 6, "heater")
	sim.try_build(14, 6, "heater")
	sim.try_build(16, 6, "heater")
	sim.battery_charge = sim.battery_capacity
	sim.slot_index = 3
	sim.slot_elapsed = 9.0
	sim.set_peak_heating_mode("eco")
	var pwr_eco := sim.power_use
	for _ec in range(20):
		sim.step(0.5)
	var avg_t_eco := sim.avg_indoor_temp
	sim.reset()
	sim.try_build(12, 6, "heater")
	sim.try_build(14, 6, "heater")
	sim.try_build(16, 6, "heater")
	sim.battery_charge = sim.battery_capacity
	sim.slot_index = 3
	sim.slot_elapsed = 9.0
	sim.set_peak_heating_mode("auto")
	_assert(sim.is_peak_heating_active and sim.power_use > pwr_eco + 8.0, "Night cold auto-activates peak heating synergy and boosts heater draw (eco=%.1fW -> peak=%.1fW)" % [pwr_eco, sim.power_use])
	var bat_peak_pre := sim.battery_charge
	for _pk in range(20):
		sim.step(0.5)
	_assert(sim.battery_charge < bat_peak_pre - 2.0 and sim.avg_indoor_temp > avg_t_eco + 0.8, "Heater-battery synergy discharges reserve during night peak and keeps greenhouse warmer (eco=%.1fC vs peak=%.1fC)" % [avg_t_eco, sim.avg_indoor_temp])

	# 7G. M2-1: >=12 crops across 4 roles, every crop plantable/harvestable with distinct yields & effects
	sim.reset()
	_assert(loader.crops.size() >= 12, "M2-1 crops expanded to >=12 (got %d)" % loader.crops.size())
	var role_counts := {"staple": 0, "root": 0, "fruit_veg": 0, "medicinal": 0}
	var all_have_sprites := true
	for cid_k in loader.crop_order:
		var cdef: Dictionary = loader.get_crop(cid_k)
		var role_k := String(cdef.get("category", ""))
		if role_counts.has(role_k):
			role_counts[role_k] = int(role_counts[role_k]) + 1
		for sp_k in cdef.get("sprites", []):
			if not ResourceLoader.exists(String(sp_k)):
				all_have_sprites = false
	_assert(int(role_counts["staple"]) >= 3 and int(role_counts["root"]) >= 3 and int(role_counts["fruit_veg"]) >= 4 and int(role_counts["medicinal"]) >= 3, "M2-1 covers staple/root/fruit_veg/medicinal roles (%s)" % str(role_counts))
	_assert(all_have_sprites, "All crop sprites resolve to real bundled Kenney assets")
	var planted_count := 0
	var distinct_food := {}
	var distinct_mat := {}
	var fx_ok := true
	for cid_k in loader.crop_order:
		sim.reset()
		sim.materials = 500
		sim.set_planter_crop(10, 6, cid_k)
		sim.grid.crop_progress[sim.grid.idx(10, 6)] = 1.0
		var ag_k: Dictionary = sim.crew_agents[0]
		ag_k["hunger"] = 20.0
		ag_k["warmth"] = 20.0
		ag_k["morale"] = 20.0
		sim.crew_agents[0] = ag_k
		var pre_f := sim.food
		var pre_w := sim.water
		var pre_hm := sim.hot_meals
		var pre_mat := sim.materials
		var h_k := sim.try_harvest(10, 6)
		if bool(h_k.get("ok", false)):
			planted_count += 1
		var cdef2: Dictionary = loader.get_crop(cid_k)
		if sim.food - pre_f != int(cdef2.get("yield_food", -1)) or sim.materials - pre_mat != int(cdef2.get("yield_materials", -1)):
			fx_ok = false
		distinct_food[int(cdef2.get("yield_food", 0))] = true
		distinct_mat[int(cdef2.get("yield_materials", 0))] = true
		if float(cdef2.get("water_bonus", 0.0)) > 0.0 and sim.water <= pre_w:
			fx_ok = false
		if int(cdef2.get("hot_meal_bonus", 0)) > 0 and sim.hot_meals != pre_hm + int(cdef2.get("hot_meal_bonus", 0)):
			fx_ok = false
		if float(cdef2.get("hunger_bonus", 0.0)) > 0.0 and float(sim.crew_agents[0]["hunger"]) <= 20.0:
			fx_ok = false
	_assert(planted_count == loader.crop_order.size(), "All %d crops can be planted and harvested (ok=%d)" % [loader.crop_order.size(), planted_count])
	_assert(fx_ok and distinct_food.size() >= 4 and distinct_mat.size() >= 4, "Crops have differentiated yields/effects (food=%s, mat=%s)" % [str(distinct_food.keys()), str(distinct_mat.keys())])
	sim.reset()
	sim.materials = 500
	sim.set_planter_crop(10, 6, "permafrost_beet")
	var beet_def: Dictionary = loader.get_crop("permafrost_beet")
	_assert(float(beet_def.get("min_temp", 99.0)) < 0.0, "Permafrost beet tolerates sub-zero (-1C) root zone")
	var ag_w0: Dictionary = sim.crew_agents[0]
	ag_w0["warmth"] = 40.0
	ag_w0["hunger"] = 40.0
	sim.crew_agents[0] = ag_w0
	sim.grid.crop_progress[sim.grid.idx(10, 6)] = 1.0
	sim.try_harvest(10, 6)
	_assert(float(sim.crew_agents[0]["warmth"]) >= 44.0, "Permafrost beet harvest provides warmth bonus (+%.1f)" % (float(sim.crew_agents[0]["warmth"]) - 40.0))
	sim.reset()
	sim.set_planter_crop(10, 6, "glacier_kelp_moss")
	var kelp_cell := -1
	for ci_k in range(sim.grid.width * sim.grid.height):
		if not sim.grid.module_ids[ci_k].is_empty() and sim.grid.fixed_flags[ci_k] == 0 and sim.grid.module_ids[ci_k] != "planter":
			sim.grid.module_durability[ci_k] = 50.0
			kelp_cell = ci_k
			break
	var pre_dur_k := 50.0
	sim.grid.crop_progress[sim.grid.idx(10, 6)] = 1.0
	var kres := sim.try_harvest(10, 6)
	_assert(bool(kres.get("ok", false)) and float(kres.get("repair_gain", 0.0)) >= 18.0 and sim.grid.module_durability[kelp_cell] > pre_dur_k + 17.0, "Glacier kelp moss harvest repairs most worn module (+%.1f%%)" % float(kres.get("repair_gain", 0.0)))

	# 7H. M2-2: >=10 buildable modules incl. water_recycler/co2_generator/heat_pump/thermal_wall with live simulation coupling
	sim.reset()
	_assert(loader.buildable_ids.size() >= 10, "M2-2 buildable modules >= 10 (got %d)" % loader.buildable_ids.size())
	for nm_k in ["water_recycler", "co2_generator", "heat_pump", "thermal_wall"]:
		_assert(loader.buildable_ids.has(nm_k), "M2-2 buildable list includes %s" % nm_k)
	sim.materials = 500
	var wr_ok := sim.try_build(13, 8, "water_recycler")
	_assert(bool(wr_ok.get("ok", false)) and sim.water_save_ratio >= 0.24, "Water recycler builds and enables 25%% station water saving (ratio=%.2f)" % sim.water_save_ratio)
	sim.water = 50.0
	sim._step_humidity(1.0)
	_assert(sim.water > 51.0 and sim.water_recovery_rate >= 1.2, "Water recycler recovers water over time (+%.2f/s)" % sim.water_recovery_rate)
	sim.reset()
	sim.materials = 500
	sim.water = 100.0
	var w_pre_base := sim.water
	sim._step_crops(2.0)
	var drain_base := w_pre_base - sim.water
	sim.reset()
	sim.materials = 500
	sim.try_build(13, 8, "water_recycler")
	sim.water = 100.0
	var w_pre_save := sim.water
	sim._step_crops(2.0)
	var drain_save := w_pre_save - sim.water
	_assert(drain_base > 0.0 and drain_save < drain_base * 0.85, "Water recycler cuts irrigation drain (%.2f -> %.2f)" % [drain_base, drain_save])
	sim.reset()
	sim.materials = 500
	var co2_pre_site := sim.grid.co2_level[sim.grid.idx(14, 7)]
	var cg_ok := sim.try_build(14, 7, "co2_generator")
	for _cgi in range(6):
		sim._step_co2(0.5)
	var co2_post_site := sim.grid.co2_level[sim.grid.idx(14, 7)]
	_assert(bool(cg_ok.get("ok", false)) and co2_post_site > co2_pre_site + 60.0, "CO2 generator enriches local CO2 (%.0f -> %.0f ppm)" % [co2_pre_site, co2_post_site])
	sim.reset()
	sim.materials = 500
	var hp_ok := sim.try_build(14, 9, "heat_pump")
	var hp_i := sim.grid.idx(14, 9)
	sim.grid.temperature[hp_i] = 8.0
	var hp_pre_w := sim.power_use
	sim._step_thermal(1.0)
	_assert(bool(hp_ok.get("ok", false)) and hp_pre_w >= 20.0 and sim.grid.temperature[hp_i] > 12.0, "Heat pump draws 5W and heats radius-3 zone efficiently (%.1fC -> %.1fC)" % [8.0, sim.grid.temperature[hp_i]])
	sim.reset()
	sim.materials = 500
	var base_win_leak := float(sim.grid.get_boundary_exposure(7, 2)["leak_mult"])
	var tw_ok := sim.try_build(8, 2, "thermal_wall")
	var wall_ins := sim.grid.get_tile_insulation(sim.grid.idx(8, 2))
	var shielded_leak := float(sim.grid.get_boundary_exposure(7, 2)["leak_mult"])
	_assert(bool(tw_ok.get("ok", false)) and wall_ins >= 0.5, "Thermal wall builds with high insulation factor (%.2f)" % wall_ins)
	_assert(shielded_leak < base_win_leak * 0.8 and bool(sim.grid.get_boundary_exposure(7, 2)["shielded"]), "Thermal wall next to window cuts neighbor boundary leak (%.2fx -> %.2fx)" % [base_win_leak, shielded_leak])
	sim.trigger_module_fault(8, 2)
	_assert(sim.grid.get_tile_insulation(sim.grid.idx(8, 2)) < wall_ins * 0.4, "Faulted thermal wall loses insulation until repaired")
	sim.reset()

	# 7I. M2-3: >=20 events library with env/equipment/crew decision events, branch choices & ongoing effects
	sim.reset()
	_assert(loader.event_order.size() >= 20, "M2-3 events library >= 20 events (got %d)" % loader.event_order.size())
	_assert(loader.hazard_order.size() == 3 and loader.decision_order.size() >= 17, "M2-3 splits 3 hazard events + >=17 decision events (%d/%d)" % [loader.hazard_order.size(), loader.decision_order.size()])
	_assert(not loader.is_decision_event(loader.get_event("polar_storm")) and loader.is_decision_event(loader.get_event("env_aurora_warm_front")), "Hazard vs decision event classification is correct")
	var cat_counts := {"environment": 0, "equipment": 0, "crew": 0}
	var decision_schema_ok := true
	for eid_k in loader.decision_order:
		var ev_k: Dictionary = loader.get_event(eid_k)
		var cat_k := String(ev_k.get("category", ""))
		if cat_counts.has(cat_k):
			cat_counts[cat_k] = int(cat_counts[cat_k]) + 1
		else:
			decision_schema_ok = false
		var opts_k: Array = ev_k.get("options", [])
		if opts_k.size() < 2:
			decision_schema_ok = false
		for opt_raw in opts_k:
			if not (opt_raw is Dictionary):
				decision_schema_ok = false
				continue
			var opt_k: Dictionary = opt_raw
			if String(opt_k.get("label", "")).is_empty() or String(opt_k.get("desc", "")).is_empty():
				decision_schema_ok = false
			var ong_k: Variant = opt_k.get("ongoing", null)
			if not (ong_k is Dictionary) or (ong_k as Dictionary).get("mods", {}).is_empty() or float((ong_k as Dictionary).get("duration_days", 0.0)) <= 0.0:
				decision_schema_ok = false
	_assert(decision_schema_ok, "All decision events have >=2 options with desc + ongoing mods/duration")
	_assert(int(cat_counts["environment"]) >= 5 and int(cat_counts["equipment"]) >= 5 and int(cat_counts["crew"]) >= 5, "M2-3 covers environment/equipment/crew decision events (%s)" % str(cat_counts))

	# Branch choice immediate + ongoing effect wired into live simulation (growth & temperature)
	sim.reset()
	var gr_before_d := sim.get_cell_growth_rate(10, 6)
	var t_base_out := sim.get_outdoor_temp()
	var wat_pre_d := sim.water
	var warm_pre_d := float(sim.crew_agents[0]["warmth"])
	var trg_d := sim.trigger_decision_event("env_aurora_warm_front")
	_assert(bool(trg_d.get("ok", false)) and sim.has_pending_decision() and String(sim.pending_decision_id) == "env_aurora_warm_front", "Decision event triggers as pending with branch options")
	var pend_sum := sim.get_pending_decision_summary()
	_assert(bool(pend_sum.get("pending", false)) and (pend_sum.get("options", []) as Array).size() >= 2, "Pending decision exposes branch option list")
	var pick_d := sim.choose_decision_option(0)
	_assert(bool(pick_d.get("ok", false)) and not sim.has_pending_decision(), "Choosing a decision option resolves pending event")
	_assert(sim.water >= wat_pre_d + 5.9 and float(sim.crew_agents[0]["warmth"]) >= warm_pre_d + 3.9, "Branch choice applies immediate effects (water +6, crew warmth +4)")
	_assert(absf(sim.get_modifier_mult("growth_mult") - 1.12) < 0.001 and absf(sim.get_modifier_sum("outdoor_delta") - 4.0) < 0.001, "Branch choice registers ongoing modifiers (growth x1.12, outdoor +4C)")
	_assert(sim.get_outdoor_temp() >= t_base_out + 3.9, "Ongoing outdoor delta raises live outdoor temperature (%.1f -> %.1f)" % [t_base_out, sim.get_outdoor_temp()])
	var gr_after_d := sim.get_cell_growth_rate(10, 6)
	_assert(float(gr_after_d["total"]) > float(gr_before_d["total"]) * 1.08, "Ongoing growth modifier raises live crop growth rate (%.2f -> %.2f)" % [float(gr_before_d["total"]), float(gr_after_d["total"])])
	_assert(sim.decisions_resolved_count == 1 and sim.decision_history.size() == 1 and sim.used_decision_ids.has("env_aurora_warm_front"), "Decision history & used list recorded (non-repeatable per run)")
	_assert(sim.active_modifiers.size() == 1 and sim.get_active_modifier_summaries().size() == 1, "Active ongoing modifier exposed in summary")
	# Modifier expires after its duration
	var dur_d := float(sim.active_modifiers[0]["duration_sec"])
	sim._step_modifiers(dur_d + 0.5)
	_assert(sim.active_modifiers.is_empty() and absf(sim.get_modifier_mult("growth_mult") - 1.0) < 0.001 and absf(sim.get_outdoor_temp() - t_base_out) < 0.05, "Ongoing modifier expires cleanly after duration and restores baseline")

	# Power-use modifier & battery branch + option affordability guard
	sim.reset()
	var pwr_pre_d := sim.power_use
	sim.trigger_decision_event("eq_battery_swell")
	var bat_pre_d := sim.battery_charge
	var pick_bs := sim.choose_decision_option(1)
	_assert(bool(pick_bs.get("ok", false)) and sim.battery_charge <= bat_pre_d - 4.9, "Battery branch applies immediate -5 charge")
	_assert(sim.power_use < pwr_pre_d * 0.9 and absf(sim.get_modifier_mult("power_use_mult") - 0.85) < 0.001, "Ongoing power_use_mult lowers live station power draw (%.1f -> %.1fW)" % [pwr_pre_d, sim.power_use])
	sim.reset()
	sim.trigger_decision_event("env_ice_quake")
	sim.materials = 3
	_assert(not sim.is_decision_option_available(0), "Costly decision option reported unavailable when materials insufficient")
	var poor_pick := sim.choose_decision_option(0)
	_assert(not bool(poor_pick.get("ok", false)) and sim.has_pending_decision() and sim.materials == 3, "Unaffordable branch rejected without resolving or deducting")
	sim.materials = 100
	var rich_pick := sim.choose_decision_option(0)
	_assert(bool(rich_pick.get("ok", false)) and sim.materials == 88 and absf(sim.get_modifier_mult("wear_mult") - 0.78) < 0.001 and absf(sim.get_modifier_mult("leak_mult") - 0.85) < 0.001, "Affordable branch deducts 12 materials and registers wear/leak modifiers")

	# Natural decision scheduler triggers unused events in order & skips used ones
	sim.reset()
	_assert(not sim.has_pending_decision() and sim.decision_timer > 20.0, "Decision timer starts at configured lead (%.1fs)" % sim.decision_timer)
	var natural_pending := false
	for _dn in range(90):
		sim.step(0.5)
		if sim.has_pending_decision():
			natural_pending = true
			break
	_assert(natural_pending and String(sim.pending_decision_id) == loader.decision_order[0], "Periodic decision event naturally appears (id=%s)" % sim.pending_decision_id)
	var nat_choice := sim.choose_decision_option(0)
	_assert(bool(nat_choice.get("ok", false)) and sim.used_decision_ids.has(loader.decision_order[0]), "Natural decision resolves and records used id")
	sim.decision_timer = 0.01
	sim.step(0.2)
	_assert(sim.has_pending_decision() and String(sim.pending_decision_id) != loader.decision_order[0], "Next decision picks a fresh unused event (%s)" % sim.pending_decision_id)

	# 7J. M2-4: 3 switchable polar scenarios (30/45/60 days) with distinct layouts & difficulty
	_assert(loader.scenario_order.size() == 3, "M2-4 loads 3 polar scenarios (got %d)" % loader.scenario_order.size())
	_assert(loader.scenario_order == ["standard_station", "cold_front_outpost", "deep_winter_lab"], "Scenario order/ids match standard/outpost/lab")
	var sc_std := loader.get_scenario("standard_station")
	var sc_out := loader.get_scenario("cold_front_outpost")
	var sc_lab := loader.get_scenario("deep_winter_lab")
	_assert(int(sc_std.get("days", 0)) == 30 and int(sc_out.get("days", 0)) == 45 and int(sc_lab.get("days", 0)) == 60, "Scenario deadlines are 30/45/60 days")
	_assert(String(sc_std.get("name", "")) == "标准站" and String(sc_out.get("name", "")) == "寒潮前哨" and String(sc_lab.get("name", "")) == "深冬科研站", "Scenario names match standard/outpost/lab Chinese names")
	_assert(int((sc_std.get("grid", {}) as Dictionary).get("width", 0)) == 22 and int((sc_out.get("grid", {}) as Dictionary).get("width", 0)) == 20 and int((sc_lab.get("grid", {}) as Dictionary).get("width", 0)) == 26, "Three scenarios have distinct layouts (22x14 / 20x12 / 26x16)")
	_assert((sc_out.get("starter_modules", []) as Array).size() != (sc_lab.get("starter_modules", []) as Array).size() and (sc_out.get("wall_windows", []) as Array) != (sc_std.get("wall_windows", []) as Array), "Scenario layouts differ in starter modules and window layout")

	sim.reset()
	_assert(sim.current_scenario_id == "standard_station" and sim.target_days == 30 and sim.grid.width == 22 and sim.grid.height == 14, "Default scenario is standard_station 30 days 22x14")
	var out_base_t := sim.get_outdoor_temp()
	var out_base_timer := sim.event_timer
	var out_base_wear_d := 0.0
	sim.step(1.0)
	out_base_wear_d = 100.0 - sim.grid.module_durability[sim.grid.idx(8, 6)]
	_assert(sim.set_scenario("cold_front_outpost"), "set_scenario switches to cold_front_outpost")
	_assert(sim.target_days == 45 and sim.grid.width == 20 and sim.grid.height == 12 and sim.materials == 150 and sim.water == 80.0, "Outpost applies 45-day deadline, 20x12 layout and leaner starting resources")
	_assert(sim.get_outdoor_temp() <= out_base_t - 3.5, "Outpost is colder than standard station (%.1f -> %.1f)" % [out_base_t, sim.get_outdoor_temp()])
	_assert(sim.event_timer < out_base_timer and sim.event_timer <= 34.0 * 0.86 + 0.2, "Outpost shortens hazard lead time (%.1fs vs %.1fs)" % [sim.event_timer, out_base_timer])
	sim.step(1.0)
	var out_wear_d := 100.0 - sim.grid.module_durability[sim.grid.idx(7, 6)]
	_assert(out_wear_d > out_base_wear_d * 1.05, "Outpost accelerates module wear vs standard (%.2f vs %.2f)" % [out_wear_d, out_base_wear_d])
	_assert(sim.set_scenario("deep_winter_lab"), "set_scenario switches to deep_winter_lab")
	_assert(sim.target_days == 60 and sim.grid.width == 26 and sim.grid.height == 16 and sim.materials == 240, "Lab applies 60-day deadline, 26x16 layout and richer starting stock")
	_assert(sim.get_outdoor_temp() <= out_base_t - 6.5, "Lab deep winter is coldest (%.1fC)" % sim.get_outdoor_temp())
	_assert(String(sim.get_scenario_info().get("name", "")) == "深冬科研站", "get_scenario_info reports active scenario name")
	_assert(not sim.set_scenario("nonexistent_scenario") and sim.current_scenario_id == "deep_winter_lab", "Invalid scenario id rejected without changing current scenario")

	# Deadline victory/defeat respects each scenario's target_days
	for sid_dead in ["standard_station", "cold_front_outpost", "deep_winter_lab"]:
		sim.set_scenario(sid_dead)
		var td_dead := sim.target_days
		sim.day = td_dead
		sim.comm_repair_pct = 40.0
		sim.step(0.1)
		_assert(sim.game_outcome == "playing", "%s stays playable on its final day %d" % [sid_dead, td_dead])
		sim.day = td_dead + 1
		sim.step(0.1)
		_assert(sim.game_outcome == "defeat", "%s ends in defeat after day %d" % [sid_dead, td_dead])
	sim.set_scenario("standard_station")
	_assert(sim.day == 1 and sim.target_days == 30 and sim.materials == 180 and sim.grid.width == 22, "Switching back to standard restores baseline 30-day run")

	# Save/load roundtrip preserves scenario, deadline, decisions, ongoing modifiers & grid
	sim.reset()
	sim.set_scenario("deep_winter_lab")
	sim.trigger_decision_event("env_thaw_pool")
	sim.choose_decision_option(0) # water +35, spoil_mult 1.35 for 2 days
	sim.try_build(12, 8, "heater")
	sim.day = 12
	sim.materials = 111
	sim.water = 77.5
	sim.comm_repair_pct = 33.3
	sim.cold_storage_enabled = true
	var saved := sim.export_save_state()
	sim.set_scenario("standard_station")
	_assert(sim.current_scenario_id == "standard_station" and sim.target_days == 30, "Switching away before loading changes scenario/deadline")
	var imp := sim.import_save_state(saved)
	_assert(bool(imp.get("ok", false)), "import_save_state accepts valid save (%s)" % String(imp.get("reason", "")))
	_assert(sim.current_scenario_id == "deep_winter_lab" and sim.target_days == 60 and sim.grid.width == 26 and sim.grid.height == 16, "Save/load restores scenario, 60-day deadline and 26x16 grid")
	_assert(sim.day == 12 and sim.materials == 111 and absf(sim.water - 77.5) < 0.2 and absf(sim.comm_repair_pct - 33.3) < 0.05, "Save/load restores day, resources and comm progress (day=%d mat=%d water=%.2f comm=%.2f)" % [sim.day, sim.materials, sim.water, sim.comm_repair_pct])
	_assert(sim.decision_history.size() == 1 and sim.used_decision_ids.has("env_thaw_pool") and absf(sim.get_modifier_mult("spoil_mult") - 1.35) < 0.001, "Save/load restores decision history and ongoing modifiers")
	_assert(sim.grid.module_ids[sim.grid.idx(12, 8)] == "heater" and sim.cold_storage_enabled, "Save/load restores built modules and flags")
	_assert(not bool(sim.import_save_state({"version": 99}).get("ok", true)) and sim.current_scenario_id == "deep_winter_lab", "Import rejects incompatible save version without clobbering run")
	sim.set_scenario("standard_station")

	# 7K. M2-5: 4-branch tech upgrade tree consuming research & work hours with live effects
	_assert(loader.tech_branch_order == ["energy", "agronomy", "climate", "comms"], "M2-5 loads 4 tech branches energy/agronomy/climate/comms")
	_assert(loader.tech_order.size() == 12, "M2-5 loads 12 techs across 4 branches (got %d)" % loader.tech_order.size())
	for br_id in ["energy", "agronomy", "climate", "comms"]:
		_assert(loader.get_branch_techs(br_id).size() == 3, "Branch %s has 3 tiers" % br_id)
	sim.reset()
	var tstate0 := sim.get_tech_state()
	_assert(int(tstate0["tech_count"]) == 12 and int(tstate0["branch_count"]) == 4 and int(tstate0["unlocked_count"]) == 0, "Tech state starts with 12 techs / 4 branches / 0 unlocked")
	_assert(sim.research_points >= 11.9 and sim.work_hours >= 11.9, "Scenario starts with 12 research & 12 work-hours (r=%.1f w=%.1f)" % [sim.research_points, sim.work_hours])
	var cap_before_tech := sim.battery_capacity
	var unlock_e1 := sim.unlock_tech("energy_cells")
	_assert(bool(unlock_e1.get("ok", false)) and sim.is_tech_unlocked("energy_cells"), "Unlock tier-1 energy tech succeeds")
	_assert(sim.research_points < 6.2 and sim.work_hours < 8.2, "Unlock deducts 6 research & 4 work-hours (r=%.1f w=%.1f)" % [sim.research_points, sim.work_hours])
	_assert(sim.battery_capacity > cap_before_tech * 1.20, "High-density cells raises battery capacity immediately (%.0f -> %.0f)" % [cap_before_tech, sim.battery_capacity])
	var dup_unlock := sim.unlock_tech("energy_cells")
	_assert(not bool(dup_unlock.get("ok", true)) and String(dup_unlock.get("reason", "")).contains("已解锁"), "Duplicate tech unlock rejected")
	var locked_tier2 := sim.unlock_tech("drip_fertigation")
	_assert(not bool(locked_tier2.get("ok", true)) and String(locked_tier2.get("reason", "")).contains("需先解锁"), "Tier-2 tech requires prerequisite tier-1")
	sim.research_points = 5.0
	sim.work_hours = 5.0
	var poor_tier := sim.unlock_tech("seedling_substrate")
	_assert(not bool(poor_tier.get("ok", true)) and String(poor_tier.get("reason", "")).contains("研究点不足"), "Unlock rejected when research/work-hours insufficient")
	# Accrual over time
	sim.reset()
	var r_pre := sim.research_points
	var w_pre := sim.work_hours
	sim.step(4.0)
	_assert(sim.research_points > r_pre + 0.3 and sim.work_hours > w_pre + 0.4, "Research points and work-hours accrue over simulation time (r=%.2f w=%.2f)" % [sim.research_points, sim.work_hours])
	_assert(sim.research_rate_per_sec > 0.05 and sim.work_rate_per_sec > 0.05, "Tech accrual rates exposed (r=%.2f/s w=%.2f/s)" % [sim.research_rate_per_sec, sim.work_rate_per_sec])
	# Growth effect live
	sim.reset()
	var gf_base := float(sim.get_cell_growth_rate(9, 5)["total"])
	sim.research_points = 200.0
	sim.work_hours = 200.0
	_assert(bool(sim.unlock_tech("seedling_substrate").get("ok", false)), "Unlock agronomy tier-1 succeeds with granted resources")
	var gf_tech := float(sim.get_cell_growth_rate(9, 5)["total"])
	_assert(gf_tech > gf_base * 1.08, "Seedling substrate boosts live crop growth factor (%.3f -> %.3f)" % [gf_base, gf_tech])
	# Power gen effect live
	sim.reset()
	sim.research_points = 200.0
	sim.work_hours = 200.0
	var gen_base := sim.power_gen
	_assert(bool(sim.unlock_tech("energy_cells").get("ok", false)) and bool(sim.unlock_tech("reactor_tuning").get("ok", false)), "Unlock energy tier-1+2")
	_assert(sim.power_gen > gen_base * 1.15, "Reactor tuning raises live power generation (%.1f -> %.1f)" % [gen_base, sim.power_gen])
	# Unlock everything and check multipliers stack
	for tid_all in loader.tech_order:
		if not sim.is_tech_unlocked(tid_all):
			sim.unlock_tech(tid_all)
	_assert(sim.unlocked_tech_ids.size() == 12, "All 12 techs unlockable in order (got %d)" % sim.unlocked_tech_ids.size())
	_assert(absf(sim.get_tech_mult("growth_mult") - 1.12 * 1.08) < 0.001, "Agronomy growth multipliers stack (%.3f)" % sim.get_tech_mult("growth_mult"))
	_assert(absf(sim.get_tech_mult("water_use_mult") - 0.80) < 0.001 and sim.get_tech_mult("harvest_food_mult") > 1.24, "Agronomy water saving & harvest bonus active")
	_assert(sim.get_tech_mult("power_use_mult") < 0.87 and sim.get_tech_mult("leak_mult") < 0.77 and sim.get_tech_mult("wear_mult") < 0.83, "Energy/climate tech multipliers active")
	_assert(sim.get_tech_mult("research_rate_mult") > 1.6 and sim.get_tech_mult("comm_rate_mult") > 1.24, "Comms tech research/comm multipliers active")
	var harvest_boost_res := {}
	sim.grid.crop_progress[sim.grid.idx(10, 6)] = 1.0
	var crop_base_yield := int(loader.get_crop(sim.grid.crop_ids[sim.grid.idx(10, 6)]).get("yield_food", 6))
	harvest_boost_res = sim.try_harvest(10, 6)
	_assert(bool(harvest_boost_res.get("ok", false)) and int(harvest_boost_res.get("food", 0)) >= int(ceil(crop_base_yield * 1.25)), "Bumper harvest boosts yielded food (%d -> %d)" % [crop_base_yield, int(harvest_boost_res.get("food", 0))])

	# 7L. M2-6: Operations statistics & trend sampling (power, food, harvest, faults, repairs)
	sim.reset()
	var stats0 := sim.get_stats_summary()
	_assert(int(stats0["sample_count"]) == 0 and float(stats0["total_power_generated"]) == 0.0, "Stats start clean after reset")
	sim.step(2.4)
	var stats1 := sim.get_stats_summary()
	_assert(float(stats1["total_power_generated"]) > 0.0 and float(stats1["total_power_used"]) > 0.0, "Power generation/use totals accumulate (gen=%.2f use=%.2f)" % [float(stats1["total_power_generated"]), float(stats1["total_power_used"])])
	_assert(int(stats1["sample_count"]) >= 2 and int(stats1["history_days"]) >= 1, "Trend samples and daily history recorded (samples=%d days=%d)" % [int(stats1["sample_count"]), int(stats1["history_days"])])
	var hist_entry: Dictionary = (stats1["history"] as Array)[0]
	_assert(float(hist_entry.get("power_gen_avg", 0.0)) > 0.0 and float(hist_entry.get("power_use_avg", 0.0)) > 0.0, "Daily history records average power gen/use")
	sim.grid.crop_progress[sim.grid.idx(10, 6)] = 1.0
	var harvest_res2 := sim.try_harvest(10, 6)
	var stats2 := sim.get_stats_summary()
	_assert(int(stats2["total_food_produced"]) >= int(harvest_res2.get("food", 0)) and int(stats2["total_harvested"]) >= 1, "Harvest updates food-produced & harvest stats (%d)" % int(stats2["total_food_produced"]))
	var fault_before_s := sim.total_faults
	var fault_res := sim.trigger_module_fault(8, 6)
	_assert(bool(fault_res.get("ok", false)) and sim.total_faults == fault_before_s + 1, "Fault event increments total_faults statistic")
	sim.materials = 120
	var rep_res2 := sim.try_repair_module(8, 6)
	_assert(bool(rep_res2.get("ok", false)) and sim.total_repairs >= 1, "Repair event increments total_repairs statistic")
	sim.hot_meals = 2
	sim.food = 20
	var cook_stats := sim.try_cook_hot_meal(false)
	var stats3 := sim.get_stats_summary()
	_assert(bool(cook_stats.get("ok", false)) and int(stats3["total_food_consumed"]) >= 2, "Cooking raw food increments consumed statistic (%d)" % int(stats3["total_food_consumed"]))
	sim.step(2.2)
	_assert(sim.stat_samples.size() >= 4 and int(sim.get_stats_summary()["sample_count"]) >= 4, "Trend sample ring keeps accumulating (size=%d)" % sim.stat_samples.size())
	# Save/load roundtrip preserves tech & statistics
	sim.reset()
	sim.research_points = 30.0
	sim.work_hours = 30.0
	sim.unlock_tech("energy_cells")
	sim.step(2.3)
	var saved_tech := sim.export_save_state()
	sim.reset()
	var imp_tech := sim.import_save_state(saved_tech)
	_assert(bool(imp_tech.get("ok", false)) and sim.is_tech_unlocked("energy_cells") and sim.unlocked_tech_ids.size() == 1, "Save/load restores unlocked techs")
	_assert(float(imp_tech.get("ok", false)) and sim.research_points > 23.0 and sim.work_hours > 25.0, "Save/load restores research & work-hours (r=%.1f w=%.1f)" % [sim.research_points, sim.work_hours])
	_assert(sim.stat_samples.size() >= 1 and sim.get_stats_summary()["history_days"] >= 1, "Save/load restores stats samples and daily history")

	# 7M. M3-1: Crew traits & morale states (breakdown / encouraged affect work efficiency)
	var pos_trait_n := 0
	var neg_trait_n := 0
	for cd in loader.crew_defs:
		var tr_raw: Variant = cd.get("traits", [])
		_assert(tr_raw is Array and (tr_raw as Array).size() == 2, "Crew %s has 2 traits (1 positive + 1 negative)" % String(cd.get("name", "")))
		for tr in (tr_raw as Array):
			if tr is Dictionary:
				if String((tr as Dictionary).get("kind", "")) == "positive":
					pos_trait_n += 1
				elif String((tr as Dictionary).get("kind", "")) == "negative":
					neg_trait_n += 1
	_assert(pos_trait_n == 4 and neg_trait_n == 4, "4 positive + 4 negative crew traits loaded (pos=%d neg=%d)" % [pos_trait_n, neg_trait_n])
	sim.reset()
	var tinfo0 := sim.get_crew_trait_info(0)
	_assert((tinfo0.get("positive", []) as Array).has("铁腕工匠") and (tinfo0.get("negative", []) as Array).has("沉默寡言"), "Lin Han trait info exposes 铁腕工匠 / 沉默寡言")
	_assert(absf(sim._trait_sum(sim.crew_agents[0], "repair_eff_mult") - 0.15) < 0.001, "Lin Han repair efficiency trait is +15%")
	_assert(absf(sim._trait_sum(sim.crew_agents[2], "team_cook_morale_bonus") - 1.5) < 0.001 and absf(sim._trait_sum(sim.crew_agents[2], "cook_eff_mult") - 0.20) < 0.001, "Chen Mo chef trait boosts cook speed +20% and team morale +1.5")
	# Breakdown state: low morale drops efficiency and sets state
	sim.reset()
	var ag_bd: Dictionary = sim.crew_agents[0]
	ag_bd["morale"] = 10.0
	sim.crew_agents[0] = ag_bd
	sim._step_crew(0.2)
	var bd_agent: Dictionary = sim.crew_agents[0]
	_assert(String(bd_agent["morale_state"]) == "breakdown", "Crew with morale < 18 enters breakdown state (state=%s)" % String(bd_agent["morale_state"]))
	var bd_eff := float(bd_agent["efficiency"])
	_assert(bd_eff < 0.75, "Breakdown state slashes work efficiency (eff=%.2f)" % bd_eff)
	# Encouraged state: high morale boosts efficiency
	sim.reset()
	var ag_en: Dictionary = sim.crew_agents[0]
	ag_en["morale"] = 96.0
	sim.crew_agents[0] = ag_en
	sim._step_crew(0.2)
	var en_agent: Dictionary = sim.crew_agents[0]
	_assert(String(en_agent["morale_state"]) == "encouraged", "Crew with morale >= threshold enters encouraged state (state=%s)" % String(en_agent["morale_state"]))
	var en_eff := float(en_agent["efficiency"])
	_assert(en_eff > bd_eff * 2.5, "Encouraged efficiency far exceeds breakdown efficiency (%.2f vs %.2f)" % [en_eff, bd_eff])
	# Encourager threshold trait: Lin Han needs 93 morale (85 + 8) so 88 is not encouraged
	sim.reset()
	var ag_en2: Dictionary = sim.crew_agents[0]
	ag_en2["morale"] = 88.0
	sim.crew_agents[0] = ag_en2
	sim._step_crew(0.2)
	_assert(String(sim.crew_agents[0]["morale_state"]) == "normal", "Lin Han taciturn trait raises encouraged threshold to 93 (morale 88 stays normal)")
	# Cold-blooded trait (Su Nuan +20% warmth loss) vs Lin Han in same freezing cell
	sim.reset()
	var cold_idx_t := sim.grid.idx(18, 10)
	sim.grid.temperature[cold_idx_t] = -10.0
	for k_t in [0, 1]:
		var ag_c: Dictionary = sim.crew_agents[k_t]
		ag_c["pos"] = sim.grid.cell_to_world_center(18, 10)
		ag_c["warmth"] = 60.0
		ag_c["hunger"] = 80.0
		ag_c["morale"] = 80.0
		sim.crew_agents[k_t] = ag_c
	sim._step_crew(0.5)
	var w0_t := float(sim.crew_agents[0]["warmth"])
	var w1_t := float(sim.crew_agents[1]["warmth"])
	_assert(w1_t < w0_t - 0.1, "Su Nuan cold-blooded trait causes faster warmth loss than Lin Han (%.2f vs %.2f)" % [w1_t, w0_t])
	# Night owl trait (Ye Qing +10% hunger decay) vs Lin Han at warm cell
	sim.reset()
	var warm_idx_t := sim.grid.idx(10, 6)
	sim.grid.temperature[warm_idx_t] = 18.0
	for k_t2 in [0, 3]:
		var ag_h: Dictionary = sim.crew_agents[k_t2]
		ag_h["pos"] = sim.grid.cell_to_world_center(10, 6)
		ag_h["warmth"] = 80.0
		ag_h["hunger"] = 80.0
		ag_h["morale"] = 80.0
		sim.crew_agents[k_t2] = ag_h
	sim._step_crew(0.5)
	var h0_t := float(sim.crew_agents[0]["hunger"])
	var h3_t := float(sim.crew_agents[3]["hunger"])
	_assert(h3_t < h0_t - 0.01, "Ye Qing night-owl trait increases hunger decay (%.3f vs %.3f)" % [h3_t, h0_t])
	# Morale state + trait survive save/load roundtrip
	sim.reset()
	var ag_sv: Dictionary = sim.crew_agents[1]
	ag_sv["morale"] = 8.0
	sim.crew_agents[1] = ag_sv
	sim._step_crew(0.1)
	var saved_m31 := sim.export_save_state()
	sim.reset()
	_assert(bool(sim.import_save_state(saved_m31).get("ok", false)), "M3-1 save/load roundtrip succeeds")
	_assert(String(sim.crew_agents[1]["morale_state"]) == "breakdown" and (sim.crew_agents[1]["traits"] as Array).size() == 2, "Save/load restores morale state and traits")

	# 7N. M3-4: SaveManager manual/auto save, version validation, corruption rejection & full restore
	sim.reset()
	sim.day = 7
	sim.slot_index = 2
	sim.slot_elapsed = 4.25
	sim.materials = 158
	sim.water = 66.5
	sim.comm_repair_pct = 48.5
	sim.try_build(12, 8, "heater")
	sim.trigger_event_forecast("polar_storm", 12.0)
	sim.step(0.5)
	var sm := SaveManager.new()
	var save_ok := sm.save_game(sim, "manual")
	_assert(bool(save_ok.get("ok", false)) and sm.has_save(), "SaveManager writes manual save to user:// file")
	var meta_ok := sm.peek_meta()
	_assert(bool(meta_ok.get("valid", false)) and int((meta_ok.get("summary", {}) as Dictionary).get("day", 0)) == 7 and String(meta_ok.get("kind", "")) == "manual", "SaveManager metadata reports valid manual save at day 7")
	sim.reset()
	_assert(sim.day == 1 and sim.materials == 180, "Simulation reset before load")
	var load_ok := sm.load_game(sim)
	_assert(bool(load_ok.get("ok", false)) and String(load_ok.get("kind", "")) == "manual", "SaveManager loads valid save (%s)" % String(load_ok.get("reason", "")))
	_assert(sim.day == 7 and sim.slot_index == 2 and absf(sim.slot_elapsed - 4.75) < 0.05 and sim.materials == 123 and absf(sim.water - 66.5) < 0.5, "Load restores day/slot/resources (day=%d mat=%d water=%.1f)" % [sim.day, sim.materials, sim.water])
	_assert(sim.grid.module_ids[sim.grid.idx(12, 8)] == "heater" and sim.event_state == "forecast" and sim.current_event_id == "polar_storm" and sim.event_timer > 10.0, "Load restores built module and active hazard forecast state")
	# Auto kind
	sim.day = 9
	var auto_ok := sm.save_game(sim, "auto")
	_assert(bool(auto_ok.get("ok", false)) and String(sm.peek_meta().get("kind", "")) == "auto" and int((sm.peek_meta().get("summary", {}) as Dictionary).get("day", 0)) == 9, "SaveManager records auto-save kind & day")
	# Version mismatch rejection
	var good_text := FileAccess.get_file_as_string(sm.get_save_path())
	var good_parsed: Dictionary = JSON.parse_string(good_text)
	var old_env := good_parsed.duplicate(true)
	old_env["version"] = 1
	_write_text_file(sm.get_save_path(), JSON.stringify(old_env))
	var v1_meta := sm.peek_meta()
	_assert(bool(v1_meta.get("exists", false)) and not bool(v1_meta.get("valid", true)) and String(v1_meta.get("reason", "")).contains("版本"), "Old save version v1 rejected with version mismatch reason (%s)" % String(v1_meta.get("reason", "")))
	var day_before_bad := sim.day
	var v1_load := sm.load_game(sim)
	_assert(not bool(v1_load.get("ok", true)) and sim.day == day_before_bad, "Version-mismatched save rejected without clobbering run")
	# Corrupt JSON rejection
	_write_text_file(sm.get_save_path(), "{not valid json!!!")
	var bad_meta := sm.peek_meta()
	_assert(bool(bad_meta.get("exists", false)) and not bool(bad_meta.get("valid", true)) and String(bad_meta.get("reason", "")).contains("损坏"), "Corrupt JSON save rejected as damaged (%s)" % String(bad_meta.get("reason", "")))
	var bad_load := sm.load_game(sim)
	_assert(not bool(bad_load.get("ok", true)) and sim.day == day_before_bad, "Corrupt save rejected without clobbering run")
	# Checksum tamper rejection
	var tampered := String((good_parsed.get("state_json", "")))
	var tampered_env := good_parsed.duplicate(true)
	tampered_env["state_json"] = tampered.replace('"day":9', '"day":99')
	_write_text_file(sm.get_save_path(), JSON.stringify(tampered_env))
	var tamper_meta := sm.peek_meta()
	_assert(not bool(tamper_meta.get("valid", true)) and String(tamper_meta.get("reason", "")).contains("校验和"), "Tampered save payload rejected by checksum (%s)" % String(tamper_meta.get("reason", "")))
	# Restore valid file & verify load again, then clear
	_write_text_file(sm.get_save_path(), good_text)
	_assert(bool(sm.peek_meta().get("valid", false)) and bool(sm.load_game(sim).get("ok", false)) and sim.day == 9, "Restored valid save loads again (day=9)")
	_assert(sm.clear_save() and not sm.has_save(), "SaveManager clear_save removes save file")
	# Sim-level version rejection with explicit v1 payload
	_assert(not bool(sim.import_save_state({"version": 1}).get("ok", true)), "import_save_state rejects v1 payload (now requires v2)")

	# 7O. M3-3: Achievements (>=12 data-driven goals, unlock notification, user:// persistence)
	_assert(loader.achievement_order.size() >= 12, "M3-3 loads >=12 achievements (got %d)" % loader.achievement_order.size())
	var am := AchievementManager.new()
	am.setup(loader)
	_assert(am.defs.size() >= 12 and am.get_unlocked_count() == 0, "AchievementManager starts with >=12 defs and 0 unlocked")
	sim.reset()
	var ach_none := am.evaluate(sim)
	_assert(ach_none.is_empty() and am.get_unlocked_count() == 0, "Fresh station unlocks no achievements yet")
	sim.total_cooked_batches = 3
	var ach_new1 := am.evaluate(sim)
	var ach_ids1: Array = []
	for it in ach_new1:
		if it is Dictionary:
			ach_ids1.append(String((it as Dictionary).get("id", "")))
	_assert(ach_ids1.has("heat_chef") and am.is_unlocked("heat_chef") and FileAccess.file_exists(AchievementManager.SAVE_PATH), "Cooking 3 batches unlocks heat_chef and persists to user://")
	var am_reload := AchievementManager.new()
	am_reload.setup(loader)
	_assert(am_reload.is_unlocked("heat_chef") and am_reload.get_unlocked_count() == 1, "Achievement progress reloads from user:// (unlocked=%d)" % am_reload.get_unlocked_count())
	var ach_again := am_reload.evaluate(sim)
	_assert(ach_again.is_empty(), "Already-unlocked achievements are not re-awarded")
	sim.reset()
	sim.total_harvested = 1
	sim.total_harvest_food = 45
	sim.total_power_generated = 160.0
	sim.total_cooked_batches = 3
	sim.total_repairs = 5
	sim.total_faults = 0
	sim.day = 10
	for ti_o in range(8):
		sim.unlocked_tech_ids.append(loader.tech_order[ti_o])
	sim.decisions_resolved_count = 4
	sim.events_mitigated_count = 2
	sim.comm_repair_pct = 55.0
	var ag_ach: Dictionary = sim.crew_agents[0]
	ag_ach["morale"] = 96.0
	sim.crew_agents[0] = ag_ach
	sim._step_crew(0.1)
	sim.alive_crew_count = 4
	sim.game_outcome = "victory"
	sim.outcome_reason = "test"
	am_reload.evaluate(sim)
	_assert(am_reload.get_unlocked_count() == am_reload.defs.size() and am_reload.defs.size() == 15, "All 15 achievements are unlockable via real sim state (unlocked=%d/%d)" % [am_reload.get_unlocked_count(), am_reload.defs.size()])
	var ach_state := am_reload.get_state()
	_assert(int(ach_state.get("unlocked_count", 0)) == 15 and (ach_state.get("achievements", []) as Array).size() == 15, "Achievement state exposes full 15-item list")
	am_reload.clear_progress()
	_assert(am_reload.get_unlocked_count() == 0 and not FileAccess.file_exists(AchievementManager.SAVE_PATH), "Achievement clear_progress resets memory and user:// file")

	# 7P. M3-5: Difficulty pressure curve & challenge modes (standard / severe / endless)
	_assert(loader.difficulty_order == ["standard", "severe", "endless"], "M3-5 loads 3 difficulty modes standard/severe/endless")
	_assert(loader.default_difficulty_mode == "standard" and loader.difficulty_modes.size() == 3, "M3-5 default mode is standard with 3 modes total")
	sim.reset()
	_assert(sim.difficulty_mode == "standard" and not sim.difficulty_endless and sim.pressure_factor == 0.0 and sim.target_days == 30, "Standard mode starts day 1 with zero pressure and 30-day deadline")
	sim.day = 16
	sim._update_difficulty_pressure()
	var out_std_d16 := sim.get_outdoor_temp()
	var wear_std_d16 := sim.pressure_wear_mult
	_assert(sim.pressure_factor > 0.45 and sim.pressure_outdoor_delta < -2.5 and wear_std_d16 > 1.6, "Day-16 standard pressure ramps cold and wear (factor=%.2f outDelta=%.1f wear=%.2f)" % [sim.pressure_factor, sim.pressure_outdoor_delta, wear_std_d16])
	var dm_sev_ok := sim.set_difficulty_mode("severe")
	_assert(dm_sev_ok and sim.difficulty_mode == "severe" and String(sim.get_difficulty_info().get("name", "")) == "严寒" and sim.day == 1, "set_difficulty_mode switches to severe and resets run to day 1")
	_assert(sim.scenario_event_interval_mult < 0.9 and sim.scenario_spoil_mult > 1.1 and sim.scenario_wear_mult > 1.25 and sim.scenario_decision_interval_mult < 0.9, "Severe mode compresses event/decision intervals and raises wear/spoil (ev=%.2f spoil=%.2f wear=%.2f)" % [sim.scenario_event_interval_mult, sim.scenario_spoil_mult, sim.scenario_wear_mult])
	sim.day = 16
	sim._update_difficulty_pressure()
	var out_sev_d16 := sim.get_outdoor_temp()
	_assert(out_sev_d16 < out_std_d16 - 4.0 and sim.pressure_wear_mult > wear_std_d16, "Severe day-16 is colder and wears faster than standard (%.1f vs %.1f, wear %.2f vs %.2f)" % [out_sev_d16, out_std_d16, sim.pressure_wear_mult, wear_std_d16])
	_assert(sim.set_difficulty_mode("endless") and sim.difficulty_endless and sim.target_days == 0, "Endless mode removes deadline (target_days=0)")
	sim.day = 120
	sim._update_difficulty_pressure()
	sim.comm_repair_pct = 50.0
	sim.step(0.2)
	_assert(sim.game_outcome == "playing", "Endless mode survives past scenario deadline (day=%d outcome=%s)" % [sim.day, sim.game_outcome])
	sim.comm_repair_pct = 100.0
	sim.step(0.2)
	_assert(sim.game_outcome == "victory", "Endless mode still wins at 100% comm repair even past day 30")
	sim.set_difficulty_mode("standard")
	sim.day = 31
	sim.comm_repair_pct = 40.0
	sim.step(0.2)
	_assert(sim.game_outcome == "defeat", "Standard mode still enforces day-30 deadline defeat")
	# Save/load restores difficulty mode & pressure; unknown mode rejected
	sim.set_difficulty_mode("severe")
	sim.day = 12
	sim._update_difficulty_pressure()
	var saved_mode_state := sim.export_save_state()
	sim.set_difficulty_mode("standard")
	var imp_mode := sim.import_save_state(saved_mode_state)
	_assert(bool(imp_mode.get("ok", false)) and sim.difficulty_mode == "severe" and sim.day == 12 and sim.pressure_outdoor_delta < -3.0 and sim.pressure_wear_mult > 1.5, "Save/load restores difficulty mode & pressure curve (mode=%s day=%d outDelta=%.1f wear=%.2f)" % [sim.difficulty_mode, sim.day, sim.pressure_outdoor_delta, sim.pressure_wear_mult])
	var bad_mode_state := saved_mode_state.duplicate(true)
	bad_mode_state["difficulty_mode"] = "unknown_mode"
	_assert(not bool(sim.import_save_state(bad_mode_state).get("ok", true)) and sim.difficulty_mode == "severe", "Save with unknown difficulty mode rejected without clobbering run")
	_assert(not sim.set_difficulty_mode("no_such_mode") and sim.difficulty_mode == "severe", "Invalid mode id rejected")
	sim.set_difficulty_mode("standard")

	# 7Q. M3-2: Multi-stage cross-day causal event chains (>=4 chains)
	_assert(loader.chain_order.size() >= 4, "M3-2 loads >=4 event chains (got %d)" % loader.chain_order.size())
	for cid_c in loader.chain_order:
		var chk_c := loader.get_chain(cid_c)
		var st_c: Array = chk_c.get("stages", [])
		_assert(st_c.size() >= 2 and int((st_c[1] as Dictionary).get("delay_days", 0)) >= 1, "Chain %s has >=2 stages with cross-day delay" % cid_c)
		var end_c: Dictionary = chk_c.get("endings", {})
		_assert(end_c.size() >= 2, "Chain %s defines multiple endings (%d)" % [cid_c, end_c.size()])
	# Path A: calibrate -> full_burst
	sim.reset()
	for cid_o in loader.chain_order:
		if cid_o != "signal_orbit":
			var cs_o: Dictionary = sim.chain_states[cid_o]
			cs_o["status"] = "done"
			sim.chain_states[cid_o] = cs_o
	sim.day = 2
	sim._step_chains()
	_assert(sim.decision_pending and sim.pending_decision_id == "chain:signal_orbit:0" and String(sim.get_pending_decision_summary().get("name", "")).contains("轨道信标链"), "Chain signal_orbit opens stage 1 on trigger day 2 (%s)" % sim.pending_decision_id)
	_assert(sim.is_decision_option_available(0) and sim.is_decision_option_available(1), "Chain stage 1 options are available in decision modal")
	var mat_before_chain := sim.materials
	var comm_before_chain := sim.comm_repair_pct
	var ch1 := sim.choose_decision_option(0)
	_assert(bool(ch1.get("ok", false)) and sim.materials == mat_before_chain - 8 and absf(sim.comm_repair_pct - (comm_before_chain + 2.0)) < 0.01, "Chain stage 1 choice applies immediate effects (mat %d->%d, comm %.1f->%.1f)" % [mat_before_chain, sim.materials, comm_before_chain, sim.comm_repair_pct])
	_assert(String(sim.chain_states["signal_orbit"]["status"]) == "waiting" and int(sim.chain_states["signal_orbit"]["stage"]) == 1 and int(sim.chain_states["signal_orbit"]["next_day"]) == 4, "Chain advances to stage 2 waiting for day 4 (status=%s next=%d)" % [String(sim.chain_states["signal_orbit"]["status"]), int(sim.chain_states["signal_orbit"]["next_day"])])
	_assert(sim.decision_history.size() == 1 and String((sim.decision_history[0] as Dictionary).get("chain_id", "")) == "signal_orbit", "Decision history records chain id")
	sim.day = 3
	sim._step_chains()
	_assert(not sim.decision_pending, "Chain does not trigger before delay day")
	sim.day = 4
	sim._step_chains()
	_assert(sim.decision_pending and sim.pending_decision_id == "chain:signal_orbit:1", "Chain opens stage 2 on day 4")
	var ch_pend_opts: Array = sim.pending_decision_def.get("options", [])
	var st2_eff0: Dictionary = (ch_pend_opts[0] as Dictionary).get("effects", {})
	_assert(absf(float(st2_eff0.get("comm_pct", 0.0)) - 10.0) < 0.001, "Stage 2 option effects resolve from earlier calibrate choice (comm=%.1f)" % float(st2_eff0.get("comm_pct", 0.0)))
	var comm_before_st2 := sim.comm_repair_pct
	var bat_before_st2 := sim.battery_charge
	var ch2 := sim.choose_decision_option(0)
	_assert(bool(ch2.get("ok", false)) and absf(sim.comm_repair_pct - (comm_before_st2 + 14.0)) < 0.05 and absf(sim.battery_charge - (bat_before_st2 - 6.0)) < 0.05, "Stage 2 + ending apply causal effects (comm +14, battery -6: %.1f %.1f)" % [sim.comm_repair_pct, sim.battery_charge])
	_assert(String(sim.chain_states["signal_orbit"]["status"]) == "done" and String(sim.chain_states["signal_orbit"]["ending"]) == "深空回声" and sim.chain_history.size() == 1, "Chain signal_orbit completes with ending 深空回声")
	# Path B: standby -> full_burst resolves different effects & ending
	sim.reset()
	for cid_o in loader.chain_order:
		if cid_o != "signal_orbit":
			var cs_o2: Dictionary = sim.chain_states[cid_o]
			cs_o2["status"] = "done"
			sim.chain_states[cid_o] = cs_o2
	sim.day = 2
	sim._step_chains()
	var w_before := sim.water
	sim.choose_decision_option(1)
	_assert(absf(sim.water - (w_before + 6.0)) < 0.05, "Standby choice adds water +6")
	sim.day = 4
	sim._step_chains()
	var b_opts2: Array = sim.pending_decision_def.get("options", [])
	var b_opt0_eff: Dictionary = (b_opts2[0] as Dictionary).get("effects", {})
	_assert(absf(float(b_opt0_eff.get("comm_pct", 0.0)) - 3.0) < 0.001 and absf(float(b_opt0_eff.get("crew_morale", 0.0)) + 2.0) < 0.001, "Stage 2 effects differ on standby path (comm=3, morale=-2 got %.1f/%.1f)" % [float(b_opt0_eff.get("comm_pct", 0.0)), float(b_opt0_eff.get("crew_morale", 0.0))])
	var comm_b_before := sim.comm_repair_pct
	sim.choose_decision_option(0)
	_assert(absf(sim.comm_repair_pct - (comm_b_before + 3.0)) < 0.05 and String(sim.chain_states["signal_orbit"]["ending"]) == "侥幸抢通", "Standby path ends with 侥幸抢通 and only +3 comm")
	_assert((sim.get_chain_summaries() as Array).size() == 4, "get_chain_summaries returns all 4 chains")
	# All 4 chains trigger on their day, advance across days and complete with endings
	for cid_t in loader.chain_order:
		sim.reset()
		for cid_o in loader.chain_order:
			if cid_o != cid_t:
				var cs_o3: Dictionary = sim.chain_states[cid_o]
				cs_o3["status"] = "done"
				sim.chain_states[cid_o] = cs_o3
		var ch_def_t := loader.get_chain(cid_t)
		sim.day = int(ch_def_t.get("trigger_day", 1))
		sim._step_chains()
		_assert(sim.decision_pending and sim.pending_decision_id == "chain:%s:0" % cid_t, "Chain %s opens stage 1" % cid_t)
		sim.choose_decision_option(0)
		var stages_t: Array = ch_def_t.get("stages", [])
		var delay_t := maxi(1, int((stages_t[1] as Dictionary).get("delay_days", 1)))
		sim.day += delay_t
		sim._step_chains()
		_assert(sim.decision_pending and sim.pending_decision_id == "chain:%s:1" % cid_t, "Chain %s opens stage 2 after %d days" % [cid_t, delay_t])
		sim.choose_decision_option(0)
		_assert(String(sim.chain_states[cid_t]["status"]) == "done" and not String(sim.chain_states[cid_t]["ending"]).is_empty() and sim.chain_history.size() == 1, "Chain %s completes with ending %s" % [cid_t, String(sim.chain_states[cid_t]["ending"])])
	# Save/load restores mid-chain progress, choices & pending resolved chain decision
	sim.reset()
	for cid_o in loader.chain_order:
		if cid_o != "signal_orbit":
			var cs_o4: Dictionary = sim.chain_states[cid_o]
			cs_o4["status"] = "done"
			sim.chain_states[cid_o] = cs_o4
	sim.day = 2
	sim._step_chains()
	sim.choose_decision_option(0)
	sim.day = 4
	var saved_chain_wait := sim.export_save_state()
	sim.reset()
	var imp_wait := sim.import_save_state(saved_chain_wait)
	_assert(bool(imp_wait.get("ok", false)) and String(sim.chain_states["signal_orbit"]["status"]) == "waiting" and int(sim.chain_states["signal_orbit"]["stage"]) == 1 and (sim.chain_states["signal_orbit"]["choices"] as Array) == ["calibrate"], "Save/load restores chain progress & choices")
	sim._step_chains()
	_assert(sim.decision_pending and sim.pending_decision_id == "chain:signal_orbit:1", "Restored chain opens pending stage on saved day")
	var saved_chain_pending := sim.export_save_state()
	sim.reset()
	var imp_pending := sim.import_save_state(saved_chain_pending)
	var p_opts_chk: Array = sim.pending_decision_def.get("options", [])
	_assert(bool(imp_pending.get("ok", false)) and sim.decision_pending and sim.pending_decision_id == "chain:signal_orbit:1" and p_opts_chk.size() == 2 and absf(float(((p_opts_chk[0] as Dictionary).get("effects", {}) as Dictionary).get("comm_pct", 0.0)) - 10.0) < 0.001, "Save/load restores pending chain decision with resolved prev-choice effects")
	sim.choose_decision_option(0)
	_assert(String(sim.chain_states["signal_orbit"]["status"]) == "done" and sim.chain_history.size() == 1, "Restored pending chain decision resolves and completes")

	# 8. Queue Main scene for frame-1 HUD, Overlay, Pause Mask, Schedule Panel, Crew Collapse & SFX integration (M0-4 / M0-5 / M1-3 / M1-4)
	if FileAccess.file_exists("user://tundra_save.json"):
		DirAccess.remove_absolute("user://tundra_save.json")
	if FileAccess.file_exists("user://tundra_achievements.json"):
		DirAccess.remove_absolute("user://tundra_achievements.json")
	if FileAccess.file_exists(SfxPlayer.SETTINGS_PATH):
		DirAccess.remove_absolute(SfxPlayer.SETTINGS_PATH)
	if FileAccess.file_exists("user://tundra_tutorial.json"):
		DirAccess.remove_absolute("user://tundra_tutorial.json")
	var main_packed: PackedScene = load("res://scenes/main.tscn")
	_assert(main_packed != null, "Main scene loads cleanly")
	if main_packed != null:
		_main_node = main_packed.instantiate()
		root.add_child(_main_node)
	else:
		print("Self-check summary: %d passed, %d failed" % [_passed, _failed])
		quit(0 if _failed == 0 else 1)


func _process(_delta: float) -> bool:
	if _scene_checked:
		return true
	_scene_checked = true
	if _main_node != null:
		var st0: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st0.get("ready", false)), "Main HUD initializes cleanly")
		_assert(int(st0.get("sfx_loaded", 0)) == 15, "All 15 CC0 SFX streams loaded (got %d)" % int(st0.get("sfx_loaded", 0)))
		_assert(not bool(st0.get("pause_overlay_visible", true)), "Pause overlay hidden on startup")
		_assert(not bool(st0.get("schedule_open", true)), "Schedule panel hidden on startup")

		# Mute toggle (test toggle_mute directly and keep muted in headless so dummy AudioServer leaves 0 leaked playbacks)
		_assert(not bool(_main_node.sfx.muted), "SFX starts unmuted")
		_assert(_main_node.sfx.toggle_mute(), "Mute toggle silences SFX")
		_assert(not _main_node.sfx.toggle_mute(), "Mute toggle re-enables SFX")
		_main_node.sfx.set_muted(true)

		# Pause mask toggles on speed=0 and hides on resume
		_main_node.sim.set_speed(0.0)
		_main_node.call("_refresh_hud")
		var st_p: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_p.get("paused", false)) and bool(st_p.get("pause_overlay_visible", false)), "Pause sets paused=true and shows pause overlay mask")
		_main_node.sim.set_speed(1.0)
		_main_node.call("_refresh_hud")
		var st_r: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(st_r.get("pause_overlay_visible", true)), "Resuming hides pause overlay mask")

		# 4D Microclimate overlay switching + legend (M0-4 & M1-1)
		_main_node.call("toggle_overlay", "thermal")
		var st_th: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_th.get("overlay", "")) == "thermal" and bool(st_th.get("legend_visible", false)), "Thermal overlay activates with legend")
		_main_node.call("toggle_overlay", "light")
		var st_li: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_li.get("overlay", "")) == "light" and bool(st_li.get("legend_visible", false)), "Light overlay activates and replaces thermal")
		_main_node.call("toggle_overlay", "humidity")
		var st_hu: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_hu.get("overlay", "")) == "humidity" and bool(st_hu.get("legend_visible", false)), "Humidity overlay activates with legend")
		_main_node.call("toggle_overlay", "co2")
		var st_co: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_co.get("overlay", "")) == "co2" and bool(st_co.get("legend_visible", false)), "CO2 overlay activates with legend")
		_main_node.call("toggle_overlay", "co2")
		var st_no: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_no.get("overlay", "")) == "none" and not bool(st_no.get("legend_visible", true)), "Toggling active overlay returns to none and hides legend")

		# Collapsible crew detail panel
		_main_node.call("toggle_crew_collapsed")
		var st_cc: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_cc.get("crew_collapsed", false)) and not bool(st_cc.get("crew_list_visible", true)), "Crew panel collapses and hides detail list")
		_main_node.call("toggle_crew_collapsed")
		var st_ce: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(st_ce.get("crew_collapsed", true)) and bool(st_ce.get("crew_list_visible", false)), "Crew panel expands back cleanly")

		# Hover build/demolish block reason computation
		var h_snow: Dictionary = _main_node.call("compute_hover_info", Vector2i(0, 0), "heater")
		_assert(bool(h_snow.get("blocked", false)) and String(h_snow.get("reason", "")).contains("保温舱"), "Hover on snow in build mode reports blocked reason")
		var h_ok: Dictionary = _main_node.call("compute_hover_info", Vector2i(12, 8), "heater")
		_assert(bool(h_ok.get("visible", false)) and not bool(h_ok.get("blocked", true)), "Hover on empty indoor tile in build mode reports buildable")
		var h_fix: Dictionary = _main_node.call("compute_hover_info", Vector2i(4, 6), "demolish")
		_assert(bool(h_fix.get("blocked", false)) and String(h_fix.get("reason", "")).contains("固定设施"), "Hover on fixed reactor in demolish mode reports blocked reason")

		# Schedule panel toggle & module toggle/repair HUD hooks (M1-3 & M1-4)
		_main_node.call("toggle_schedule_panel")
		var st_sc1: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_sc1.get("schedule_open", false)), "toggle_schedule_panel opens schedule panel")
		_main_node.call("toggle_schedule_panel")
		var st_sc0: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(st_sc0.get("schedule_open", true)), "toggle_schedule_panel closes schedule panel")
		_main_node.view.selected_cell = Vector2i(8, 6)
		_main_node.call("_toggle_selected_module")
		var st_tg: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(st_tg.get("selected_module_enabled", true)), "Selected heater toggles off via HUD action")
		_main_node.call("_toggle_selected_module")
		var st_tg2: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_tg2.get("selected_module_enabled", false)), "Selected heater toggles back on via HUD action")

		# M1-5 / M1-6 / M1-7 HUD hooks: cold storage, manual cook, peak heating mode, event emergency action
		_main_node.call("_toggle_cold_storage_action")
		var st_cs: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_cs.get("cold_storage", false)), "HUD action toggles cold storage ON")
		var hm_hud0 := int(st_cs.get("hot_meals", 0))
		var fd_hud0 := int(st_cs.get("food", 0))
		_main_node.call("_trigger_manual_cook")
		var st_ck: Dictionary = _main_node.call("get_hud_state")
		_assert(int(st_ck.get("hot_meals", 0)) == hm_hud0 + 1 and int(st_ck.get("food", 0)) == fd_hud0 - 2, "HUD manual cook converts 2 fresh food to +1 hot meal")
		var pm0 := String(st_ck.get("peak_heating_mode", ""))
		_main_node.call("_cycle_peak_heating_action")
		var st_pm: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_pm.get("peak_heating_mode", "")) != pm0, "HUD cycles peak heating synergy mode (%s -> %s)" % [pm0, String(st_pm.get("peak_heating_mode", ""))])
		_main_node.sim.trigger_event_forecast("polar_storm", 10.0)
		_main_node.call("_refresh_hud")
		_main_node.call("_trigger_emergency_action")
		var st_ev: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_ev.get("event_mitigated", false)) and String(st_ev.get("event_id", "")) == "polar_storm", "HUD emergency action mitigates forecasted polar_storm")

		# M2-3 / M2-4 HUD hooks: scenario menu switch & decision modal choice
		var st_m2_init: Dictionary = _main_node.call("get_hud_state")
		_assert(int(st_m2_init.get("event_total", 0)) >= 20 and int(st_m2_init.get("decision_event_count", 0)) >= 17, "HUD exposes event library counts (total=%d, decisions=%d)" % [int(st_m2_init.get("event_total", 0)), int(st_m2_init.get("decision_event_count", 0))])
		_assert(String(st_m2_init.get("scenario_id", "")) == "standard_station" and int(st_m2_init.get("scenario_count", 0)) == 3 and int(st_m2_init.get("scenario_days", 0)) == 30, "HUD reports default standard_station scenario (count=3, 30d)")
		_main_node.call("toggle_scenario_panel")
		var st_m2_scp: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_m2_scp.get("scenario_panel_open", false)), "Scenario menu opens from HUD")
		var sc_sel_ok: bool = _main_node.call("select_scenario", "cold_front_outpost")
		var st_m2_out: Dictionary = _main_node.call("get_hud_state")
		_assert(sc_sel_ok and String(st_m2_out.get("scenario_id", "")) == "cold_front_outpost" and int(st_m2_out.get("scenario_days", 0)) == 45 and int(st_m2_out.get("grid_width", 0)) == 20 and not bool(st_m2_out.get("scenario_panel_open", true)), "HUD scenario switch applies outpost 45d 20x12 and closes menu")
		var sc_lab_ok: bool = _main_node.call("select_scenario", "deep_winter_lab")
		var st_m2_lab: Dictionary = _main_node.call("get_hud_state")
		_assert(sc_lab_ok and int(st_m2_lab.get("target_days", 0)) == 60 and int(st_m2_lab.get("grid_height", 0)) == 16, "HUD scenario switch applies lab 60d 26x16")
		_main_node.call("select_scenario", "standard_station")
		var st_m2_back: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_m2_back.get("scenario_id", "")) == "standard_station" and int(st_m2_back.get("target_days", 0)) == 30, "HUD can switch back to standard station")
		_main_node.sim.trigger_decision_event("env_aurora_warm_front")
		_main_node.call("_refresh_hud")
		var st_m2_dec: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_m2_dec.get("decision_pending", false)) and String(st_m2_dec.get("decision_name", "")) == "极光暖流", "Pending decision appears in HUD state")
		_main_node.call("_choose_decision", 0)
		_main_node.call("_refresh_hud")
		var st_m2_dec2: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(st_m2_dec2.get("decision_pending", true)) and int(st_m2_dec2.get("decision_choice_count", 0)) >= 1 and int(st_m2_dec2.get("modifier_count", 0)) >= 1, "HUD choice resolves decision and applies ongoing modifier")

		# M2-5 / M2-6 HUD hooks: tech tree panel & unlock, stats panel & live sampling
		_main_node.sim.reset()
		_main_node.call("_refresh_hud")
		var st_tk0: Dictionary = _main_node.call("get_hud_state")
		_assert(int(st_tk0.get("tech_count", 0)) == 12 and int(st_tk0.get("tech_branch_count", 0)) == 4 and int(st_tk0.get("tech_unlocked_count", -1)) == 0, "HUD reports 12 techs / 4 branches / 0 unlocked")
		_assert(float(st_tk0.get("research_points", 0.0)) >= 11.9 and float(st_tk0.get("work_hours", 0.0)) >= 11.9, "HUD exposes research points & work hours")
		_main_node.call("toggle_tech_panel")
		var st_tk1: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_tk1.get("tech_panel_open", false)), "toggle_tech_panel opens tech tree panel")
		_main_node.call("_unlock_next_in_branch", 0)
		var st_tk2: Dictionary = _main_node.call("get_hud_state")
		_assert(int(st_tk2.get("tech_unlocked_count", 0)) == 1 and (st_tk2.get("tech_unlocked_ids", []) as Array).has("energy_cells"), "HUD branch shortcut unlocks energy tier-1 tech")
		_assert(float(st_tk2.get("tech_battery_cap_mult", 1.0)) > 1.2, "HUD tech unlock applies live battery capacity multiplier")
		_main_node.call("toggle_tech_panel")
		var st_tk3: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(st_tk3.get("tech_panel_open", true)), "toggle_tech_panel closes tech tree panel")
		_main_node.call("toggle_stats_panel")
		var st_st1: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_st1.get("stats_panel_open", false)), "toggle_stats_panel opens stats & trend panel")
		_main_node.sim.step(2.2)
		_main_node.call("_refresh_hud")
		var st_st2: Dictionary = _main_node.call("get_hud_state")
		_assert(float(st_st2.get("total_power_generated", 0.0)) > 0.0 and int(st_st2.get("stat_samples_count", 0)) >= 2 and int(st_st2.get("stat_history_days", 0)) >= 1, "Stats panel exposes live power totals, samples and daily history")
		_main_node.call("toggle_stats_panel")
		var st_st3: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(st_st3.get("stats_panel_open", true)), "toggle_stats_panel closes stats panel")

		# M3-1 / M3-4 HUD hooks: crew traits & morale state, manual save/load, day-end auto-save, corrupt rejection
		_main_node.sim.reset()
		_main_node.call("_refresh_hud")
		var st_m3_init: Dictionary = _main_node.call("get_hud_state")
		var cs0_m3: Dictionary = (st_m3_init.get("crew_states", []) as Array)[0]
		_assert((cs0_m3.get("traits", []) as Array).size() == 2 and cs0_m3.has("morale_state") and float(cs0_m3.get("efficiency", 0.0)) > 0.0, "HUD crew states expose 2 traits, morale state and efficiency")
		_assert(int(st_m3_init.get("save_version", 0)) == 2, "HUD exposes save format version 2")
		_main_node.sim.day = 4
		_main_node.sim.materials = 172
		_main_node.sim.try_build(12, 8, "heater")
		_main_node.call("_refresh_hud")
		var ms_res: Dictionary = _main_node.call("manual_save")
		var st_sv1: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(ms_res.get("ok", false)) and bool(st_sv1.get("save_exists", false)) and bool(st_sv1.get("save_valid", false)) and int(st_sv1.get("save_meta_day", 0)) == 4 and String(st_sv1.get("save_kind", "")) == "manual", "HUD manual_save writes valid save at day 4")
		_main_node.sim.day = 11
		_main_node.sim.materials = 999
		var ml_res: Dictionary = _main_node.call("manual_load")
		var st_sv2: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(ml_res.get("ok", false)) and _main_node.sim.day == 4 and _main_node.sim.materials == 137 and bool(st_sv2.get("save_last_ok", false)), "HUD manual_load restores day 4 & materials 137")
		_main_node.sim.day = 7
		_main_node.call("_on_day_sfx", 7)
		var st_sv3: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_sv3.get("save_valid", false)) and String(st_sv3.get("save_kind", "")) == "auto" and int(st_sv3.get("save_meta_day", 0)) == 7, "Day-end hook writes auto save at day 7")
		_write_text_file("user://tundra_save.json", "corrupted!!")
		var ml_bad: Dictionary = _main_node.call("manual_load")
		var st_sv4: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(ml_bad.get("ok", true)) and not bool(st_sv4.get("save_last_ok", true)) and _main_node.sim.day == 7 and String(st_sv4.get("save_reason", "")).contains("损坏"), "Corrupt save rejected by HUD load and run preserved")
		if _main_node._save_manager != null:
			_main_node._save_manager.clear_save()
		if FileAccess.file_exists("user://tundra_save.json"):
			DirAccess.remove_absolute("user://tundra_save.json")

		# M3-5 HUD hooks: difficulty mode switching via scenario panel & pressure curve
		_main_node.call("select_scenario", "standard_station")
		_main_node.call("toggle_scenario_panel")
		var st_dm0: Dictionary = _main_node.call("get_hud_state")
		_assert(int(st_dm0.get("difficulty_count", 0)) == 3 and String(st_dm0.get("difficulty_mode", "")) == "standard" and String(st_dm0.get("difficulty_name", "")) == "标准", "HUD reports 3 difficulty modes with standard active")
		_main_node.call("_select_difficulty_by_index", 1)
		var st_dm1: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_dm1.get("difficulty_mode", "")) == "severe" and String(st_dm1.get("difficulty_name", "")) == "严寒" and bool(st_dm1.get("scenario_panel_open", false)), "HUD difficulty switch to severe resets run and keeps menu open")
		_main_node.sim.day = 16
		_main_node.sim._update_difficulty_pressure()
		_main_node.call("_refresh_hud")
		var st_dm2: Dictionary = _main_node.call("get_hud_state")
		_assert(float(st_dm2.get("pressure_factor", 0.0)) > 0.45 and float(st_dm2.get("pressure_outdoor_delta", 0.0)) < -3.0 and float(st_dm2.get("pressure_wear_mult", 1.0)) > 1.5, "HUD exposes day-16 severe pressure curve cold/wear values")
		_main_node.call("_select_difficulty_by_index", 2)
		var st_dm3: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_dm3.get("is_endless", false)) and int(st_dm3.get("target_days", -1)) == 0 and String(st_dm3.get("difficulty_mode", "")) == "endless", "HUD endless mode removes deadline (target_days=0)")
		_main_node.sim.day = 99
		_main_node.sim.comm_repair_pct = 30.0
		_main_node.sim.step(0.2)
		_assert(_main_node.sim.game_outcome == "playing", "HUD endless mode survives past deadline without defeat")
		_main_node.call("toggle_scenario_panel")
		_main_node.call("select_difficulty_mode", "standard")
		var st_dm4: Dictionary = _main_node.call("get_hud_state")
		_assert(String(st_dm4.get("difficulty_mode", "")) == "standard" and int(_main_node.sim.target_days) == 30, "HUD switches back to standard 30-day mode")

		# M3-2 HUD hooks: cross-day chain decision modal, endings & summaries
		var st_ch0: Dictionary = _main_node.call("get_hud_state")
		_assert(int(st_ch0.get("chain_count", 0)) == 4 and (st_ch0.get("chain_summaries", []) as Array).size() == 4, "HUD exposes 4 event chains & summaries")
		for cid_mo in _main_node.config_loader.chain_order:
			if cid_mo != "signal_orbit":
				var cs_mo: Dictionary = _main_node.sim.chain_states[cid_mo]
				cs_mo["status"] = "done"
				_main_node.sim.chain_states[cid_mo] = cs_mo
		_main_node.sim.day = 2
		_main_node.sim._step_chains()
		_main_node.call("_refresh_hud")
		var st_ch1: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(st_ch1.get("decision_pending", false)) and String(st_ch1.get("decision_id", "")).begins_with("chain:signal_orbit:"), "Chain stage appears in HUD decision modal (%s)" % String(st_ch1.get("decision_id", "")))
		_main_node.call("_choose_decision", 0)
		_main_node.sim.day = 4
		_main_node.sim._step_chains()
		_main_node.call("_choose_decision", 0)
		_main_node.call("_refresh_hud")
		var st_ch2: Dictionary = _main_node.call("get_hud_state")
		_assert(int(st_ch2.get("chains_done", 0)) >= 1 and String(st_ch2.get("chain_last_ending", "")) == "深空回声" and int(st_ch2.get("chain_history_count", 0)) >= 1, "HUD reports completed chain ending 深空回声 (%s)" % String(st_ch2.get("chain_last_ending", "")))

		# M3-3 HUD hooks: achievement list, unlock popup & persistence
		var st_ach0: Dictionary = _main_node.call("get_hud_state")
		_assert(int(st_ach0.get("achievements_total", 0)) == 15, "HUD exposes 15 achievements total (got %d)" % int(st_ach0.get("achievements_total", 0)))
		var ach_before_m: int = int(st_ach0.get("achievements_unlocked_count", 0))
		_main_node.sim.total_cooked_batches = int(_main_node.sim.total_cooked_batches) + 4
		_main_node.sim.comm_repair_pct = 60.0
		var ach_new_m: Array = _main_node.call("_check_achievements")
		var st_ach1: Dictionary = _main_node.call("get_hud_state")
		_assert(ach_new_m.size() >= 1 and int(st_ach1.get("achievements_unlocked_count", 0)) > ach_before_m, "Main scene evaluates achievements and unlocks new ones (count=%d)" % int(st_ach1.get("achievements_unlocked_count", 0)))
		_assert(bool(st_ach1.get("achievement_popup_visible", false)) and not String(st_ach1.get("achievement_popup_name", "")).is_empty(), "Achievement unlock shows popup with name (%s)" % String(st_ach1.get("achievement_popup_name", "")))
		if _main_node._achievement_manager != null:
			_main_node._achievement_manager.clear_progress()

		# --- M4-1: seven event SFX classes + master volume / mute persistence ---
		print("Running M4-1 audio checks...")
		var m4_sfx: SfxPlayer = _main_node.sfx
		_assert(m4_sfx.has_stream("storm") and m4_sfx.has_stream("victory") and m4_sfx.has_stream("defeat"), "M4-1 storm/victory/defeat streams loaded")
		_assert(m4_sfx.get_volume_percent() == 80, "M4-1 default master volume is 80%% (got %d%%)" % m4_sfx.get_volume_percent())
		_assert(is_equal_approx(m4_sfx.set_volume_percent(140), 1.0) and m4_sfx.get_volume_percent() == 100, "M4-1 volume clamps to 100%%")
		_assert(is_equal_approx(m4_sfx.set_volume_percent(-30), 0.0) and m4_sfx.get_volume_percent() == 0, "M4-1 volume clamps to 0%%")
		m4_sfx.set_volume_percent(55)
		_assert(FileAccess.file_exists(SfxPlayer.SETTINGS_PATH), "M4-1 volume change writes user:// audio settings")
		var audio_raw := FileAccess.get_file_as_string(SfxPlayer.SETTINGS_PATH)
		_assert(audio_raw.contains("0.55") and audio_raw.contains("\"muted\":true"), "M4-1 audio settings stores muted=true & volume=0.55 (%s)" % audio_raw.strip_edges())
		var sfx_reload := SfxPlayer.new()
		_main_node.add_child(sfx_reload)
		_assert(sfx_reload.muted and sfx_reload.get_volume_percent() == 55, "M4-1 new SfxPlayer restores persisted mute & volume (muted=%s, vol=%d%%)" % [str(sfx_reload.muted), sfx_reload.get_volume_percent()])
		_main_node.remove_child(sfx_reload)
		sfx_reload.free()
		m4_sfx.set_muted(true)
		m4_sfx.set_volume_percent(80)
		_main_node.call("select_scenario", "standard_station")
		_main_node.call("_select_tool", "heater")
		_main_node.call("_on_grid_left_click", Vector2i(12, 8))
		var gi_harv: int = _main_node.sim.grid.idx(10, 6)
		_main_node.sim.grid.crop_progress[gi_harv] = 1.0
		var harv_res_m4: Dictionary = _main_node.sim.try_harvest(10, 6)
		_main_node.sim.add_fresh_food("frost_sprout", 4, 100.0)
		var cook_res_m4: Dictionary = _main_node.sim.try_cook_hot_meal(false)
		var fault_res_m4: Dictionary = _main_node.sim.trigger_module_fault(12, 8)
		var storm_res_m4: Dictionary = _main_node.sim.trigger_event_now("polar_storm")
		_main_node.sim._finish_game("victory", "M4-1 test")
		_main_node.sim._finish_game("defeat", "M4-1 test")
		_assert(bool(harv_res_m4.get("ok", false)), "M4-1 harvest event executes for wiring test")
		_assert(bool(cook_res_m4.get("ok", false)), "M4-1 cook event executes for wiring test (%s)" % String(cook_res_m4.get("reason", "ok")))
		_assert(bool(fault_res_m4.get("ok", false)), "M4-1 fault event executes for wiring test")
		_assert(bool(storm_res_m4.get("ok", false)), "M4-1 polar storm event executes for wiring test")
		_assert(m4_sfx.get_play_count("build") >= 1, "M4-1 build event triggers build SFX")
		_assert(m4_sfx.get_play_count("harvest") >= 1, "M4-1 harvest event triggers harvest SFX")
		_assert(m4_sfx.get_play_count("cook") >= 1, "M4-1 cook event triggers cook SFX")
		_assert(m4_sfx.get_play_count("fault") >= 1, "M4-1 module fault triggers fault SFX")
		_assert(m4_sfx.get_play_count("storm") >= 1, "M4-1 polar storm triggers storm SFX")
		_assert(m4_sfx.get_play_count("victory") >= 1 and m4_sfx.get_play_count("defeat") >= 1, "M4-1 victory/defeat outcomes trigger distinct SFX")
		_assert(String(m4_sfx.get_last_played()) == "defeat", "M4-1 last played SFX after defeat is defeat")

		# --- M4-2: skippable/replayable 5-step interactive tutorial ---
		print("Running M4-2 tutorial checks...")
		_main_node.call("select_scenario", "standard_station")
		_main_node.call("tutorial_replay")
		var tu0: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(tu0.get("tutorial_visible", false)) and String(tu0.get("tutorial_status", "")) == "pending" and int(tu0.get("tutorial_step_index", -1)) == 0 and String(tu0.get("tutorial_step_key", "")) == "heat" and int(tu0.get("tutorial_total", 0)) == 5, "M4-2 tutorial starts at step 1/5 heat")
		_main_node.call("tutorial_skip")
		var tu_skip: Dictionary = _main_node.call("get_hud_state")
		_assert(not bool(tu_skip.get("tutorial_visible", true)) and String(tu_skip.get("tutorial_status", "")) == "skipped" and bool(tu_skip.get("tutorial_skipped", false)), "M4-2 skip button hides guide and marks skipped")
		_assert(FileAccess.get_file_as_string("user://tundra_tutorial.json").contains("skipped"), "M4-2 skipped state persisted to user://")
		_main_node.call("_load_tutorial_state")
		_main_node.call("_refresh_tutorial_ui")
		_assert(String((_main_node.call("get_hud_state") as Dictionary).get("tutorial_status", "")) == "skipped", "M4-2 reload keeps skipped tutorial state")
		_main_node.call("tutorial_replay")
		var tu_rp: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(tu_rp.get("tutorial_visible", false)) and int(tu_rp.get("tutorial_step_index", -1)) == 0, "M4-2 replay restarts guide at step 1")
		_main_node.call("_select_tool", "heater")
		_main_node.call("_on_grid_left_click", Vector2i(12, 8))
		var tu1: Dictionary = _main_node.call("get_hud_state")
		_assert(int(tu1.get("tutorial_step_index", -1)) == 1 and String(tu1.get("tutorial_step_key", "")) == "plant", "M4-2 step1 building heat advances to step2 plant")
		_main_node.call("_select_tool", "planter")
		_main_node.call("_on_grid_left_click", Vector2i(13, 8))
		var tu2: Dictionary = _main_node.call("get_hud_state")
		_assert(int(tu2.get("tutorial_step_index", -1)) == 2 and String(tu2.get("tutorial_step_key", "")) == "speed", "M4-2 step2 building planter advances to step3 speed")
		_main_node.call("_change_sim_speed", 2.0)
		var tu3: Dictionary = _main_node.call("get_hud_state")
		_assert(int(tu3.get("tutorial_step_index", -1)) == 3 and String(tu3.get("tutorial_step_key", "")) == "harvest", "M4-2 step3 speed change advances to step4 harvest")
		var gi_tut: int = _main_node.sim.grid.idx(10, 6)
		_main_node.sim.grid.crop_progress[gi_tut] = 1.0
		_main_node.sim.try_harvest(10, 6)
		var tu4: Dictionary = _main_node.call("get_hud_state")
		_assert(int(tu4.get("tutorial_step_index", -1)) == 4 and String(tu4.get("tutorial_step_key", "")) == "comm", "M4-2 step4 harvesting advances to step5 comm")
		_main_node.sim.comm_repair_pct = minf(100.0, _main_node.sim.comm_repair_pct + 1.0)
		_main_node.call("_check_tutorial_progress")
		var tu5: Dictionary = _main_node.call("get_hud_state")
		_assert(String(tu5.get("tutorial_status", "")) == "completed" and bool(tu5.get("tutorial_completed", false)) and not bool(tu5.get("tutorial_visible", true)), "M4-2 step5 comm progress completes tutorial and hides panel")
		_assert(FileAccess.get_file_as_string("user://tundra_tutorial.json").contains("completed"), "M4-2 completion persisted to user://")
		_main_node.call("tutorial_replay")
		var tu6: Dictionary = _main_node.call("get_hud_state")
		_assert(bool(tu6.get("tutorial_visible", false)) and int(tu6.get("tutorial_step_index", -1)) == 0 and String(tu6.get("tutorial_status", "")) == "pending", "M4-2 tutorial can be replayed after completion")
		_main_node.call("tutorial_skip")
		if FileAccess.file_exists("user://tundra_tutorial.json"):
			DirAccess.remove_absolute("user://tundra_tutorial.json")
		if FileAccess.file_exists(SfxPlayer.SETTINGS_PATH):
			DirAccess.remove_absolute(SfxPlayer.SETTINGS_PATH)
		_main_node.sfx.set_muted(true)
		if FileAccess.file_exists(SfxPlayer.SETTINGS_PATH):
			DirAccess.remove_absolute(SfxPlayer.SETTINGS_PATH)

		# --- M4-3: static base-map cache + MultiMesh entity batches + stress mode ---
		print("Running M4-3 rendering performance checks...")
		_main_node.call("select_scenario", "standard_station")
		var rstats0: Dictionary = _main_node.view.get_render_stats()
		_assert(int(rstats0.get("static_base_tiles", 0)) == 308, "M4-3 static base cache covers all 22x14=308 tiles (got %d)" % int(rstats0.get("static_base_tiles", 0)))
		_assert(int(rstats0.get("entity_batch_layers", 0)) >= 2, "M4-3 module/crop sprites batched into >=2 MultiMesh layers (got %d)" % int(rstats0.get("entity_batch_layers", 0)))
		var g43: GreenhouseGrid = _main_node.sim.grid
		var expected_inst := 0
		for i43 in range(g43.terrain.size()):
			if not g43.module_ids[i43].is_empty():
				expected_inst += 1
				if g43.module_ids[i43] == "planter" and not g43.crop_ids[i43].is_empty():
					expected_inst += 1
		_assert(int(rstats0.get("entity_batch_instances", 0)) == expected_inst, "M4-3 MultiMesh batch instances match all module+crop entities (%d)" % expected_inst)
		_assert(int(rstats0.get("particle_instances", 0)) == 140 and int(rstats0.get("rendered_entities_total", 0)) == 140 + expected_inst, "M4-3 default scene renders 140 snow particles + %d batched entities" % expected_inst)
		var base_layer43: StaticBaseLayer = _main_node.view._base_layer
		var builds_before: int = base_layer43.build_count
		var changed_43: bool = base_layer43.sync_if_needed()
		_assert(not changed_43 and base_layer43.build_count == builds_before, "M4-3 static base map stays cached across frames (no per-frame rebuild, builds=%d)" % base_layer43.build_count)
		_assert(not base_layer43._dirty, "M4-3 static base cache clean flag remains false after sync")
		var ent_layer43: EntityBatchLayer = _main_node.view._entity_layer
		var ent_rebuilds_before: int = ent_layer43.rebuild_count
		ent_layer43.refresh()
		_assert(ent_layer43.rebuild_count == ent_rebuilds_before, "M4-3 MultiMesh entity batches skip rebuild when state unchanged")
		_main_node.call("_select_tool", "heater")
		_main_node.call("_on_grid_left_click", Vector2i(12, 8))
		ent_layer43.refresh()
		_assert(ent_layer43.rebuild_count == ent_rebuilds_before + 1 and ent_layer43.last_instance_total == expected_inst + 1, "M4-3 building a module refreshes MultiMesh batches once (+1 instance)")
		_main_node.call("_select_tool", "inspect")
		var perf_toggled_on: bool = _main_node.call("toggle_perf_overlay")
		var st_perf_on: Dictionary = _main_node.call("get_hud_state")
		_assert(perf_toggled_on and bool(st_perf_on.get("perf_overlay_visible", false)), "M4-3 F3/perf overlay toggles on")
		var perf_toggled_off: bool = _main_node.call("toggle_perf_overlay")
		_assert(not perf_toggled_off and not bool((_main_node.call("get_hud_state") as Dictionary).get("perf_overlay_visible", true)), "M4-3 perf overlay toggles off")
		var stress_view := GreenhouseView.new()
		root.add_child(stress_view)
		stress_view.setup(_main_node.sim, true)
		var sstats43: Dictionary = stress_view.get_render_stats()
		_assert(bool(sstats43.get("stress_mode", false)) and int(sstats43.get("particle_instances", 0)) == 640, "M4-3 stress mode configures 640 real snow particles")
		_assert(int(sstats43.get("rendered_entities_total", 0)) >= 500, "M4-3 stress scene renders >=500 entities/particles (%d)" % int(sstats43.get("rendered_entities_total", 0)))
		_assert(stress_view._snow_mm != null and stress_view._snow_mm.multimesh != null and stress_view._snow_mm.multimesh.instance_count == 640, "M4-3 stress MultiMesh really holds 640 instances")
		root.remove_child(stress_view)
		stress_view.free()

		root.remove_child(_main_node)
		_main_node.free()
		_main_node = null

	print("Self-check summary: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
	return true


func _write_text_file(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true
