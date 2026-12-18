class_name SfxPlayer
extends Node

const SETTINGS_PATH := "user://audio_settings.json"
const SETTINGS_VERSION := 1
const DEFAULT_VOLUME := 0.8
const POOL_SIZE := 8

var muted: bool = false
var volume: float = DEFAULT_VOLUME
var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _pool_index: int = 0
var _play_log: Array[String] = []
var _play_counts: Dictionary = {}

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
	"storm": "res://assets/audio/sfx_storm.wav",
	"victory": "res://assets/audio/sfx_victory.ogg",
	"defeat": "res://assets/audio/sfx_defeat.ogg",
}


func _ready() -> void:
	_load_settings()
	for key in SFX_PATHS:
		var p: String = SFX_PATHS[key]
		if ResourceLoader.exists(p):
			_streams[key] = load(p)
	for _i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.volume_db = 0.0
		add_child(player)
		_pool.append(player)
	_apply_master()


func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var d := parsed as Dictionary
	if int(d.get("version", 0)) != SETTINGS_VERSION:
		return
	muted = bool(d.get("muted", false))
	volume = clampf(float(d.get("volume", DEFAULT_VOLUME)), 0.0, 1.0)


func save_settings() -> bool:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify({
		"version": SETTINGS_VERSION,
		"muted": muted,
		"volume": snappedf(volume, 0.001),
	}))
	f.close()
	return true


func _apply_master() -> void:
	var bus := AudioServer.get_bus_index("Master")
	if bus < 0:
		return
	AudioServer.set_bus_mute(bus, muted)
	if volume <= 0.001:
		AudioServer.set_bus_volume_db(bus, -80.0)
	else:
		AudioServer.set_bus_volume_db(bus, linear_to_db(clampf(volume, 0.001, 1.0)))


func play(sfx_name: String) -> void:
	_play_log.append(sfx_name)
	if _play_log.size() > 48:
		_play_log.pop_front()
	_play_counts[sfx_name] = int(_play_counts.get(sfx_name, 0)) + 1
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
	_apply_master()
	save_settings()
	return muted


func set_muted(value: bool) -> void:
	muted = value
	_apply_master()
	save_settings()


func set_volume(value: float) -> float:
	volume = clampf(value, 0.0, 1.0)
	_apply_master()
	save_settings()
	return volume


func set_volume_percent(percent: int) -> float:
	return set_volume(clampf(float(percent) / 100.0, 0.0, 1.0))


func adjust_volume(delta: float) -> float:
	return set_volume(volume + delta)


func get_volume_percent() -> int:
	return int(round(volume * 100.0))


func get_loaded_count() -> int:
	return _streams.size()


func has_stream(sfx_name: String) -> bool:
	return _streams.has(sfx_name) and _streams[sfx_name] != null


func get_play_log() -> Array[String]:
	return _play_log.duplicate()


func get_play_count(sfx_name: String) -> int:
	return int(_play_counts.get(sfx_name, 0))


func get_play_counts() -> Dictionary:
	return _play_counts.duplicate()


func clear_play_log() -> void:
	_play_log.clear()
	_play_counts.clear()


func get_last_played() -> String:
	if _play_log.is_empty():
		return ""
	return _play_log[_play_log.size() - 1]


func _exit_tree() -> void:
	for player in _pool:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_streams.clear()
