extends Node
## Courtyard combat SFX bank. Uses CC0 foley layered and mastered into crisp,
## punchy arcade-action stereo WAVs (see samples/freestyle/audio/LICENSE.txt).

const POLYPHONY := 14
const MIN_HIT_GAP := 3
const MIN_BUMP_GAP := 4
const AUDIO_DIR := "res://samples/freestyle/audio/"
const TAKES := {
	&"cut": [&"cut", &"cut2"],
	&"cut_heavy": [&"cut_heavy"],
	&"dash": [&"dash"],
	&"pull": [&"pull"],
	&"rise": [&"rise"],
	&"slip": [&"slip"],
	&"hit": [&"hit", &"hit2"],
	&"hit_heavy": [&"hit_heavy"],
	&"pierce": [&"pierce"],
	&"riposte": [&"riposte"],
	&"burst_hit": [&"burst_hit"],
	&"final": [&"final"],
	&"land": [&"land"],
	&"hurt": [&"hurt"],
	&"bump": [&"bump"],
	&"guard": [&"guard"],
	&"parry": [&"parry"],
	&"ram": [&"ram"],
	&"windup": [&"windup"],
	&"sweep": [&"sweep"],
	&"flick": [&"flick"],
	&"veil": [&"veil"],
	&"swap": [&"swap"],
	&"knife": [&"knife"],
	&"knife2": [&"knife2"],
	&"thrust": [&"thrust"],
	&"backstab": [&"backstab"],
	&"whirl": [&"whirl"],
	&"launch": [&"launch"],
	&"kick1": [&"kick1"],
	&"kick2": [&"kick2"],
	&"kick3": [&"kick3"],
	&"spiral": [&"spiral"],
	&"slam": [&"slam"],
}

static var _bank: Dictionary[StringName, Array] = {}
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var trim_db := 0.0
var _last_hit := -MIN_HIT_GAP
var _last_bump := -MIN_BUMP_GAP
var _last_take := {}
var _pitch := RandomNumberGenerator.new()
var _noise := RandomNumberGenerator.new()


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_noise.seed = 62753
	_pitch.seed = 11313
	_load_bank()
	for i in POLYPHONY:
		var channel := AudioStreamPlayer.new()
		add_child(channel)
		_voices.append(channel)


func _load_bank() -> void:
	if not _bank.is_empty():
		return
	for kind: StringName in TAKES:
		var list: Array[AudioStreamWAV] = []
		for clip_name: StringName in TAKES[kind]:
			var clip := load(AUDIO_DIR + String(clip_name) + ".wav") as AudioStreamWAV
			if clip:
				list.append(clip)
		if not list.is_empty():
			_bank[kind] = list


func _synth(kind: StringName) -> AudioStreamWAV:
	_load_bank()
	if _bank.has(kind) and not _bank[kind].is_empty():
		return _bank[kind][0]
	return load(AUDIO_DIR + String(kind) + ".wav") as AudioStreamWAV


func play(kind: StringName) -> void:
	if not _bank.has(kind) or _voices.is_empty():
		return
	var frame := Engine.get_physics_frames()
	if kind == &"hit":
		if frame - _last_hit < MIN_HIT_GAP:
			return
		_last_hit = frame
	elif kind == &"bump":
		if frame - _last_bump < MIN_BUMP_GAP:
			return
		_last_bump = frame
	var takes: Array = _bank[kind]
	var idx := 0
	if takes.size() > 1:
		idx = (int(_last_take.get(kind, -1)) + 1) % takes.size()
		_last_take[kind] = idx
	var channel := _voices[_next]
	_next = (_next + 1) % POLYPHONY
	channel.stream = takes[idx]
	var spread := 0.040 if kind in [&"cut", &"cut_heavy", &"hit", &"hit_heavy", &"knife", &"knife2", &"flick", &"bump"] else 0.018
	channel.pitch_scale = _pitch.randf_range(1.0 - spread, 1.0 + spread)
	channel.volume_db = trim_db + _pitch.randf_range(-0.8, 0.0)
	channel.play()


func reset() -> void:
	_last_hit = -MIN_HIT_GAP
	_last_bump = -MIN_BUMP_GAP
	_last_take.clear()
	for channel in _voices:
		channel.stop()
