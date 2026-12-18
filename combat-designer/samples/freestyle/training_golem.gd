@tool
extends Node3D
## Articulated sparring stone. The match supplies facing, vertical travel and contacts.
const Duel = preload("elite_duel.gd")
const Lotus = preload("lotus_pose.gd")
const GuardGear = preload("bell_gear.gd")
const WardenGear = preload("warden_gear.gd")
const CHALK := Color("a4b0b7")
const STONE := Color("717f88")
const IRON := Color("303947")
const SLIT := Color("141d2c")
const MARK := Color("ff641d")
const MAGE_WEIGHT := {
	&"vault":1.31, &"sky_chase":.86, &"sky_arc":.9, &"sky_spin":1.12, &"sky_sting":1.32, &"meteor":1.48,
	&"point": .55, &"arc": .96, &"reel": .84, &"gale": 1.14,
	&"tide": .95, &"flow": 1.08, &"pierce": 1.14, &"pursue": .92,
	&"flare": 1.38, &"weight": 1.01, &"stone": 1.12, &"breaker": 1.23,
	&"riposte": 1.38, &"whorl": 1.18, &"ascend": 1.04,
	&"bolt_water": .47, &"bolt_wind": .53, &"bolt_fire": .82, &"bolt_earth": .96,
	&"weave": 1.18, &"finish": 1.35,
}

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
# Only the live court guards use a travelling stance. Each anchor is the
# transform of a boot on the deck, independent of the torso's heading.
var _soles: Array[Transform3D] = []
var _swing := 0
var _step_progress := 0.
var _step_target := Vector3.ZERO
var _first_step := true
var _flash := 0.
var _recoil := 0.
var _glint: StandardMaterial3D
var _impact_steps := 0
var _force := Vector3.ZERO
var _twist := 0.
var _mage_impact := false
var _deflected_strike: CDBehaviorTrack
var _deflect_age := -1
var _deflect_away := Vector3.BACK
var _deflect_start: Array[Vector3] = []
var _lift := 0.
var _landing := 0.
var _ice := 0.
var _caught: Array[Transform3D] = []
var strike: CDBehaviorTrack
var strike_from := 0
var _guard_distance := INF
var _tracking := &""
var _elite := false
var _gear: GuardGear
var _warden: WardenGear
var _mantle: MeshInstance3D


func make_warden() -> void:
	if _warden:return
	_warden = WardenGear.new()
	_warden.equip(self)
	pose(&"idle",0,1,Vector3.FORWARD,false)


func make_captain() -> void:
	if _mantle:return
	make_elite()
	_stone.albedo_color = Color("9e96d2")
	_fists.albedo_color = Color("ffdd96")
	_mantle = _part(_chest,&"captain_sun",_fists,[
		[Vector3(0,0,.02),Vector3(.596,.386,.851),Color("9f481d"),.12],
		[Vector3(0,.102,0),Vector3(.632,.064,.889),Color("ffd973"),.093],
		[Vector3(.02,.201,0),Vector3(.47,.118,.65),Color("ef9a36"),.08],
		[Vector3(0,.301,0),Vector3(.19,.173,.335),Color("32263d"),.033]])
	_mantle.position = Vector3(.567,.303,0)
	_part(_chest,&"captain_collar",_stone,[
		[Vector3(0,.277,0),Vector3(.832,.144,.658),Color("ad1036"),.13],
		[Vector3(.06,.068,.327),Vector3(.614,.496,.118),Color("781632"),.05]])


func make_guard(definition: CDBehaviorDef) -> void:
	if _gear:return
	_gear = GuardGear.new()
	_gear.equip(self, definition)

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


func prepare_strike(definition: CDBehaviorDef, frame: int, guard_distance := INF, tracking := false) -> void:
	_guard_distance = guard_distance
	_tracking = definition.behavior_id if tracking else &""
	if _warden:
		_warden.bind(definition)
		strike = _warden.beat
		return
	if _gear:
		_gear.bind(self,definition)
		return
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
	if strike == _deflected_strike:
		# Let this fist spring back early. The next windup owns its original
		# track, timing and telegraph even when both punches share an action.
		release = maxf(release, smoothstep(0, 4 if left else 8, _deflect_age))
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


# The parry kicks the fist outward on contact. Pose samples resume the
# recoil after hit stop and blend into the graph's planted stagger.
func deflect(force: Vector3) -> void:
	_deflected_strike = strike
	_deflect_age = 0
	_deflect_start = [_hands[0].position, _hands[1].position]
	var axes := global_basis if is_inside_tree() else basis
	_deflect_away = axes.orthonormalized().inverse() * force.normalized()
	_deflect_pose()
	_join_arms()


func _deflect_pose() -> void:
	var snap := lerpf(.40, 1., smoothstep(0, 3, _deflect_age))
	var recover := smoothstep(4, 14, _deflect_age)
	var beat := snap * (1. - recover)
	var both := not _deflected_strike or _deflected_strike.track_id == &"crush_strike"
	var lead := 0 if _gear or (_deflected_strike and _deflected_strike.track_id == &"flurry_left") else 1
	_chest.position += (_deflect_away * .21 + Vector3(-.08, .10, 0.)) * beat
	_chest.rotation += Vector3(.46, .63, .20) * beat
	_head.rotation += Vector3(.18, .16, .09) * beat
	for i in 2:
		if not both and i != lead:continue
		var lateral := (.5 if i else -.5) if both else -.58
		# Recover from the contact point even when the guard is released
		# or the other fist starts winding up mid-recoil.
		var goal := _deflect_start[i] + (_deflect_away * .77 + Vector3(lateral, .72, 0.)) * snap
		_hands[i].position = goal.lerp(_hands[i].position, recover)
		_hands[i].rotation += Vector3(.77, -.48 * lateral, .53) * beat
	_deflect_age += 1


# Keep the fists' authored warning colour. Only the armour catches the light.
func impact(action: StringName, force: Vector3) -> void:
	_mage_impact = MAGE_WEIGHT.has(action)
	var weight: float = MAGE_WEIGHT.get(action, .62)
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
	_twist = (.49 if _mage_impact else .32) * lateral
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
	# Even a resisted spear strike turns the shoulder. Keep the live fists
	# on their authored attack arcs until a successful deflection.
	var resistance := .53 if _mage_impact else .26
	var ease := smoothstep(0,9,_impact_steps) * (resistance if braced else 1.)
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


func _walk_guard(at: Vector3, travel: Vector3, old_yaw: float) -> void:
	var turn := angle_difference(old_yaw,rotation.y)
	var moving := travel.length() > .002 or absf(turn) > .03
	var root := Transform3D(Basis(Vector3.UP,rotation.y),at)
	var local := root.basis.inverse() * travel
	if _soles.is_empty():
		if not moving:return
		# Start on the leading foot. Keep the other heel at its previous
		# world location even during the first frame of a sidestep.
		var start := Transform3D(Basis(Vector3.UP,old_yaw),at-travel)
		for foot in _feet:_soles.append(start * foot.transform)
		_swing = 1 if local.x > 0. else 0
		_step_progress = 0.
		_first_step = true
	var direction := local.normalized()
	var lateral := absf(direction.x)
	var length := lerpf(.44,.23,lateral)
	var side := -1. if _swing == 0 else 1.
	# Short, wide side steps keep either foot on its own side. A retreat
	# reaches back along local +Z while the head keeps watching the player.
	var rest := Vector3(.18*side,0,0)
	var goal := rest + Vector3(.125*side*lateral,0,0) + direction*(.5*length)
	# Once a foot has left the ground it cannot change course instantly.
	if not moving:goal = rest
	_step_target = goal if _step_progress == 0. else _step_target.move_toward(goal,.055)
	# The first half-stride starts with both feet together; subsequent
	# strides cover the entire distance between the front and back stance.
	var pace := travel.length()/length * (1.65 if _first_step else 1.) + absf(turn)*.42
	_step_progress += clampf(pace,.072,.28) if moving else .22
	if _step_progress > .95:_step_progress = 1.
	var reach := smoothstep(0.,1.,_step_progress)
	var lift := sin(PI*_step_progress)
	var deck := root.inverse()
	# Adjust the travelling boot first when the feet would cross. Only a
	# tight pivot or abrupt reversal should push the support leg out of reach.
	for k in 2:
		var i := 1-_swing if k == 0 else _swing
		var boot := _feet[i]
		var plant := deck * _soles[i]
		if i == _swing:
			var landing := Transform3D(Basis(Vector3.UP,-side*.14),_step_target)
			boot.transform = plant.interpolate_with(landing,reach)
			boot.position.x = side * maxf(side*boot.position.x,.35+side*_feet[1-i].position.x)
			boot.position.y += .115 * lift
			boot.rotation.x += .19 * lift * direction.z
			boot.rotation.z -= .16 * lift * direction.x
		else:
			boot.transform = plant
		var sign_x := -1. if i == 0 else 1.
		boot.position.x = sign_x*clampf(sign_x*boot.position.x,-.04,.49)
		boot.position.z = clampf(boot.position.z,-.36,.36)
		_hands[i].position.z -= .52 * boot.position.z
		_hands[i].position.y += .25 * boot.position.y
	_chest.position += Vector3(-side*.035,.026,0)*lift
	_chest.rotation += Vector3(.10*direction.z,0,-.13*direction.x)*lift
	if _step_progress >= 1.:
		_soles[_swing] = root * _feet[_swing].transform
		_swing = 1-_swing
		_step_progress = 0.
		_first_step = false
		# Bring the trailing foot in after stopping, then release the anchors.
		if not moving and _feet[_swing].position.distance_to(-rest)<.005 and _step_target == rest:
			_soles.clear()


func pose(action: StringName, frame: int, duration: int, direction: Vector3, airborne: bool) -> void:
	var down := action in [&"dead",&"slam_defeat",&"starfall_defeat"]
	if action == &"mage_ice":
		# Capture the actual swing from the contact frame. The attack has
		# already been interrupted in the world and must not keep advancing.
		if _ice<1.:
			_caught.clear()
			for part: Node3D in [_chest,_head]+_hands+_feet:
				_caught.append(part.transform)
		_ice=1.
	elif _ice > 0.:
		_ice = move_toward(_ice, 0., .2) if action in [&"idle", &"hurt", &"stagger", &"mage_stagger"] else 0.
	var walking := action==&"idle" and not airborne
	var guard := _gear != null or _mantle != null
	var guard_walk := walking and guard
	var at := global_position if is_inside_tree() else Vector3.ZERO
	var step := 0. if not _last.is_finite() else at.distance_to(_last)
	var ground_step := guard_walk and _last.is_finite() and step <= .12 and _ice <= 0. and _lift <= .16
	var travel := (at-_last)*Vector3(1,0,1) if ground_step else Vector3.ZERO
	if not ground_step and not _soles.is_empty():_soles.clear()
	var pivot := guard and _last.is_finite() and _ice <= 0. and action in [&"idle",&"hurt",_tracking]
	_last=at
	var old_yaw := rotation.y
	if not down and action != &"mage_ice" and not direction.is_zero_approx():
		var facing := atan2(-direction.x, -direction.z)
		# Keep a guard from snapping through a half-turn on recovery.
		# The committed direction takes effect on the exact Timeline lock.
		if pivot:
			rotation.y = rotate_toward(old_yaw,facing,.42 if action == _tracking else .24)
		else:
			rotation.y = lerp_angle(rotation.y, facing, 1. - _ice) if _ice > 0. else facing
	_wave+=.077
	var idle := sin(_wave)
	if walking and not guard_walk:_stride+=minf(.42,step*8.3)
	var stride := sin(_stride)*clampf(step*40.,0.,1.) if walking and not guard_walk else 0.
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
	# The deflection supplies the first snap. Open the other shoulder,
	# then sink into a planted stagger before the enemy can turn again.
	var fling := (1.-smoothstep(4,14,frame)) if broken else 0.
	var buckle := smoothstep(5,16,frame)*(1.-smoothstep(duration-18,duration,frame)) if broken else 0.
	var rock := sin(PI*smoothstep(10,27,frame)) if broken else 0.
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
	_chest.position+=Vector3(-.06*buckle,.07*fling-.19*buckle-.06*rock,.17*fling-.17*buckle)
	_chest.rotation+=Vector3(.31*fling-.67*buckle-.14*rock,.14*fling-.20*buckle,.16*buckle)
	_head.rotation.x+=.24*fling-.42*buckle
	for i in 2:
		var side := -1. if i==0 else 1.
		var gait := side*stride
		var fist := _hands[i]
		fist.position=_chest.position+Vector3(side*(.471+.15*wind-.215*thrust+.064*stagger),
				-.09+.45*wind+.25*thrust+.087*stagger+.035*gait+.092*fall,.105*gait-.14+.46*wind-1.17*thrust+.18*stagger)
		fist.rotation=Vector3(-.51+.6*thrust+.77*wind-.25*stagger,.11*side,side*(-.093-.27*wind))
		fist.position+=Vector3(side*(.47*fling+.08*buckle),.41*fling-.18*buckle,.32*fling-.29*buckle)
		fist.position += Vector3(.16*side,-.17,.13)*weight
		fist.rotation.z+=side*(.61*fling-.23*buckle+.45*weight)
		var boot := _feet[i]
		boot.position=Vector3(side*.18,.091*maxf(gait,0.)+.18*_lift+.183*fall,.148*gait-.165*_lift-.5*fall)
		boot.rotation=Vector3(.37*_lift+.19*gait+1.43*fall,-side*.14,.16*side*_lift)
		boot.position.z -= (.2-.13*side)*weight
		boot.position.z += side*(.14*fling+.10*buckle)
		boot.rotation.x += (.42-.24*side)*weight
		if sliding:
			boot.rotation.x+=.42
			boot.position.z-=.2
	if ground_step:
		_walk_guard(at*Vector3(1,0,1),travel,old_yaw)
	var committed := _elite and Duel.LOCK_LEAD.has(action)
	# A ward can break posture on the same contact. Carry the fist into
	# the kneel even though the opponent has already left its attack node.
	if down or (_deflect_age >= 14 and (not committed or strike != _deflected_strike)):
		_deflected_strike = null
		_deflect_age = -1
	if committed and strike:
		_elite_attack(action, frame, duration)
	if _mantle:
		_mantle.rotation.z = -.17+.58*float(action==&"sweep")*sin(PI*frame/maxi(1,duration))
	if _warden:
		_warden.pose(self,action,frame,duration)
	if _gear:
		_gear.pose(self, action, frame, duration)
	if _deflect_age >= 0 and _deflect_age < 14 and not down:
		_deflect_pose()
	if _impact_steps>0:
		_react(attacking or committed or broken or down or action == &"mage_stagger")
	match action:
		&"mage_ground": _earth_slam(frame, duration)
		&"mage_dive":
			_earth_slam(frame,duration)
			# Catch the overhead blow on one shoulder, then roll out of
			# the landing, unlike the two-handed brace against earth.
			var roll:=sin(PI*smoothstep(0.,duration,frame))
			_chest.rotation.z+=.71*roll
			_chest.position.y+=.23*sin(PI*smoothstep(8.,17.,frame))
			_hands[1].position+=Vector3(.1,.27,.34)*roll
		&"mage_wind", &"mage_blast": _blown_back(action == &"mage_wind", frame, duration)
		&"mage_stagger":
			var sink := smoothstep(-2, 9, frame) * (1. - smoothstep(duration - 16, duration, frame))
			_kneel(sink, sin(PI * clampf(frame / 13., 0., 1.)))
		&"starfall_defeat": _starfall(frame)
		&"stun", &"paralyzed": _controlled(action,frame,duration)
		&"launched", &"kick1_hit", &"kick2_hit", &"kick3_hit": _juggle(action,frame)
		&"grabbed", &"down": _throw(action,frame)
		&"slam_defeat": _throw(&"down",mini(frame,Lotus.RELEASE))
	if _ice > 0.: _frozen_pose(_ice)
	if _ice > 0. or broken or action in [&"mage_ground", &"mage_dive", &"mage_wind", &"mage_blast"]:
		# Account for the elite's larger fists during landing and the toes
		# rotating towards the floor as the shins fold under the body.
		for part: MeshInstance3D in _hands + _feet:
			var bounds := part.transform * part.get_aabb()
			part.position.y -= minf(0., bounds.position.y)
	_join_arms()
	scale=Vector3.ONE*maxf(.001,1.-fade)


func _join_arms() -> void:
	if _warden:
		_warden.join(self)
		return
	for i in 2:
		var side := -1. if i==0 else 1.
		var arm := _arms[i]
		arm.position = _chest.transform * Vector3(side*.31,.155,0)
		var reach := _hands[i].position - arm.position
		var up := Vector3.FORWARD if absf(reach.normalized().y) > .98 else Vector3.UP
		arm.basis = Basis.looking_at(reach, up) * Basis.from_scale(Vector3(1, 1, reach.length()))


func _place(part: Node3D, at: Vector3, angles: Vector3, weight: float) -> void:
	# Absolute targets stop idle motion at full weight. Preserve the elite's fist scale.
	part.position = at.lerp(part.position, 1. - weight)
	part.rotation = angles.lerp(part.rotation, 1. - weight)


func _frozen_pose(weight: float) -> void:
	var parts:= [_chest,_head]+_hands+_feet
	for i in _caught.size():
		var part: Node3D=parts[i]
		part.transform=part.transform.interpolate_with(_caught[i],weight)


func _earth_slam(frame: int, duration: int) -> void:
	# Catch the fall on both fists. Draw the knees under the chest and push
	# up before lifting the supporting hand. The match owns the vertical drop.
	var steps := maxi(1, duration)
	var t := clampf(float(frame + 1) / steps, 0., 1.)
	var sink := smoothstep(0., minf(5., steps * .2), frame) * (1. - smoothstep(.59, 1., t))
	var plant := smoothstep(0., minf(4., steps * .15), frame)
	var rebound := sin(PI * clampf((t - .16) / .23, 0., 1.))
	_place(_chest, Vector3(0, .35 + .07 * rebound, -.14), Vector3(-1.3 + .14 * rebound, .08, .04), sink)
	_place(_head, Vector3(0, .53, .04), Vector3(-.14, -.12, 0), sink)
	for i in 2:
		var side := 1. if i else -1.
		var brace := plant * (1. - smoothstep(.79 if i else .68, 1., t))
		var palm := _hands[i]
		_place(palm, Vector3(.56 * side, .235 * palm.scale.y, -.56 - .12 * side), Vector3(0, .16 * side, 0), brace)
		_place(_feet[i], Vector3(.23 * side, 0, .38 + .07 * side), Vector3(-1.12, -.11 * side, 0), sink)


func _blown_back(wind: bool, frame: int, duration: int) -> void:
	# Wind alternates the trailing limbs through the arc. The fireball
	# drives both heels forward together, then lets them skid to a stop.
	var steps := maxi(1, duration)
	var t := clampf(float(frame + 1) / steps, 0., 1.)
	var weight := smoothstep(0., minf(5. if wind else 4., steps * .29), frame) * (1. - smoothstep(.71, 1., t))
	var sway := sin(frame * .31)
	var kick := cos(frame * .31)
	var snap := 1. - smoothstep(.18, .76, t)
	if wind:
		_place(_chest, Vector3(.06 * sway, .84, .12), Vector3(.84 + .14 * kick, .31 * sway, -.25 * kick), weight)
		_place(_head, Vector3(0, .52, -.02), Vector3(.3, -.24 * sway, .16 * kick), weight)
	else:
		_place(_chest, Vector3(0, .62 + .14 * snap, .2), Vector3(.58 + .46 * snap, -.18, -.1), weight)
		_place(_head, Vector3(0, .52, -.02), Vector3(.38 * snap, .16, 0), weight)
	for i in 2:
		var side := 1. if i else -1.
		if wind:
			_place(_hands[i], Vector3(.79 * side, .9 + .34 * sway * side, .32 * kick * side),
					Vector3(-.63 + .58 * kick * side, .18 * side, -.46 * side), weight)
			_place(_feet[i], Vector3(.26 * side, .26 - .12 * kick * side, -.12 + .3 * sway * side),
					Vector3(.35 - .61 * sway * side, -.22 * side, .15 * side), weight)
		else:
			_place(_hands[i], Vector3((.67 + .18 * snap) * side, .56 + .32 * snap, -.34 + .12 * side),
					Vector3(-.54, .35 * side, -.64 * side), weight)
			_place(_feet[i], Vector3(.23 * side, .13 + .16 * snap, -.38 - .18 * snap + .09 * side),
					Vector3(.75 + .31 * snap - .12 * side, -.18 * side, 0), weight)


func _kneel(sink: float, shock := 0.) -> void:
	# Posture, rather than the underlying AI animation, owns this pose.
	# Buckle on impact, then hold one fist on the floor until recovery.
	_chest.position += Vector3(-.095 * sink, -.31 * sink - .065 * shock, -.13 * sink)
	_chest.rotation += Vector3(-.59, .23, .14) * sink
	_head.rotation.x -= .36 * sink
	for i in 2:
		var fist := Vector3(.49, .31, -.51) if i else Vector3(-.64, .57, -.18)
		_hands[i].position = _hands[i].position.lerp(fist, sink)
		_hands[i].rotation.x += .64 * sink
	_feet[0].position.z += .26 * sink
	_feet[0].rotation.x += .75 * sink


func _starfall(frame: int) -> void:
	# Start in the exposed kneel. Brace against the deck before the low
	# skip, then compress again as the back lands at the end of the arc.
	_kneel(1. - smoothstep(4, 16, frame))
	var plant := smoothstep(0, 4, frame) * (1. - smoothstep(4, 9, frame))
	var land := smoothstep(24, 26, frame) * (1. - smoothstep(26, 31, frame))
	_chest.position.y -= .11 * plant + .054 * land
	_chest.rotation.x += .15 * land - .27 * plant
	_head.rotation.x -= .22 * land
	for i in 2:
		var side := -1. if i == 0 else 1.
		_hands[i].position = _hands[i].position.lerp(Vector3(.57 * side, .31, -.51), plant)
		_hands[i].position.x += side * (.23 * plant + .12 * land)
		_feet[i].position.y += .14 * plant + .08 * land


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
