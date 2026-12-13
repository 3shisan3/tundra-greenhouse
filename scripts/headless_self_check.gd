extends SceneTree

var _passed: int = 0
var _failed: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("[FAIL] %s" % msg)


func _initialize() -> void:
	print("=== tundra-greenhouse headless self-check ===")
	var loader := ConfigLoader.new()
	_assert(loader.load_all(), "ConfigLoader.load_all() succeeds")
	_assert(loader.buildable_ids.size() == 6, "6 buildable modules loaded (got %d)" % loader.buildable_ids.size())
	_assert(loader.crops.size() >= 3, "At least 3 crops loaded")
	_assert(loader.crew_defs.size() == 4, "4 crew defs loaded")

	var sim := GreenhouseSimulation.new()
	sim.setup(loader)
	_assert(sim.grid.width == 22 and sim.grid.height == 14, "Grid size is 22x14")
	_assert(sim.grid.terrain.size() == 22 * 14, "Flat terrain array matches grid cells")
	_assert(sim.grid.module_ids[sim.grid.idx(4, 6)] == "reactor", "Fixed reactor placed at (4,6)")
	_assert(sim.grid.module_ids[sim.grid.idx(17, 6)] == "comm_tower", "Fixed comm_tower placed at (17,6)")
	_assert(sim.active_planters == 3, "3 starter planters active")

	# Build & Demolish validation (M0-1)
	var out_res := sim.try_build(0, 0, "planter")
	_assert(not bool(out_res.get("ok", false)), "Reject building on outdoor snow")
	var mat_before := sim.materials
	var ok_build := sim.try_build(12, 8, "heater")
	_assert(bool(ok_build.get("ok", false)), "Allow building heater inside greenhouse")
	_assert(sim.materials == mat_before - 35, "Building heater deducts 35 materials")
	var dup_build := sim.try_build(12, 8, "planter")
	_assert(not bool(dup_build.get("ok", false)), "Reject building on occupied tile")
	var fixed_demo := sim.try_demolish(4, 6)
	_assert(not bool(fixed_demo.get("ok", false)), "Reject demolishing fixed reactor")
	var ok_demo := sim.try_demolish(12, 8)
	_assert(bool(ok_demo.get("ok", false)), "Allow demolishing built heater")
	_assert(sim.materials == mat_before - 35 + int(round(35.0 * 0.75)), "Demolish refunds 75% materials")

	# Time progression & pause/speed (M0-2)
	sim.set_speed(0.0)
	var t0 := sim.total_sim_seconds
	sim.step(5.0)
	_assert(absf(sim.total_sim_seconds - t0) < 0.0001, "Pause freezes simulation time")
	sim.set_speed(2.0)
	sim.step(10.0)
	_assert(absf(sim.total_sim_seconds - 20.0) < 0.01, "2x speed advances 20 sim seconds for 10 real seconds")
	_assert(sim.slot_index == 1, "Advancing 20s crosses first 18s slot into slot 1")
	# Advance full day (total >= 72s)
	for _k in range(12):
		sim.step(3.0)
	_assert(sim.day >= 2, "Advancing >= 72 sim seconds wraps to Day 2 (day=%d)" % sim.day)

	# Power & Battery balance (M0-2)
	sim.reset()
	var base_use := sim.power_use
	_assert(sim.power_gen >= 40.0 and base_use > 0.0, "Reactor generates power and station consumes power")
	# Build 4 heaters to trigger net negative power and drain battery
	for hx in [12, 13, 14, 15]:
		sim.try_build(hx, 9, "heater")
	_assert(sim.net_power < 0.0, "Adding 4 heaters creates power deficit (net=%.1f)" % sim.net_power)
	var bat_start := sim.battery_charge
	sim.step(4.0)
	_assert(sim.battery_charge < bat_start, "Power deficit drains battery charge")

	# Thermal gradient (M0-2)
	sim.reset()
	for _s in range(24):
		sim.step(0.5)
	var near_heater := sim.grid.temperature[sim.grid.idx(8, 6)]
	var far_corner := sim.grid.temperature[sim.grid.idx(18, 11)]
	var snow_temp := sim.grid.temperature[sim.grid.idx(0, 0)]
	_assert(near_heater > far_corner + 2.0, "Heater tile (%.1fC) is warmer than far corner (%.1fC)" % [near_heater, far_corner])
	_assert(far_corner > snow_temp + 10.0, "Indoor greenhouse (%.1fC) is warmer than snowfield (%.1fC)" % [far_corner, snow_temp])

	# Crop growth & harvest loop (M0-2)
	sim.reset()
	var food_before := sim.food
	var planter_i := sim.grid.idx(10, 6)
	var p_start := sim.grid.crop_progress[planter_i]
	# Warm & lit planter should mature within simulated time
	for _g in range(180):
		sim.step(0.5)
	_assert(sim.grid.crop_progress[planter_i] > p_start, "Crop progresses under heat & light")
	_assert(sim.grid.crop_progress[planter_i] >= 1.0, "Starter planter reaches maturity (%.2f)" % sim.grid.crop_progress[planter_i])
	var hres := sim.try_harvest(10, 6)
	_assert(bool(hres.get("ok", false)), "Harvesting mature planter succeeds")
	_assert(sim.food > food_before, "Harvest adds food (%d -> %d)" % [food_before, sim.food])
	_assert(sim.grid.crop_progress[planter_i] < 0.05, "Harvested planter automatically re-sows")

	# Freezing stalls crop growth
	var cold_cell := Vector2i(18, 2)
	sim.try_build(cold_cell.x, cold_cell.y, "planter")
	var ci := sim.grid.idx(cold_cell.x, cold_cell.y)
	sim.grid.temperature[ci] = -5.0
	sim._step_crops(5.0)
	_assert(sim.grid.crop_progress[ci] == 0.0 and sim.grid.crop_frost_damage[ci] > 0.0, "Sub-zero cell stalls crop growth and accrues frost damage")

	print("Self-check summary: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
