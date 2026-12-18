extends Node
## Pitched glass partials over the courtyard foley. Generated once per key.
const NOTES := {&"fire":523.25,&"water":659.26,&"earth":392.,&"wind":783.99,
	&"weave":261.63,&"infuse":329.63,&"perfect":880.,&"finish":196.}
# Courtyard foley, playback pitch, trim in dB, and the resonance of the pole.
# A point recoils quickly. The shaft rings higher on the way up, lower on
# the way down. Sweep contacts leave space for the passing blade.
const CONTACTS := {
	&"sky_chase":[&"pierce",1.28,-7.,&"lift"], &"sky_arc":[&"hit2",1.32,-7.,&"slice"],
	&"sky_spin":[&"whirl",1.14,-5.,&"lift"], &"sky_sting":[&"pierce",.96,-5.,&"punch"],
	&"vault":[&"launch",.91,-6.,&"lift"], &"meteor":[&"hit_heavy",.76,-4.,&"drop"],
	&"point":[&"hit2",1.34,-9.,&"tap"], &"pierce":[&"pierce",1.13,-6.,&"tap"],
	&"flow":[&"pierce",1.24,-6.,&"tap"], &"flare":[&"pierce",.86,-5.,&"punch"],
	&"arc":[&"hit",1.15,-7.,&"slice"], &"reel":[&"hit2",1.22,-7.,&"slice"],
	&"tide":[&"hit",.98,-7.,&"slice"], &"gale":[&"hit",.91,-6.,&"slice"],
	&"weight":[&"hit_heavy",1.14,-6.,&"drop"], &"stone":[&"hit_heavy",.96,-5.,&"drop"],
	&"breaker":[&"hit_heavy",.84,-5.,&"drop"], &"whorl":[&"whirl",1.07,-6.,&"slice"],
	&"riposte":[&"riposte",1.08,-6.,&"lift"],
}
# Frequency of the steel tip, glide in Hz/s, impact body, metal, decay.
const RING := {
	&"tap":[1710.,-700.,.48,.6,46.], &"slice":[970.,-1740.,.47,.45,27.],
	&"punch":[1280.,-2950.,1.45,.59,20.], &"drop":[492.,-1590.,1.5,.55,18.],
	&"lift":[743.,2180.,1.25,.58,19.],
}
static var bank: Dictionary={}
var voices: Array[AudioStreamPlayer]=[]
var serial:=0

func _ready() -> void:
	if DisplayServer.get_name()=="headless":return
	# Generate the layered crackle during setup, never on a contact frame.
	if not bank.has(&"ice"):
		bank[&"ice"]=_frost(false)
		bank[&"shatter"]=_frost(true)
		for key: StringName in RING:bank[key]=_resonance(RING[key])
	for i in 10:
		var channel:=AudioStreamPlayer.new()
		add_child(channel)
		voices.append(channel)

func _glass(note: StringName) -> AudioStreamWAV:
	var rate:=24000
	var rich:=note in [&"finish",&"weave",&"infuse"]
	var samples:=rate if rich else 16320
	var data:=PackedByteArray()
	data.resize(samples*2)
	for i in samples:
		var t:=i/float(rate)
		var phase: float=TAU*NOTES[note]*t
		var transient:=exp(-t*25.)
		var ring:=.6*sin(phase+1.15*transient*sin(2.03*phase))
		ring+=.42*sin(2.007*phase)+.24*sin(3.973*phase)*exp(-6.*t)
		ring+=.19*sin(5.37*phase)*transient+.18*sin(1.496*phase)
		ring+=.25*sin(phase*.995+sin(t*17.)*.22)
		if rich:
			ring+=.42*sin(phase*.5)+.29*sin(phase*2.51)
			ring+=.17*sin(phase*3.02+.68*sin(7.*t))
		var air:=minf(t*185.,1.)*exp(-t*(4.4 if rich else 7.))*minf((samples-i)*.004,1.)
		data.encode_s16(i*2,roundi(3100.*ring*air))
	var clip:=AudioStreamWAV.new()
	clip.mix_rate=rate
	clip.format=AudioStreamWAV.FORMAT_16_BITS
	clip.data=data
	return clip

func _frost(shatter: bool) -> AudioStreamWAV:
	# A rising series of brittle clicks when freezing, a wider scatter
	# after the spear breaks the shell. Leave room for the physical hit.
	var rng:=RandomNumberGenerator.new()
	rng.seed=5921 if shatter else 3843
	var rate:=24000
	var mix:=PackedFloat32Array()
	mix.resize(rate/2)
	for i in (21 if shatter else 12):
		var delay:=0. if i==0 else .29*pow(rng.randf(),1.69)
		var pitch:=rng.randf_range(1060,3370) if shatter else 760.+delay*6900.+rng.randf_range(-150,150)
		var gain: float=(1. if i==0 else rng.randf_range(.25,.57))*exp(-delay*4.)
		var offset:=roundi(delay*rate)
		for j in 3100:
			var t:=j/float(rate)
			var phase:=TAU*pitch*t
			var chip: float=sin(phase)+.46*sin(2.41*phase)
			var snap: float=rng.randf_range(-1,1)*exp(-t*126.)
			var envelope:=gain*minf(t*1350.,1.)*minf((3100-j)*.01,1.)
			mix[offset+j]+=envelope*(chip*.38*exp(-t*32.)+snap)
	var data:=PackedByteArray()
	data.resize(mix.size()*2)
	for i in mix.size():data.encode_s16(i*2,roundi(5300.*tanh(mix[i])))
	var clip:=AudioStreamWAV.new()
	clip.mix_rate=rate
	clip.format=AudioStreamWAV.FORMAT_16_BITS
	clip.data=data
	return clip

func _resonance(tuning: Array) -> AudioStreamWAV:
	var rate:=24000
	var samples:=5280
	var rng:=RandomNumberGenerator.new()
	rng.seed=5918
	var data:=PackedByteArray()
	data.resize(samples*2)
	var last:=0.
	for i in samples:
		var t:=i/float(rate)
		var phase: float=TAU*t*(tuning[0]+.5*tuning[1]*t)
		var blade: float=(sin(phase)+.33*sin(2.68*phase))*exp(-t*tuning[4])
		var shaft:=sin(TAU*(68.*t+2.62*(1.-exp(-64.*t))))*exp(-22.*t)
		# The leading crack is synchronous even when the recorded swish
		# peaks several frames later, particularly on the sidestep.
		var noise:=rng.randf_range(-1.,1.)
		var crack:=(noise-last)*exp(-t*105.)
		last=noise
		var wave: float=shaft*tuning[2]+blade*tuning[3]+.79*crack
		var edge:=minf(t*1800.,1.)*minf((samples-i)*.005,1.)
		data.encode_s16(i*2,roundi(6500.*tanh(wave)*edge))
	var clip:=AudioStreamWAV.new()
	clip.mix_rate=rate
	clip.format=AudioStreamWAV.FORMAT_16_BITS
	clip.data=data
	return clip

func contact(action: StringName,sounds) -> void:
	if voices.is_empty():return
	var profile: Array=CONTACTS[action]
	# Run the existing sample and its pole overtone once per confirmed
	# strike. These players are independent of the shared guard/foley pool.
	_trigger(sounds._synth(profile[0]),profile[1],profile[2])
	_trigger(bank[profile[3]],profile[1],0.)

func play(note: StringName, pitch:=1.) -> void:
	if voices.is_empty():return
	if not bank.has(note):
		if not NOTES.has(note):return
		bank[note]=_glass(note)
	_trigger(bank[note],pitch,0.)

func _trigger(clip: AudioStreamWAV,pitch: float,gain: float) -> void:
	var voice:=voices[serial%voices.size()]
	serial+=1
	voice.stream=clip
	voice.volume_db=gain
	voice.pitch_scale=pitch
	voice.play()
