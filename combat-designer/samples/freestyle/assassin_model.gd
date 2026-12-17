@tool
extends Node3D
## Original segmented rig in metres. Solid parts share vertex-coloured meshes
## across the live actor and Timeline. The local forward direction is -Z.
const Golem = preload("training_golem.gd")
const INK := Color("18172b")
const CLOTH := Color("373559")
const HOOD := Color("514780")
const TRIM := Color("9276d4")
const SILK := Color("e32665")
const HEM := Color("ff598b")
const ICE := Color("8ffaff")
const BRASS := Color("f8ac59")
const EDGE := .54
const TOE := Vector3(0, -.035, -.225)

static var _meshes := {}
var surface := ShaderMaterial.new()
var hidden_stance := false:
	set(value):
		hidden_stance = value
		surface.set_shader_parameter("concealed",value)
var rig := Node3D.new()
var torso: MeshInstance3D
var hood: MeshInstance3D
var dagger: MeshInstance3D
var thighs: Array[MeshInstance3D] = []
var shins: Array[MeshInstance3D] = []
var boots: Array[MeshInstance3D] = []
var arms: Array[MeshInstance3D] = []
var sleeves: Array[MeshInstance3D] = []
var gloves: Array[MeshInstance3D] = []
var ribbons: Array[MeshInstance3D] = []
var _log: Node3D
var _log_at := Transform3D.IDENTITY
var _log_age := 0


# The same bevel as the sparring dolls, with elliptical profiles for the cowl,
# wraps and blade. A profile row is height, two radii and a fore/aft offset.
func _part(parent: Node3D, key: StringName, blocks: Array, profile: Array = [],
		tint := CLOTH, sides := 12) -> MeshInstance3D:
	if not _meshes.has(key):
		var mesh := SurfaceTool.new()
		mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
		for block: Array in blocks:
			Golem._block(mesh, block[0], block[1], block[2], block[3])
		mesh.set_color(tint.srgb_to_linear())
		var prev := PackedVector3Array()
		for row: Vector4 in profile:
			var ring := PackedVector3Array()
			for n in sides:
				var a := TAU*n/sides
				ring.append(Vector3(row.y*sin(a),row.x,row.w-row.z*cos(a)))
			if not prev.is_empty():
				for n in sides:
					var m := (n+1)%sides
					var normal := (ring[n]-prev[n]).cross(ring[m]-prev[m])
					if normal.is_zero_approx(): normal = (ring[n]-prev[n]).cross(prev[m]-prev[n])
					mesh.set_normal(normal.normalized())
					for vertex: Vector3 in [prev[n],ring[m],ring[n],prev[n],prev[m],ring[m]]:
						mesh.add_vertex(vertex)
			prev = ring
		_meshes[key] = mesh.commit()
	var node := MeshInstance3D.new()
	node.mesh = _meshes[key]
	node.material_override = surface
	parent.add_child(node)
	return node


func build() -> void:
	surface.shader = preload("assassin.gdshader")
	add_child(rig)
	torso = _part(rig,&"jacket",[
		[Vector3(0,0,0),Vector3(.42,.20,.30),INK,.086],
		[Vector3(0,.095,0),Vector3(.45,.10,.34),SILK,.091],
		[Vector3(0,.107,-.172),Vector3(.09,.086,.04),BRASS,.016],
		[Vector3(0,.32,0),Vector3(.51,.23,.34),CLOTH,.098],
		[Vector3(0,.424,-.01),Vector3(.53,.15,.44),SILK,.135],
		[Vector3(0,.461,-.012),Vector3(.535,.052,.45),HEM,.141],
		[Vector3(0,.425,.24),Vector3(.22,.18,.16),HEM,.065]],
		[Vector4(0,.225,.16,0),Vector4(.175,.19,.147,0),Vector4(.39,.247,.193,0)])
	var sash := _part(torso,&"sash",[[Vector3.ZERO,Vector3(.088,.384,.042),TRIM,.018]])
	sash.position = Vector3(0,.266,-.16)
	sash.rotation.z = -.86
	hood = _part(rig,&"hood",[
		[Vector3(0,-.066,-.185),Vector3(.557,.37,.35),INK,.14],
		[Vector3(0,-.159,-.241),Vector3(.53,.158,.29),CLOTH,.113],
		[Vector3(0,-.106,-.25),Vector3(.518,.037,.284),TRIM,.088]],
		[Vector4(-.262,0,0,.024),Vector4(-.242,.315,.285,.027),
			Vector4(.003,.352,.36,.019),Vector4(.169,.321,.315,.04),
			Vector4(.275,.245,.244,.062),Vector4(.333,.101,.105,.102),
			Vector4(.358,0,0,.158)],HOOD)
	var crest := _part(hood,&"crest",[[Vector3.ZERO,Vector3(.103,.10,.042),BRASS,.015],
		[Vector3(0,0,-.022),Vector3(.056,.055,.032),ICE,.012]])
	crest.position = Vector3(0,.096,-.329)
	crest.rotation = Vector3(-.27,0,PI*.25)
	var band := _part(hood,&"band",[],[Vector4(.04,.356,.367,.023),
		Vector4(.116,.343,.349,.031)],CLOTH)
	_part(band,&"piping",[],[Vector4(.113,.344,.35,.031),
		Vector4(.135,.338,.342,.033)],TRIM)
	var knot := _part(hood,&"knot",[[Vector3.ZERO,Vector3(.121,.111,.08),BRASS,.024],
		[Vector3(0,0,.04),Vector3(.068,.059,.052),SILK,.018]])
	knot.position = Vector3(0,.076,.371)
	knot.rotation.z = PI*.25
	for side: float in [-1.,1.]:
		var eye := _part(hood,&"eye",[[Vector3.ZERO,Vector3(.115,.045,.045),ICE,.019]])
		eye.position = Vector3(.114*side,-.025,-.355)
		eye.rotation.z = side*.29
		var clasp := _part(hood,&"clasp",[[Vector3.ZERO,Vector3(.084,.203,.103),TRIM,.039],
			[Vector3(0,-.079,0),Vector3(.095,.057,.11),BRASS,.018]])
		clasp.position = Vector3(side*.30,-.013,-.143)
		clasp.rotation.z = -side*.29
		thighs.append(_part(rig,&"thigh",[
			[Vector3(0,.5,0),Vector3(.196,1.08,.208),INK,.071],
			[Vector3(0,.55,0),Vector3(.202,.18,.217),HOOD,.064]]))
		shins.append(_part(rig,&"shin",[
			[Vector3(0,.5,0),Vector3(.182,1.,.181),CLOTH,.068],
			[Vector3(0,.158,0),Vector3(.21,.34,.224),TRIM,.072],
			[Vector3(0,.348,0),Vector3(.197,.10,.20),BRASS,.043]]))
		boots.append(_part(rig,&"boot",[
			[Vector3(0,0,-.051),Vector3(.19,.149,.346),INK,.052],
			[Vector3(0,-.055,-.051),Vector3(.20,.055,.357),TRIM,.045],
			[Vector3(0,.018,.0),Vector3(.204,.061,.216),SILK,.039]]))
		arms.append(_part(rig,&"arm",[
			[Vector3(0,.5,0),Vector3(.165,1.12,.164),INK,.063],
			[Vector3(0,.18,0),Vector3(.222,.67,.203),HOOD,.078],
			[Vector3(0,.42,0),Vector3(.226,.14,.209),TRIM,.071]]))
		sleeves.append(_part(rig,&"sleeve",[
			[Vector3(0,.5,0),Vector3(.17,1.06,.182),CLOTH,.048],
			[Vector3(0,.31,0),Vector3(.19,.41,.20),TRIM,.052],
			[Vector3(0,.84,0),Vector3(.178,.19,.183),BRASS,.051]]))
		gloves.append(_part(rig,&"hand",[[Vector3.ZERO,Vector3(.177,.185,.18),INK,.057]]))
		for j in 3:
			ribbons.append(_part(rig,&"tail" if j==2 else &"ribbon",[
				[Vector3(0,.5,0),Vector3(.136,1.09,.027),HEM if j==2 else SILK,.012],
				[Vector3(.056,.5,0),Vector3(.025,1.1,.032),HEM,.01]]))
	dagger = _part(rig,&"blade",[
		[Vector3(0,-.025,0),Vector3(.055,.328,.057),INK,.02],
		[Vector3(0,-.179,0),Vector3(.086,.051,.085),BRASS,.02],
		[Vector3(0,.106,0),Vector3(.255,.064,.084),BRASS,.025]],
		[Vector4(.13,.054,.031,0),Vector4(.226,.08,.032,0),Vector4(EDGE,.0,.0,0)],ICE,4)
	var fuller := _part(dagger,&"fuller",[[Vector3.ZERO,Vector3(.028,.218,.069),TRIM,.01]])
	fuller.position.y = .236


func blade_tip() -> Vector3:
	return dagger.to_global(Vector3.UP*EDGE)


func toe_tip(action: StringName) -> Vector3:
	var boot := boots[0] if action in [&"kick2", &"launch"] else boots[1]
	return boot.to_global(TOE)


# The clone stays behind in world space. Keep its clock on actor ticks so
# Hit Stop, F6 and F7 work without timers, tweens or a second simulation.
func decoy() -> void:
	if not _log:
		_log = Node3D.new()
		add_child(_log)
		_log.top_level = true
		var wood := surface.duplicate() as ShaderMaterial
		wood.set_shader_parameter("concealed",false)
		wood.set_shader_parameter("decoy",true)
		for i in 3:
			var piece := _part(_log,&"log_top" if i==2 else &"log",[
				[Vector3(0,0,0),Vector3(.52,.458,.52),Color("8c4827"),.144],
				[Vector3(0,.226,0),Vector3(.472,.016,.472),Color("ffc185"),.148],
				[Vector3(0,0,0),Vector3(.541,.12,.54),SILK if i==2 else BRASS,.138]])
			piece.material_override = wood
	_log.visible = true
	rig.visible = false
	_log_at = global_transform
	_log_age = 0
	_animate_decoy()


func _animate_decoy() -> void:
	if not _log or not _log.visible: return
	var t := smoothstep(2,19,_log_age)
	_log_age += 1
	for i in 3:
		var part := _log.get_child(i) as Node3D
		var offset := Vector3(.59*float(i-1)*t, (.24+.455*i)*(1.-t*t)+.23*sin(PI*t), (.41+.36*i)*t)
		part.global_transform = _log_at * Transform3D(Basis.from_euler(Vector3(i,-1.,1.-i)*t*2.1),offset)
		part.scale = Vector3.ONE*maxf(.01,1.-smoothstep(.46,1.,t))
	if t>=1.: _log.visible = false
