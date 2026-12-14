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
	print("=== tundra-greenhouse headless self-check (M0 full suite) ===")
	var loader := ConfigLoader.new()
	_assert(loader.load_all(), "ConfigLoader.load_all() succeeds")
	_assert(loader.buildable_ids.size() == 6, "6 buildable modules loaded (got %d)" % loader.buildable_ids.size())
	_assert(loader.crops.size() >= 6, "At least 6 crops loaded for M1-2 (got %d)" % loader.crops.size())
	_assert(loader.crew_defs.size() == 4, "4 crew defs loaded")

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

	# 6. Crew needs, rest pod, collapse & comm repair (M0-3)
	sim.reset()
	_assert(sim.alive_crew_count == 4 and sim.game_outcome == "playing", "4 crew start alive in playing state")
	var ag0: Dictionary = sim.crew_agents[0]
	ag0["hunger"] = 30.0
	ag0["pos"] = sim.grid.cell_to_world_center(4, 4)
	sim.crew_agents[0] = ag0
	var f_pre := sim.food
	sim.step(0.5)
	_assert(sim.food < f_pre and float(sim.crew_agents[0]["hunger"]) > 55.0, "Hungry crew eats at kitchen hub and restores hunger")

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

	# 8. Queue Main scene for frame-1 HUD, Overlay, Pause Mask, Crew Collapse & SFX integration (M0-4 / M0-5)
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
		_assert(int(st0.get("sfx_loaded", 0)) == 8, "All 8 Kenney CC0 SFX streams loaded (got %d)" % int(st0.get("sfx_loaded", 0)))
		_assert(not bool(st0.get("pause_overlay_visible", true)), "Pause overlay hidden on startup")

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

		root.remove_child(_main_node)
		_main_node.free()
		_main_node = null

	print("Self-check summary: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
	return true
