@tool
extends "storm_fx.gd"
## Short, world-space accents for the freestyle combo. Origins are contact points.
const Strikes = preload("strikes.gd")
const Lotus = preload("lotus_pose.gd")
const ROSE := Color(0,0,1)
const ICE := Color(0,1,1)
const SILK := 12
const DUST := 13
const CHIP := 14
const SHADOW := 15
const STREAK := 16
const FLOW_LIVES := {&"rebound": 20, &"step": 13, &"plunge": 26, &"climb": 18, &"parry": 17,
	&"deflect":14, &"drive":13, &"wall":18, &"danger":18, &"finish":16, &"wound":10, &"swipe":6,
	&"guard":9, &"veil":7, &"knife":7, &"backstab":12, &"whirl":16, &"launch":13,
	&"kick1":8, &"kick2":10, &"kick3":12, &"vortex":1, &"slam":30, &"shadow":10, &"wake_kick":7, &"turn_kick":6}
var _kick_execution := -1
var _last_kick := Vector3.INF


func reset() -> void:
	super.reset()
	_kick_execution = -1
	_last_kick = Vector3.INF


func sample_kick(execution: int, point: Vector3) -> void:
	sample_blade(execution, point)
	_kick_execution = execution


static func clash_track(definition: CDBehaviorDef) -> CDBehaviorTrack:
	for item in definition.tracks:
		var track := item as CDBehaviorTrack
		if track and track.kind == &"effect" and track.signal_key() == &"guard":
			return track
	return null


func clash(at: Vector3, forward: Vector3, perfect: bool, track: CDBehaviorTrack, age := 0) -> void:
	var kind := &"parry" if perfect else &"guard"
	var life := track.anchor_hold_frames if track and track.anchor_hold_frames >= 0 else _effect_lifetime(kind)
	if age >= life: return
	var spark := cast(kind,at,forward)
	spark.life = life
	spark.age = age


# A single step of wind follows the inverted victim. An interrupted throw
# cannot leave a detached vortex, and only confirmed touchdown casts slam.
func lotus_spin(frame: int, feet: Vector3, forward: Vector3) -> void:
	if frame >= Lotus.INVERT and frame < Lotus.IMPACT:
		cast(&"vortex", feet, forward, frame)


# Wind and footwork follow the caster. Impact accents have a separate entry
# point so a missed kick, a rejected grab or an interrupted fall stays quiet.
func assassin_move(action: StringName, frame: int, p: Vector3, forward: Vector3, sounds: Strikes) -> void:
	if frame == 0:
		match action:
			&"kick2", &"kick3":
				cast(&"turn_kick", p + UP*.84, forward)
			&"stealth", &"grab":
				sounds.play(&"veil")
			&"swap":
				sounds.play(&"swap")
			&"dodge":
				cast(&"slip", p, forward)
				sounds.play(&"slip")
	if (action == &"knife1" and frame == 3) or (action == &"knife2" and frame == 4) or (action == &"knife3" and frame == 7):
		sounds.play(&"flick")
	# Sample actual world travel. Facing may already be reversed on exit.
	# A stopped pose, interruption or change of action cannot paint a shortcut.
	if action in [&"kick1",&"kick2",&"kick3"]:
		if frame>0 and _last_kick.is_finite() and p.distance_squared_to(_last_kick)>.0025:
			var wake := cast(&"wake_kick",(_last_kick + p)*.5 + UP*.82,forward,
					1 if action==&"kick1" else (2 if action==&"kick2" else 3))
			wake.force = p - _last_kick
		_last_kick = p
	else:
		_last_kick = Vector3.INF
	if action == &"kick1" and frame <= 6 and frame % 2 == 0:
		cast(&"shadow", p + UP * .73, forward, frame)
	if action == &"stealth" and frame < 10 and frame % 2 == 0:
		cast(&"veil", p, forward)


func assassin_hit(action: StringName, point: Vector3, forward: Vector3, feet: Vector3, first: bool, sounds: Strikes) -> void:
	var kind := &"knife" if action in [&"knife1", &"knife2", &"knife3"] else action
	if first:
		var accent := kind
		if action == &"knife2":
			accent = &"knife2"
		elif action == &"knife3":
			accent = &"thrust"
		sounds.play(accent)
	var style := {&"knife1":1, &"knife2":2, &"knife3":3}.get(action,0) as int
	cast(kind, feet if kind == &"slam" else point, forward, style)


func _effect_lifetime(kind: StringName) -> int:
	if FLOW_LIVES.has(kind):
		return FLOW_LIVES[kind]
	return super._effect_lifetime(kind)


func _draw_extra(e: Effect, t: float) -> void:
	match e.kind:
		&"turn_kick":
			var side := _right * signf(e.facing.dot(_right))
			var center := e.pos - _eye*.33
			var fade := 1.-smoothstep(.08,1.,t)
			_billboard(center,_right*(.85+.36*t),_top*.68,SHADOW,.98*fade)
			_billboard(center-side*.16,_top*(.52+.34*t),_right*.46,SHADOW,.96*fade)
		&"wake_kick":
			var travel := e.force.slide(_eye)
			var axis := travel.normalized()
			var width := .22 + .15*smoothstep(.05,.45,travel.length())
			var center := e.pos - _eye*.56
			var fade := smoothstep(.02,.28,e.force.length()) * (1.-smoothstep(.1,1.,t))
			var normal := axis.cross(_eye)
			_billboard(center,axis*(.44+.55*travel.length()),
					normal*width*(1.+.34*t),STREAK,.82*fade)
			# A narrow edge along the actual passage, behind the feet. Fade
			# before the return pass so its direction is unambiguous.
			_tint = ROSE if e.variant == 2 else ICE
			var edge := center + normal * width * .59
			_beam(edge-travel*.76,edge+travel*.60,.047,fade*(1.-t)*.85)
		&"shadow":
			var axis := (UP * (1.32 - e.variant * .19) + .54 * e.facing).normalized()
			var across := axis.cross(_eye).normalized()
			var center := e.pos - _eye * .18 + axis * (.17 + .32 * t)
			var fade := 1. - smoothstep(.10,.96,t)
			_billboard(center,axis*(.83+.35*t),across*(.65+.12*t),SHADOW,.94*fade)
			_billboard(center + across * (.17*sin(e.seed_angle)+.22*t),axis*.88,across*.32,SHADOW,.85*fade)
			if e.variant == 0:
				_billboard(center+_eye*.63,axis*.97,across*.83,SHADOW,.8*fade)
		&"vortex":
			_vortex(e)
		&"veil":
			_tint = ROSE
			var tip := e.pos + UP * (.42 + .17 * sin(e.seed_angle))
			_beam(tip - e.facing * .65, tip + e.facing * .23, .095, .9 * (1. - t))
		&"kick1", &"kick2", &"kick3":
			_kick_hit(e, t)
		&"knife", &"backstab", &"whirl", &"launch":
			_assassin_strike(e, t)
		&"slam":
			_lotus(e, t)
		&"swipe":
			_beam(e.pos-e.facing*.44,e.pos+e.facing*.42,.22,1.-t)
			_glint(e.pos,.31,1.-t,.17)
		&"danger":
			var radius := e.variant * .1 * (.32 + .68*smoothstep(0,.68,t))
			var center := e.pos + UP*.11
			_arc(center, _right*radius, _right.cross(UP)*radius, 0., TAU, .24, 1.-t)
			_spray(e,center,t,radius,.57,9)
		&"finish":
			# Cross flash only on confirmed damage, never on a whiff.
			var span := (.16 + 1.24*smoothstep(.04,.45,t)) * (1. if e.variant == 0 else .6)
			var flash := .91*(1.-smoothstep(.2,.78,t))
			for side: float in [-1.,1.]:
				var slash := (_right + _top*side*.54) * span
				_beam(e.pos-slash,e.pos+slash,.095,flash)
			_glint(e.pos+_eye*.24,.66,flash,.5)
			if e.variant == 0:_spray(e,e.pos,t,1.52,.67,8)
		&"rebound": _rebound(e, t)
		&"step": _footstep(e, t)
		&"plunge": _plunge(e, t)
		&"climb": _climb(e, t)
		&"parry": _parry(e, t)
		&"guard":
			# Both fighters overlap at the pier. Depth bias along the sight
			# line keeps the clash visible without shifting its screen point.
			_tint.r = 1.
			var p := e.pos+_eye*.84
			var alpha := 1.-smoothstep(.15,.94,t)
			var radius := .39+.19*smoothstep(0.,.7,t)
			# The compact guard bows back towards the braced wrist.
			var outward := _right if e.facing.dot(_right) >= 0. else -_right
			_arc(p-outward*.24,outward*.33,_top*radius,-1.5,1.5,.145,alpha)
			_glint(p,.34,alpha,.26)
			for i in 5:
				var v := outward*(.24+.10*i) + _top*(.41-.17*i)
				var end := p + v*t - _top*.60*t*t
				_beam(end-(v-_top*1.2*t)*.17,end,.046,alpha)
		&"deflect":
			var side := e.facing.cross(UP)
			var end := smoothstep(.06,.66,t)
			_arc(e.pos+UP*1.08,e.facing*1.06,side*1.33+UP*.48,
					-.48+1.71*smoothstep(.34,1.,t),-.38+1.85*end,.15,sin(PI*t))
		&"drive":
			for i in 5:
				var offset := e.facing.cross(UP)*(.19*(i-2))+UP*(.25*cos(4.*i))
				var a := e.pos+offset+e.facing*(t*1.94-.42)
				_beam(a,a+e.facing*(1.35-.11*absf(i-2)),.092,1.-t)
		&"wall":
			var side := e.facing.cross(UP)
			var p := e.pos+e.facing*.055
			var r := .24+.72*smoothstep(0,.83,t)
			_arc(p,side*r,UP*r,0,TAU,.145,1.-t)
			_glint(p+_eye*.2,.76,1.-smoothstep(.1,.52,t),.85)
			_spray(e,p,t,1.08,.72,11)


func _blade_ribbon() -> void:
	if _swing != _kick_execution:
		super._blade_ribbon()
		return
	# Reuse the weapon sampler's execution boundary and Hit Stop. As the
	# foot retracts the trail shortens from the tail, keeping its tip pinned.
	var n := _blade.size()
	var curve := _blade.duplicate()
	for i in range(1, n - 1):
		curve[i] = .68 * _blade[i] + .16 * (_blade[i - 1] + _blade[i + 1])
	var path := PackedVector3Array()
	for i in range(_fade, n - 1):
		var a := curve[maxi(0, i - 1)]
		var b := curve[i]
		var c := curve[i + 1]
		var d := curve[mini(n - 1, i + 2)]
		for j in 4:
			path.append(b.cubic_interpolate(c, a, d, j * .25))
	if path.is_empty(): return
	path.append(_blade[-1])
	_tint = ICE
	var fade := 1. - smoothstep(0., 5., _fade)
	_silk(path, .31, .82 * fade, SHADOW)
	_silk(path, .165, fade)
	_glint(_blade[-1] + _eye * .068, .21, .74 * fade, .35)


# Camera-facing edges stay narrow at grazing angles. Preserve the edge
# orientation through a turn to avoid a bow tie in the projected ribbon.
func _silk(path: PackedVector3Array, width: float, opacity: float, brush := SILK) -> void:
	var count := path.size() - 1
	var edge := Vector3.ZERO
	for i in count + 1:
		var tangent := path[mini(i + 1, count)] - path[maxi(i - 1, 0)]
		var normal := tangent.normalized().cross(_eye)
		var projection := normal.length()
		normal *= width / maxf(.50, projection)
		if normal.dot(edge) < 0.: normal = -normal
		if i > 0:
			_brush(brush, opacity * smoothstep(.04, .34, projection))
			_panel(path[i - 1] - edge, path[i] - normal, path[i] + normal, path[i - 1] + edge,
					float(i - 1) / count, float(i) / count)
		edge = normal


# Two offset wakes follow the same yaw as the paired pose. Their narrow
# heads descend first, leaving longer, wider tails as the fall accelerates.
func _vortex(e: Effect) -> void:
	var sweep := Lotus.spin(e.variant)
	var fall := inverse_lerp(Lotus.INVERT, Lotus.IMPACT, e.variant)
	var open := smoothstep(Lotus.INVERT - 1, Lotus.INVERT + 3, e.variant)
	for i in 2:
		_tint = ICE if i == 0 else ROSE
		var path := PackedVector3Array()
		var length := (3.18 + 2.42 * fall - i * .78) * open
		for j in 49:
			var tail := 1. - j / 48.
			var angle := sweep + PI * i - length * tail
			var radial := e.facing.rotated(UP, angle)
			var radius := .86 + .43 * tail + .055 * i
			var height := .29 + i * .27 + (1.13 + 1.21 * fall) * tail * open
			path.append(e.pos + radial * radius + UP * height)
		_silk(path, .145 if i == 0 else .09, open * (.88 - .16 * i))


# The toe supplies the arc. Only add the brief contact fan here.
func _kick_hit(e: Effect, t: float) -> void:
	var p := e.pos + _eye * .54
	var direction := e.facing
	if e.kind == &"kick2": direction += e.facing.cross(UP) * 1.3
	if e.kind == &"kick3": direction += UP * 2.2
	var angle := atan2(direction.dot(_top), direction.dot(_right))
	var reach := .72 if e.kind == &"kick1" else (.88 if e.kind == &"kick2" else 1.07)
	var flash := 1. - smoothstep(.13, .85, t)
	_tint = ICE
	_glint(p, .46, 1. - smoothstep(1., 5., e.age), angle + .38)
	for i in range(-2, 3):
		_tint = ROSE if absi(i) == 1 else ICE
		var ray := _right.rotated(_eye, angle + .48 * i)
		var tip := ray * reach * (.42 + .65 * smoothstep(0., .54, t)) * (1. - .17 * absi(i))
		_beam(p + tip * t, p + tip, .062 if i else .115, flash)


func _assassin_strike(e: Effect, t: float) -> void:
	var p := e.pos + _eye * .54
	var side := e.facing.cross(UP)
	var flash := 1. - smoothstep(.13, .85, t)
	var open := smoothstep(0., .54, t)
	_tint = ICE
	_glint(p, .39 + .21 * open, flash, .38)
	match e.kind:
		&"knife":
			# Two opposing short cuts, then a driving thrust.
			var axis := (e.facing + UP*.2).normalized()
			if e.variant != 3:
				axis = (_right + _top*(.48 if e.variant == 1 else -.48)).normalized()
			var size := .83 if e.variant == 3 else .5
			_beam(p-axis*size*(1.-open),p+axis*size*(.58+open),.095,flash)
			_tint = ROSE
			_impact(e, t)
		&"backstab":
			var axis := (e.facing + UP * .18).normalized()
			# A single point through the shoulder, with two short barbs.
			var tip := p + axis * (.46 + .91 * open)
			_beam(p - axis * .64,tip,.16,flash)
			for sign_y: float in [-1.,1.]:
				_beam(tip-axis*.46+_top*.105*sign_y,tip,.053,flash)
			_tint = ROSE
			_glint(p,.48*(1.-t),flash,.22)
		&"whirl":
			# Both low ribbons follow the ankle sweep, below the torso.
			var pivot := p - e.facing * .79 - UP*.29
			var span := 3.55
			var a := -.83 + t * span
			var b := .71 + open * span
			var across := side * 1.15 + UP * .13
			_arc(pivot, e.facing, across, a, b, .24, flash)
			_tint = ROSE
			_arc(pivot, e.facing * 1.14, across * 1.16, a + .18, b, .086, flash)
		&"launch":
			var pivot := p - e.facing * .69
			var a := -1.3 + t * 1.75
			var b := .41 + open * .99
			var lift := UP * 1.62 + side * .32
			_arc(pivot, e.facing * .83, lift, a, b, .24, flash)
			_tint = ROSE
			_arc(pivot, e.facing, lift, a + .12, b, .14, flash)
			_spray(e, e.pos, t, .62, .86, 5)


# The flash and leading edge clear the centre within Hit Stop. Dust rolls
# behind the rim, then the last fragments fall back onto the deck.
func _lotus(e: Effect, t: float) -> void:
	var base := e.pos + UP * .058
	var swell := 1. - pow(1. - t, 4.)
	var fade := 1. - smoothstep(.17, .72, t)
	var radius := .36 + 2.47 * swell
	var flash := 1. - smoothstep(.01, .23, t)
	var side := e.facing.cross(UP)
	_tint = ICE
	_glint(base + _eye * .42, 1.17, flash, .04)
	_beam(base - _right * 1.65, base + _right * 1.65, .24, flash)
	_billboard(base, e.facing * radius, side * radius, GLOW, .66 * flash)
	_arc(base, e.facing * radius, side * radius, 0., TAU, .18, fade)
	var dust := (.44 + .37 * smoothstep(0., .26, t)) * (1. - smoothstep(.28, .97, t))
	for i in 18:
		var radial := e.facing.rotated(UP, TAU * i / 18. + .07 * sin(i * 7.1))
		var size := (.30 + .59 * swell) * (.85 + .24 * sin(i * 5.1))
		var spread := radius * (.79 + .09 * cos(i * 4.3))
		var lift := size * (.05 + .08 * sin(PI * t))
		var center := base + radial * spread + UP * lift
		_tint = ICE if i % 2 else ROSE
		_billboard(center, _right * size * 1.14, _top * size * .49, DUST, dust)
		if i % 3 == 0:
			var crest := radial * radius + UP * (.13 + .19 * sin(PI * swell))
			_arc(base, crest, radial.cross(UP) * radius, -.42, .61, .14, fade)
	_debris(e, base, t)


func _debris(e: Effect, base: Vector3, t: float) -> void:
	for i in 23:
		var angle := e.seed_angle + i * 2.39996
		var radial := e.facing.rotated(UP, angle)
		var flight := t * (1.24 + .24 * cos(i * 7.8))
		if flight >= 1.: continue
		# Throw the tallest splinters to either side of the bodies.
		var height := (.77 + .37 * sin(i * 4.9)) * (.45 + .62 * absf(radial.dot(_right)))
		var span := radial * (2.82 + .61 * cos(i * 9.1))
		var head := base + span * flight + UP * (4. * height * flight * (1. - flight))
		var spin := angle + flight * (4.1 + i * .23)
		var axis := (_right * cos(spin) + _top * sin(spin)) * (.079 + .032 * sin(i * 8.7))
		_tint = ROSE if i % 3 else ICE
		var style := SHARD if i % 4 == 0 else CHIP
		_billboard(head, axis, _eye.cross(axis) * .62, style, 1. - smoothstep(.67, 1., flight))
		var speed := span + UP * (4. * height * (1. - 2. * flight))
		_beam(head - speed * minf(.16, flight), head, .062, 1. - smoothstep(.04, .45, flight))


func _parry(e: Effect, t: float) -> void:
	var p := e.pos+_eye*.84
	var flash := 1.-smoothstep(.1,.56,t)
	var side := _right if e.facing.dot(_right) >= 0. else -_right
	var lift := (side*.57+_top*.82).normalized()
	var open := smoothstep(0,.36,t)
	_glint(p,.79,flash,.37)
	_beam(p-lift*.63,p+lift*(.67+open*.97),.13,flash)
	_beam(p-side*.42,p+side*.94,.07,flash)
	# The sword throws the incoming force back up and out, away from Iris.
	for i in 11:
		var a := -.43 + .19*i
		var v := (side*cos(a)+_top*sin(a))*(1.19+.51*sin(2.3*i))
		var q := t*(1.62-.62*t)
		var tip := p + v*q + _top*(.43*t-.74*t*t)
		var alpha := 1.-smoothstep(.36,1.,t)
		var tangent := (v*(1.62-1.24*t)+_top*(.43-1.48*t)).normalized()
		_beam(tip-tangent*(.13+.32*(1.-t)),tip,.055,alpha)
		_billboard(tip,tangent*.075,_eye.cross(tangent)*.033,SHARD,alpha)


func _rebound(e: Effect, t: float) -> void:
	# Paired downward streaks converge on the deck. The return stroke opens upward.
	var base := e.pos + UP * .07
	var inward := smoothstep(0, .23, t)
	var outward := smoothstep(.09, .76, t)
	var rise := 1.0 - smoothstep(.47, .98, t)
	for hand in [-1.0, 1.0]:
		var side: Vector3 = _right * hand
		var tip := base + side * .16
		var start := base + side * (1.0 - inward * .53) + UP * (2.57 - inward * 1.8)
		_beam(start, tip, .19, 1.0 - inward)
		var crest := .92 * outward + .43
		var heel := smoothstep(.29, .82, t) * .88
		_arc(base + side * .24, side * (.47 + .22 * outward), UP * 2.28,
			heel, crest, .22, rise * inward)
	_glint(base + _eye * .18, .57, 1.0 - smoothstep(.13, .43, t), .14)
	if t > .1:
		_spray(e, base, (t - .1) / .9, 1.24, .48, 6)


func _footstep(e: Effect, t: float) -> void:
	# The contact stays on the enemy's crown as the player springs away.
	var width := .42 + .49 * (1.0 - pow(1.0 - t, 3))
	_arc(e.pos, -UP * .19, _right * width, -1.8, 1.8, .17, 1.0 - t)
	_glint(e.pos, .45, .85 * (1.0 - smoothstep(.03, .48, t)), -.25)
	_spray(e, e.pos, t, 1.06, .29, 7)


func _plunge(e: Effect, t: float) -> void:
	# The breaking wave rolls out along the boards, leaving the centre clear.
	var base := e.pos + UP * .073
	var pulse := 1.0 - pow(1.0 - t, 3.1)
	var fade := 1.0 - smoothstep(.18, .89, t)
	for i in 5:
		var spoke := e.facing.rotated(UP, i * TAU / 5.0)
		var width := .61 + pulse * (1.55 + .26 * cos(4.1 * i))
		var crest := spoke * width + UP * (.07 + (.31 + .15 * sin(3.92 * i)) * sin(pulse * PI))
		var tangent := spoke.cross(UP) * width
		_arc(base, crest, tangent, -.54, .42, .31, fade * .72, FOAM)
		_arc(base, crest * 1.12, tangent, -.32, .65, .13, fade * .77)
	_spray(e, base, t, 2.45, 1.33, 12)


func _spray(e: Effect, base: Vector3, t: float, radius: float, height: float, count: int) -> void:
	# Each jet detaches from its origin. Its droplets follow the same ballistic path.
	var fade := 1.0 - smoothstep(.46, 1.0, t)
	for i in count:
		var angle := e.seed_angle + i * TAU / count + .13 * sin(i * 2.0)
		var radial := e.facing.rotated(UP, angle)
		var span := radial * radius * (.83 + .15 * sin(i * 4.25))
		var lift := height * (.7 + .30 * cos(i * 2.6))
		var head := minf(.20 + t * (1.01 + .13 * sin(i * 4.8)), 1.0)
		var tail := maxf(.04, head - .34 * (1.0 - t))
		var start := base + span * tail + UP * (4.0 * lift * tail * (1.0 - tail))
		var tip := base + span * head + UP * (4.0 * lift * head * (1.0 - head))
		_beam(start, tip, .08 + .036 * height, fade * .87)
		var tangent := (span + UP * (4.0 * lift * (1.0 - 2.0 * head))).normalized()
		var axis := tangent * (.068 + .044 * height)
		_billboard(tip, axis, _eye.cross(axis) * .51, SHARD, fade)
		if i % 3 == 0:
			_glint(tip + tangent * .12, .16 + height * .08, fade, angle)


func _climb(e: Effect, t: float) -> void:
	# Optional distance in tenths of a metre, matching dash and wake.
	var distance := clampf(e.variant * .1, .2, 5.4) if e.variant > 0 else 2.1
	var travel := e.facing * distance
	var elevation := UP * 1.76
	var side := e.facing.cross(UP)
	var foot := e.pos + UP * .095 + side * .26
	var head := minf(1.0, .19 + 1.18 * t)
	var tail := maxf(0.0, 1.1 * t - .15)
	var fade := 1.0 - smoothstep(.57, 1.0, t)
	# Sample a curved streak along the ascent, with a narrow white crest.
	_brush(ARC, fade)
	var a := foot
	var b := foot
	for i in 13:
		var u := i / 12.0
		var s := lerpf(tail, head, u)
		var point := foot + travel * s + elevation * (s * (2.0 - s)) + side * (.32 * sin(s * PI))
		var tangent := travel + elevation * (2.0 - 2.0 * s) + side * (.32 * PI * cos(s * PI))
		var normal := tangent.cross(_eye).normalized() * .29
		if i > 0:
			_panel(a, point - normal, point + normal, b, (i - 1) / 12.0, u)
		a = point - normal
		b = point + normal
	_glint((a + b) * .5, .32, fade * .77, .48)
