class_name SfxPlayer
extends Node

var muted: bool = false
var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_index: int = 0

const SFX_PATHS := {
	"click": "res://assets/audio/sfx_click.ogg",
	"build": "res://assets/audio/sfx_build.ogg",
	"demolish": "res://assets/audio/sfx_demolish.ogg",
	"harvest": "res://assets/audio/sfx_harvest.ogg",
	"error": "res://assets/audio/sfx_error.ogg",
	"day": "res://assets/audio/sfx_day.ogg",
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
