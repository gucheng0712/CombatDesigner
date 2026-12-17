@tool
extends Node3D
## Articulated sparring stone. The match supplies facing, vertical travel and contacts.
const Duel = preload("elite_duel.gd")
const Lotus = preload("lotus_pose.gd")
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
var _glint: StandardMaterial3D
var _impact_steps := 0
var _force := Vector3.ZERO
var _twist := 0.
var _lift := 0.
var _landing := 0.
var strike: CDBehaviorTrack
var strike_from := 0
var _guard_distance := INF
var _elite := false

func make_elite() -> void:
	if _elite:return
	_elite = true
	_stone.albedo_color = Color("6684a4")
	_stone.metallic = .32
	_fists.albedo_color = Color("ffbf72")
	_eye.emission = Color(2.0, .6, .08)
	var gold := Color("ffba54")
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var horn := _part(_head, &"gilded_fin", _fists, [
			[Vector3.ZERO, Vector3(.105,.31,.15),gold,.024],
			[Vector3(0,-.12,0),Vector3(.15,.115,.24),IRON,.018]])
		horn.position = Vector3(.29 * side, .19, .02)
		horn.rotation.z = -.54 * side
		var plate := _part(_chest, &"gilded_armour", _stone, [
			[Vector3.ZERO,Vector3(.35,.24,.63),STONE,.07],
			[Vector3(0,.135,0),Vector3(.41,.065,.71),CHALK,.045]])
		plate.position = Vector3(.505 * side,.20,.085)
		plate.rotation.z = side * .18
		_hands[i].scale = Vector3.ONE * 1.18


func prepare_strike(definition: CDBehaviorDef, frame: int, guard_distance := INF) -> void:
	_guard_distance = guard_distance
	strike = Duel.strike(definition, frame)
	var first := Duel.strike(definition)
	strike_from = first.end_frame if first and first != strike else 0


func sample(definition: CDBehaviorDef, frame: int, guard_distance := INF) -> Dictionary:
	# Deterministic seek with the unsaved Timeline snapshot.
	prepare_strike(definition,frame,guard_distance)
	position.y = Duel.leap_height(Duel.leap_progress(strike.start_frame,frame)) if definition.behavior_id == &"leap" and strike else 0.
	_wave = frame * .077
	_stride = 0.
	_last = Vector3.INF
	pose(definition.behavior_id, frame, definition.frame_count, Vector3.FORWARD, false)
	return {"clip":definition.behavior_id, "time":frame / 60.0}


func sample_air(at: Vector3, yaw: float, action: StringName, age: int) -> void:
	# Clear history-dependent motion before an arbitrary seek or rewind.
	transform = Transform3D(Basis(Vector3.UP,yaw),at)
	_last = Vector3.INF
	_stride = 0.
	_lift = 1. if action!=&"stun" else 0.
	_landing = 0.
	_wave = age*.077
	pose(action,age,32 if action==&"stun" else 24,Vector3.ZERO,action not in [&"stun",&"down"])


func sample_throw(frame: int) -> void:
	position = Lotus.OFFSET
	_wave = frame * .077
	_lift = 0.
	_landing = 0.
	var landed := frame > Lotus.IMPACT
	pose(&"down" if landed else &"grabbed", frame-Lotus.IMPACT if landed else frame,
		24, Vector3.BACK, not landed)


func _elite_attack(action: StringName, frame: int, duration: int) -> void:
	var heavy := action in [&"crush", &"leap"]
	var sweep := action == &"sweep"
	var combo := action == &"flurry"
	var left := combo and strike_from == 0
	var first := strike.start_frame
	var last := strike.end_frame
	var load_up := smoothstep(strike_from-1, lerpf(strike_from,first,.58),frame)
	var commit := smoothstep(first - (10 if heavy else 6), first, frame)
	var release := smoothstep(last-1, (last+9 if left else duration-1),frame)
	var region := strike.regions[0] as CDAttackRegion if not strike.regions.is_empty() else null
	var arc := clampf(float(frame+1-first) / maxi(1,last-first),0.,1.)
	var turn := -1. if left else 1.
	var wind := load_up * (1.0 - commit)
	var slam := commit * (1.0 - release)
	var glow := Color(2.4,.68,.035) if heavy else Color(2.0,.12,.01)
	_fists.emission += glow * (wind + .4 * slam)
	_chest.position += Vector3(0, (.16 if heavy else -.08)*wind - .23*slam, .12*wind - .29*slam)
	_chest.rotation.x += -.25*wind + .52*slam
	_chest.rotation.y += 0. if heavy else turn*.75*(wind - slam)
	if sweep:
		_chest.rotation.y = lerpf(.94,-1.23,arc)*load_up*(1.-release)
		_chest.rotation.x = -.20*load_up
	elif action == &"leap":
		var flight := Duel.leap_progress(first,frame)
		var crouch := load_up*(1.-smoothstep(.0,.25,flight))
		_chest.position.y -= .36*crouch
		_chest.rotation.x += .59*crouch - .28*sin(PI*flight)
		for i in 2:
			var tuck := sin(PI*flight)
			_feet[i].position += Vector3(0.,.17,.13 if i == 0 else -.075)*tuck
			_feet[i].rotation.x += .42*tuck
	elif combo:
		_chest.position.z -= .12*slam
		_fists.emission += Color(1.9,.35,.07)*wind
	_head.rotation.x += .32*wind - .18*slam
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var hand := _hands[i]
		var raised := Vector3(.43*side, 2.12, .10)
		var impact := Vector3(.31*side, .32, -1.21)
		if sweep and region:
			var span := region.local_center(arc)
			raised = span if i == 1 else Vector3(-.45,.88,-.3)
			impact = raised
		elif not heavy:
			var punching := i == (0 if left else 1)
			raised = Vector3(.76*turn,1.05,.59) if punching else Vector3(-.39*turn,1.02,-.64)
			# Stop the visible knuckles at the braced blade. The swept
			# attack region and the timing of the two contacts stay intact.
			var reach := clampf(_guard_distance-.66,.57,1.88 if combo else 1.72)
			impact = Vector3(.1*turn,.97,-reach) if punching else Vector3(-.70*turn,.65,.21)
			if combo:
				raised.y += .28
			if strike_from > 0 and frame < strike_from + 9:
				# Recover the first fist as the second winds up.
				var prior := Vector3(-.1,.97,-reach) if i == 0 else Vector3(.70,.65,.21)
				hand.position = prior.lerp(hand.position,smoothstep(strike_from,strike_from+9,frame))
		hand.position = hand.position.lerp(raised,load_up).lerp(impact,commit).lerp(hand.position,release)
		hand.rotation.x += -1.3*wind + .73*slam
		_feet[i].position.z -= (.22 if i == 0 else -.10) * (wind + slam)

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
	_impact_steps=0
	_chest.material_override=_stone
	_head.material_override=_stone
	_flash=1.
	_recoil=1.
	_stone.emission=Color(1.9,1.03,.48)
	_fists.emission=_stone.emission

# Keep the fists' authored warning colour. Only the armour catches the light.
func impact(action: StringName, force: Vector3) -> void:
	var weight := .62
	match action:
		&"pull", &"storm": weight=.40
		&"cut3", &"air3", &"rise", &"burst", &"break_cut", &"knife3", &"launch", &"kick3": weight=.88
		&"plunge", &"counter", &"final", &"slam": weight=1.15
	var facing := global_basis if is_inside_tree() else basis
	var axes := facing.orthonormalized()
	# A dash can cross the target. Fix torque at contact and keep the
	# translational impulse in world space even if the target turns around.
	_force = axes.z if force.is_zero_approx() else force.normalized()
	var lateral := axes.x.dot(_force)
	_twist = .32*lateral
	match action:
		&"kick2": _twist = -.91
		&"knife1", &"knife2", &"knife3": _twist = -.41 if action==&"knife2" else .41
		&"cut1", &"cut2", &"cut3", &"air1", &"air2", &"air3", &"final":
			var side := signf(lateral)
			if absf(lateral)<.22: side=-1. if action in [&"cut2",&"air2",&"final"] else 1.
			_twist = side * (.51 if action==&"final" else .36)
	_force *= weight
	_twist *= weight
	_impact_steps=11
	_recoil=0.
	_flash=0.
	_stone.emission=Color.BLACK
	if not _glint: _glint=_stone.duplicate()
	_glint.emission=Color(.78,.36,.14)*weight
	_chest.material_override=_glint
	_head.material_override=_glint


func _react(braced: bool) -> void:
	_impact_steps-=1
	if _impact_steps>=9:
		_glint.emission *= .30
	elif _impact_steps==8:
		_chest.material_override=_stone
		_head.material_override=_stone
	# The glint arrives on contact. Recoil follows as the actor thaws.
	var ease := smoothstep(0,9,_impact_steps) * (.26 if braced else 1.)
	var facing := global_basis if is_inside_tree() else basis
	var push := facing.orthonormalized().inverse() * _force * ease
	var turn := _twist * ease
	var pitch := .27*push.z + .32*push.y
	_chest.position += Vector3(.10*push.x,.12*push.y,.11*push.z)
	_chest.rotation += Vector3(pitch,turn,-.24*push.x)
	_head.rotation += Vector3(.5*pitch,.34*turn,-.12*push.x)
	if braced: return
	for i in 2:
		var side := -1. if i==0 else 1.
		_hands[i].position += .13*push - Vector3(0,.08*push.x,.36*turn)*side


func pose(action: StringName, frame: int, duration: int, direction: Vector3, airborne: bool) -> void:
	var down := action in [&"dead",&"slam_defeat"]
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
	# A deliberate leap has its own pose, independent of the juggle recoil.
	var air := airborne and not down and action != &"leap"
	if not air and not down and _lift>=.9:_landing=1.
	_lift=move_toward(_lift,float(air),.16)
	_landing=move_toward(_landing,0.,.08)
	_recoil=move_toward(_recoil,0.,.073)
	_flash=move_toward(_flash,0.,.18)
	# sentinel_graph opens at 42 and closes at 51. Telegraph with both fists.
	var attacking := action==&"cut1"
	var wind := smoothstep(0,31,frame)*(1.-smoothstep(36,42,frame)) if attacking else 0.
	var thrust := smoothstep(36,42,frame)*(1.-smoothstep(50,71,frame)) if attacking else 0.
	var fall := smoothstep(0,31,frame) if down else 0.
	var fade := smoothstep(.66,1.,float(frame)/maxi(1,duration-1)) if down else 0.
	var sliding := action==&"tumble"
	var stagger := _recoil+.3*_lift+(.77 if sliding else 0.)
	var weight := _lift * (1. - fall) if _elite else 0.
	# The fists spring apart, then the exposed golem buckles forward.
	var broken := action==&"stagger"
	var fling := (1.-smoothstep(4,16,frame)) if broken else 0.
	var buckle := smoothstep(4,18,frame)*(1.-smoothstep(duration-16,duration,frame)) if broken else 0.
	_stone.emission=Color(1.9,1.03,.48)*_flash*_flash
	_fists.emission=_stone.emission+Color(1.6,.18,.012)*(wind+.36*thrust)
	_chest.position=Vector3(0,.79+.016*idle-.107*_landing-.08*wind-.075*thrust-.48*fall,
			.081*wind-.31*thrust+.144*stagger)
	_chest.rotation=Vector3(.28*stagger+.3*_lift-.33*thrust+.18*wind+1.53*fall,.064*idle,-.21*_recoil)
	if _elite:
		_chest.rotation += Vector3(.31*weight - .24*_landing, -.22*weight*_recoil, -.17*weight)
		_chest.position.y -= .09*_landing
	_head.position=Vector3(0,.524+.008*idle,-.024)
	_head.rotation=Vector3(.27-.18*wind+.14*thrust+.18*stagger,.06*idle,0)
	_chest.position+=Vector3(0,.095*fling-.15*buckle,.22*fling-.17*buckle)
	_chest.rotation+=Vector3(.46*fling-.56*buckle,.19*fling,.14*buckle)
	_head.rotation.x+=.26*fling-.34*buckle
	for i in 2:
		var side := -1. if i==0 else 1.
		var gait := side*stride
		var fist := _hands[i]
		fist.position=_chest.position+Vector3(side*(.471+.15*wind-.215*thrust+.064*stagger),
				-.09+.45*wind+.25*thrust+.087*stagger+.035*gait+.092*fall,.105*gait-.14+.46*wind-1.17*thrust+.18*stagger)
		fist.rotation=Vector3(-.51+.6*thrust+.77*wind-.25*stagger,.11*side,side*(-.093-.27*wind))
		fist.position+=Vector3(side*(.37*fling+.09*buckle),.29*fling-.23*buckle,.25*fling-.23*buckle)
		fist.position += Vector3(.16*side,-.17,.13)*weight
		fist.rotation.z+=side*(.61*fling-.23*buckle+.45*weight)
		var boot := _feet[i]
		boot.position=Vector3(side*.18,.091*maxf(gait,0.)+.18*_lift+.183*fall,.148*gait-.165*_lift-.5*fall)
		boot.rotation=Vector3(.37*_lift+.19*gait+1.43*fall,-side*.14,.16*side*_lift)
		boot.position.z -= (.2-.13*side)*weight
		boot.rotation.x += (.42-.24*side)*weight
		if sliding:
			boot.rotation.x+=.42
			boot.position.z-=.2
	var committed := _elite and Duel.LOCK_LEAD.has(action)
	if committed and strike:
		_elite_attack(action, frame, duration)
	if _impact_steps>0:
		_react(attacking or committed or broken or down)
	match action:
		&"stun", &"paralyzed": _controlled(action,frame,duration)
		&"launched", &"kick1_hit", &"kick2_hit", &"kick3_hit": _juggle(action,frame)
		&"grabbed", &"down": _throw(action,frame)
		&"slam_defeat": _throw(&"down",mini(frame,Lotus.RELEASE))
	# Join the final shoulder and fist positions once, after all pose layers.
	for i in 2:
		var side := -1. if i==0 else 1.
		var arm := _arms[i]
		arm.position = _chest.transform * Vector3(side*.31,.155,0)
		var reach := _hands[i].position - arm.position
		var up := Vector3.FORWARD if absf(reach.normalized().y) > .98 else Vector3.UP
		arm.basis = Basis.looking_at(reach, up) * Basis.from_scale(Vector3(1, 1, reach.length()))
	scale=Vector3.ONE*maxf(.001,1.-fade)


func _controlled(action: StringName, frame: int, duration: int) -> void:
	var kneel := action==&"paralyzed"
	var weight := smoothstep(-2,7 if kneel else 4,frame)*(1.-smoothstep(duration-7,duration,frame))
	var beat := sin(PI*clampf(frame/10.,0.,1.))
	if kneel:
		# The lead leg buckles. Catch the weight on both fists, then settle.
		var sink := .395*weight + .045*beat
		_chest.position += Vector3(.07*weight,-sink,-.135*weight)
		_chest.rotation += Vector3(-.86,.13,.10)*weight
		_head.rotation.x -= .62*weight
	else:
		# Snap upright before clutching the struck shoulder. Keep the boots
		# planted and the head high enough to see the opening for a launcher.
		_chest.position += Vector3(-.055,.035,.06)*weight
		_chest.rotation += Vector3(.19+.19*beat,.51,-.23)*weight
		_head.rotation += Vector3(-.37,-.32,-.28)*weight
	for i in 2:
		var side := 1. if i else -1.
		var reach := Vector3(-.25,1.13,-.39) if i else Vector3(-.67,.445,.13)
		if kneel:
			reach = Vector3(.52*side,.209,-.51-.19*i)
			_feet[i].rotation.x += (1.35 if i else .92)*weight
			_feet[i].position += Vector3(.055*side,.112,.31 if i else .12)*weight
			_hands[i].rotation = _hands[i].rotation.lerp(Vector3(0,.13*side,0),weight)
		_hands[i].position = _hands[i].position.lerp(reach,weight)


func _juggle(action: StringName, frame: int) -> void:
	var force := 1.-smoothstep(1,6,frame)
	var spin := -.92*force if action==&"kick2_hit" else 0.
	var arch := .82*force if action==&"kick3_hit" else 0.
	var thrust := .16*force if action==&"kick1_hit" else 0.
	# The launch comes from behind. Keep the back exposed to the next
	# instep instead of curling the shoulders back into the attacker's head.
	_chest.position.z = -.065-thrust
	_chest.rotation.x = -.28-arch-thrust
	_chest.rotation += Vector3(0,spin,spin*.60)
	_head.rotation += Vector3(-.28*arch,.42*spin,0)
	for i in 2:
		var side := 1. if i else -1.
		_hands[i].position += Vector3(side*.14,.18*arch,-.24+.55*side*spin)
		_feet[i].position.z = .32-side*.18*spin
		_feet[i].rotation.x = -.59+.28*side


func _throw(action: StringName, frame: int) -> void:
	_lift = 0.
	_landing = 0.
	var down := action==&"down"
	var turn := Lotus.topple(frame,_elite) if down else Lotus.turn(frame,true)
	var inverted := 1. if down else smoothstep(0,Lotus.INVERT,frame)
	var tuck := smoothstep(0,Lotus.RELEASE,frame) if down else 0.
	var spread := 1.-tuck if down else smoothstep(0,Lotus.IMPACT,frame)
	var stand := smoothstep(11,23,frame) if down else 0.
	var chest := Transform3D(turn.basis, turn * Lotus.CHEST)
	_chest.transform = chest.interpolate_with(_chest.transform,stand)
	# The gilded fins project further than the plain helmet.
	var neck := .53 if _elite else .581
	var head := Vector3(0,lerpf(.52,neck,inverted*(1.-tuck)),.095*tuck if _elite else 0.)
	_head.position = head.lerp(_head.position,stand)
	_head.rotation = Vector3.ZERO.lerp(_head.rotation,stand)
	for i in 2:
		var side := 1. if i else -1.
		var hand := Transform3D(Basis(Vector3.RIGHT,.44*(1.-tuck)),
				Vector3((.73+.12*spread)*side,.69-.19*spread,-.085+.22*spread+.15*tuck))
		var foot := Transform3D(Basis.from_euler(Vector3(-.17*spread,-.13*side,-.15*side*spread)),
				Vector3(side*(.19+.057*spread),.038+.29*tuck,.045+.12*tuck-.122*side*spread))
		_hands[i].transform = (turn*hand).interpolate_with(_hands[i].transform,stand)
		_feet[i].transform = (turn*foot).interpolate_with(_feet[i].transform,stand)
		_feet[i].position.y += .18*sin(PI*stand)
