class_name GreenhouseView
extends Node2D

const OVERLAY_NONE := "none"
const OVERLAY_THERMAL := "thermal"
const OVERLAY_LIGHT := "light"
const OVERLAY_HUMIDITY := "humidity"
const OVERLAY_CO2 := "co2"

var sim: GreenhouseSimulation
var overlay_mode: String = OVERLAY_NONE
var show_heatmap: bool:
	get:
		return overlay_mode == OVERLAY_THERMAL
	set(v):
		if v:
			overlay_mode = OVERLAY_THERMAL
		elif overlay_mode == OVERLAY_THERMAL:
			overlay_mode = OVERLAY_NONE
var hover_cell: Vector2i = Vector2i(-1, -1)
var selected_cell: Vector2i = Vector2i(-1, -1)
var active_tool: String = "inspect" # "inspect", "demolish", or module_id

var _textures: Dictionary = {}
var _rock_textures: Array[Texture2D] = []
var _anim_time: float = 0.0
var _floating_texts: Array[Dictionary] = []

# MultiMeshInstance2D for drifting polar snow particles (zero per-particle SceneTree nodes)
var _snow_mm: MultiMeshInstance2D
var _snow_positions: PackedVector2Array = PackedVector2Array()
var _snow_vels: PackedVector2Array = PackedVector2Array()
var _snow_scales: PackedFloat32Array = PackedFloat32Array()
const SNOW_COUNT := 140


func setup(simulation: GreenhouseSimulation) -> void:
	sim = simulation
	_load_textures()
	_setup_snow_multimesh()
	if sim:
		sim.harvest_happened.connect(_on_harvest_happened)
		sim.module_faulted.connect(_on_module_faulted)
		sim.module_repaired.connect(_on_module_repaired)
		sim.meal_cooked.connect(_on_meal_cooked)
		sim.food_spoiled.connect(_on_food_spoiled)
	queue_redraw()


func set_overlay_mode(mode: String) -> String:
	if mode != OVERLAY_NONE and mode != OVERLAY_THERMAL and mode != OVERLAY_LIGHT and mode != OVERLAY_HUMIDITY and mode != OVERLAY_CO2:
		overlay_mode = OVERLAY_NONE
	else:
		overlay_mode = mode
	queue_redraw()
	return overlay_mode


func toggle_overlay_mode(mode: String) -> String:
	if overlay_mode == mode:
		overlay_mode = OVERLAY_NONE
	else:
		overlay_mode = mode
	queue_redraw()
	return overlay_mode


func _load_textures() -> void:
	var paths := {
		"snow_a": "res://assets/sprites/tiles/snow_a.png",
		"snow_b": "res://assets/sprites/tiles/snow_b.png",
		"floor_a": "res://assets/sprites/tiles/floor_deck_a.png",
		"floor_b": "res://assets/sprites/tiles/floor_deck_b.png",
		"wall_a": "res://assets/sprites/tiles/wall_bulkhead.png",
		"wall_b": "res://assets/sprites/tiles/wall_insulated.png",
		"select": "res://assets/sprites/tiles/select_frame.png",
		"hover": "res://assets/sprites/tiles/hover_frame.png",
		"ico_warning": "res://assets/icons/ico_warning.png",
		"ico_pause": "res://assets/icons/ico_pause.png",
		"ico_wrench": "res://assets/icons/ico_wrench.png",
		"ico_door": "res://assets/icons/ico_door.png",
		"ico_alert": "res://assets/icons/ico_alert.png",
	}
	for k in paths:
		if ResourceLoader.exists(paths[k]):
			_textures[k] = load(paths[k])

	_rock_textures.clear()
	for rpath in [
		"res://assets/sprites/env/ice_rock_1.png",
		"res://assets/sprites/env/ice_rock_2.png",
		"res://assets/sprites/env/ice_rock_3.png",
	]:
		var tex: Texture2D = load(rpath)
		if tex:
			_rock_textures.append(tex)

	if sim == null:
		return
	for mid in sim.config_loader.modules:
		var mod: Dictionary = sim.config_loader.modules[mid]
		var sp := String(mod.get("sprite", ""))
		if not sp.is_empty() and ResourceLoader.exists(sp):
			_textures[sp] = load(sp)
		var spa := String(mod.get("sprite_active", ""))
		if not spa.is_empty() and ResourceLoader.exists(spa):
			_textures[spa] = load(spa)

	for cid in sim.config_loader.crops:
		var crop: Dictionary = sim.config_loader.crops[cid]
		var sprs: Array = crop.get("sprites", [])
		for s in sprs:
			var sp := String(s)
			if not sp.is_empty() and ResourceLoader.exists(sp):
				_textures[sp] = load(sp)

	for cdef in sim.config_loader.crew_defs:
		var sp := String(cdef.get("sprite", ""))
		if not sp.is_empty() and ResourceLoader.exists(sp):
			_textures[sp] = load(sp)


func _setup_snow_multimesh() -> void:
	if _snow_mm != null:
		_snow_mm.queue_free()
	_snow_mm = MultiMeshInstance2D.new()
	_snow_mm.z_index = 20
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	mm.instance_count = SNOW_COUNT
	var qm := QuadMesh.new()
	qm.size = Vector2(5.0, 5.0)
	mm.mesh = qm
	_snow_mm.multimesh = mm
	add_child(_snow_mm)

	var map_w := float(sim.grid.width * sim.grid.tile_size) if sim else 1408.0
	var map_h := float(sim.grid.height * sim.grid.tile_size) if sim else 896.0
	_snow_positions.resize(SNOW_COUNT)
	_snow_vels.resize(SNOW_COUNT)
	_snow_scales.resize(SNOW_COUNT)
	for i in range(SNOW_COUNT):
		var sx := fmod(float(i * 197 + 43) * 1.37, map_w)
		var sy := fmod(float(i * 131 + 29) * 1.61, map_h)
		_snow_positions[i] = Vector2(sx, sy)
		_snow_vels[i] = Vector2(-28.0 - float(i % 5) * 9.0, 18.0 + float(i % 4) * 7.0)
		_snow_scales[i] = 0.65 + float(i % 4) * 0.28
		mm.set_instance_color(i, Color(0.86, 0.95, 1.0, 0.45 + float(i % 3) * 0.14))


func _on_harvest_happened(cell: Vector2i, crop_name: String, food_gain: int, mat_gain: int) -> void:
	if sim == null:
		return
	var pos := sim.grid.cell_to_world_center(cell.x, cell.y) + Vector2(0, -18)
	_floating_texts.append({
		"pos": pos,
		"text": "+%d 口粮  +%d 建材" % [food_gain, mat_gain],
		"sub": crop_name,
		"color": Color(0.55, 1.0, 0.65),
		"life": 1.8,
		"max_life": 1.8,
	})


func _on_module_faulted(cell: Vector2i, module_name: String, fault_label: String) -> void:
	if sim == null:
		return
	var pos := sim.grid.cell_to_world_center(cell.x, cell.y) + Vector2(0, -22)
	_floating_texts.append({
		"pos": pos,
		"text": "故障：%s·%s" % [module_name, fault_label],
		"color": Color(1.0, 0.42, 0.36),
		"life": 2.4,
		"max_life": 2.4,
	})


func _on_module_repaired(cell: Vector2i, module_name: String) -> void:
	if sim == null:
		return
	var pos := sim.grid.cell_to_world_center(cell.x, cell.y) + Vector2(0, -22)
	_floating_texts.append({
		"pos": pos,
		"text": "已修复 %s" % module_name,
		"color": Color(0.46, 0.94, 1.0),
		"life": 1.8,
		"max_life": 1.8,
	})


func _on_meal_cooked(hot_meals_total: int, raw_used: int) -> void:
	if sim == null:
		return
	var kc := sim._find_first_module_cell("kitchen_hub")
	if kc.x < 0:
		return
	var pos := sim.grid.cell_to_world_center(kc.x, kc.y) + Vector2(0, -22)
	_floating_texts.append({
		"pos": pos,
		"text": "热餐 +1（-%d生鲜 · 共%d）" % [raw_used, hot_meals_total],
		"color": Color(1.0, 0.84, 0.42),
		"life": 1.9,
		"max_life": 1.9,
	})


func _on_food_spoiled(crop_name: String, amount: int) -> void:
	if sim == null:
		return
	var kc := sim._find_first_module_cell("kitchen_hub")
	if kc.x < 0:
		return
	var pos := sim.grid.cell_to_world_center(kc.x, kc.y) + Vector2(0, -26)
	_floating_texts.append({
		"pos": pos,
		"text": "腐败：%s -%d" % [crop_name, amount],
		"color": Color(1.0, 0.45, 0.36),
		"life": 2.3,
		"max_life": 2.3,
	})


func _process(delta: float) -> void:
	_anim_time += delta
	if sim != null:
		_update_snow(delta)
	var alive: Array[Dictionary] = []
	for ft in _floating_texts:
		var life := float(ft["life"]) - delta
		if life > 0.0:
			ft["life"] = life
			ft["pos"] = (ft["pos"] as Vector2) + Vector2(0, -24.0 * delta)
			alive.append(ft)
	_floating_texts = alive
	queue_redraw()


func _update_snow(delta: float) -> void:
	if _snow_mm == null or _snow_mm.multimesh == null:
		return
	var mm := _snow_mm.multimesh
	var g := sim.grid
	var map_w := float(g.width * g.tile_size)
	var map_h := float(g.height * g.tile_size)
	var indoor_px := Rect2(
		float(g.indoor_rect.position.x * g.tile_size),
		float(g.indoor_rect.position.y * g.tile_size),
		float(g.indoor_rect.size.x * g.tile_size),
		float(g.indoor_rect.size.y * g.tile_size)
	)
	var is_storm := (sim.event_state == "active" and sim.current_event_id == "polar_storm")
	var storm_mult := (1.65 if sim.event_mitigated else 2.85) if is_storm else (1.0 + 0.35 * sim.night_cold_severity)
	var step_dt := delta * (0.2 if sim.speed_scale <= 0.01 else storm_mult)
	for i in range(SNOW_COUNT):
		var vel := _snow_vels[i]
		if is_storm:
			vel = Vector2(vel.x * 1.35, vel.y * 0.85)
		var p := _snow_positions[i] + vel * step_dt
		if p.x < 0.0:
			p.x += map_w
		if p.y > map_h:
			p.y -= map_h
		_snow_positions[i] = p
		var sc := _snow_scales[i] * (1.28 if is_storm else 1.0)
		var alpha := 0.14 if indoor_px.has_point(p) else (0.86 if is_storm else 0.62)
		mm.set_instance_transform_2d(i, Transform2D(0.0, Vector2(sc, sc), 0.0, p))
		var snow_col := Color(0.76, 0.92, 1.0, alpha) if is_storm else Color(0.86, 0.95, 1.0, alpha)
		mm.set_instance_color(i, snow_col)


func _draw() -> void:
	if sim == null:
		return
	var g := sim.grid
	var ts := float(g.tile_size)
	var slot_dict := sim.get_current_slot()
	var tint_arr: Array = slot_dict.get("tint", [0.88, 0.94, 1.0])
	var sky_tint := Color(float(tint_arr[0]), float(tint_arr[1]), float(tint_arr[2]), 1.0)
	var snow_tint := sky_tint.lerp(Color(0.82, 0.92, 1.0, 1.0), 0.35)
	var floor_tint_a := Color(0.54, 0.62, 0.70, 1.0)
	var floor_tint_b := Color(0.49, 0.57, 0.65, 1.0)

	# 1. Terrain & outer ice rocks
	for y in range(g.height):
		for x in range(g.width):
			var i := g.idx(x, y)
			var rect := Rect2(float(x) * ts, float(y) * ts, ts, ts)
			var t := g.terrain[i]
			if t == GreenhouseGrid.TERRAIN_SNOW:
				var tex: Texture2D = _textures["snow_a"] if ((x + y) % 2 == 0) else _textures["snow_b"]
				draw_texture_rect(tex, rect, false, snow_tint)
				var rv := g.decor_rocks[i]
				if rv >= 0 and rv < _rock_textures.size():
					var rrect := Rect2(rect.position + Vector2(8, 8), Vector2(ts - 16, ts - 16))
					draw_texture_rect(_rock_textures[rv], rrect, false, snow_tint)
			elif t == GreenhouseGrid.TERRAIN_WALL:
				var wtex: Texture2D = _textures["wall_a"] if (y == g.indoor_rect.position.y - 1 or y == g.indoor_rect.end.y) else _textures["wall_b"]
				var wk := g.wall_kind[i]
				if wk == GreenhouseGrid.WALL_WINDOW:
					draw_texture_rect(wtex, rect, false, Color(0.56, 0.78, 0.96, 1.0))
					var glass_r := rect.grow(-8.0)
					var frost_mix := clampf(sim.night_cold_severity * 0.55 + (0.35 if sim.event_state == "active" and sim.current_event_id == "polar_storm" else 0.0), 0.0, 0.85)
					draw_rect(glass_r, Color(0.42, 0.80, 0.98, 0.45 + frost_mix * 0.28), true)
					draw_rect(glass_r, Color(0.76, 0.94, 1.0, 0.86), false, 2.0)
					draw_line(glass_r.position + Vector2(4, glass_r.size.y * 0.5), glass_r.position + Vector2(glass_r.size.x - 4, glass_r.size.y * 0.5), Color(0.82, 0.96, 1.0, 0.55), 1.5)
				elif wk == GreenhouseGrid.WALL_AIRLOCK:
					draw_texture_rect(wtex, rect, false, Color(0.62, 0.70, 0.82, 1.0))
					draw_rect(rect.grow(-5.0), Color(0.18, 0.30, 0.44, 0.72), true)
					draw_rect(rect.grow(-5.0), Color(0.95, 0.76, 0.34, 0.88), false, 2.0)
					var dtex: Texture2D = _textures.get("ico_door", null)
					if dtex != null:
						draw_texture_rect(dtex, rect.grow(-14.0), false, Color(0.86, 0.96, 1.0, 0.95))
				else:
					draw_texture_rect(wtex, rect, false, Color(0.68, 0.78, 0.88, 1.0))
			else:
				var ftex: Texture2D = _textures["floor_a"] if ((x + y) % 2 == 0) else _textures["floor_b"]
				var ftint: Color = floor_tint_a if ((x + y) % 2 == 0) else floor_tint_b
				draw_texture_rect(ftex, rect, false, ftint)
				draw_rect(rect, Color(0.16, 0.28, 0.40, 0.38), false, 1.0)

				if overlay_mode == OVERLAY_THERMAL:
					draw_rect(rect.grow(-1.0), _temp_to_color(g.temperature[i], 0.46), true)
				elif overlay_mode == OVERLAY_LIGHT:
					draw_rect(rect.grow(-1.0), _light_to_color(g.light_level[i], 0.46), true)
				elif overlay_mode == OVERLAY_HUMIDITY:
					draw_rect(rect.grow(-1.0), _humidity_to_color(g.humidity[i], 0.46), true)
				elif overlay_mode == OVERLAY_CO2:
					draw_rect(rect.grow(-1.0), _co2_to_color(g.co2_level[i], 0.46), true)
				else:
					var tv := g.temperature[i]
					if tv < 4.0:
						var cold_a := clampf((4.0 - tv) / 22.0, 0.05, 0.34)
						draw_rect(rect.grow(-1.0), Color(0.45, 0.78, 1.0, cold_a), true)

	# 2. Greenhouse glass-roof perimeter highlight
	var dome_rect := Rect2(
		float(g.indoor_rect.position.x) * ts,
		float(g.indoor_rect.position.y) * ts,
		float(g.indoor_rect.size.x) * ts,
		float(g.indoor_rect.size.y) * ts
	)
	var dome_col := Color(0.46, 0.82, 0.98, 0.55)
	if overlay_mode == OVERLAY_THERMAL:
		dome_col = Color(1.0, 0.64, 0.32, 0.72)
	elif overlay_mode == OVERLAY_LIGHT:
		dome_col = Color(1.0, 0.90, 0.42, 0.72)
	elif overlay_mode == OVERLAY_HUMIDITY:
		dome_col = Color(0.32, 0.84, 0.98, 0.76)
	elif overlay_mode == OVERLAY_CO2:
		dome_col = Color(0.54, 0.94, 0.48, 0.76)
	draw_rect(dome_rect, dome_col, false, 3.0)

	# 3. Soft warm light/heat/climate auras beneath operational modules only
	for y in range(g.height):
		for x in range(g.width):
			var i := g.idx(x, y)
			if not g.is_module_operational(i):
				continue
			var mid := g.module_ids[i]
			var center := g.cell_to_world_center(x, y)
			if mid == "heater" or mid == "reactor":
				var pulse := 0.88 + 0.12 * sin(_anim_time * (5.2 if (mid == "heater" and sim.is_peak_heating_active) else 3.0) + float(i))
				var rad := ts * (2.15 if (mid == "heater" and sim.is_peak_heating_active) else (1.8 if mid == "heater" else 1.55))
				var alpha := 0.24 if (mid == "heater" and sim.is_peak_heating_active) else (0.18 if overlay_mode == OVERLAY_THERMAL else 0.13)
				var hcol := Color(1.0, 0.68, 0.22, alpha * sim.power_efficiency * pulse) if (mid == "heater" and sim.is_peak_heating_active) else Color(1.0, 0.55, 0.18, alpha * sim.power_efficiency * pulse)
				draw_circle(center, rad, hcol)
				if mid == "heater" and sim.is_peak_heating_active:
					draw_arc(center, ts * 0.56, 0.0, TAU, 28, Color(1.0, 0.82, 0.30, 0.75 * pulse), 2.0)
				if mid == "reactor" and sim.event_state == "active" and sim.current_event_id == "power_overload":
					var epulse := 0.55 + 0.45 * sin(_anim_time * 9.0)
					draw_arc(center, ts * 0.72, 0.0, TAU, 32, Color(1.0, 0.36, 0.26, epulse), 2.6)
			elif mid == "kitchen_hub" and sim.cold_storage_enabled:
				draw_circle(center, ts * 0.62, Color(0.32, 0.84, 1.0, 0.18))
				draw_arc(center, ts * 0.52, 0.0, TAU, 28, Color(0.42, 0.90, 1.0, 0.65), 1.8)
			elif mid == "grow_lamp":
				var rad := ts * 1.45
				var alpha := 0.24 if overlay_mode == OVERLAY_LIGHT else 0.14
				draw_circle(center, rad, Color(1.0, 0.90, 0.42, alpha * sim.power_efficiency))
				if overlay_mode == OVERLAY_LIGHT:
					draw_arc(center, ts * 2.35, 0.0, TAU, 36, Color(1.0, 0.92, 0.44, 0.45), 1.5)
			elif mid == "dehumidifier" and overlay_mode == OVERLAY_HUMIDITY:
				draw_arc(center, ts * 3.1, 0.0, TAU, 40, Color(0.34, 0.88, 1.0, 0.45), 1.5)
			elif mid == "rest_pod":
				draw_circle(center, ts * 0.95, Color(0.62, 0.78, 1.0, 0.11 * sim.power_efficiency))

	# 4. Modules, Durability Bars, Fault States & Crops
	var warn_tex: Texture2D = _textures.get("ico_warning", null)
	var pause_tex: Texture2D = _textures.get("ico_pause", null)
	for y in range(g.height):
		for x in range(g.width):
			var i := g.idx(x, y)
			var mid := g.module_ids[i]
			if mid.is_empty():
				continue
			var mod := sim.config_loader.get_module(mid)
			var rect := Rect2(float(x) * ts + 3.0, float(y) * ts + 3.0, ts - 6.0, ts - 6.0)
			var is_faulted := (g.module_faulted[i] == 1)
			var is_disabled := (g.module_enabled[i] == 0)
			var sp := String(mod.get("sprite", ""))
			if mid == "planter" and not g.crop_ids[i].is_empty() and g.crop_progress[i] >= 0.35:
				sp = String(mod.get("sprite_active", sp))
			var tex: Texture2D = _textures.get(sp, null)
			if tex != null:
				var mtint := Color.WHITE
				if is_faulted:
					mtint = Color(0.92, 0.42, 0.38, 0.92)
				elif is_disabled:
					mtint = Color(0.55, 0.62, 0.72, 0.78)
				draw_texture_rect(tex, rect, false, mtint)

			# Comm tower repair progress bar
			if mid == "comm_tower":
				var cbar_bg := Rect2(float(x) * ts + 6.0, float(y) * ts + ts - 10.0, ts - 12.0, 5.0)
				draw_rect(cbar_bg, Color(0.06, 0.09, 0.14, 0.85), true)
				draw_rect(Rect2(cbar_bg.position, Vector2(cbar_bg.size.x * clampf(sim.comm_repair_pct / 100.0, 0.0, 1.0), cbar_bg.size.y)), Color(0.56, 0.78, 1.0, 1.0), true)

			# Planter crop growth sprite & progress bar
			if mid == "planter" and not g.crop_ids[i].is_empty():
				var prog := g.crop_progress[i]
				var crop := sim.config_loader.get_crop(g.crop_ids[i])
				var sprs: Array = crop.get("sprites", [])
				var stage := 0
				if prog >= 0.85:
					stage = 2
				elif prog >= 0.35:
					stage = 1
				if stage < sprs.size():
					var ctex: Texture2D = _textures.get(String(sprs[stage]), null)
					if ctex != null:
						var crect := Rect2(float(x) * ts + 14.0, float(y) * ts + 10.0, ts - 28.0, ts - 28.0)
						var ctint := Color.WHITE
						var t_arr: Array = crop.get("tint", [])
						if t_arr.size() >= 3:
							ctint = Color(float(t_arr[0]), float(t_arr[1]), float(t_arr[2]), 1.0)
						if is_faulted or is_disabled:
							ctint = ctint.lerp(Color(0.5, 0.5, 0.55, 0.85), 0.5)
						draw_texture_rect(ctex, crect, false, ctint)

				var bar_bg := Rect2(float(x) * ts + 8.0, float(y) * ts + ts - 10.0, ts - 16.0, 5.0)
				draw_rect(bar_bg, Color(0.06, 0.09, 0.14, 0.85), true)
				var is_frozen := g.temperature[i] < float(crop.get("min_temp", 4.0))
				var bar_col := Color(0.32, 0.88, 0.48, 1.0)
				if is_faulted:
					bar_col = Color(0.96, 0.36, 0.32, 1.0)
				elif prog >= 1.0:
					bar_col = Color(1.0, 0.84, 0.24, 1.0)
				elif is_frozen:
					bar_col = Color(0.42, 0.78, 1.0, 1.0)
				draw_rect(Rect2(bar_bg.position, Vector2(bar_bg.size.x * clampf(prog, 0.0, 1.0), bar_bg.size.y)), bar_col, true)

				if prog >= 1.0 and not is_faulted:
					var pulse := 0.55 + 0.45 * sin(_anim_time * 5.2 + float(i))
					draw_rect(Rect2(float(x) * ts + 2.0, float(y) * ts + 2.0, ts - 4.0, ts - 4.0), Color(1.0, 0.86, 0.25, pulse), false, 2.5)
				elif g.planter_tended_timer[i] > 0.0 and not is_faulted:
					draw_rect(Rect2(float(x) * ts + 3.0, float(y) * ts + 3.0, ts - 6.0, ts - 6.0), Color(0.40, 0.96, 0.58, 0.62), false, 1.8)

			# Durability top bar for worn buildable modules
			if g.fixed_flags[i] == 0 and not is_faulted and g.module_durability[i] < 78.0:
				var d_pct := clampf(g.module_durability[i] / 100.0, 0.0, 1.0)
				var d_bg := Rect2(float(x) * ts + 8.0, float(y) * ts + 5.0, ts - 16.0, 4.0)
				draw_rect(d_bg, Color(0.05, 0.08, 0.12, 0.85), true)
				var d_col := Color(1.0, 0.72, 0.24, 0.95) if d_pct >= 0.35 else Color(1.0, 0.34, 0.30, 0.98)
				draw_rect(Rect2(d_bg.position, Vector2(d_bg.size.x * d_pct, d_bg.size.y)), d_col, true)

			# Faulted overlay: pulsing red frame + warning badge
			if is_faulted:
				var fpulse := 0.55 + 0.45 * sin(_anim_time * 6.5 + float(i))
				draw_rect(Rect2(float(x) * ts + 2.0, float(y) * ts + 2.0, ts - 4.0, ts - 4.0), Color(1.0, 0.28, 0.24, fpulse), false, 2.8)
				if warn_tex != null:
					var b_pos := Vector2(float(x) * ts + ts - 22.0, float(y) * ts + 4.0)
					draw_circle(b_pos + Vector2(9, 9), 10.0, Color(0.68, 0.10, 0.10, 0.92))
					draw_texture_rect(warn_tex, Rect2(b_pos, Vector2(18, 18)), false, Color(1.0, 0.92, 0.42, 1.0))
			elif is_disabled:
				draw_rect(Rect2(float(x) * ts + 3.0, float(y) * ts + 3.0, ts - 6.0, ts - 6.0), Color(0.60, 0.70, 0.82, 0.65), false, 1.8)
				if pause_tex != null:
					var p_pos := Vector2(float(x) * ts + ts - 20.0, float(y) * ts + 5.0)
					draw_circle(p_pos + Vector2(8, 8), 9.0, Color(0.10, 0.16, 0.24, 0.88))
					draw_texture_rect(pause_tex, Rect2(p_pos, Vector2(16, 16)), false, Color(0.75, 0.86, 0.98, 0.95))

			# Overlay numeric badge on occupied indoor tiles
			if overlay_mode != OVERLAY_NONE and g.terrain[i] == GreenhouseGrid.TERRAIN_FLOOR:
				var font := ThemeDB.fallback_font
				if font != null:
					var val_str := _format_overlay_value(g, i, true)
					draw_string(font, Vector2(float(x) * ts + 5.0, float(y) * ts + 17.0), val_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.04, 0.06, 0.10, 0.85))
					draw_string(font, Vector2(float(x) * ts + 4.0, float(y) * ts + 16.0), val_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1, 1, 1, 0.96))

	# Show overlay numeric readouts on empty indoor tiles
	if overlay_mode != OVERLAY_NONE:
		var font := ThemeDB.fallback_font
		if font != null:
			for y in range(g.height):
				for x in range(g.width):
					var i := g.idx(x, y)
					if g.terrain[i] == GreenhouseGrid.TERRAIN_FLOOR and g.module_ids[i].is_empty():
						var val_str := _format_overlay_value(g, i, false)
						var pos_txt := Vector2(float(x) * ts + 12.0, float(y) * ts + 38.0)
						draw_string(font, pos_txt + Vector2(1, 1), val_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.04, 0.07, 0.12, 0.78))
						draw_string(font, pos_txt, val_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.98, 0.99, 1.0, 0.94))

	# 5. Crew Pathfinding Routes & Agents with Live Work Status Badges (M1-4)
	var bfont := ThemeDB.fallback_font
	for agent in sim.crew_agents:
		var pos: Vector2 = agent["pos"]
		var alive: bool = bool(agent.get("alive", true))
		var acc: Array = agent.get("accent", [0.4, 0.8, 1.0])
		var base_acc := Color(float(acc[0]), float(acc[1]), float(acc[2]), 1.0)

		# Subtle pathfinding route line
		if alive:
			var path: Array = agent.get("path", [])
			if path.size() > 0:
				var prev_pt := pos
				var line_col := Color(base_acc.r, base_acc.g, base_acc.b, 0.42)
				for wp_v in path:
					var wp: Vector2i = wp_v
					var next_pt := g.cell_to_world_center(wp.x, wp.y)
					draw_line(prev_pt, next_pt, line_col, 2.0)
					prev_pt = next_pt
				draw_circle(prev_pt, 4.0, Color(base_acc.r, base_acc.g, base_acc.b, 0.65))

		var acol := Color(base_acc.r, base_acc.g, base_acc.b, 0.35) if alive else Color(0.95, 0.25, 0.25, 0.45)
		draw_circle(pos + Vector2(0, 12), 14.0, Color(0.03, 0.06, 0.10, 0.45))
		draw_circle(pos + Vector2(0, 8), 11.0, acol)
		var ctex: Texture2D = _textures.get(String(agent.get("sprite", "")), null)
		if ctex != null:
			var tint := Color.WHITE if alive else Color(0.55, 0.42, 0.42, 0.75)
			draw_texture_rect(ctex, Rect2(pos - Vector2(20, 22), Vector2(40, 40)), false, tint)
		if alive and (float(agent.get("hunger", 100.0)) < 35.0 or float(agent.get("warmth", 100.0)) < 35.0):
			var w_pulse := 0.55 + 0.45 * sin(_anim_time * 6.0)
			draw_arc(pos, 18.0, 0.0, TAU, 24, Color(1.0, 0.38, 0.28, w_pulse), 2.0)

		# Floating compact work-status pill + job progress bar above crew
		if alive and bfont != null:
			var st_txt := String(agent.get("state", ""))
			var w_prog := float(agent.get("work_progress", 0.0))
			if not st_txt.is_empty():
				var pill_w := clampf(float(st_txt.length()) * 11.5 + 12.0, 46.0, 86.0)
				var pill_rect := Rect2(pos.x - pill_w * 0.5, pos.y - 36.0, pill_w, 15.0)
				draw_rect(pill_rect, Color(0.04, 0.09, 0.15, 0.84), true)
				draw_rect(pill_rect, Color(base_acc.r, base_acc.g, base_acc.b, 0.72), false, 1.0)
				draw_string(bfont, Vector2(pill_rect.position.x + 4.0, pill_rect.position.y + 11.5), st_txt, HORIZONTAL_ALIGNMENT_CENTER, int(pill_w - 8.0), 10, Color(0.95, 0.98, 1.0, 0.96))
				if w_prog > 0.02 and w_prog < 0.99:
					var wp_bg := Rect2(pill_rect.position.x, pill_rect.end.y + 1.0, pill_w, 3.0)
					draw_rect(wp_bg, Color(0.05, 0.08, 0.13, 0.90), true)
					draw_rect(Rect2(wp_bg.position, Vector2(pill_w * w_prog, 3.0)), base_acc, true)

	# 6. Hover preview, range indicator & blocked marker
	if g.in_bounds(hover_cell.x, hover_cell.y):
		var hrect := Rect2(float(hover_cell.x) * ts, float(hover_cell.y) * ts, ts, ts)
		if active_tool == "inspect":
			var htex: Texture2D = _textures.get("hover", null)
			if htex != null:
				draw_texture_rect(htex, hrect, false, Color(0.6, 0.88, 1.0, 0.8))
		elif active_tool == "demolish":
			var chk := g.can_demolish(hover_cell.x, hover_cell.y)
			var ok := bool(chk.get("ok", false))
			var col := Color(1.0, 0.52, 0.22, 0.38) if ok else Color(0.92, 0.24, 0.24, 0.22)
			var border_col := Color(1.0, 0.64, 0.28, 0.95) if ok else Color(1.0, 0.34, 0.34, 0.90)
			draw_rect(hrect.grow(-2.0), col, true)
			draw_rect(hrect.grow(-2.0), border_col, false, 2.5)
			if not ok:
				var p1 := hrect.position + Vector2(14, 14)
				var p2 := hrect.end - Vector2(14, 14)
				draw_line(p1, p2, Color(1.0, 0.36, 0.36, 0.85), 2.5)
				draw_line(Vector2(p2.x, p1.y), Vector2(p1.x, p2.y), Color(1.0, 0.36, 0.36, 0.85), 2.5)
		else:
			var chk := g.can_build(hover_cell.x, hover_cell.y, active_tool, sim.materials)
			var ok := bool(chk.get("ok", false))
			var mod := sim.config_loader.get_module(active_tool)
			var h_rad := int(mod.get("heat_radius", 0))
			var l_rad := int(mod.get("light_radius", 0))
			var hum_rad := int(mod.get("humidity_radius", 0))
			var show_rad: int = maxi(maxi(h_rad, l_rad), hum_rad)
			if show_rad > 0:
				var c := g.cell_to_world_center(hover_cell.x, hover_cell.y)
				var rcol := Color(1.0, 0.72, 0.28, 0.16) if ok else Color(1.0, 0.3, 0.3, 0.12)
				draw_circle(c, float(show_rad) * ts + ts * 0.35, rcol)
				draw_arc(c, float(show_rad) * ts + ts * 0.35, 0.0, TAU, 48, Color(1.0, 0.8, 0.35, 0.6) if ok else Color(1.0, 0.38, 0.34, 0.55), 2.0)
			var ghost_col := Color(0.4, 1.0, 0.62, 0.76) if ok else Color(1.0, 0.35, 0.35, 0.62)
			var sp := String(mod.get("sprite", ""))
			var mtex: Texture2D = _textures.get(sp, null)
			if mtex != null:
				draw_texture_rect(mtex, hrect.grow(-3.0), false, ghost_col)
			draw_rect(hrect.grow(-1.0), ghost_col, false, 2.5)
			if not ok:
				var p1 := hrect.position + Vector2(14, 14)
				var p2 := hrect.end - Vector2(14, 14)
				draw_line(p1, p2, Color(1.0, 0.36, 0.36, 0.85), 2.5)
				draw_line(Vector2(p2.x, p1.y), Vector2(p1.x, p2.y), Color(1.0, 0.36, 0.36, 0.85), 2.5)

	# 7. Selected cell bracket
	if g.in_bounds(selected_cell.x, selected_cell.y):
		var srect := Rect2(float(selected_cell.x) * ts, float(selected_cell.y) * ts, ts, ts)
		var stex: Texture2D = _textures.get("select", null)
		if stex != null:
			draw_texture_rect(stex, srect, false, Color(0.98, 0.86, 0.32, 0.95))

	# 8. Floating harvest / fault / repair popups
	var pfont := ThemeDB.fallback_font
	if pfont != null:
		for ft in _floating_texts:
			var alpha := clampf(float(ft["life"]) / float(ft["max_life"]), 0.0, 1.0)
			var p: Vector2 = ft["pos"]
			var fcol: Color = ft.get("color", Color(0.55, 1.0, 0.65))
			draw_string(pfont, p + Vector2(1, 1), String(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, 200, 14, Color(0, 0, 0, alpha * 0.85))
			draw_string(pfont, p, String(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, 200, 14, Color(fcol.r, fcol.g, fcol.b, alpha))


func _temp_to_color(t: float, alpha: float) -> Color:
	if t <= 0.0:
		return Color(0.22, 0.56, 0.96, alpha)
	elif t <= 10.0:
		var k := t / 10.0
		return Color(0.22, 0.56, 0.96, alpha).lerp(Color(0.20, 0.82, 0.72, alpha), k)
	elif t <= 22.0:
		var k := (t - 10.0) / 12.0
		return Color(0.20, 0.82, 0.72, alpha).lerp(Color(0.32, 0.88, 0.42, alpha), k)
	else:
		var k := clampf((t - 22.0) / 14.0, 0.0, 1.0)
		return Color(0.32, 0.88, 0.42, alpha).lerp(Color(0.98, 0.52, 0.22, alpha), k)


func _light_to_color(light_val: float, alpha: float) -> Color:
	var lv := clampf(light_val, 0.0, 100.0)
	if lv <= 20.0:
		var k := lv / 20.0
		return Color(0.09, 0.13, 0.32, alpha).lerp(Color(0.16, 0.34, 0.54, alpha), k)
	elif lv <= 55.0:
		var k := (lv - 20.0) / 35.0
		return Color(0.16, 0.34, 0.54, alpha).lerp(Color(0.76, 0.80, 0.26, alpha), k)
	else:
		var k := (lv - 55.0) / 45.0
		return Color(0.76, 0.80, 0.26, alpha).lerp(Color(1.0, 0.92, 0.36, alpha), k)


func _humidity_to_color(hum_val: float, alpha: float) -> Color:
	var hv := clampf(hum_val, 15.0, 95.0)
	if hv <= 38.0:
		var k := (hv - 15.0) / 23.0
		return Color(0.86, 0.58, 0.24, alpha).lerp(Color(0.32, 0.78, 0.68, alpha), k)
	elif hv <= 68.0:
		var k := (hv - 38.0) / 30.0
		return Color(0.32, 0.78, 0.68, alpha).lerp(Color(0.22, 0.70, 0.94, alpha), k)
	else:
		var k := (hv - 68.0) / 27.0
		return Color(0.22, 0.70, 0.94, alpha).lerp(Color(0.18, 0.32, 0.86, alpha), k)


func _co2_to_color(co2_val: float, alpha: float) -> Color:
	var cv := clampf(co2_val, 180.0, 1500.0)
	if cv <= 420.0:
		var k := (cv - 180.0) / 240.0
		return Color(0.36, 0.32, 0.56, alpha).lerp(Color(0.24, 0.68, 0.58, alpha), k)
	elif cv <= 850.0:
		var k := (cv - 420.0) / 430.0
		return Color(0.24, 0.68, 0.58, alpha).lerp(Color(0.56, 0.90, 0.32, alpha), k)
	else:
		var k := (cv - 850.0) / 650.0
		return Color(0.56, 0.90, 0.32, alpha).lerp(Color(0.96, 0.46, 0.24, alpha), k)


func _format_overlay_value(g: GreenhouseGrid, i: int, compact: bool) -> String:
	match overlay_mode:
		OVERLAY_THERMAL:
			return "%d°" % int(round(g.temperature[i])) if compact else "%d℃" % int(round(g.temperature[i]))
		OVERLAY_LIGHT:
			return "%d%%" % int(round(g.light_level[i]))
		OVERLAY_HUMIDITY:
			return "%d%%" % int(round(g.humidity[i]))
		OVERLAY_CO2:
			return "%d" % int(round(g.co2_level[i]))
		_:
			return ""
