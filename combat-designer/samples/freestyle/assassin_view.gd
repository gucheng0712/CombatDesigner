@tool
extends "assassin_model.gd"
## Pose keys target the wrists and ankles. Two-link limbs keep the knee or
## elbow on its intended side of a strike, including the aerial turn.
const Lotus = preload("lotus_pose.gd")
const ACTIONS := [&"knife1",&"knife2",&"knife3",&"stealth",&"substitute",&"swap",
	&"backstab",&"whirl",&"launch",&"kick1",&"kick2",&"kick3",&"grab",&"slam"]
var scrub := false
var _hip: Vector3
var _tilt: Vector3
var _ankles: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _soles: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _hands: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _poles: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _point: Vector3
var _wind: float
var _last: StringName
var _blend: Array[Transform3D] = []
var _fade := 0


func _stance(clock: int, airborne: bool) -> void:
	var breath := .018*sin(clock*.083)
	_hip = Vector3(0,.747+breath,0)
	_poles[0] = Vector3(-.39,.1,-1.)
	_poles[1] = Vector3(.39,.1,-1.)
	_tilt = Vector3(-.21,.29,.035)
	_ankles[0] = Vector3(-.21,.085,-.265)
	_ankles[1] = Vector3(.18,.085,.235)
	_soles[0] = Vector3(0,.19,0)
	_soles[1] = Vector3(0,-.71,0)
	_hands[0] = Vector3(-.26,1.03+breath,-.52)
	_hands[1] = Vector3(.38,.76+breath,.13)
	_point = Vector3(.27,-.32,-1.)
	_wind = 0.
	rig.visible = true
	rig.transform = Transform3D.IDENTITY
	dagger.visible = true
	if airborne:
		_ankles[0] = Vector3(-.18,.40,-.25)
		_ankles[1] = Vector3(.16,.26,.34)
		_soles[1].x = -.83
		_hands[0] = Vector3(-.38,1.24,-.39)
		_hands[1] = Vector3(.50,.97,.28)
		_wind = .63


func pose(action: StringName, frame: int, duration: int, airborne: bool, clock: int, stride: float) -> void:
	if action!=_last:
		_blend.clear()
		if not scrub and _last!=&"" and action!=&"slam":
			# Preserve the outgoing spin when a kick is cancelled into a catch.
			for part: Node3D in rig.get_children(): _blend.append(rig.transform*part.transform)
			_fade = 3
		_last = action
	_stance(clock,airborne)
	var shade := _shade(action,frame)
	rig.visible = shade<1.
	surface.set_shader_parameter("shadow_mix",shade)
	match action:
		&"run", &"dodge":
			_dash(action,frame,stride)
		&"stealth", &"swap":
			_vanish(action,frame)
		&"knife1", &"knife2", &"knife3", &"backstab":
			_cut(action,frame)
		&"substitute":
			# The crossed guard breaks at the end of the actual counter.
			var seal := smoothstep(-2,2,frame)*(1.-smoothstep(11,15,frame))
			var miss := smoothstep(11,16,frame)*(1.-smoothstep(18,29,frame))
			_hip += Vector3(0,-.16*seal-.26*miss,.09*seal-.12*miss)
			_tilt = _tilt.lerp(Vector3(-.13,-.18,.12),seal).lerp(Vector3(-.68,.42,-.2),miss)
			_ankles[1].z += .14*seal
			for i in 2:
				var side := 1. if i else -1.
				var cross := Vector3(-side*.074,1.18-.17*i,-.43)
				_hands[i] = _hands[i].lerp(cross,seal).lerp(Vector3(side*.50,.57,-.28),miss)
			_point = _point.lerp(Vector3.LEFT,seal)
		&"whirl", &"launch":
			_ground_kick(action,frame)
		&"kick1", &"kick2", &"kick3":
			_air_kick(action,frame)
		&"grab", &"slam":
			_lotus(action,frame,duration)
		&"hurt", &"dead":
			var down := action==&"dead"
			var fall := smoothstep(-1,24,frame) if down else 0.
			var stagger := 1.-smoothstep(4,duration,frame) if not down else 1.
			_tilt = Vector3(.49*stagger+1.07*fall,.22*(1.-fall),-.16*stagger)
			_hip = Vector3(0,.74-.50*fall,.12*stagger)
			for i in 2:
				_ankles[i].z -= (.54+.16*i)*fall
				_soles[i].x = 1.15*fall
				_hands[i] = _hands[i].lerp(Vector3(.51 if i else -.51,.12,.26),fall)
		&"victory":
			var salute := sin(PI*clampf(frame/51.,0.,1.))
			_hands[1] = _hands[1].lerp(Vector3(.33,1.29,-.36),salute)
			_point = _point.lerp(Vector3(-.4,1.,0),salute)
	_solve(clock)
	if not _blend.is_empty():
		_fade -= 1
		var mix_weight := smoothstep(0,3,3-_fade)
		var local := rig.transform.affine_inverse()
		for n in _blend.size():
			var part := rig.get_child(n) as Node3D
			part.transform = local * _blend[n].interpolate_with(rig.transform*part.transform,mix_weight)
		if _fade<=0: _blend.clear()
	_animate_decoy()


func _dash(action: StringName, frame: int, stride: float) -> void:
	var run := action==&"run"
	var low := .35 if run else 1.-smoothstep(9,20,frame)
	var phase := stride*TAU if run else lerpf(-1.2,1.6,smoothstep(0,11,frame))
	_hip.y -= .23*low+.047*absf(sin(phase))
	_tilt = Vector3(-.45-.54*low,.16,-.22*low)
	_wind = 1.
	for i in 2:
		var side := 1. if i else -1.
		var step := sin(phase)*side
		var lift := maxf(0.,cos(phase)*side)
		_ankles[i] = Vector3(side*.16,.09+lift*.26,.53*step)
		_soles[i] = Vector3(-1.16*lift,0,0)
		_hands[i] = Vector3(side*.39,.77-.097*low,.14-.21*step+.16*low)
	_point = Vector3(.32,.11,.91)


func _vanish(action: StringName, frame: int) -> void:
	# Enter with the lead foot tucked and brake on the other foot. In a
	# swap the decoy stays solid until the attacker clears the opponent.
	var swap := action == &"swap"
	var u := smoothstep(0,5 if swap else 9,frame)
	var weight := 1.-smoothstep(4 if swap else 10,7 if swap else 20,frame)
	var flight := sin(PI*u)
	_hip += Vector3(.065*flight,-.18-.105*flight,.12-.28*flight)*weight
	_tilt = _tilt.lerp(Vector3(-.65-.56*flight,.71-.92*u,-.33*flight),weight)
	_ankles[0] = _ankles[0].lerp(Vector3(-.21,.09+.26*flight,.37-.87*u),weight)
	_ankles[1] = _ankles[1].lerp(Vector3(.17,.09+.09*flight,-.36+.74*u),weight)
	_soles[1].x = -.85*flight
	_hands[0] = _hands[0].lerp(Vector3(-.38,.50-.34*flight,-.59+.37*u),weight)
	_hands[1] = _hands[1].lerp(Vector3(.38,.65,.41-.30*u),weight)
	_point = _point.lerp(Vector3(.16,.05,.95),weight)
	_wind = weight*(.42+.8*flight)


func _cut(action: StringName, frame: int) -> void:
	var hard := action==&"knife3"
	var stab := action==&"backstab"
	var hit := 9 if hard else (5 if action==&"knife1" else 6)
	var load := smoothstep(-1,hit-3,frame)
	var strike := smoothstep(hit-3,hit,frame)
	var ease := 1.-smoothstep(hit+4,hit+(17 if hard else 14),frame)
	var drive := strike*ease
	var wind := load*(1.-strike)
	# Forward weight transfer. Plant the lead foot before contact, keep
	# the rear foot anchored until the finishing thrust rolls off its toe.
	var plant := smoothstep(0,hit-1,frame)*ease
	_hip += Vector3(-.07*wind,-.14*wind-.085*drive,-(.24 if hard or stab else .14)*drive)
	_ankles[0] += Vector3(0,.115*sin(PI*plant),-.29*plant)
	_ankles[1].z -= .085*drive
	_soles[1].x -= .32*drive
	if stab or hard:
		# Backstab comes in under the ribs and snaps back. The third
		# knife uses the longer low-to-high drive of its swept region.
		var sink := smoothstep(hit,hit+3,frame)
		var draw := smoothstep(hit+3,hit+8,frame)
		var lane := 1.10 if stab else .87
		_tilt = _tilt.lerp(Vector3(-.33,.98,-.17),wind)
		_tilt = _tilt.lerp(Vector3(-.47,-.69,.18 if stab else -.17),drive)
		var chamber := Vector3(.39,1.16 if stab else .57,.23)
		var wrist := Vector3(.038,lane-.05+.13*sink,-.74-.13*sink)
		_hands[1] = _hands[1].lerp(chamber,wind).lerp(wrist,drive*(1.-.78*draw))
		_hands[0] = _hands[0].lerp(Vector3(-.31,1.31,-.58) if stab else Vector3(-.54,.84,.28),drive)
		_point = _point.lerp(Vector3(0,.08 if stab else .21,-1.),load*ease)
	else:
		# Knife one and two sweep through opposite sides of the same arc.
		# A buffered link starts on the side where the previous cut ended.
		var right := action==&"knife1"
		var side := 1. if right else -1.
		var cut := smoothstep(hit-4,hit+4,frame)
		var angle := side*lerpf(1.30,-1.30,cut)
		var axis := Vector3(sin(angle),angle*.16 if right else angle*.31,-cos(angle))
		_tilt.y = lerpf(_tilt.y,.71*angle-.37,load*ease)
		_tilt.z = .17*angle*load*ease
		_tilt.x -= .18*drive
		_hands[1] = _hands[1].lerp(Vector3(.07,.96,-.21)+axis*.56,load*ease)
		_hands[0] = _hands[0].lerp(Vector3(-.33,.98,.11-.24*angle),load*ease)
		_point = _point.lerp(axis,load*ease)
	_wind = drive
	for i in 2:
		var socket := _hip + _leg_socket(i)
		_ankles[i] = socket + (_ankles[i]-socket).limit_length(.796)


func _ground_kick(action: StringName, frame: int) -> void:
	if action==&"whirl":
		var crouch := smoothstep(0,5,frame)*(1.-smoothstep(16,31,frame))
		# Wind away first, cross forward on frame 9 and finish facing forward.
		var spin := -1.95*smoothstep(-1,4,frame)+TAU*smoothstep(4,16.5,frame)
		spin += 1.95*smoothstep(16,27,frame)
		var reach := smoothstep(4,8,frame)*(1.-smoothstep(15,22,frame))
		rig.rotation.y = spin
		_hip = _hip.lerp(Vector3(0,.36,-.205),crouch)
		_tilt = _tilt.lerp(Vector3(.94,.21,.58),crouch)
		_poles[0] = Vector3(-.83,.09,-.88)
		_ankles[0] = _ankles[0].lerp(Vector3(-.08,.09,.09),crouch)
		_ankles[1] = _ankles[1].lerp(Vector3(.08,.26,-.99),reach)
		_soles[0].y -= spin*crouch
		# Pivot over the supporting boot instead of tracing a circle with it.
		var pivot := Vector3(-.08,0,.09)
		rig.position = pivot-rig.basis*pivot
		_soles[1] = Vector3(0,0,1.35*reach)
		_hands[0] = _hands[0].lerp(Vector3(-.68,.088,.13),crouch)
		_hands[1] = _hands[1].lerp(Vector3(.08,.85,.59),crouch)
		_point = Vector3(.38,.31,.91)
		_wind = crouch
		return
	var bend := smoothstep(0,4,frame)*(1.-smoothstep(4,8,frame))
	var lift := smoothstep(3,9,frame)*(1.-smoothstep(12,23,frame))
	var foot := smoothstep(3,8,frame)*(1.-smoothstep(13,22,frame))
	# Set the kicking foot down under the hips, storing the rise for either
	# chase. Ease out of the low stance if the player lets the window pass.
	var coil := smoothstep(15,24,frame)*(1.-smoothstep(29,39,frame))
	_hip += Vector3(0,-.26*bend+.058*lift,-.21*lift)
	_tilt = _tilt.lerp(Vector3(-.77,.65,.28),bend).lerp(Vector3(.76,-.34,-.31),lift)
	_ankles[1] = _ankles[1].lerp(Vector3(.11,.085,.017),lift)
	_ankles[0] = _ankles[0].lerp(Vector3(-.05,.94,-.93),foot)
	var peak := smoothstep(8,12,frame)*(1.-smoothstep(13,19,frame))
	_ankles[0] += Vector3(0,.59,.40)*peak
	_hip += Vector3(0,-.21,.065)*coil
	_tilt = _tilt.lerp(Vector3(-.69,.68,.22),coil)
	var socket := _hip + _leg_socket(0)
	_ankles[0] = socket + (_ankles[0]-socket).limit_length(.796)
	_soles[0].x = 1.36*lift
	_hands[0] = _hands[0].lerp(Vector3(-.55,.91,.45),lift)
	_hands[1] = _hands[1].lerp(Vector3(.41,1.32,.06),lift)
	_point = _point.lerp(Vector3(.27,.38,.86),lift)
	_hands[0] = _hands[0].lerp(Vector3(-.35,.84,-.62),coil)
	_hands[1] = _hands[1].lerp(Vector3(.54,.72,.52),coil)
	_point = _point.lerp(Vector3(.16,.19,.96),coil)
	_wind = lift+.54*coil


# Fade on approach and while the two bodies overlap, leaving the boot
# fully solid at contact and the whole pose visible beyond the target.
func _shade(action: StringName, frame: int) -> float:
	var hit: int
	match action:
		&"swap":return 1.-smoothstep(2,5,frame)
		&"kick1": hit = 7
		&"kick2": hit = 4
		&"kick3": hit = 5
		_: return 0.
	var age := frame-hit
	# Show the bent knee before the last upward kick. The two fully
	# concealed crossing frames still separate its hit and exit poses.
	if age <= 0:
		if action == &"kick3":return 1.-smoothstep(0,3,frame)
		return 1.-smoothstep(-4,0,age)
	return 1.-smoothstep(2,4,age)


func _air_kick(action: StringName, frame: int) -> void:
	# Each strike uses a different plane. Targets below are hip-relative,
	# so the whole silhouette can travel without pulling a limb off its joint.
	match action:
		&"kick1": _chase(frame)
		&"kick2": _wheel(frame)
		&"kick3": _rise(frame)
	for i in 2:
		var socket := _leg_socket(i)
		_ankles[i] = _hip + socket + (_ankles[i]-socket).limit_length(.796)
		_hands[i] += _hip
	_wind = 1.


# Extend *through* the hit. Only tuck the leading leg on the far side,
# when the body starts to face back towards the airborne target.
func _chase(f: int) -> void:
	var spring := smoothstep(0,4,f)
	var drive := smoothstep(4,7,f)
	var fold := smoothstep(11,16,f)
	var hold := drive*(1.-fold)
	_hip = Vector3(.05*hold,.71+.10*spring-.055*fold,.14*(1.-spring)-.03*hold)
	_tilt = Vector3(-.68,.85,.21).lerp(Vector3(1.30,.36,.18),drive).lerp(Vector3(.23,-.74,-.31),fold)
	_poles[1] = Vector3(.32,.82,-.85)
	_ankles[1] = Vector3(.19,-.57,.16).lerp(Vector3(.24,-.06,-.24),spring)
	_ankles[1] = _ankles[1].lerp(Vector3(.055,.22,-.795),drive).lerp(Vector3(.38,-.31,.15),fold)
	_ankles[0] = Vector3(-.26,-.61,.46).lerp(Vector3(-.29,-.47,.13),drive).lerp(Vector3(-.23,-.12,-.29),fold)
	_soles[1] = Vector3(-.83+1.17*hold,.19,.83*hold)
	_soles[0] = Vector3(-1.22+.83*fold,-.32,-.29)
	_hands[0] = Vector3(-.36,.43,-.44).lerp(Vector3(-.43,.33,-.13),hold)
	_hands[1] = Vector3(.51,.03,.48).lerp(Vector3(.38,.04,.86),hold)
	_point = Vector3(.26,.15,.96)


func _wheel(f: int) -> void:
	var open := smoothstep(1,4,f)
	var fold := smoothstep(8,13,f)
	var strike := open*(1.-fold)
	# Throw the left leg across the line of travel and roll onto the side.
	# The match already turns the actor around at each end of the pass.
	_hip = Vector3(0,.78+.08*strike,-.015*strike)
	_tilt = Vector3(.21,-.98,-.32).lerp(Vector3(.57,-1.24,-1.31),open).lerp(Vector3(-.55,.36,.19),fold)
	_ankles[0] = Vector3(-.26,-.21,-.32).lerp(Vector3(-.05,.108,-.81),open).lerp(Vector3(-.29,-.22,.48),fold)
	_ankles[0].x -= .44*smoothstep(0,1,f)*(1.-open)
	_poles[0] = Vector3(-.93,.32,-.61)
	_ankles[1] = Vector3(.36,-.34,.19).lerp(Vector3(.40,-.31,-.32),open).lerp(Vector3(.14,-.56,-.19),fold)
	_soles[0] = Vector3(.06,-.13,1.47*strike)
	_soles[1] = Vector3(-.96,-.33,-.45)
	_hands[0] = Vector3(-.44,.49,-.17).lerp(Vector3(-.61,.28,.68),strike)
	_hands[1] = Vector3(.43,.24,.47).lerp(Vector3(.55,-.36,.54),strike)
	_point = Vector3(.14,-.22,.92)


func _rise(f: int) -> void:
	var extend := smoothstep(2,5,f)
	var fold := smoothstep(7,11,f)
	var strike := extend*(1.-fold)
	# Tuck under the target, straighten the right leg upside down and let
	# the remaining half-turn catch the body up to the boot before grab.
	var turn := PI*(smoothstep(-1,6,f)+smoothstep(7,12,f))
	_hip = Vector3(.025,.73+.33*strike,-.14*strike)
	var roll := Basis(Vector3.RIGHT,turn)
	rig.transform = Transform3D(roll,_hip-roll*_hip)
	_tilt = Vector3(-.48,.34,.21).lerp(Vector3(-.18,.08,.10),extend).lerp(Vector3(-.38,.22,.24),fold)
	_ankles[1] = Vector3(.24,-.20,-.28).lerp(Vector3(.10,-.78,.18),extend).lerp(Vector3(.24,-.42,-.13),fold)
	_ankles[0] = Vector3(-.29,-.29,.39).lerp(Vector3(-.30,-.37,-.35),extend).lerp(Vector3(-.21,-.21,.36),fold)
	_soles[1] = Vector3(-.72-.96*strike,0,.09)
	_soles[0] = Vector3(-1.09,.19,-.32)
	_hands[0] = Vector3(-.46,.19,-.41).lerp(Vector3(-.64,.67,-.24),strike)
	_hands[1] = Vector3(.45,.12,.34).lerp(Vector3(.69,.39,.08),strike).lerp(Vector3(.34,.29,-.38),fold)
	_point = Vector3(.57,.12,.73)
	dagger.visible = f<2 or f>10


func _lotus(action: StringName, frame: int, duration: int) -> void:
	var slam := action==&"slam"
	var close := 1. if slam else smoothstep(-1,duration-1,frame)
	var age := frame - Lotus.IMPACT
	var release := smoothstep(0,Lotus.RELEASE,age) if slam else 0.
	var settle := 1.-smoothstep(Lotus.IMPACT+Lotus.RELEASE,duration-1,frame) if slam else 1.
	var grip := close*(1.-release)
	var crouch := release*settle
	var flare := smoothstep(1,Lotus.IMPACT-2,frame) if slam else 0.
	dagger.visible = close<.4 or release>.85
	if slam: rig.transform = Lotus.turn(frame,false)
	# Sink under the belt before rolling; the helmet must lead the hood.
	_hip = _hip.lerp(Vector3(0,.49-.19*flare,-.132-.054*flare),grip)
	_hip += Vector3(0,-.31,.17)*crouch
	_tilt = _tilt.lerp(Vector3(.224+.18*flare,0,.068),grip).lerp(Vector3(-.62,.22,.23),crouch)
	for i in 2:
		var side := 1. if i else -1.
		var ankle := Vector3(side*.20,.31,.34-.24*i)
		ankle = ankle.lerp(Vector3(side*.41,.105+.26*i,.48-.14*i),flare)
		_ankles[i] = _ankles[i].lerp(ankle,grip)
		_soles[i] = _soles[i].lerp(Vector3(-.85,-.37*side,.25*side),grip)
		_hands[i] = _hands[i].lerp(Lotus.BELT+Vector3(side*.316,0,.071),grip)
		_hands[i] = _hands[i].lerp(Vector3(side*.44,.105+.27*i,-.56+.74*i),crouch)
	_point = _point.lerp(Vector3(.66,.13,.73),settle)
	_wind = settle - 1.32*flare*grip


func _frame(axis: Vector3) -> Basis:
	var up := axis.normalized()
	var cross := Vector3.BACK if absf(up.z)<.95 else Vector3.UP
	var right := up.cross(cross).normalized()
	return Basis(right,up,right.cross(up))


func _span(part: Node3D, start: Vector3, end: Vector3) -> void:
	var delta := end-start
	var axes := _frame(delta)
	axes.y *= delta.length()
	part.transform = Transform3D(axes,start)


func _joint(start: Vector3, end: Vector3, pole: Vector3, length: float) -> Vector3:
	var axis := end-start
	var bend := sqrt(maxf(0.,length*length-axis.length_squared()*.25))
	return (start+end)*.5 + pole.slide(axis.normalized()).normalized()*bend


func _leg_socket(i: int) -> Vector3:
	return Vector3(.125 if i else -.125,0,0).rotated(Vector3.UP,_tilt.y*.39)


func _solve(clock: int) -> void:
	torso.transform = Transform3D(Basis.from_euler(_tilt),_hip)
	hood.position = torso.transform * Vector3(0,.682,-.018)
	hood.rotation = _tilt*Vector3(.49,.38,.81)
	for i in 2:
		var side := 1. if i else -1.
		var socket := _hip + _leg_socket(i)
		var ankle := _ankles[i]
		var knee := _joint(socket,ankle,_poles[i],.401)
		_span(thighs[i],socket,knee)
		_span(shins[i],knee,ankle)
		boots[i].transform = Transform3D(Basis.from_euler(_soles[i]),ankle)
		var shoulder := torso.transform * Vector3(side*.232,.33,0)
		var wrist := shoulder + (_hands[i]-shoulder).limit_length(.691)
		var elbow := _joint(shoulder,wrist,Vector3(.87*side,-.61,.69),.347)
		_span(arms[i],shoulder,elbow)
		_span(sleeves[i],elbow,wrist)
		gloves[i].position = wrist
		var start := torso.transform * Vector3(side*.062,.432,.24)
		for j in 3:
			var wave := sin(clock*.20-j*.83+i)
			var axis := Vector3(.27*side+.14*wave,.22-.43*j+.68*_wind+.19*wave,1.)
			var end := start+axis.normalized()*(.28 if i else .351)
			_span(ribbons[i*3+j],start,end)
			start = end
	dagger.transform = Transform3D(_frame(_point),gloves[1].position)
