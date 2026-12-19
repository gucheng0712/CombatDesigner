@tool
extends RefCounted
## The Warden keeps the same reaction, throw and Hit Stop clocks as the
## smaller court guards. The two hands drive a single rigid striking tool.
const Court := preload("courtyard.gd")
const IRON := Color("212337")
const STEEL := Color("41465f")
const RED := Color("a6202c")
const CORD := Color("ff662e")
const EDGE := Color("ffcf76")
const BRONZE := Color("bb702b")
const SPLIT_STEP := 7
var _pauldrons: Array[MeshInstance3D] = []
var _shins: Array[MeshInstance3D] = []
var _sleeves: Array[MeshInstance3D] = []
var _plates: Array[Node3D] = []
var _core: MeshInstance3D
var _hammer: MeshInstance3D
var _gold := StandardMaterial3D.new()
var _light := StandardMaterial3D.new()
var _vow := StandardMaterial3D.new()
var _midpoint := -1
var _break_age := -1
var _shattered := false
var _broken := false
var close_guard := 0.
var beat: CDBehaviorTrack


func _replace(rig, joint: MeshInstance3D, id: StringName, blocks: Array) -> void:
	var shell: MeshInstance3D = rig._part(rig,id,rig._stone,blocks)
	joint.mesh = shell.mesh
	shell.free()


func equip(rig) -> void:
	for mat in [_gold,_light,_vow]:
		mat.vertex_color_use_as_albedo = true
		mat.metallic = .33
		mat.roughness = .38
		mat.emission_enabled = true
	rig._stone.metallic = .29
	rig._stone.roughness = .43
	_light.albedo_color = Color("d54611")
	_replace(rig,rig._chest,&"warden_chest",[
		[Vector3(0,.06,0),Vector3(.79,.65,.52),IRON,.16],
		[Vector3(0,.10,-.04),Vector3(.84,.39,.556),STEEL,.15],
		[Vector3(0,.23,-.03),Vector3(.87,.055,.61),EDGE,.13],
		[Vector3(0,-.19,0),Vector3(.745,.13,.57),BRONZE,.092],
		[Vector3(0,-.31,0),Vector3(.78,.145,.58),RED,.09],
		[Vector3(0,-.42,0),Vector3(.8,.13,.553),IRON,.083],
		[Vector3(0,-.3,-.30),Vector3(.19,.19,.084),EDGE,.04],
		[Vector3(0,.39,0),Vector3(.65,.16,.60),RED,.16]])
	_replace(rig,rig._head,&"warden_mask",[
		[Vector3(0,.014,0),Vector3(.565,.56,.53),IRON,.115],
		[Vector3(0,-.12,-.163),Vector3(.42,.23,.287),BRONZE,.07],
		[Vector3(0,-.143,-.24),Vector3(.24,.21,.18),IRON,.051],
		[Vector3(0,.12,.025),Vector3(.69,.31,.64),STEEL,.13],
		[Vector3(0,.06,0),Vector3(.752,.075,.675),EDGE,.09],
		[Vector3(0,.265,.044),Vector3(.48,.158,.49),IRON,.11],
		[Vector3(0,.353,.078),Vector3(.225,.101,.21),BRONZE,.041]])
	rig._head.get_child(0).position = Vector3(0,-.026,-.312)
	rig._head.get_child(0).scale = Vector3(2.15,.64,.8)
	var seal: MeshInstance3D = rig._part(rig._chest,&"warden_seal",_light,[
		[Vector3.ZERO,Vector3(.213,.213,.069),EDGE,.035],
		[Vector3(0,0,-.027),Vector3(.135,.135,.06),CORD,.022]])
	seal.position = Vector3(0,.099,-.32)
	seal.rotation.z = PI*.25
	for i in 2:
		var side := float(i*2-1)
		var fin: MeshInstance3D = rig._part(rig._head,&"warden_crest",_gold,[
			[Vector3.ZERO,Vector3(.112,.427,.18),BRONZE,.042],
			[Vector3(0,.22,0),Vector3(.072,.212,.136),EDGE,.029]])
		fin.position = Vector3(.326*side,.248,-.155)
		fin.rotation = Vector3(.49,0,-.533*side)
		var shoulder: MeshInstance3D = rig._part(rig._chest,&"warden_pauldron",_vow,[
			[Vector3(0,-.155,.014),Vector3(.457,.114,.595),RED,.085],
			[Vector3(0,-.05,0),Vector3(.504,.123,.64),STEEL,.09],
			[Vector3(0,.019,0),Vector3(.526,.057,.659),EDGE,.096],
			[Vector3(0,.123,0),Vector3(.523,.195,.673),BRONZE,.105],
			[Vector3(0,.231,0),Vector3(.424,.095,.562),EDGE,.075],
			[Vector3(0,.285,0),Vector3(.217,.113,.34),IRON,.062]])
		shoulder.position = Vector3(.515*side,.226,.011)
		_pauldrons.append(shoulder)
		var split: MeshInstance3D = rig._part(rig._chest,&"warden_skirt",rig._stone,[
			[Vector3.ZERO,Vector3(.409,.14,.624),STEEL,.083],
			[Vector3(0,-.121,.026),Vector3(.40,.103,.621),IRON,.067],
			[Vector3(0,-.204,.051),Vector3(.37,.084,.607),BRONZE,.042]])
		split.position = Vector3(.25*side,-.432,.015)
		split.rotation.z = side*.37
		_replace(rig,rig._feet[i],&"warden_boot",[
			[Vector3(0,.24,0),Vector3(.312,.364,.338),STEEL,.077],
			[Vector3(0,.36,0),Vector3(.346,.107,.36),BRONZE,.078],
			[Vector3(0,.158,-.056),Vector3(.34,.178,.522),IRON,.058],
			[Vector3(0,.067,-.066),Vector3(.354,.13,.548),STEEL,.043]])
		_replace(rig,rig._hands[i],&"warden_grip",[
			[Vector3.ZERO,Vector3(.28,.297,.296),IRON,.062],
			[Vector3(0,.026,-.115),Vector3(.285,.198,.12),BRONZE,.035]])
		_replace(rig,rig._arms[i],&"warden_sleeve",[
			[Vector3(0,0,-.51),Vector3(.257,.262,1.12),IRON,.06],
			[Vector3(0,0,-.68),Vector3(.32,.31,.63),STEEL,.07]])
		_sleeves.append(rig._part(rig,&"warden_brace",_vow,[
			[Vector3(0,0,-.52),Vector3(.313,.325,.95),STEEL,.064],
			[Vector3(0,0,-.73),Vector3(.326,.351,.22),BRONZE,.047]]))
		_shins.append(rig._part(rig,&"warden_greave",rig._stone,[
			[Vector3(0,0,-.48),Vector3(.29,.323,1.087),IRON,.08],
			[Vector3(0,0,-.84),Vector3(.318,.329,.364),RED,.064]]))
	_build_bell(rig)
	_build_hammer(rig)
	state(1,-1,false,false)


func _build_bell(rig) -> void:
	var bell := Node3D.new()
	rig._chest.add_child(bell)
	bell.position = Vector3(0,.125,.596)
	bell.rotation.x = -.45
	_core = Court.cylinder(bell,.438,.25,.94,Vector3.ZERO,_light,12)
	Court.cylinder(bell,.28,.18,.22,Vector3.UP*.575,Court.material("863e22",.36,.42))
	Court.sphere(bell,.14,.30,Vector3.UP*.68,Court.material("fcc86d",.37,.4))
	# A ring of separate cast bronze plates can open without scaling the
	# warrior's body. The bands are interrupted by a shard on each side.
	for i in 12:
		var mount := Node3D.new()
		bell.add_child(mount)
		mount.rotation.y = i*TAU/12.
		var plate: MeshInstance3D = rig._part(mount,&"warden_bell_plate",_gold,[
			[Vector3(0,.259,.351),Vector3(.199,.51,.138),BRONZE,.024],
			[Vector3(0,.437,.366),Vector3(.21,.066,.17),EDGE,.025],
			[Vector3(0,.028,.417),Vector3(.239,.094,.169),EDGE,.025],
			[Vector3(0,-.225,.448),Vector3(.273,.45,.151),BRONZE,.028],
			[Vector3(0,-.457,.489),Vector3(.294,.129,.175),EDGE,.032],
			[Vector3(0,-.208,.526),Vector3(.093,.129,.046),IRON,.019]])
		_plates.append(plate)


func _build_hammer(rig) -> void:
	_hammer = rig._part(rig,&"warden_hammer",_gold,[
		[Vector3(0,.385,0),Vector3(.112,1.786,.112),IRON,.036],
		[Vector3(0,-.472,0),Vector3(.176,.153,.168),BRONZE,.034],
		[Vector3(0,.677,0),Vector3(.178,.159,.179),RED,.042],
		[Vector3(0,.759,0),Vector3(.195,.072,.186),EDGE,.033],
		[Vector3(0,1.099,0),Vector3(.941,.574,.601),STEEL,.122],
		[Vector3(0,1.409,0),Vector3(.294,.127,.265),BRONZE,.045],
		[Vector3(0,1.099,0),Vector3(.235,.625,.641),RED,.07]])
	for s in [-1,1]:
		var cap: MeshInstance3D = rig._part(_hammer,&"warden_hammer_face",_gold,[
			[Vector3.ZERO,Vector3(.189,.646,.681),BRONZE,.072],
			[Vector3.ZERO,Vector3(.213,.56,.564),EDGE,.051],
			[Vector3.ZERO,Vector3(.234,.367,.35),IRON,.052]])
		cap.position = Vector3(s*.411,1.099,0.)
		var badge: MeshInstance3D = rig._part(_hammer,&"warden_stud",_light,[
			[Vector3.ZERO,Vector3(.24,.239,.051),EDGE,.035]])
		badge.position = Vector3(0,1.099,s*.326)
		badge.rotation.z = PI*.25


func state(phase: int, age: int, armored: bool, broken: bool, break_age := -1) -> void:
	_midpoint = age if phase == 2 else -1
	_break_age = break_age if broken else -1
	_shattered = phase == 2
	_broken = broken
	var crack := smoothstep(SPLIT_STEP-1,SPLIT_STEP+6,_midpoint)
	var flash := crack*(1.-smoothstep(13,27,_midpoint))
	_core.visible = crack > 0.
	_gold.albedo_color = Color("ff9a6a") if _shattered else Color.WHITE
	_gold.emission = Color(.46,.13,.012)*flash
	_light.emission = Color(2.73,.049,.003)*(.23+.77*crack)+Color(2.,1.2,.35)*flash
	_vow.emission = Color(2.1,1.06,.18) if armored else Color.BLACK
	if _broken:
		var burst := 1.-smoothstep(2,15,_break_age) if _break_age >= 0 else 0.
		_vow.emission = Color(.01,.53,.78)*(.16+.84*burst)
	for i in _plates.size():
		var plate: Node3D = _plates[i]
		# Fan the outer ribs above the shoulder line, leaving the inner
		# plates close to the back so they never stab through the chest.
		var angle := i*TAU/12.
		var free := smoothstep(-.85,-.05,cos(angle))
		var spread := absf(sin(angle))*free
		var jolt := (.12*free+.38*spread)*flash
		plate.position.z = ((.054+.052*(i%3))*free+.23*spread)*crack+jolt
		plate.position.y = (.106*sin(i*3.)*free+.144*spread)*crack+.66*jolt
		plate.rotation.x = -.36*crack*(i%2)*free-jolt


func bind(definition: CDBehaviorDef) -> void:
	beat = null
	for track: CDBehaviorTrack in definition.tracks:
		if track.kind in [&"spawn",&"attack"]:
			beat = track
			return


func pose(rig, action: StringName, frame: int, duration: int) -> void:
	var chest: MeshInstance3D = rig._chest
	var head: MeshInstance3D = rig._head
	var recoil := action in [&"hurt",&"stagger",&"stun",&"mage_stagger"]
	chest.position.y += .44 if action != &"dead" else .44*(1.-smoothstep(1,26,frame))
	head.position.y += .119
	head.rotation.x -= .17
	# Relaxed, asymmetric guard stance. Both hands grasp the same haft.
	var grip := Vector3(-.42,1.02,-.49).lerp(Vector3(-.58,.88,-.29),close_guard)
	var axis := Vector3(-.13,.47,-.873).lerp(Vector3(-.71,.32,-.44),close_guard).normalized()
	var cross := Vector3(.19,.93,.36)
	var angle := .0
	var weight := 0.
	var step := 0.
	var armed := action in [&"ram",&"sweep",&"bell",&"crush"] and beat != null
	if armed:
		var first := beat.start_frame
		var raised := smoothstep(0,first*.65,frame)
		var drop := smoothstep(first-(12 if action==&"ram" else 9),first,frame)
		var recover := smoothstep(beat.end_frame+3,duration-1,frame)
		var load := raised*(1.-drop)
		var hit := drop*(1.-recover)
		weight = load+hit
		var reach := Vector3(-.64,1.6,.1)
		var wind := Vector3(.13,.91,.45)
		var goal := Vector3(-.54,.98,-.52)
		var swing := Vector3(-.23,.56,-.78)
		match action:
			&"ram":
				chest.rotation += Vector3(-.34,.76,-.20)*load+Vector3(-.84,1.1,-.18)*hit
				chest.position += Vector3(.13,-.26,.19)*load+Vector3(-.025,-.17,-.43)*hit
				reach = Vector3(.32,.88,-.35)
				wind = Vector3(.62,.24,.79)
				goal = Vector3(.27,.85,-.21)
				swing = Vector3(.72,.15,.68)
				step = hit*.31
			&"crush":
				chest.rotation.x += .39*load-.76*hit
				chest.position += Vector3(0,.083,.14)*load+Vector3(0,-.28,-.27)*hit
				reach = Vector3(-.196,1.94,-.23)
				wind = Vector3(.16,.86,.49)
				goal = Vector3(-.153,.676,-.56)
				swing = Vector3(.17,-.20,-.98)
				# Lower the head along a forward arc rather than passing through the mask.
				wind = Vector3(.16,cos(.51-2.28*drop),sin(.51-2.28*drop))
				swing = wind
				cross = Vector3(0,-wind.z,wind.y)
				step = .27*hit
			&"bell":
				chest.rotation += Vector3(-.16,-.72,.037)*load+Vector3(.23,.07,.15)*hit
				reach = Vector3(-.814,1.14,-.48)
				wind = Vector3(-.56,.67,-.57)
				goal = Vector3(-.86,1.11,.12)
				swing = Vector3(.021,.44,.95)
				cross = Vector3(-1,0,0)
			&"sweep":
				var progress := clampf(float(frame+1-first)/maxi(1,beat.end_frame-first),0.,1.)
				var region := beat.regions[0] as CDAttackRegion
				angle = region.yaw_at(progress)
				chest.rotation.y += angle*weight*.68
				chest.position.y -= weight*.18
				reach = Vector3(0,1.21,-.462).rotated(Vector3.UP,angle)
				goal = Vector3(0,.943,-.576).rotated(Vector3.UP,angle)
				wind = Vector3(0,.29,-1).rotated(Vector3.UP,angle)
				swing = Vector3.FORWARD.rotated(Vector3.UP,angle)
				cross = Vector3.RIGHT.rotated(Vector3.UP,angle)
				step = .31*weight
		grip = grip.lerp(reach,raised).lerp(goal,drop).lerp(grip,recover)
		axis = axis.lerp(wind,raised).lerp(swing,drop).lerp(axis,recover).normalized()
		head.rotation.y -= chest.rotation.y*.54
	if _midpoint >= 0 and _midpoint < 36 and not armed:
		# Brace low, then throw the shoulders open as the bronze splits.
		var release := smoothstep(SPLIT_STEP-1,13,_midpoint)
		var brace := smoothstep(0,SPLIT_STEP-1,_midpoint)*(1.-release)
		var arch := release*(1.-smoothstep(18,35,_midpoint))
		chest.position += Vector3(0,-.19,-.11)*brace+Vector3(0,.105,.18)*arch
		chest.rotation += Vector3(-.47,.18,0)*brace+Vector3(.44,-.27,.09)*arch
		head.rotation.x += .17*arch-.23*brace
		grip += Vector3(.25,-.31,-.13)*brace+Vector3(-.12,.25,.16)*arch
		axis = axis.lerp(Vector3(-.89,.31,-.33),arch).normalized()
		weight += 1.9*arch
	if _broken and not armed and action in [&"idle",&"broken",&"hurt",&"stagger"]:
		# Let the first impact kick the guard open before the hammer
		# drops. A scrubbed replay without an age shows the settled pose.
		var flinch := 1.-smoothstep(2,10,_break_age) if _break_age >= 0 else 0.
		chest.position += Vector3(-.088,-.267,-.054)*(1.-flinch)
		chest.rotation += Vector3(-.44,.16,.13).lerp(Vector3(.29,-.19,-.09),flinch)
		head.rotation.x -= .36-.56*flinch
		grip += Vector3(-.08,-.34,.0).lerp(Vector3(-.14,.17,.13),flinch)
		weight += 1.85*flinch
	if recoil:
		grip.z += .23
		axis = Vector3(-.84,.02,-.51)
	for i in 2:
		var sign_x := float(i*2-1)
		_pauldrons[i].rotation.z = sign_x*(-.18+weight*.31)
		rig._feet[i].position += Vector3(.112*sign_x,0.,(.149+step)*sign_x)
		var hand: MeshInstance3D = rig._hands[i]
		hand.position = grip+axis*(.388 if i else .0)
		hand.rotation = Vector3(-.1,angle,.0)
	_hammer.basis = _haft(axis,cross)


func _haft(axis: Vector3, across: Vector3) -> Basis:
	var normal := across.cross(axis).normalized()
	if normal.is_zero_approx():normal = axis.cross(Vector3.RIGHT).normalized()
	return Basis(axis.cross(normal),axis,normal)


func _link(part: Node3D, from: Vector3, to: Vector3) -> void:
	part.position = from
	var span := to-from
	if span.length_squared() < .00001:return
	part.basis = Basis.looking_at(span,Vector3.FORWARD if absf(span.normalized().y)>.98 else Vector3.UP)
	part.scale.z = span.length()


func join(rig) -> void:
	# Refit the upper and lower arms after parry recoil and air captures
	# have displaced the hands. The haft never floats free of the grip.
	var grip: Vector3 = rig._hands[0].position
	var axis := grip.direction_to(rig._hands[1].position)
	_hammer.position = grip
	if not axis.is_zero_approx():_hammer.basis = _haft(axis,_hammer.basis.x)
	for i in 2:
		var side := float(i*2-1)
		var shoulder: Vector3 = rig._chest.transform * Vector3(side*.435,.194,0)
		var palm: Vector3 = rig._hands[i].position
		var curl := 1.-smoothstep(.39,1.13,shoulder.distance_to(palm))
		var elbow := shoulder.lerp(palm,.51)+Vector3(.19*side,-.245,.207)*curl
		_link(rig._arms[i],shoulder,elbow)
		_link(_sleeves[i],elbow,palm)
		_link(_shins[i],rig._chest.transform*Vector3(.214*side,-.33,0),rig._feet[i].transform*Vector3.UP*.306)
