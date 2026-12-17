extends Node
## Synthesised for this scene. The cached samples are shared across restarts.
## Iris has a bright glass edge. The assassin's dry, rising kick accents
## leave room for the low slam that only plays on landing.

const RATE := 24000
const POLYPHONY := 12
const MIN_HIT_GAP := 4
const LENGTHS := {
	&"cut":0.38, &"dash":0.54, &"pull":0.87, &"rise":0.72, &"slip":0.28,
	&"final":1.34, &"land":0.54, &"hit":0.27, &"guard":0.78, &"ram":.38, &"windup":.28, &"sweep":.49,
	&"parry":.30,
	&"veil":.22, &"swap":.46, &"knife":.22, &"backstab":.41, &"whirl":.39,
	&"launch":.37, &"kick1":.19, &"kick2":.22, &"kick3":.29, &"slam":.94, &"spiral":.295,
}
# Each direct signal has its own peak ceiling before the quiet room returns.
const PEAKS := {
	&"cut":0.27, &"dash":0.30, &"pull":0.31, &"rise":0.30, &"slip":0.17,
	&"final":0.46, &"land":0.29, &"hit":0.26, &"guard":0.31, &"ram":.31, &"windup":.16, &"sweep":.31,
	&"parry":.31,
	&"veil":.12, &"swap":.27, &"knife":.23, &"backstab":.33, &"whirl":.31,
	&"launch":.34, &"kick1":.28, &"kick2":.3, &"kick3":.34, &"slam":.49, &"spiral":.18,
}

static var _bank: Dictionary[StringName,AudioStreamWAV] = {}
var _voices: Array[AudioStreamPlayer] = []
var _next := 0
var _last_hit := -MIN_HIT_GAP
var _pitch := RandomNumberGenerator.new()
var _noise := RandomNumberGenerator.new()
var _signal := PackedFloat32Array()

func _ready() -> void:
	if DisplayServer.get_name()=="headless":return
	_noise.seed = 62753
	_pitch.seed = 11313
	if _bank.is_empty():
		for kind: StringName in LENGTHS:
			_bank[kind] = _synth(kind)
		_signal.clear()
	for i in POLYPHONY:
		var channel := AudioStreamPlayer.new()
		add_child(channel)
		_voices.append(channel)

func play(kind: StringName) -> void:
	if not _bank.has(kind) or _voices.is_empty(): return
	if kind == &"hit":
		var frame := Engine.get_physics_frames()
		if frame - _last_hit < MIN_HIT_GAP: return
		_last_hit = frame
	var channel := _voices[_next]
	_next = (_next + 1) % POLYPHONY
	channel.stream = _bank[kind]
	var spread := .083 if kind in [&"cut",&"hit"] else .033
	channel.pitch_scale = _pitch.randf_range(1.0-spread,1.0+spread)
	channel.volume_db = _pitch.randf_range(-1.0,0.0)
	channel.play()

func reset() -> void:
	_last_hit = -MIN_HIT_GAP
	for channel in _voices: channel.stop()

# Air through a moving resonant band, with the low component mixed back in.
func _air(offset:float, seconds:float, peak:float, start_hz:float, end_hz:float, gain:float) -> void:
	var first := int(offset*RATE)
	var count := mini(int(seconds*RATE),_signal.size()-first)
	var band := 0.0
	var low := 0.0
	var freq := TAU*start_hz/RATE
	var slope := TAU*(end_hz-start_hz)/(RATE*count)
	for i in count:
		var u := float(i)/count
		var env := u/peak if u<peak else (1.0-u)/(1.0-peak)
		env *= env*(3.-2.*env)
		low += freq*band
		band += freq*(_noise.randf_range(-1.,1.)-low-.79*band)
		_signal[first+i] += gain*env*(band+.31*low)
		freq += slope

# Short, pitched decays. The first partial makes the body and the higher
# inharmonic components supply the metal or glass tail.
func _tone(offset:float, seconds:float, start_hz:float, end_hz:float, gain:float, attack:float=.003) -> void:
	var first := int(offset*RATE)
	var count := mini(int(seconds*RATE),_signal.size()-first)
	var phase := 0.
	var sustain := 1.0
	var decay := exp(-5.6/count)
	var slope := TAU*(end_hz-start_hz)/(RATE*count)
	var freq := TAU*start_hz/RATE
	var ramp := attack*RATE
	for i in count:
		_signal[first+i] += gain*sustain*minf(1.,i/ramp)*sin(phase)
		phase += freq
		freq += slope
		sustain *= decay

func _thump(offset:float, gain:float, depth:float=1.) -> void:
	_tone(offset,.135,232.*depth,48.*depth,.60*gain)
	_tone(offset+.009,.29,111.*depth,32.*depth,.76*gain,.013)
	_air(offset,.062,.045,3030,420,.79*gain)
	_air(offset,.137,.06,950,147,.96*gain)

func _chime(offset:float, hz:float, gain:float, tail:float=.46) -> void:
	_tone(offset,tail,hz,hz*.994,gain)
	_tone(offset+.005,tail*.81,hz*1.504,hz*1.49,gain*.49)
	_tone(offset,tail*.58,hz*2.077,hz*2.071,gain*.32)
	_tone(offset+.015,tail*.73,hz*3.215,hz*3.24,gain*.18)

func _synth(kind:StringName) -> AudioStreamWAV:
	_signal.resize(roundi(float(LENGTHS[kind])*RATE))
	_signal.fill(0.)
	match kind:
		&"sweep":
			_air(0.,.34,.31,490.,2260.,1.)
			_air(.09,.36,.22,1300.,180.,.8)
			_tone(.04,.28,190.,63.,.52)
		&"ram":
			_air(.0,.16,.12,1300,270,.87)
			_thump(.025,.9,.82)
		&"windup":
			_air(0.,.19,.63,270,1700,.6)
			_tone(.02,.24,182.,345.,.57,.027)
		&"cut":
			_air(0,.215,.28,3370,310,.68)
			_air(.018,.235,.24,1010,112,1.13)
			_chime(.050,1482,.152,.296)
		&"dash":
			_air(0,.17,.44,241,1904,1.22)
			_air(.044,.36,.17,1580,136,.83)
			_tone(.051,.253,220.,61.,.42)
			_air(.13,.225,.21,3070,935,.25)
		&"pull":
			_air(0,.53,.76,142,1972,.86)
			_air(.054,.44,.76,92,532,1.56)
			_tone(.09,.46,204.,522.,1.41,.24)
			_chime(.29,783.99,.23,.51)
			_thump(.41,.63,.74)
		&"rise":
			_air(0,.295,.39,346,2700,.81)
			_air(.11,.30,.13,890,110,1.38)
			_tone(.014,.34,120.,658.,.94,.067)
			_chime(.117,987.77,.245,.56)
		&"slip":
			_air(0,.2,.15,780,159,.93)
			_air(.03,.18,.14,2650,420,.28)
			_tone(.02,.13,119,46,.25)
		&"final":
			_air(0,.141,.45,3512,920,.88)
			_thump(.047,1.03,.71)
			_air(.065,.84,.13,472,26,1.42)
			_chime(.066,392.,.39,1.19)
			_chime(.094,1174.66,.21,1.12)
			for j in 12:
				var t := _noise.randf_range(.11,.54)
				var hz := _noise.randf_range(1330.,4130.)
				_tone(t,.34,hz,hz*.93,.088)
				_air(t,.038,.03,2380,1620,.14)
		&"land":
			_thump(0,1.,.77)
			_air(.032,.398,.16,525,126,1.40)
			for j in 5:
				_air(.032*j,.075,.05,1480.,362.,.55)
		&"hit":
			_thump(0,1.,1.21)
			_air(0,.081,.05,2692.,1665.,.64)
			_tone(.004,.106,587.,334.,.27)
			_tone(.013,.159,1898.,1352.,.16)
		&"guard":
			_thump(0,.63,1.49)
			_chime(0,937,.84,.74)
			_chime(.008,1163.,.25,.51)
		&"parry":
			_thump(0,.34,1.55)
			_chime(0,1568.,.86,.26)
			_chime(.012,2093.,.35,.19)
		&"veil":
			_air(0,.18,.43,280,2300,.75)
			_air(.04,.16,.24,1430,180,1.2)
		&"swap":
			_air(0,.07,.04,2470,310,.93)
			_tone(0,.12,486,110,.7)
			_air(.018,.37,.15,187,1310,.73)
			_chime(.03,1318.51,.26,.35)
		&"knife", &"backstab":
			_air(0,.086,.06,3440,1040,.61)
			_thump(0,.63,1.3)
			_chime(.008,1975.53,.22,.17)
			if kind == &"backstab":
				_thump(.009,.82,.81)
				_chime(.02,987.77,.43,.36)
		&"whirl":
			_thump(0,.86,.89)
			_air(.01,.31,.19,2200,170,.91)
		&"launch":
			_thump(0,.96,.94)
			_air(.01,.23,.41,395,2470,.78)
			_tone(.008,.22,150,610,.66,.021)
		&"kick1", &"kick2", &"kick3":
			var stage: int = [&"kick1", &"kick2", &"kick3"].find(kind)
			_thump(0,1.,1.39 - stage * .24)
			_air(0,.079 + stage * .036,.08,2690,400,.91)
			_chime(.004,[659.25,830.61,987.77][stage],.39,.16 + .03 * stage)
		&"spiral":
			# Two passes around the belt, the second tighter and faster.
			# Leave the low end and the transient for actual ground contact.
			_air(0,.183,.55,1760,348,.75)
			_air(.128,.157,.75,2760,274,1.)
			_air(.18,.111,.72,261,803,.64)
		&"slam":
			_thump(0,1.2,.73)
			_tone(.008,.62,98,29,.93)
			_air(.02,.76,.07,692,62,1.34)
			_chime(.036,329.63,.36,.87)
			for i in 7:
				_air(.03 * i,.09,.05,1860,420,.58 - .05 * i)
	return _wave(PEAKS[kind])

func _wave(peak:float) -> AudioStreamWAV:
	var count := _signal.size()
	var strongest := .001
	for i in count:
		_signal[i] = tanh(_signal[i]*1.53)*minf(1.,float(count-i)/225.)
		strongest = maxf(strongest,absf(_signal[i]))
	var gain := 32767.*peak/strongest
	var bytes := PackedByteArray()
	bytes.resize(count*4)
	# Different early reflections in each ear preserve a centred direct signal.
	for i in count:
		var v := _signal[i]
		var l := v + (.168*_signal[i-541] if i>=541 else 0.)
		var r := v + (.174*_signal[i-769] if i>=769 else 0.)
		bytes.encode_s16(i*4,roundi(l*gain))
		bytes.encode_s16(i*4+2,roundi(r*gain))
	var audio := AudioStreamWAV.new()
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.mix_rate = RATE
	audio.stereo = true
	audio.data = bytes
	return audio
