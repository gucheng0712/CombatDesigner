extends "storm_fx.gd"
## Short, world-space accents for the freestyle combo. Origins are contact points.
const FLOW_LIVES := {&"rebound": 20, &"step": 13, &"plunge": 26, &"climb": 18, &"parry": 17,
	&"deflect":14, &"drive":13, &"wall":18, &"danger":18, &"finish":16, &"wound":10, &"swipe":6,
	&"guard":9}


func _effect_lifetime(kind: StringName) -> int:
	if FLOW_LIVES.has(kind):
		return FLOW_LIVES[kind]
	return super._effect_lifetime(kind)


func _draw_extra(e: Effect, t: float) -> void:
	match e.kind:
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
			_tint.r = .83
			var p := e.pos+_eye*.84
			var alpha := 1.-smoothstep(.15,.94,t)
			var radius := .32+.24*smoothstep(0.,.7,t)
			_arc(p,_top*radius,_right*radius,-1.22,1.22,.19,alpha)
			_glint(p,.42,alpha,.26)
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


func _parry(e: Effect, t: float) -> void:
	var p := e.pos+_eye*.84
	var flash := 1.-smoothstep(.08,.55,t)
	_glint(p,.94,flash,.37)
	for angle: float in [.37,1.96]:
		var axis := (_right*cos(angle)+_top*sin(angle))*(.55+.86*smoothstep(0,.34,t))
		_beam(p-axis,p+axis,.089,flash)
	_spray(e,p,t,1.78,.64,13)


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
