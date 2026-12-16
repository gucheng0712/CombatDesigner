extends Node3D
## Articulated sparring stone. The match supplies facing, vertical travel and contacts.
const CHALK := Color("a4b0b7")
const STONE := Color("717f88")
const IRON := Color("303947")
const SLIT := Color("141d2c")
const MARK := Color("ff641d")

static var _parts := {}
var _stone := StandardMaterial3D.new()
var _fists := StandardMaterial3D.new()
var _eye := StandardMaterial3D.new()
var _chest: MeshInstance3D
var _head: MeshInstance3D
var _arms: Array[MeshInstance3D] = []
var _hands: Array[MeshInstance3D] = []
var _feet: Array[MeshInstance3D] = []
var _wave := 0.
var _stride := 0.
var _last := Vector3.INF
var _flash := 0.
var _recoil := 0.
var _lift := 0.
var _landing := 0.

# Each rigid part shares one mesh across the crowd. Octagonal blocks have
# chamfered caps so even the backs of the heads read in the overhead view.
static func _block(surface: SurfaceTool, center: Vector3, size: Vector3, tint: Color, bevel: float) -> void:
	var half := size*.5
	var r := minf(bevel, minf(half.x,half.z)*.8)
	var cap := minf(r*.64,half.y*.65)
	var rings: Array[PackedVector3Array] = []
	for j in 4:
		var outer := j==1 or j==2
		var x := half.x if outer else half.x-cap
		var z := half.z if outer else half.z-cap
		var y := (half.y-cap if outer else half.y)*(-1 if j<2 else 1)
		var edge := r if outer else r-cap*.5
		var ring := PackedVector3Array()
		for v: Vector2 in [Vector2(x,edge-z),Vector2(x,z-edge),Vector2(x-edge,z),Vector2(edge-x,z),
				Vector2(-x,z-edge),Vector2(-x,edge-z),Vector2(edge-x,-z),Vector2(x-edge,-z)]:
			ring.append(center+Vector3(v.x,y,v.y))
		rings.append(ring)
	surface.set_color(tint.srgb_to_linear())
	for i in 8:
		var k := (i+1)%8
		for j in 3:
			var a := rings[j][i]
			var b := rings[j][k]
			var c := rings[j+1][k]
			surface.set_normal((c-a).cross(b-a).normalized())
			for vertex in [a,b,c,a,c,rings[j+1][i]]:surface.add_vertex(vertex)
		surface.set_normal(Vector3.UP)
		for vertex in [center+Vector3.UP*half.y,rings[3][i],rings[3][k]]:surface.add_vertex(vertex)
		surface.set_normal(Vector3.DOWN)
		for vertex in [center+Vector3.DOWN*half.y,rings[0][k],rings[0][i]]:surface.add_vertex(vertex)

func _part(parent: Node3D, id: StringName, material: Material, blocks: Array) -> MeshInstance3D:
	if not _parts.has(id):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for block: Array in blocks:_block(surface,block[0],block[1],block[2],block[3])
		_parts[id]=surface.commit()
	var part := MeshInstance3D.new()
	part.mesh=_parts[id]
	part.material_override=material
	parent.add_child(part)
	return part

func build(index: int) -> void:
	_wave=index*2.39996
	for mat in [_stone,_fists,_eye]:
		mat.vertex_color_use_as_albedo=true
		mat.roughness=.91
		mat.emission_enabled=true
	_eye.emission=Color(1.6,.22,.012)
	_chest=_part(self,&"body",_stone,[
		[Vector3(0,-.21,0),Vector3(.47,.31,.38),IRON,.1],
		[Vector3(0,-.11,0),Vector3(.6,.18,.47),STONE,.085],
		[Vector3(0,.085,0),Vector3(.77,.39,.59),CHALK,.13],
		[Vector3(0,.06,-.291),Vector3(.20,.19,.056),IRON,.041],
		[Vector3(0,.06,-.32),Vector3(.115,.11,.04),MARK,.028],
		[Vector3(0,.25,0),Vector3(.41,.2,.37),IRON,.08]])
	_head=_part(_chest,&"helmet",_stone,[
		[Vector3(0,-.155,0),Vector3(.61,.19,.53),STONE,.089],
		[Vector3(0,-.04,-.02),Vector3(.67,.29,.61),SLIT,.115],
		[Vector3(0,.132,0),Vector3(.77,.3,.69),CHALK,.156],
		[Vector3(0,.275,.04),Vector3(.125,.028,.40),MARK,.011],
		[Vector3(0,.013,.31),Vector3(.125,.28,.048),MARK,.012]])
	var lens := _part(_head,&"eye",_eye,[[Vector3.ZERO,Vector3(.19,.108,.056),MARK,.035]])
	lens.position=Vector3(0,-.075,-.331)
	for i in 2:
		_arms.append(_part(self,&"arm",_stone,[
			[Vector3(0,0,-.5),Vector3(.165,.155,1.),IRON,.04],
			[Vector3(0,0,-.26),Vector3(.214,.212,.48),STONE,.064]]))
		_hands.append(_part(self,&"fist",_fists,[
			[Vector3(0,.077,.142),Vector3(.238,.26,.283),IRON,.078],
			[Vector3(0,.038,.034),Vector3(.38,.395,.128),MARK,.071],
			[Vector3(0,0,-.114),Vector3(.43,.47,.34),CHALK,.107],
			[Vector3(0,-.043,-.276),Vector3(.314,.29,.115),STONE,.062]]))
		_feet.append(_part(self,&"foot",_stone,[
			[Vector3(0,.345,0),Vector3(.208,.32,.23),IRON,.06],
			[Vector3(0,.165,-.05),Vector3(.285,.265,.41),STONE,.065],
			[Vector3(0,.077,-.062),Vector3(.305,.154,.443),IRON,.044]]))
	pose(&"idle",0,1,Vector3.FORWARD,false)

func hit() -> void:
	_flash=1.
	_recoil=1.
	_stone.emission=Color(1.9,1.03,.48)
	_fists.emission=_stone.emission

func pose(action: StringName, frame: int, duration: int, direction: Vector3, airborne: bool) -> void:
	var down := action==&"dead"
	if not down and not direction.is_zero_approx():
		rotation.y=atan2(-direction.x,-direction.z)
	var at := global_position if is_inside_tree() else Vector3.ZERO
	var step := 0. if not _last.is_finite() else at.distance_to(_last)
	_last=at
	_wave+=.077
	var idle := sin(_wave)
	var walking := action==&"idle" and not airborne
	if walking:_stride+=minf(.42,step*8.3)
	var stride := sin(_stride)*clampf(step*40.,0.,1.) if walking else 0.
	var air := airborne and not down
	if not air and not down and _lift>=.9:_landing=1.
	_lift=move_toward(_lift,float(air),.16)
	_landing=move_toward(_landing,0.,.08)
	_recoil=move_toward(_recoil,0.,.073)
	_flash=move_toward(_flash,0.,.18)
	# sentinel_graph opens at 42 and closes at 51. Telegraph with both fists.
	var attacking := action==&"cut1"
	var wind := smoothstep(0,31,frame)*(1.-smoothstep(36,42,frame)) if attacking else 0.
	var strike := smoothstep(36,42,frame)*(1.-smoothstep(50,71,frame)) if attacking else 0.
	var fall := smoothstep(0,31,frame) if down else 0.
	var fade := smoothstep(.66,1.,float(frame)/maxi(1,duration-1)) if down else 0.
	var sliding := action==&"tumble"
	var stagger := _recoil+.3*_lift+(.77 if sliding else 0.)
	# The fists spring apart, then the exposed golem buckles forward.
	var broken := action==&"stagger"
	var fling := (1.-smoothstep(4,16,frame)) if broken else 0.
	var buckle := smoothstep(4,18,frame)*(1.-smoothstep(duration-16,duration,frame)) if broken else 0.
	_stone.emission=Color(1.9,1.03,.48)*_flash*_flash
	_fists.emission=_stone.emission+Color(1.6,.18,.012)*(wind+.36*strike)
	_chest.position=Vector3(0,.79+.016*idle-.107*_landing-.08*wind-.075*strike-.48*fall,
			.081*wind-.31*strike+.144*stagger)
	_chest.rotation=Vector3(.28*stagger+.3*_lift-.33*strike+.18*wind+1.53*fall,.064*idle,-.21*_recoil)
	_head.position=Vector3(0,.524+.008*idle,-.024)
	_head.rotation=Vector3(.27-.18*wind+.14*strike+.18*stagger,.06*idle,0)
	_chest.position+=Vector3(0,.095*fling-.15*buckle,.22*fling-.17*buckle)
	_chest.rotation+=Vector3(.46*fling-.56*buckle,.19*fling,.14*buckle)
	_head.rotation.x+=.26*fling-.34*buckle
	for i in 2:
		var side := -1. if i==0 else 1.
		var gait := side*stride
		var fist := _hands[i]
		fist.position=_chest.position+Vector3(side*(.471+.15*wind-.215*strike+.064*stagger),
				-.09+.45*wind+.25*strike+.087*stagger+.035*gait+.092*fall,.105*gait-.14+.46*wind-1.17*strike+.18*stagger)
		fist.rotation=Vector3(-.51+.6*strike+.77*wind-.25*stagger,.11*side,side*(-.093-.27*wind))
		fist.position+=Vector3(side*(.37*fling+.09*buckle),.29*fling-.23*buckle,.25*fling-.23*buckle)
		fist.rotation.z+=side*(.61*fling-.23*buckle)
		var arm := _arms[i]
		arm.position=_chest.transform*Vector3(side*.31,.155,0)
		var reach := fist.position-arm.position
		arm.basis=Basis.looking_at(reach,Vector3.UP)*Basis.from_scale(Vector3(1.,1.,reach.length()))
		var boot := _feet[i]
		boot.position=Vector3(side*.18,.091*maxf(gait,0.)+.18*_lift+.183*fall,.148*gait-.165*_lift-.5*fall)
		boot.rotation=Vector3(.37*_lift+.19*gait+1.43*fall,-side*.14,.16*side*_lift)
		if sliding:
			boot.rotation.x+=.42
			boot.position.z-=.2
	scale=Vector3.ONE*maxf(.001,1.-fade)
