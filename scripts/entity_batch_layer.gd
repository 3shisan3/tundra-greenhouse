class_name EntityBatchLayer
extends Node2D

# M4-3: MultiMesh batch renderer for greenhouse modules & crop sprites.
# Each distinct sprite texture is drawn as ONE MultiMeshInstance2D with all its
# instances (transform + modulate color), replacing per-frame draw_texture_rect calls.
# Rebuilds only when the entity state signature changes (build/demolish/fault/stage).

var sim: GreenhouseSimulation
var textures: Dictionary = {}
var rebuild_count: int = 0
var last_instance_total: int = 0
var active_batch_count: int = 0
var last_signature: int = 0
var _has_signature: bool = false
var _batches: Dictionary = {} # key -> { "mmi": MultiMeshInstance2D, "quad": QuadMesh }


func setup(simulation: GreenhouseSimulation, tex: Dictionary) -> void:
	sim = simulation
	textures = tex
	_has_signature = false
	refresh(true)


func _compute_signature() -> int:
	var g := sim.grid
	var h: int = 17
	for i in range(g.terrain.size()):
		var mid := g.module_ids[i]
		if mid.is_empty():
			continue
		h = (h * 131 + mid.hash()) & 0x7fffffff
		h = (h * 131 + int(g.module_faulted[i])) & 0x7fffffff
		h = (h * 131 + int(g.module_enabled[i])) & 0x7fffffff
		if mid == "planter":
			var cid := g.crop_ids[i]
			if cid.is_empty():
				h = (h * 131 + 3) & 0x7fffffff
			else:
				var prog := g.crop_progress[i]
				var stage := 0
				if prog >= 0.85:
					stage = 2
				elif prog >= 0.35:
					stage = 1
				h = (h * 131 + cid.hash()) & 0x7fffffff
				h = (h * 131 + stage * 7 + 11) & 0x7fffffff
	return h


func refresh(force: bool = false) -> void:
	if sim == null:
		return
	var sig := _compute_signature()
	if not force and _has_signature and sig == last_signature:
		return
	_has_signature = true
	last_signature = sig
	_rebuild()


func _rebuild() -> void:
	rebuild_count += 1
	last_instance_total = 0
	active_batch_count = 0
	var g := sim.grid
	var ts := float(g.tile_size)
	var groups: Dictionary = {}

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
			var mtex: Texture2D = textures.get(sp, null)
			if mtex != null:
				var mtint := Color.WHITE
				if is_faulted:
					mtint = Color(0.92, 0.42, 0.38, 0.92)
				elif is_disabled:
					mtint = Color(0.55, 0.62, 0.72, 0.78)
				_add_item(groups, sp, rect.size, rect.get_center(), mtint)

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
					var cpath := String(sprs[stage])
					var ctex: Texture2D = textures.get(cpath, null)
					if ctex != null:
						var crect := Rect2(float(x) * ts + 14.0, float(y) * ts + 10.0, ts - 28.0, ts - 28.0)
						var ctint := Color.WHITE
						var t_arr: Array = crop.get("tint", [])
						if t_arr.size() >= 3:
							ctint = Color(float(t_arr[0]), float(t_arr[1]), float(t_arr[2]), 1.0)
						if is_faulted or is_disabled:
							ctint = ctint.lerp(Color(0.5, 0.5, 0.55, 0.85), 0.5)
						_add_item(groups, cpath, crect.size, crect.get_center(), ctint)

	# Hide batches that no longer have instances
	for key in _batches:
		if not groups.has(key):
			var entry: Dictionary = _batches[key]
			var mmi: MultiMeshInstance2D = entry["mmi"]
			if mmi.multimesh != null:
				mmi.multimesh.instance_count = 0
			mmi.visible = false

	for key in groups:
		var grp: Dictionary = groups[key]
		var items: Array = grp["items"]
		if items.is_empty():
			continue
		var path := String(grp["path"])
		var tex: Texture2D = textures.get(path, null)
		if tex == null:
			continue
		var size: Vector2 = grp["size"]
		var entry: Dictionary = {}
		if _batches.has(key):
			entry = _batches[key]
		else:
			var mmi := MultiMeshInstance2D.new()
			var qm := QuadMesh.new()
			qm.size = size
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_2D
			mm.use_colors = true
			mm.mesh = qm
			mmi.multimesh = mm
			mmi.texture = tex
			add_child(mmi)
			entry = {"mmi": mmi, "quad": qm}
			_batches[key] = entry
		var bmmi: MultiMeshInstance2D = entry["mmi"]
		var bmm := bmmi.multimesh
		bmmi.visible = true
		bmmi.texture = tex
		bmm.instance_count = items.size()
		for j in range(items.size()):
			var it: Dictionary = items[j]
			bmm.set_instance_transform_2d(j, Transform2D(0.0, Vector2.ONE, 0.0, it["pos"]))
			bmm.set_instance_color(j, it["color"])
		active_batch_count += 1
		last_instance_total += items.size()


func _add_item(groups: Dictionary, path: String, size: Vector2, center: Vector2, color: Color) -> void:
	var key := "%s|%d" % [path, int(size.x)]
	if not groups.has(key):
		groups[key] = {"path": path, "size": size, "items": []}
	(groups[key]["items"] as Array).append({"pos": center, "color": color})


func get_stats() -> Dictionary:
	return {
		"batch_layers": active_batch_count,
		"batch_instances": last_instance_total,
		"rebuild_count": rebuild_count,
	}
