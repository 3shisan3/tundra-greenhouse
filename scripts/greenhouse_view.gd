class_name GreenhouseView
extends Node2D

var sim: GreenhouseSimulation
var show_heatmap: bool = false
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
	queue_redraw()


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
	}
	for k in paths:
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
		"life": 1.8,
		"max_life": 1.8,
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
	for i in range(SNOW_COUNT):
		var p := _snow_positions[i] + _snow_vels[i] * delta
		if p.x < 0.0:
			p.x += map_w
		if p.y > map_h:
			p.y -= map_h
		_snow_positions[i] = p
		var sc := _snow_scales[i]
		# Keep snow gently outside the sealed greenhouse roof
		var alpha := 0.10 if indoor_px.has_point(p) else 0.62
		mm.set_instance_transform_2d(i, Transform2D(0.0, Vector2(sc, sc), 0.0, p))
		mm.set_instance_color(i, Color(0.86, 0.95, 1.0, alpha))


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
				draw_texture_rect(wtex, rect, false, Color(0.68, 0.78, 0.88, 1.0))
			else:
				var ftex: Texture2D = _textures["floor_a"] if ((x + y) % 2 == 0) else _textures["floor_b"]
				var ftint: Color = floor_tint_a if ((x + y) % 2 == 0) else floor_tint_b
				draw_texture_rect(ftex, rect, false, ftint)
				# Subtle glass-house structural grid line
				draw_rect(rect, Color(0.16, 0.28, 0.40, 0.38), false, 1.0)

				# Optional Thermal Heatmap Overlay
				if show_heatmap:
					draw_rect(rect.grow(-1.0), _temp_to_color(g.temperature[i], 0.44), true)
				else:
					# Subtle frost tint if indoor cell falls below 4C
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
	draw_rect(dome_rect, Color(0.46, 0.82, 0.98, 0.55), false, 3.0)

	# 3. Soft warm light/heat auras beneath modules
	for y in range(g.height):
		for x in range(g.width):
			var i := g.idx(x, y)
			var mid := g.module_ids[i]
			if mid.is_empty():
				continue
			var center := g.cell_to_world_center(x, y)
			if mid == "heater" or mid == "reactor":
				var pulse := 0.88 + 0.12 * sin(_anim_time * 3.0 + float(i))
				var rad := ts * (1.8 if mid == "heater" else 1.55)
				draw_circle(center, rad, Color(1.0, 0.55, 0.18, 0.13 * sim.power_efficiency * pulse))
			elif mid == "grow_lamp":
				var rad := ts * 1.45
				draw_circle(center, rad, Color(1.0, 0.90, 0.42, 0.14 * sim.power_efficiency))

	# 4. Modules & Crops
	for y in range(g.height):
		for x in range(g.width):
			var i := g.idx(x, y)
			var mid := g.module_ids[i]
			if mid.is_empty():
				continue
			var mod := sim.config_loader.get_module(mid)
			var rect := Rect2(float(x) * ts + 3.0, float(y) * ts + 3.0, ts - 6.0, ts - 6.0)
			var sp := String(mod.get("sprite", ""))
			if mid == "planter" and not g.crop_ids[i].is_empty() and g.crop_progress[i] >= 0.35:
				sp = String(mod.get("sprite_active", sp))
			var tex: Texture2D = _textures.get(sp, null)
			if tex != null:
				draw_texture_rect(tex, rect, false, Color.WHITE)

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
						draw_texture_rect(ctex, crect, false, Color.WHITE)

				# Progress bar along bottom of tile
				var bar_bg := Rect2(float(x) * ts + 8.0, float(y) * ts + ts - 10.0, ts - 16.0, 5.0)
				draw_rect(bar_bg, Color(0.06, 0.09, 0.14, 0.85), true)
				var is_frozen := g.temperature[i] < float(crop.get("min_temp", 4.0))
				var bar_col := Color(0.32, 0.88, 0.48, 1.0)
				if prog >= 1.0:
					bar_col = Color(1.0, 0.84, 0.24, 1.0)
				elif is_frozen:
					bar_col = Color(0.42, 0.78, 1.0, 1.0)
				draw_rect(Rect2(bar_bg.position, Vector2(bar_bg.size.x * clampf(prog, 0.0, 1.0), bar_bg.size.y)), bar_col, true)

				# Golden harvest ready ring
				if prog >= 1.0:
					var pulse := 0.55 + 0.45 * sin(_anim_time * 5.2 + float(i))
					draw_rect(Rect2(float(x) * ts + 2.0, float(y) * ts + 2.0, ts - 4.0, ts - 4.0), Color(1.0, 0.86, 0.25, pulse), false, 2.5)

			# Heatmap numeric label inside indoor tiles when heatmap active
			if show_heatmap and g.terrain[i] == GreenhouseGrid.TERRAIN_FLOOR:
				var font := ThemeDB.fallback_font
				if font != null:
					draw_string(font, Vector2(float(x) * ts + 6.0, float(y) * ts + 18.0), "%d°" % int(round(g.temperature[i])), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.92))

	# Show temperature numbers on empty indoor tiles too when heatmap is on
	if show_heatmap:
		var font := ThemeDB.fallback_font
		if font != null:
			for y in range(g.height):
				for x in range(g.width):
					var i := g.idx(x, y)
					if g.terrain[i] == GreenhouseGrid.TERRAIN_FLOOR and g.module_ids[i].is_empty():
						draw_string(font, Vector2(float(x) * ts + 14.0, float(y) * ts + 38.0), "%d℃" % int(round(g.temperature[i])), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.96, 0.98, 1.0, 0.9))

	# 5. Crew Agents
	for agent in sim.crew_agents:
		var pos: Vector2 = agent["pos"]
		var alive: bool = bool(agent.get("alive", true))
		var acc: Array = agent.get("accent", [0.4, 0.8, 1.0])
		var acol := Color(float(acc[0]), float(acc[1]), float(acc[2]), 0.35) if alive else Color(0.95, 0.25, 0.25, 0.45)
		draw_circle(pos + Vector2(0, 12), 14.0, Color(0.03, 0.06, 0.10, 0.45))
		draw_circle(pos + Vector2(0, 8), 11.0, acol)
		var ctex: Texture2D = _textures.get(String(agent.get("sprite", "")), null)
		if ctex != null:
			var tint := Color.WHITE if alive else Color(0.55, 0.42, 0.42, 0.75)
			draw_texture_rect(ctex, Rect2(pos - Vector2(20, 22), Vector2(40, 40)), false, tint)
		if alive and (float(agent.get("hunger", 100.0)) < 35.0 or float(agent.get("warmth", 100.0)) < 35.0):
			var w_pulse := 0.55 + 0.45 * sin(_anim_time * 6.0)
			draw_arc(pos, 18.0, 0.0, TAU, 24, Color(1.0, 0.38, 0.28, w_pulse), 2.0)

	# 6. Hover preview & range indicator
	if g.in_bounds(hover_cell.x, hover_cell.y):
		var hrect := Rect2(float(hover_cell.x) * ts, float(hover_cell.y) * ts, ts, ts)
		if active_tool == "inspect":
			var htex: Texture2D = _textures.get("hover", null)
			if htex != null:
				draw_texture_rect(htex, hrect, false, Color(0.6, 0.88, 1.0, 0.8))
		elif active_tool == "demolish":
			var chk := g.can_demolish(hover_cell.x, hover_cell.y)
			var col := Color(1.0, 0.38, 0.32, 0.45) if bool(chk.get("ok", false)) else Color(0.55, 0.55, 0.62, 0.25)
			draw_rect(hrect.grow(-2.0), col, true)
			draw_rect(hrect.grow(-2.0), Color(1.0, 0.42, 0.36, 0.9), false, 2.0)
		else:
			var chk := g.can_build(hover_cell.x, hover_cell.y, active_tool, sim.materials)
			var ok := bool(chk.get("ok", false))
			var mod := sim.config_loader.get_module(active_tool)
			var h_rad := int(mod.get("heat_radius", 0))
			var l_rad := int(mod.get("light_radius", 0))
			var show_rad: int = maxi(h_rad, l_rad)
			if show_rad > 0:
				var c := g.cell_to_world_center(hover_cell.x, hover_cell.y)
				var rcol := Color(1.0, 0.72, 0.28, 0.16) if ok else Color(1.0, 0.3, 0.3, 0.12)
				draw_circle(c, float(show_rad) * ts + ts * 0.35, rcol)
				draw_arc(c, float(show_rad) * ts + ts * 0.35, 0.0, TAU, 48, Color(1.0, 0.8, 0.35, 0.6), 2.0)
			var ghost_col := Color(0.4, 1.0, 0.62, 0.72) if ok else Color(1.0, 0.35, 0.35, 0.62)
			var sp := String(mod.get("sprite", ""))
			var mtex: Texture2D = _textures.get(sp, null)
			if mtex != null:
				draw_texture_rect(mtex, hrect.grow(-3.0), false, ghost_col)
			draw_rect(hrect.grow(-1.0), ghost_col, false, 2.5)

	# 7. Selected cell bracket
	if g.in_bounds(selected_cell.x, selected_cell.y):
		var srect := Rect2(float(selected_cell.x) * ts, float(selected_cell.y) * ts, ts, ts)
		var stex: Texture2D = _textures.get("select", null)
		if stex != null:
			draw_texture_rect(stex, srect, false, Color(0.98, 0.86, 0.32, 0.95))

	# 8. Floating harvest popups
	var pfont := ThemeDB.fallback_font
	if pfont != null:
		for ft in _floating_texts:
			var alpha := clampf(float(ft["life"]) / float(ft["max_life"]), 0.0, 1.0)
			var p: Vector2 = ft["pos"]
			draw_string(pfont, p + Vector2(1, 1), String(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, 180, 15, Color(0, 0, 0, alpha * 0.8))
			draw_string(pfont, p, String(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, 180, 15, Color(0.55, 1.0, 0.65, alpha))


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
