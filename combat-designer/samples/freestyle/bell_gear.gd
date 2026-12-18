@tool
extends RefCounted
## Court armour stays on the existing jointed rig, including during an air throw.
const Court := preload("courtyard.gd")
const BRASS := Color("fbc267")
const ENAMEL := Color("982e22")
const SLATE := Color("232d40")
var _ringer := false
var _beat: CDBehaviorTrack
var _lip: StandardMaterial3D
var _crown: Node3D
var _mallet: Node3D


func equip(rig, definition: CDBehaviorDef) -> void:
	_ringer = definition.behavior_id == &"bell"
	rig._stone.metallic = .24
	rig._stone.albedo_color = Color("96b3d3" if _ringer else "ddbb9b")
	rig._fists.albedo_color = Color("93aadc" if _ringer else "ffad6c")
	rig._eye.emission = Color(1.8, .47, .02)
	if _ringer:
		_bell(rig)
	else:
		for hand: MeshInstance3D in rig._hands:
			hand.scale = Vector3.ONE*1.16
			rig._part(hand, &"guard_plate", rig._fists, [
				[Vector3(0,0,-.216), Vector3(.468,.47,.266), ENAMEL,.088],
				[Vector3(0,.006,-.10), Vector3(.514,.52,.104), BRASS,.072],
				[Vector3(0,.04,.09), Vector3(.41,.425,.08), SLATE,.07],
				[Vector3(0,.042,-.342),Vector3(.37,.28,.06),BRASS,.045]])
		rig._part(rig._head, &"guard_brow", rig._stone, [
			[Vector3(0,.08,0),Vector3(.81,.116,.72),ENAMEL,.13],
			[Vector3(0,.08,-.368),Vector3(.146,.145,.045),BRASS,.028]])
	bind(rig,definition)


func bind(rig, definition: CDBehaviorDef) -> void:
	for track: CDBehaviorTrack in definition.tracks:
		if track.kind == (&"spawn" if _ringer else &"attack"):
			_beat = track
			if not _ringer:rig.strike = track
			return
	_beat = null


func _bell(rig) -> void:
	var bronze := Court.material("d17b27",.41,.47)
	var brass := Court.material("ffcf69",.28,.35)
	var dark := Court.material("532f25",.34,.63)
	_lip = Court.material("ffb52d",.25,.4)
	_lip.emission_enabled = true
	_crown = Node3D.new()
	rig._head.add_child(_crown)
	# Turn the dome into a flared temple bell. The eye slit remains exposed.
	Court.cylinder(_crown,.514,.439,.115,Vector3.UP*.127,bronze,16)
	Court.cylinder(_crown,.51,.518,.051,Vector3.UP*.063,_lip,16)
	Court.cylinder(_crown,.433,.344,.291,Vector3.UP*.313,bronze,16)
	Court.cylinder(_crown,.445,.438,.039,Vector3.UP*.209,brass,16)
	Court.cylinder(_crown,.36,.30,.07,Vector3.UP*.459,brass,16)
	Court.sphere(_crown,.30,.23,Vector3.UP*.489,bronze)
	Court.cylinder(_crown,.119,.088,.096,Vector3.UP*.627,dark)
	Court.sphere(_crown,.088,.16,Vector3.UP*.70,brass)
	for i in 8:
		var stud := Court.box(_crown,Vector3(.102,.105,.039),Vector3(0,.335,.389).rotated(Vector3.UP,PI*i/4.),brass)
		stud.rotation = Vector3(-.30,PI*i/4.,PI*.25)
	for hand: MeshInstance3D in rig._hands:hand.scale = Vector3.ONE*.77
	_mallet = Node3D.new()
	rig._hands[0].add_child(_mallet)
	var paint := Court.material("bc3427",.19)
	Court.cylinder(_mallet,.061,.048,1.24,Vector3.UP*.308,paint)
	Court.cylinder(_mallet,.073,.073,.111,Vector3.DOWN*.30,brass)
	Court.cylinder(_mallet,.175,.175,.425,Vector3.UP*.88,dark).rotation.z = PI*.5
	for side in [-1,1]:
		Court.cylinder(_mallet,.197,.197,.061,Vector3(.174*side,.88,0),brass).rotation.z = PI*.5
		Court.cylinder(_mallet,.146,.146,.066,Vector3(.24*side,.88,0),paint).rotation.z = PI*.5


func pose(rig, action: StringName, frame: int, duration: int) -> void:
	if _ringer:
		var swing := 0.
		var glow := 0.
		if action == &"bell" and _beat:
			var first := _beat.start_frame
			var lift := smoothstep(0,first*.56,frame)
			var ring := smoothstep(first-9,first,frame)
			var follow := smoothstep(first+2,duration-1,frame)
			var wind := lift*(1.-ring)
			var impact := ring*(1.-follow)
			swing = sin(maxf(0.,frame-first)*.86)*impact
			glow = wind*.53 + impact
			rig._chest.rotation += Vector3(.12,-.48,.11)*wind + Vector3(-.30,.35,-.16)*impact
			rig._head.rotation.x -= .32*wind
			var hand: MeshInstance3D = rig._hands[0]
			var ready := Vector3(-.77,1.47,.76)
			var hit := Vector3(-.67,1.07,-.29)
			hand.position = hand.position.lerp(ready,lift).lerp(hit,ring).lerp(hand.position,follow)
			hand.rotation = hand.rotation.lerp(Vector3(.65,.89,.28),lift).lerp(Vector3(0,0,-.18),ring).lerp(hand.rotation,follow)
			rig._hands[1].position += Vector3(.22,.31,-.38)*wind + Vector3(.15,-.1,.18)*impact
		_crown.rotation.z = .112*swing
		_lip.emission = Color(3.,.85,.026)*glow
		# Fold the crest and rotate the haft alongside the arm in a piledriver.
		var tucked := action in [&"down",&"grabbed",&"slam_defeat",&"dead",&"starfall_defeat"]
		_crown.scale.y = .34 if tucked else 1.
		_mallet.rotation.x = -1.35 if tucked else 0.
		return
	if not _beat or action != &"punch":return
	var load := smoothstep(0,_beat.start_frame*.62,frame)
	var thrust := smoothstep(_beat.start_frame-6,_beat.start_frame,frame)
	var recover := smoothstep(_beat.end_frame,duration-1,frame)
	var prep := load*(1.-thrust)
	var cross := thrust*(1.-recover)
	rig._chest.position += Vector3(.08,-.13,.104)*prep + Vector3(-.097,-.08,-.4)*cross
	rig._chest.rotation += Vector3(-.12,.70,.12)*prep + Vector3(-.43,-.79,-.12)*cross
	rig._head.rotation.y -= .5*(prep-cross)
	rig._fists.emission += Color(1.77,.135,.006)*(prep+.27*cross)
	for i in 2:
		var hand: MeshInstance3D = rig._hands[i]
		var reach := clampf(rig._guard_distance-.64,.59,1.64)
		var ready := Vector3(.35,1.11,-.57) if i else Vector3(-.72,1.12,.41)
		var hit := Vector3(.62,.74,.16) if i else Vector3(-.04,.94,-reach)
		hand.position = hand.position.lerp(ready,load).lerp(hit,thrust).lerp(hand.position,recover)
		hand.rotation += Vector3(.59*cross,-.18*prep,1.44*cross)
		rig._feet[i].position.z += (.17 if i else -.25)*(prep+cross)
