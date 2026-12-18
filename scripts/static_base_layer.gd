class_name StaticBaseLayer
extends Node2D

# M4-3: Static base-map cache. Terrain, ice rocks, walls and floor deck tiles are
# rendered once into this CanvasItem's retained draw list and only rebuilt when the
# base map or day-slot tint actually changes (scenario switch / reset / slot change).
# Per-frame dynamic content (overlays, auras, modules, crew, HUD) is drawn elsewhere.

var sim: GreenhouseSimulation
var textures: Dictionary = {}
var rock_textures: Array[Texture2D] = []
var build_count: int = 0
var drawn_tiles: int = 0
var last_signature: String = ""
var _dirty: bool = true
var _last_check_frame: int = -1


func setup(simulation: GreenhouseSimulation, tex: Dictionary, rocks: Array[Texture2D]) -> void:
	sim = simulation
	textures = tex
	rock_textures = rocks
	last_signature = _current_signature()
	_dirty = true
	_last_check_frame = -1
	queue_redraw()


func mark_dirty() -> void:
	_dirty = true
	queue_redraw()


func _current_signature() -> String:
	if sim == null:
		return ""
	var g := sim.grid
	var slot: Dictionary = sim.get_current_slot()
	var tint_arr: Array = slot.get("tint", [0.88, 0.94, 1.0])
	return "%s|%d|%d|%d|%.3f|%.3f|%.3f" % [
		sim.current_scenario_id,
		g.width,
		g.height,
		sim.slot_index,
		float(tint_arr[0]),
		float(tint_arr[1]),
		float(tint_arr[2]),
	]


func sync_if_needed() -> bool:
	if sim == null:
		return false
	var sig := _current_signature()
	if sig != last_signature:
		last_signature = sig
		_dirty = true
		queue_redraw()
		return true
	return false


func _draw() -> void:
	if sim == null:
		return
	_dirty = false
	build_count += 1
	drawn_tiles = 0
	var g := sim.grid
	var ts := float(g.tile_size)
	var slot_dict := sim.get_current_slot()
	var tint_arr: Array = slot_dict.get("tint", [0.88, 0.94, 1.0])
	var sky_tint := Color(float(tint_arr[0]), float(tint_arr[1]), float(tint_arr[2]), 1.0)
	var snow_tint := sky_tint.lerp(Color(0.82, 0.92, 1.0, 1.0), 0.35)
	var floor_tint_a := Color(0.54, 0.62, 0.70, 1.0)
	var floor_tint_b := Color(0.49, 0.57, 0.65, 1.0)

	for y in range(g.height):
		for x in range(g.width):
			var i := g.idx(x, y)
			var rect := Rect2(float(x) * ts, float(y) * ts, ts, ts)
			var t := g.terrain[i]
			if t == GreenhouseGrid.TERRAIN_SNOW:
				var tex: Texture2D = textures.get("snow_a") if ((x + y) % 2 == 0) else textures.get("snow_b")
				if tex != null:
					draw_texture_rect(tex, rect, false, snow_tint)
				var rv := g.decor_rocks[i]
				if rv >= 0 and rv < rock_textures.size():
					var rrect := Rect2(rect.position + Vector2(8, 8), Vector2(ts - 16, ts - 16))
					draw_texture_rect(rock_textures[rv], rrect, false, snow_tint)
			elif t == GreenhouseGrid.TERRAIN_WALL:
				var wtex: Texture2D = textures.get("wall_a") if (y == g.indoor_rect.position.y - 1 or y == g.indoor_rect.end.y) else textures.get("wall_b")
				var wk := g.wall_kind[i]
				if wk == GreenhouseGrid.WALL_WINDOW:
					if wtex != null:
						draw_texture_rect(wtex, rect, false, Color(0.56, 0.78, 0.96, 1.0))
					var glass_r := rect.grow(-8.0)
					draw_rect(glass_r, Color(0.42, 0.80, 0.98, 0.45), true)
					draw_rect(glass_r, Color(0.76, 0.94, 1.0, 0.86), false, 2.0)
					draw_line(glass_r.position + Vector2(4, glass_r.size.y * 0.5), glass_r.position + Vector2(glass_r.size.x - 4, glass_r.size.y * 0.5), Color(0.82, 0.96, 1.0, 0.55), 1.5)
				elif wk == GreenhouseGrid.WALL_AIRLOCK:
					if wtex != null:
						draw_texture_rect(wtex, rect, false, Color(0.62, 0.70, 0.82, 1.0))
					draw_rect(rect.grow(-5.0), Color(0.18, 0.30, 0.44, 0.72), true)
					draw_rect(rect.grow(-5.0), Color(0.95, 0.76, 0.34, 0.88), false, 2.0)
					var dtex: Texture2D = textures.get("ico_door", null)
					if dtex != null:
						draw_texture_rect(dtex, rect.grow(-14.0), false, Color(0.86, 0.96, 1.0, 0.95))
				else:
					if wtex != null:
						draw_texture_rect(wtex, rect, false, Color(0.68, 0.78, 0.88, 1.0))
			else:
				var ftex: Texture2D = textures.get("floor_a") if ((x + y) % 2 == 0) else textures.get("floor_b")
				var ftint: Color = floor_tint_a if ((x + y) % 2 == 0) else floor_tint_b
				if ftex != null:
					draw_texture_rect(ftex, rect, false, ftint)
				draw_rect(rect, Color(0.16, 0.28, 0.40, 0.38), false, 1.0)
			drawn_tiles += 1
