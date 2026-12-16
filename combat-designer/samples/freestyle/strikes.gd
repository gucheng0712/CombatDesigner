extends Node
## Courtyard Foley. Each clip is a complete mix with its own peak and tail.
const CONTACT := preload("flow_view.gd").CONTACT
const BANK := {
	&"cut": [preload("audio/cut_1.wav"), preload("audio/cut_2.wav")],
	&"sweep": [preload("audio/sweep.wav")],
	&"rise": [preload("audio/rise.wav")],
	&"chase": [preload("audio/chase.wav")],
	&"plunge": [preload("audio/plunge.wav")],
	&"dash": [preload("audio/dash.wav")],
	&"step": [preload("audio/step.wav")],
	&"slip": [preload("audio/slip.wav")],
	&"pull": [preload("audio/pull.wav")],
	&"burst": [preload("audio/burst.wav")],
	&"final": [preload("audio/final.wav")],
	&"hit": [preload("audio/hit_1.wav"), preload("audio/hit_2.wav"), preload("audio/hit_3.wav")],
	&"heavy": [preload("audio/heavy_1.wav"), preload("audio/heavy_2.wav")],
	&"pierce": [preload("audio/pierce.wav")],
	&"riposte": [preload("audio/riposte.wav")],
	&"bump": [preload("audio/bump.wav")],
	&"hurt": [preload("audio/hurt.wav")],
	&"ground": [preload("audio/ground.wav")],
	&"guard": [preload("audio/guard_1.wav"), preload("audio/guard_2.wav")],
	&"parry": [preload("audio/parry.wav")],
	&"windup": [preload("audio/windup.wav")],
}

var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _last_take := {}
var _swing_execution := -1
var _played_segments: Dictionary[StringName, bool] = {}
var _last_collision := -100
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	if DisplayServer.get_name()=="headless":return
	_rng.seed = 11313
	for i in 10:
		var channel := AudioStreamPlayer.new()
		add_child(channel)
		_voices.append(channel)

func reset() -> void:
	_swing_execution = -1
	_played_segments.clear()
	_last_collision = -100
	_last_take.clear()
	_next = 0
	for channel in _voices:channel.stop()

func play(kind: StringName) -> void:
	if _voices.is_empty():return
	var takes: Array = BANK[kind]
	var take := 0
	if takes.size()>1:
		var previous: int = _last_take.get(kind,-1)
		take = _rng.randi_range(0,takes.size()-1 if previous<0 else takes.size()-2)
		if previous>=0 and take>=previous:take+=1
		_last_take[kind]=take
	var voice := _voices[_next]
	_next = (_next+1)%_voices.size()
	voice.stream = takes[take]
	var spread := .024 if kind in [&"parry",&"guard"] else .048
	voice.pitch_scale = _rng.randf_range(1.-spread,1.+spread)
	voice.volume_db = _rng.randf_range(-.8,0.)
	voice.play()

# Start each swish ahead of the hit frame so its crest follows the blade.
func swing(action: StringName, frame: int) -> void:
	match action:
		&"cut1",&"cut2",&"air1",&"air2":
			if frame==CONTACT[action]-4:play(&"cut")
		&"cut3",&"break_cut",&"air3":
			if frame==CONTACT[action]-6:play(&"sweep")
		&"rise",&"dash":
			if frame==CONTACT[action]-6:play(action)
		&"plunge",&"chase":
			if frame==CONTACT[action]-9:play(action)
		&"counter":
			if frame==8:play(&"sweep")
		&"storm":
			if frame in [10,26]:play(&"cut")
			if frame==40:play(&"sweep")
		&"dodge":
			if frame==0:play(&"slip")
		&"step":
			if frame==0:play(&"step")
		&"pull":
			if frame==10:play(&"pull")
		&"burst":
			if frame==8:play(&"burst")
		&"final":
			if frame==2:play(&"final")

func impact(action: StringName, frame: int, execution: int, segment: StringName) -> void:
	# One sound per blade pass, even if a crowd is reached on different frames.
	if execution!=_swing_execution:
		_swing_execution=execution
		_played_segments.clear()
	if _played_segments.has(segment):return
	_played_segments[segment]=true
	match action:
		&"counter":play(&"riposte")
		&"chase",&"dash":play(&"pierce")
		&"cut3",&"air3",&"break_cut",&"burst",&"final":play(&"heavy")
		&"storm":play(&"heavy" if frame>=46 else &"hit")
		_:play(&"hit")

func collision(step: int) -> void:
	if step-_last_collision<5:return
	_last_collision=step
	play(&"bump")
