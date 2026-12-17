extends SceneTree
## M3-6 balance regression: batch headless strategy runs across the 30/45/60-day scenarios.
## Verifies early/mid/late feasible solutions, failure boundaries (deadline + starvation)
## and asserts zero deadlocks / non-finite states. Exit code 0 iff all checks pass.
##
## Run: & "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\tundra-greenhouse" --script "res://tools/balance_regression.gd"

const DT: float = 1.0

var loader: ConfigLoader
var passed: int = 0
var failed: int = 0
var deadlocks: int = 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		passed += 1
		print("  [PASS] %s" % msg)
	else:
		failed += 1
		printerr("  [FAIL] %s" % msg)


func _find_free_cell(sim: GreenhouseSimulation, prefer: Vector2i) -> Vector2i:
	var r: Rect2i = sim.grid.indoor_rect
	var best := Vector2i(-1, -1)
	var best_d := 1e9
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var i := sim.grid.idx(x, y)
			if sim.grid.terrain[i] != GreenhouseGrid.TERRAIN_FLOOR:
				continue
			if not sim.grid.module_ids[i].is_empty():
				continue
			var d := (x - prefer.x) * (x - prefer.x) + (y - prefer.y) * (y - prefer.y)
			if d < best_d:
				best_d = d
				best = Vector2i(x, y)
	return best


func _try_build_near(sim: GreenhouseSimulation, mid: String, prefer: Vector2i) -> bool:
	var c := _find_free_cell(sim, prefer)
	if c.x < 0:
		return false
	if not bool(sim.grid.can_build(c.x, c.y, mid, sim.materials).get("ok", false)):
		return false
	return bool(sim.try_build(c.x, c.y, mid).get("ok", false))


func _apply_no_comm_schedule(sim: GreenhouseSimulation) -> void:
	var slot_cnt := maxi(sim.slots.size(), 4)
	for i in range(4):
		for s in range(slot_cnt):
			var duty := "farm"
			if i == 0:
				duty = "repair"
			elif i == 1:
				duty = "farm"
			elif i == 2:
				duty = "cook" if s < slot_cnt / 2 else "farm"
			else:
				duty = "farm"
			sim.set_crew_schedule(i, s, duty)


func _apply_all_rest_schedule(sim: GreenhouseSimulation) -> void:
	var slot_cnt := maxi(sim.slots.size(), 4)
	for i in range(4):
		for s in range(slot_cnt):
			sim.set_crew_schedule(i, s, "rest")


func _setup_steady_sim(sid: String) -> GreenhouseSimulation:
	var sim := GreenhouseSimulation.new()
	sim.setup(loader)
	sim.set_scenario(sid)
	sim.set_speed(1.0)
	var r: Rect2i = sim.grid.indoor_rect
	var center := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
	_try_build_near(sim, "water_recycler", center)
	_try_build_near(sim, "heat_pump", center)
	if r.size.x * r.size.y > 180:
		_try_build_near(sim, "heat_pump", center)
		_try_build_near(sim, "heat_pump", center)
	_apply_no_comm_schedule(sim)
	return sim


func _policy_tick(sim: GreenhouseSimulation, allow_lamp_build: bool) -> void:
	if sim.has_pending_decision():
		var opts: Array = sim.get_pending_decision_summary().get("options", [])
		var picked := false
		for o in opts:
			if o is Dictionary and sim.is_decision_option_available(int((o as Dictionary).get("index", 0))):
				sim.choose_decision_option(int((o as Dictionary).get("index", 0)))
				picked = true
				break
		if not picked:
			sim.choose_decision_option(0)
	if sim.event_state != "calm" and not sim.event_mitigated:
		sim.try_emergency_response()
	if allow_lamp_build and sim.day <= 3 and sim.materials >= 60 and sim.power_use + 4.0 <= sim.power_gen - 2.0:
		var r: Rect2i = sim.grid.indoor_rect
		var center := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
		_try_build_near(sim, "grow_lamp", center)


func _finite_state(sim: GreenhouseSimulation) -> bool:
	return is_finite(sim.water) and is_finite(sim.avg_indoor_temp) and is_finite(sim.comm_repair_pct) and is_finite(sim.battery_charge) and sim.alive_crew_count >= 0 and sim.alive_crew_count <= 4


func _run_rush(sid: String, target_days: int) -> Dictionary:
	var sim := GreenhouseSimulation.new()
	sim.setup(loader)
	sim.set_scenario(sid)
	sim.set_speed(1.0)
	var r: Rect2i = sim.grid.indoor_rect
	var center := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
	_try_build_near(sim, "water_recycler", center)
	_try_build_near(sim, "heat_pump", center)
	if r.size.x * r.size.y > 180:
		_try_build_near(sim, "heat_pump", center)
		_try_build_near(sim, "heat_pump", center)
	# default balanced schedule (comm specialist works comm shifts) + opportunistic lamp
	var max_steps := int((target_days + 2) * 72.0 / DT)
	var steps := 0
	var timeout := false
	while sim.game_outcome == "playing":
		_policy_tick(sim, true)
		sim.step(DT)
		steps += 1
		if steps >= max_steps:
			timeout = true
			break
	if timeout:
		deadlocks += 1
	return {
		"outcome": sim.game_outcome, "day": sim.day, "alive": sim.alive_crew_count,
		"comm": sim.comm_repair_pct, "steps": steps, "timeout": timeout, "finite": _finite_state(sim),
		"faults": sim.total_faults, "food": sim.food, "water": sim.water,
	}


func _run_starvation(sid: String, target_days: int) -> Dictionary:
	var sim := GreenhouseSimulation.new()
	sim.setup(loader)
	sim.set_scenario(sid)
	sim.set_speed(1.0)
	_apply_all_rest_schedule(sim)
	var max_steps := int((target_days + 2) * 72.0 / DT)
	var steps := 0
	var timeout := false
	while sim.game_outcome == "playing":
		_policy_tick(sim, false)
		sim.step(DT)
		steps += 1
		if steps >= max_steps:
			timeout = true
			break
	if timeout:
		deadlocks += 1
	return {
		"outcome": sim.game_outcome, "day": sim.day, "alive": sim.alive_crew_count,
		"reason": sim.outcome_reason, "steps": steps, "timeout": timeout, "finite": _finite_state(sim),
	}


func _run_survival_and_snapshots(sid: String, target_days: int, mid_day: int, late_day: int) -> Dictionary:
	var sim := _setup_steady_sim(sid)
	var check_day_early := maxi(2, int(ceil(float(target_days) / 3.0)))
	var check_day_late := maxi(3, int(ceil(float(target_days) * 2.0 / 3.0)))
	var mid_snapshot: Dictionary = {}
	var late_snapshot: Dictionary = {}
	var checkpoints: Array = []
	var last_day_playing := false
	var max_steps := int((target_days + 2) * 72.0 / DT)
	var steps := 0
	var timeout := false
	var prev_day := sim.day
	var prev_sec := sim.total_sim_seconds
	var day_stalled := false
	var min_alive := 4
	var min_temp := 999.0
	var max_faults := 0
	while sim.game_outcome == "playing":
		_policy_tick(sim, true)
		sim.step(DT)
		steps += 1
		if sim.total_sim_seconds <= prev_sec - 0.0001 and sim.day == prev_day:
			day_stalled = true
		prev_sec = sim.total_sim_seconds
		min_alive = mini(min_alive, sim.alive_crew_count)
		min_temp = minf(min_temp, sim.avg_indoor_temp)
		max_faults = maxi(max_faults, sim.faulted_module_count)
		if sim.day == target_days and sim.game_outcome == "playing":
			last_day_playing = true
		if sim.day >= check_day_early and sim.day < check_day_early + 1 and not _has_checkpoint(checkpoints, "early"):
			checkpoints.append({"name": "early", "day": sim.day, "outcome": sim.game_outcome, "alive": sim.alive_crew_count, "finite": _finite_state(sim), "temp": sim.avg_indoor_temp, "comm": sim.comm_repair_pct, "food": sim.food})
		if sim.day >= check_day_late and sim.day < check_day_late + 1 and not _has_checkpoint(checkpoints, "mid"):
			checkpoints.append({"name": "mid", "day": sim.day, "outcome": sim.game_outcome, "alive": sim.alive_crew_count, "finite": _finite_state(sim), "temp": sim.avg_indoor_temp, "comm": sim.comm_repair_pct, "food": sim.food})
		# snapshots taken on exact scheduled days
		if sim.day == mid_day and sim.game_outcome == "playing" and mid_snapshot.is_empty():
			mid_snapshot = sim.export_save_state()
		if sim.day == late_day and sim.game_outcome == "playing" and late_snapshot.is_empty():
			late_snapshot = sim.export_save_state()
		if steps >= max_steps:
			timeout = true
			break
	if timeout:
		deadlocks += 1
	if checkpoints.size() < 2 and day_stalled:
		pass
	return {
		"outcome": sim.game_outcome, "day": sim.day, "alive": sim.alive_crew_count, "reason": sim.outcome_reason,
		"steps": steps, "timeout": timeout, "finite": _finite_state(sim), "day_stalled": day_stalled,
		"last_day_playing": last_day_playing, "checkpoints": checkpoints, "min_alive": min_alive,
		"min_temp": min_temp, "max_faults": max_faults, "final_faults": sim.faulted_module_count,
		"mid_snapshot": mid_snapshot, "late_snapshot": late_snapshot, "comm": sim.comm_repair_pct,
		"final_food": sim.food, "final_water": sim.water, "snapshot_day_mid": mid_day, "snapshot_day_late": late_day,
	}


func _has_checkpoint(checkpoints: Array, nm: String) -> bool:
	for c in checkpoints:
		if c is Dictionary and String((c as Dictionary).get("name", "")) == nm:
			return true
	return false


func _run_comm_push_from_snapshot(sid: String, target_days: int, snapshot: Dictionary, label: String) -> Dictionary:
	if snapshot.is_empty():
		return {"outcome": "missing_snapshot", "day": 0, "alive": 0, "comm": 0.0, "timeout": false, "finite": false, "steps": 0, "faults": 0}
	var sim := GreenhouseSimulation.new()
	sim.setup(loader)
	sim.set_scenario(sid)
	sim.set_speed(1.0)
	var imp := sim.import_save_state(snapshot)
	if not bool(imp.get("ok", false)):
		return {"outcome": "import_failed", "day": 0, "alive": 0, "comm": 0.0, "timeout": false, "finite": false, "steps": 0, "faults": 0, "reason": String(imp.get("reason", ""))}
	var start_day := sim.day
	sim.apply_schedule_preset("balanced")
	var max_steps := int((target_days + 3) * 72.0 / DT)
	var steps := 0
	var timeout := false
	while sim.game_outcome == "playing":
		_policy_tick(sim, true)
		sim.step(DT)
		steps += 1
		if steps >= max_steps:
			timeout = true
			break
	if timeout:
		deadlocks += 1
	return {
		"label": label, "start_day": start_day, "outcome": sim.game_outcome, "day": sim.day,
		"alive": sim.alive_crew_count, "comm": sim.comm_repair_pct, "steps": steps,
		"timeout": timeout, "finite": _finite_state(sim), "faults": sim.total_faults,
		"reason": sim.outcome_reason,
	}


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	print("=== tundra-greenhouse M3-6 balance regression (30/45/60-day scenarios) ===")
	loader = ConfigLoader.new()
	if not loader.load_all():
		printerr("[FAIL] ConfigLoader.load_all() failed")
		quit(1)
		return
	var scenario_targets := {"standard_station": 30, "cold_front_outpost": 45, "deep_winter_lab": 60}
	for sid in ["standard_station", "cold_front_outpost", "deep_winter_lab"]:
		var target_days: int = int(scenario_targets[sid])
		print("--- %s (%d days) ---" % [sid, target_days])
		# 1. Early feasible: standard rush strategy wins well before deadline
		var rush := _run_rush(sid, target_days)
		_check(String(rush["outcome"]) == "victory" and int(rush["day"]) <= target_days and int(rush["alive"]) >= 1 and bool(rush["finite"]) and not bool(rush["timeout"]),
			"%s rush feasible: victory day %d/%d (alive=%d, comm=%.0f%%, faults=%d)" % [sid, int(rush["day"]), target_days, int(rush["alive"]), float(rush["comm"]), int(rush["faults"])])
		# 2. Early failure boundary: no food production -> crew collapse well before deadline
		var starve := _run_starvation(sid, target_days)
		_check(String(starve["outcome"]) == "defeat" and int(starve["day"]) <= target_days and int(starve["alive"]) == 0 and bool(starve["finite"]) and not bool(starve["timeout"]),
			"%s starvation boundary: defeat day %d/%d (alive=%d, reason=%s)" % [sid, int(starve["day"]), target_days, int(starve["alive"]), String(starve["reason"])])
		# 3. Long no-comm survival: checkpoints early/mid/late + deadline failure boundary + snapshot branches
		var mid_day := maxi(2, int(floor(float(target_days) * 0.35)))
		var late_day := maxi(3, int(floor(float(target_days) * 0.70)))
		var surv := _run_survival_and_snapshots(sid, target_days, mid_day, late_day)
		var cps: Array = surv["checkpoints"]
		var cp_ok := cps.size() == 2
		for c in cps:
			if c is Dictionary:
				var cd: Dictionary = c
				if String(cd.get("outcome", "")) != "playing" or int(cd.get("alive", 0)) < 2 or not bool(cd.get("finite", false)):
					cp_ok = false
		_check(cp_ok, "%s survival checkpoints early+mid/late stay feasible (alive>=2, finite): %s" % [sid, str(cps)])
		_check(String(surv["outcome"]) == "defeat" and bool(surv["last_day_playing"]) and int(surv["day"]) == target_days + 1 and String(surv["reason"]).contains("期限") and not bool(surv["timeout"]) and not bool(surv["day_stalled"]),
			"%s deadline failure boundary: playing on day %d, defeat on day %d (reason=%s)" % [sid, target_days, int(surv["day"]), String(surv["reason"])])
		_check(int(surv["min_alive"]) == 4 and bool(surv["finite"]), "%s long survival keeps all 4 crew alive to deadline (min_alive=%d, min_temp=%.1fC, max_faults=%d, final_faults=%d)" % [sid, int(surv["min_alive"]), float(surv["min_temp"]), int(surv["max_faults"]), int(surv["final_faults"])])
		# 4. Mid-phase recovery: load snapshot at ~35% deadline and push comm -> victory before deadline
		var mid_branch := _run_comm_push_from_snapshot(sid, target_days, surv["mid_snapshot"], "mid")
		_check(String(mid_branch["outcome"]) == "victory" and int(mid_branch["day"]) <= target_days and int(mid_branch["alive"]) >= 2 and bool(mid_branch["finite"]) and not bool(mid_branch["timeout"]),
			"%s mid-phase recovery from day %d wins on day %d/%d (alive=%d, comm=%.0f%%)" % [sid, int(mid_branch.get("start_day", 0)), int(mid_branch["day"]), target_days, int(mid_branch["alive"]), float(mid_branch["comm"])])
		# 5. Late-phase recovery: load snapshot at ~70% deadline and push comm -> victory before deadline
		var late_branch := _run_comm_push_from_snapshot(sid, target_days, surv["late_snapshot"], "late")
		_check(String(late_branch["outcome"]) == "victory" and int(late_branch["day"]) <= target_days and int(late_branch["alive"]) >= 2 and bool(late_branch["finite"]) and not bool(late_branch["timeout"]),
			"%s late-phase recovery from day %d wins on day %d/%d (alive=%d, comm=%.0f%%)" % [sid, int(late_branch.get("start_day", 0)), int(late_branch["day"]), target_days, int(late_branch["alive"]), float(late_branch["comm"])])
		print("  summary %s: rush day %d | starve day %d | deadline day %d (minT %.1fC, maxFaults %d, minAlive %d) | mid win day %d | late win day %d" % [
			sid, int(rush["day"]), int(starve["day"]), int(surv["day"]), float(surv["min_temp"]), int(surv["max_faults"]), int(surv["min_alive"]), int(mid_branch["day"]), int(late_branch["day"])
		])
	_check(deadlocks == 0, "Zero deadlocks across all batch strategy runs (deadlocks=%d)" % deadlocks)
	print("Balance regression summary: %d passed, %d failed, deadlocks=%d, elapsed=%.1fs" % [passed, failed, deadlocks, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0 if failed == 0 else 1)
