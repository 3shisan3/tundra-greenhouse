class_name SfxPlayer
extends Node

var muted: bool = false
var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_index: int = 0

const SFX_PATHS := {
	"click": "res://assets/audio/sfx_click.ogg",
	"select": "res://assets/audio/sfx_select.ogg",
	"toggle": "res://assets/audio/sfx_toggle.ogg",
	"build": "res://assets/audio/sfx_build.ogg",
	"demolish": "res://assets/audio/sfx_demolish.ogg",
	"harvest": "res://assets/audio/sfx_harvest.ogg",
	"error": "res://assets/audio/sfx_error.ogg",
	"day": "res://assets/audio/sfx_day.ogg",
	"fault": "res://assets/audio/sfx_fault.ogg",
	"repair": "res://assets/audio/sfx_repair.ogg",
	"alert": "res://assets/audio/sfx_alert.ogg",
	"cook": "res://assets/audio/sfx_cook.ogg",
}


func _ready() -> void:
	for key in SFX_PATHS:
		var p: String = SFX_PATHS[key]
		if ResourceLoader.exists(p):
			_streams[key] = load(p)
	for _i in range(6):
		var player := AudioStreamPlayer.new()
		player.volume_db = -8.0
		add_child(player)
		_pool.append(player)


func play(sfx_name: String) -> void:
	if muted or _pool.is_empty():
		return
	var stream: AudioStream = _streams.get(sfx_name, null)
	if stream == null:
		return
	var player := _pool[_pool_index]
	_pool_index = (_pool_index + 1) % _pool.size()
	player.stream = stream
	player.play()


func toggle_mute() -> bool:
	muted = not muted
	return muted


func set_muted(value: bool) -> void:
	muted = value


func get_loaded_count() -> int:
	return _streams.size()


func has_stream(sfx_name: String) -> bool:
	return _streams.has(sfx_name) and _streams[sfx_name] != null


func _exit_tree() -> void:
	for player in _pool:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_streams.clear()
