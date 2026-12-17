@tool
extends Node3D
## World-space effects for the courtyard. The host advances this once per combat step.
## No wall-clock animation. Sparks, shards and cut angles are deterministic.
const LIVES := {&"dash":19, &"pull":31, &"rise":19, &"hit":10,
	&"wake":46, &"slip":12}
const FOAM := 6
const MIST := 11
const ARC := 0
const RAY := 1
const GLINT := 2
const SHARD := 3
const CRACK := 4
const GLOW := 5
const UP := Vector3.UP

class Effect:
	var kind: StringName
	var pos: Vector3
	var facing: Vector3
	var variant: int
	var age := 0
	var seed_angle: float
	var life: int
	var execution := -1
	var head := 0.
	var force := Vector3.ZERO

var _active: Array[Effect] = []
var _mesh := ImmediateMesh.new()
var _mat := ShaderMaterial.new()
var _eye := Vector3(0,14,12.8).normalized()
var _right := Vector3.RIGHT
var _top := _eye.cross(_right)
var _serial := 0
var _vertices := false
var duel := false
var _blade := PackedVector3Array()
var _swing := -1
var _fade := 0
var _tracing := false
var _bow: Effect
var _tint := Color.BLACK

func _ready() -> void:
	_mat.shader = preload("storm_fx.gdshader")
	var display := MeshInstance3D.new()
	display.name = "CombatTrails"
	display.top_level = true
	display.mesh = _mesh
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(display)

func reset() -> void:
	_active.clear()
	_bow = null
	_blade.clear()
	_swing = -1
	_tracing = false
	_fade = 0
	_mesh.clear_surfaces()
	_serial = 0

func cast(kind: StringName, origin: Vector3, forward: Vector3, variant: int = 0) -> Effect:
	var lifetime := _effect_lifetime(kind)
	if lifetime <= 0: return null
	var e := Effect.new()
	e.kind = kind
	e.pos = origin
	e.facing = Vector3(forward.x,0,forward.z).normalized()
	if e.facing.is_zero_approx(): e.facing = Vector3.FORWARD
	e.variant = variant
	e.life = lifetime
	_serial += 1
	e.seed_angle = fmod(_serial*2.39996,TAU)
	_active.append(e)
	return e


func wake(origin: Vector3, forward: Vector3, execution: int) -> void:
	_bow = cast(&"wake",origin,forward)
	_bow.execution = execution


func follow_wake(execution: int, foot: Vector3) -> void:
	if not _bow:return
	if _bow.execution != execution or _bow.age >= _bow.life:
		# Old foam fades in place, even if a return stroke has already begun.
		_bow = null
		return
	_bow.head = maxf(0., (foot - _bow.pos).dot(_bow.facing))


func sample_blade(execution: int, point: Vector3) -> void:
	if _swing != execution or _fade > 0:
		_blade.clear()
		_swing = execution
	_tracing = true
	_fade = 0
	if _blade.is_empty() or _blade[-1].distance_squared_to(point) > .0001:
		_blade.append(point)
		if _blade.size() > 6:_blade.remove_at(0)


func _effect_lifetime(kind: StringName) -> int:
	return LIVES.get(kind,0)

func _draw_extra(_effect: Effect, _progress: float) -> void:
	pass

func tick(hold_blade := false) -> void:
	_mesh.clear_surfaces()
	if _active.is_empty() and _blade.is_empty(): return
	var cam := get_viewport().get_camera_3d()
	if cam:
		_eye = cam.global_basis.z.normalized()
		_right = cam.global_basis.x.normalized()
		_top = cam.global_basis.y.normalized()
	_vertices = false
	if not _blade.is_empty():
		if not _tracing and not hold_blade:_fade += 1
		_tracing = false
		if _fade >= 6:
			_blade.clear()
		else:
			_tint = Color(0.,.46,0.) if duel else Color.BLACK
			_blade_ribbon()
	for e: Effect in _active:
		var t := float(e.age)/e.life
		_tint = Color.BLACK
		if duel:
			if e.kind in [&"danger", &"wound", &"swipe"]:_tint.r = 1.
			elif e.kind in [&"rise", &"dash", &"climb", &"hit", &"wake", &"finish"]:_tint.g = 1.
		match e.kind:
			&"wound": _impact(e,t)
			&"dash": _dash(e,t)
			&"slip": _slip(e,t)
			&"pull": _pull(e,t)
			&"rise": _rise(e,t)
			&"wake": _wake(e,t)
			&"hit": _impact(e,t)
			_: _draw_extra(e,t)
		e.age += 1
	if _vertices: _mesh.surface_end()
	for i in range(_active.size()-1,-1,-1):
		if _active[i].age >= _active[i].life: _active.remove_at(i)

# All brushes, including the billboarded ones, share a single depth-tested surface.
func _brush(kind: int, opacity: float) -> void:
	if not _vertices:
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES,_mat)
		_vertices = true
	_mesh.surface_set_color(Color(_tint,clampf(opacity,0,1)))
	_mesh.surface_set_uv2(Vector2(kind,0))

func _panel(a: Vector3,b: Vector3,c: Vector3,d: Vector3,u := 0.0,v := 1.0) -> void:
	_mesh.surface_set_uv(Vector2(u,0))
	_mesh.surface_add_vertex(a)
	_mesh.surface_set_uv(Vector2(v,0))
	_mesh.surface_add_vertex(b)
	_mesh.surface_set_uv(Vector2(v,1))
	_mesh.surface_add_vertex(c)
	_mesh.surface_add_vertex(c)
	_mesh.surface_set_uv(Vector2(u,1))
	_mesh.surface_add_vertex(d)
	_mesh.surface_set_uv(Vector2(u,0))
	_mesh.surface_add_vertex(a)

func _billboard(origin: Vector3, x: Vector3,y: Vector3,style: int,opacity: float) -> void:
	if opacity < .008: return
	_brush(style,opacity)
	_panel(origin-x-y,origin+x-y,origin+x+y,origin-x+y)

func _glint(origin: Vector3, radius: float, opacity: float, angle := 0.0) -> void:
	var axis := _right*cos(angle)+_top*sin(angle)
	_billboard(origin,axis*radius,_eye.cross(axis)*radius,GLINT,opacity)

func _beam(a: Vector3,b: Vector3,width: float,opacity: float,style := RAY) -> void:
	if opacity < .008: return
	var ortho := (b-a).cross(_eye).normalized()*width
	_brush(style,opacity)
	_panel(a-ortho,b-ortho,b+ortho,a+ortho)

func _arc(origin: Vector3,x: Vector3,y: Vector3,first: float,last: float,radius: float,opacity: float,style := ARC) -> void:
	if opacity < .008 or absf(first-last)<.005: return
	_brush(style,opacity)
	var steps := clampi(ceili(absf(last-first)*7.8),9,42)
	var a := origin
	var b := a
	for i in range(steps+1):
		var u := float(i)/steps
		var rad := lerpf(first,last,u)
		var p := origin+x*cos(rad)+y*sin(rad)
		var n := (y*cos(rad)-x*sin(rad)).cross(_eye).normalized()*radius
		if i>0: _panel(a,p-n,p+n,b,float(i-1)/steps,u)
		a = p-n
		b = p+n

# Interpolate only between sampled tips. Repeating both endpoints prevents
# the trail from overshooting the stopped blade or predicting a future pose.
func _blade_ribbon() -> void:
	var n := _blade.size()
	if n < 2:return
	var fade := 1. - smoothstep(0.,6.,_fade)
	# Smooth the interior only. Keep the newest sample exactly at the tip.
	var curve := _blade.duplicate()
	for i in range(1,n-1):
		curve[i] = _blade[i]*.76 + (_blade[i-1]+_blade[i+1])*.12
	var last := curve[0]
	var normal := Vector3.ZERO
	_brush(ARC,fade)
	for i in range(n-1):
		var a := curve[maxi(0,i-1)]
		var b := curve[i]
		var c := curve[i+1]
		var d := curve[mini(n-1,i+2)]
		for j in range(1,5):
			var u := j * .25
			var tip := b.cubic_interpolate(c,a,d,u)
			var edge := (tip-last).cross(_eye).normalized() * .29
			var v := (i+u)/(n-1)
			_panel(last-normal,tip-edge,tip+edge,last+normal,v-.25/(n-1),v)
			normal = edge
			last = tip
	_glint(last,.24,fade*.88,.38)


func _dash(e: Effect,t: float) -> void:
	var length := e.variant*.1 if e.variant>0 else 5.0
	var origin := e.pos+UP*.48
	var f := e.facing*length
	var side := e.facing.cross(UP)
	var end := origin+f*(.11+.89*smoothstep(.0,.75,t))
	var start := end-e.facing*minf(end.distance_to(origin),2.1)
	var alpha := 1.0-smoothstep(.14,.99,t)
	_beam(start,end,.25,alpha*.86)
	for i in range(3):
		var v := side*sin(i*2.1)+UP*cos(i*2.1)
		_beam(start+v*(.26+t*.64),end+v*.13,.056+.01*i,alpha*.85)
	_glint(end,.38,alpha*.68,.28)
	_arc(end,e.facing*.49,side*.97+UP*.28,-1.4,1.4,.19,alpha)

func _slip(e: Effect,t: float) -> void:
	var side := e.facing.cross(UP)
	var base := e.pos+UP*.052
	for i in 3:
		var sign_x := float(i-1)
		var foot := base+side*sign_x*.18
		var tail := foot-e.facing*(.13+.56*t)+side*sign_x*(.05+.17*t)
		var tip := foot+e.facing*(.41+.28*sin(i*1.73)+.35*t)
		var width := side*(.076+.063*t)
		_brush(MIST,.68*(1.0-t))
		_panel(tail-width,tip-width,tip+width,tail+width)

func _pull(e: Effect,t: float) -> void:
	var opacity := 1.0-smoothstep(.71,1.0,t)
	var center := e.pos+UP*(.13+.34*t)
	var radius := lerpf(3.1,.31,1.0-pow(1.0-t,1.55))
	var x := e.facing.rotated(UP,3.92*t)
	var y := x.cross(UP)
	_billboard(center,x*radius,y*radius,GLOW,.35*opacity)
	for i in 3:
		var a := i*TAU/3
		var middle := center + (x*cos(a)+y*sin(a))*.4
		_arc(middle,x*radius,y*radius+UP*.24,a-.9,a+1.2,.41,opacity)
		_arc(middle,x*radius*1.13,y*radius*1.13,a-.52,a+1.46,.083,opacity*.94,RAY)
	for i in 11:
		var a := TAU*(i*.38196+t*.7)
		var d := x*cos(a)+y*sin(a)
		var p := center+d*radius*(.76+.38*cos(i*2.0))+UP*(.41+.45*sin(i*1.3))
		_beam(p,p+(d*.4+d.cross(UP)*.48),.073,opacity*.97)
	_glint(center+UP*.58,.62,smoothstep(.44,.78,t)*opacity,.14)

func _rise(e: Effect,t: float) -> void:
	var p := e.pos+e.facing*.41+UP*1.69
	var x := e.facing*1.81
	var y := UP*1.86+e.facing.cross(UP)*.97
	var a := -1.5+t*1.72
	var b := .42+1.53*smoothstep(0,.38,t)
	var alpha := 1.0-smoothstep(.33,.98,t)
	_arc(p,x,y,a,b,.67,alpha)
	_arc(p,x*1.08,y,a-.16,b-.3,.095,alpha,RAY)
	for i in 4:
		var start := e.pos+e.facing*(.87+.68*cos(i*2.0))+e.facing.cross(UP)*sin(i*2.1)
		_beam(start+UP*(.07+t*1.3),start+UP*(1.97+1.31*sin(i*1.83)+1.4*t),.13,alpha*.94)

func _impact(e: Effect,t: float) -> void:
	# A small contact core with sparks biased towards the actual cut.
	var p := e.pos + _eye*.59
	var a := e.seed_angle
	if not e.force.is_zero_approx():
		a = atan2(e.force.dot(_top),e.force.dot(_right))
	var alpha := 1. - smoothstep(.12,.95,t)
	var strength := 1. if e.variant == 0 else .68
	_glint(p,(.34+.21*t)*strength,alpha,a+.28)
	for i in 6:
		var angle := a + (i-2)*.51 + e.seed_angle*.05
		if i == 5:angle = a+PI
		var dir := _right*cos(angle)+_top*sin(angle)
		var radius := (.64+.20*cos(4.*i+e.seed_angle))*strength
		var tip := radius*(.62+.92*(1.-pow(1.-t,2)))
		var tail := tip*smoothstep(.0,.94,t)
		_beam(p+dir*tail,p+dir*tip,.045,alpha)


func _wake(e: Effect,t: float) -> void:
	# Only the foam and droplets use world time. The bow stops with the sword.
	var head := e.head
	var center := e.pos+UP*.085
	var forward := e.facing
	var side := forward.cross(UP)
	var bow := center+forward*head
	var spray := 1.0-smoothstep(13,24,e.age)
	var fade := 1.0-smoothstep(.42,1.0,t)
	var half_angle := 1.42
	_arc(bow+UP*.20,forward*.55,side*1.11,-half_angle,half_angle,.27,spray*.97)
	if head < .08: return
	for handed in [-1.0,1.0]:
		var right: Vector3 = side*handed
		var a := center
		var b := center
		_brush(FOAM,fade*.94)
		for i in 17:
			var u := i/16.0
			var separation := head*u
			var depth := 1.0-exp(-separation*.61)
			var width := .12+depth*1.63+.076*sin(11.2*u+5.0*t)+.31*t
			var peak := .59*sin(depth*PI)*spray
			var q := bow-forward*separation+right*width
			var outer := q+right*(.15+.29*depth)+UP*peak
			var inner := q-right*(.18+.49*depth)
			if i>0: _panel(a,outer,inner,b,u-.0625,u)
			a = outer
			b = inner
		# The fading twin keel marks are low and narrow enough to read a return pass.
		_beam(center+right*.13,bow+right*.21,.069,fade*.51)
		for i in 14:
			var u := fmod(i*.618+e.age*.041,1.0)
			var offset := head*minf(1.,3.6/maxf(head,.05))*u
			var dir := right*(.45+u*1.21+.27*sin(3.8*i))
			var point := bow-forward*offset+dir+UP*sin(u*PI)*(.82+.51*cos(i*2.7))
			var velocity := (right*.5-forward*.88+UP*cos(u*PI)).normalized()
			var axis := velocity*(.078+.053*sin(4.71*i))
			_billboard(point,axis,_eye.cross(axis)*.43,SHARD,spray*.90)
			if i%4==0:_glint(point,.23,spray*.82)
