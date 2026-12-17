extends SceneTree
## Headless geometry checks, independent of the camera, HUD and particle trails.
const View = preload("res://samples/freestyle/flow_view.gd")
const Preview = preload("res://samples/freestyle/preview_adapter.gd")
const Role = preload("res://samples/freestyle/assassin.tres")
const Iris = preload("res://samples/freestyle/iris.tres")
const Lotus = preload("res://samples/freestyle/lotus_pose.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: return
	failures += 1
	printerr("FAIL ",label)


func _combat() -> void:
	var hero := View.new()
	var victim := View.new()
	root.add_child(hero)
	root.add_child(victim)
	hero.build(true,0,true)
	victim.build(false,1,true)
	victim.target.make_elite()
	var golem := victim.target
	hero.position = Vector3(2,0,1)
	hero.decoy()
	var log_piece := hero.assassin._log.get_child(0) as Node3D
	var anchor := log_piece.global_position
	hero.position = Vector3(-2,0,1)
	hero.pose(&"swap",0,6,Vector3.BACK,false)
	check(anchor.is_equal_approx(log_piece.global_position),"decoy stays at the counter")
	hero.set_hidden_stance(true)
	check(hero.assassin.surface.get_shader_parameter("concealed") and
			not log_piece.material_override.get_shader_parameter("concealed"),"clone and actor materials")
	hero.set_hidden_stance(false)
	hero.position = Vector3.ZERO
	for frame in 24:hero.pose(&"idle",frame,24,Vector3.FORWARD,false)
	check(not hero.assassin._log.visible,"clone clears on actor ticks")
	var rig := hero.assassin
	check(is_equal_approx(hero.sword_edge().distance_to(rig.gloves[1].global_position),rig.EDGE),"dagger socket")
	for name: StringName in [&"whirl",&"launch",&"kick1",&"kick2",&"kick3"]:
		var definition := Role.graph.node_for(name).definition
		var contact := definition.attack_for(name).start_frame
		for frame in contact+1:
			hero.pose(name,frame,definition.frame_count,Vector3.FORWARD,String(name).begins_with("kick"))
		var toe := hero.toe_edge(name)
		if name==&"kick3":
			check(absf(toe.z+.55)<.12 and absf(toe.x)<.20,"strike under the target")
		else:
			check(toe.z<-.63 and absf(toe.x)<.26,"%s contact in front"%name)
		if name==&"whirl":check(toe.y<.4,"sweep at ankle height")
		if name==&"kick2":check(rig.torso.basis.y.dot(Vector3.UP)<.5 and absf(rig.torso.rotation.y)>.75,"turned hips")
		if name==&"kick3":
			check(toe.y>1.80 and rig.torso.global_basis.y.y<-.9,"inverted vertical kick")
	victim.pose(&"stun",10,32,Vector3.FORWARD,false)
	var shoulder := golem._hands[1].position
	victim.pose(&"paralyzed",10,60,Vector3.FORWARD,false)
	check(shoulder.y-golem._hands[1].position.y>.5 and golem._chest.position.y<.5,"stun versus kneel")
	hero.free()
	victim.free()


func _footwork() -> void:
	var hero := View.new()
	root.add_child(hero)
	hero.build(true,0,true)
	var model := hero.assassin
	model.scrub = true
	for name: StringName in [&"kick1",&"kick2",&"kick3"]:
		var definition := Role.graph.node_for(name).definition
		var contact := definition.attack_for(name).start_frame
		var start := Vector3.ZERO
		var reach := 0.
		var error := 0.
		for f in definition.frame_count:
			hero.pose(name,f,definition.frame_count,Vector3.FORWARD,true)
			var toe := hero.toe_edge(name)
			for i in 2:
				var hip := model.thighs[i].global_position
				var knee := model.shins[i].global_position
				var ankle := model.boots[i].global_position
				error = maxf(error,maxf(absf(hip.distance_to(knee)-.401),absf(knee.distance_to(ankle)-.401)))
				if f==contact and i==(0 if name==&"kick2" else 1):reach = hip.distance_to(ankle)
			if f==contact-3:start = toe
			if f==contact:
				if name==&"kick1":check(start.z-toe.z>.45,"knee leads the heel")
				if name==&"kick2":check(absf(start.x-toe.x)>.34,"instep sweeps across the victim")
				if name==&"kick3":check(toe.y-start.y>.8,"low-to-high strike")
			var shade: float = model.surface.get_shader_parameter("pursuit")
			if f==0:check(shade==1.,"%s enters as a shadow"%name)
			if f==contact:check(shade==0. and model.rig.visible,"%s solid at contact"%name)
			if f in [contact+1,contact+2]:
				check(shade==1. and not model.rig.visible,"%s conceals while crossing"%name)
			if f==contact+4:
				check(shade==0. and model.rig.visible,"%s appears on exit"%name)
			if name==&"kick3":
				if f in [5,6,7]:
					check(model.hood.global_position.y+.55 < model.torso.global_position.y and
						toe.y>model.boots[0].global_position.y+.32,"heel leads the inverted body %d"%f)
				if f==12:
					check(model.torso.global_basis.y.y>.85 and model.dagger.visible,"uncoil before catch")
			elif f==contact+5:
				check(shade==0. and model.rig.basis.is_equal_approx(Basis.IDENTITY) and
					toe.z<-.72 and model.hood.global_position.z>.45,"%s flies clear, heel first"%name)
		check(error<.001 and reach>.75,"%s reaches without stretching"%name)
	hero.free()


# Include the elite's tilted horns when measuring ground clearance.
func _lowest_y(part: Node3D) -> float:
	var low := INF
	if part is MeshInstance3D:
		var transform := part.global_transform
		for vertex: Vector3 in part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			low = minf(low,(transform*vertex).y)
	for child in part.get_children():
		if child is Node3D and child.visible:low = minf(low,_lowest_y(child))
	return low


func _throw(elite: bool) -> void:
	var hero := View.new()
	var victim := View.new()
	root.add_child(hero)
	root.add_child(victim)
	hero.build(true,0,true)
	victim.build(false,1,true)
	var rig := hero.assassin
	var golem := victim.target
	if elite:golem.make_elite()
	var slam := Role.graph.node_for(&"slam").definition
	check(slam.attack_for(&"slam").start_frame==Lotus.IMPACT,"throw and strike synchronized")
	var facing := Vector3(-.6,0,-.8)
	victim.position = facing*.75
	for frame in 4:hero.pose(&"grab",frame,4,facing,true)
	var grip: Array[Transform3D] = []
	var spoke := Vector3.ZERO
	var angle := 0.
	var speed := 0.
	for frame in Lotus.IMPACT+1:
		hero.pose(&"slam",frame,slam.frame_count,facing,frame<Lotus.IMPACT)
		victim.pose(&"grabbed",frame,Lotus.IMPACT+1,-facing,frame<Lotus.IMPACT)
		var torso := golem._chest.global_transform
		for i in 2:
			var relative := torso.affine_inverse()*rig.gloves[i].global_transform
			if frame==0:grip.append(relative)
			check(relative.is_equal_approx(grip[i]) and relative.origin.length()<.41
					and relative.origin.y<-.1,"waist grip %d at %d"%[i,frame])
		if frame<Lotus.INVERT:continue
		check(torso.basis.y.y<-.98 and rig.torso.global_basis.y.y<-.87
				and minf(golem._feet[0].global_position.y,golem._feet[1].global_position.y)
				>golem._head.global_position.y+1.2,"inverted until contact %d"%frame)
		var radial := rig.torso.global_position - torso.origin
		radial.y = 0.
		if frame>Lotus.INVERT:
			var step := spoke.signed_angle_to(radial,Vector3.UP)
			check(step>speed and step<PI*.5,"accelerating spiral %d"%frame)
			speed = step
			angle += step
		spoke = radial
	check(angle>1.5*TAU,"complete spiral after inversion")
	var impact := golem._chest.global_transform
	var head := _lowest_y(golem._head)
	check(head>=0. and head<.02 and is_equal_approx(_lowest_y(golem),head)
			and _lowest_y(rig)>.30,"helmet contacts first")
	victim.pose(&"down",0,24,-facing,false)
	check(impact.is_equal_approx(golem._chest.global_transform),"ground pose continuity")
	var clearance := INF
	for age in range(1,24):
		var frame := Lotus.IMPACT+age
		hero.pose(&"slam" if frame<slam.frame_count else &"idle",frame,slam.frame_count,facing,false)
		victim.pose(&"down",age,24,-facing,false)
		check(_lowest_y(golem)>=-.0001 and _lowest_y(rig)>=-.0001,"no floor clipping %d"%age)
		if age==Lotus.RELEASE:
			check(absf(golem._chest.global_basis.y.y)<.01 and rig.torso.global_basis.y.y>.7,
					"roll off and plant after contact")
		for boot in rig.boots:
			for foot in golem._feet:
				clearance = minf(clearance,boot.to_global(Vector3(0,0,-.05)).distance_to(
						foot.to_global(Vector3(0,.16,-.064))))
	check(clearance>.35,"boots clear each other on release")
	check(rig.dagger.visible and golem._chest.position.y>.7 and rig.rig.transform.is_equal_approx(Transform3D.IDENTITY),
			"release, land and rise")
	hero.free()
	victim.free()


func _timeline() -> void:
	var preview := Preview.new()
	root.add_child(preview)
	preview.build(true)
	var slam := Role.graph.node_for(&"slam").definition
	var idle := Role.graph.node_for(&"idle").definition.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	preview.preview_pose(idle,0)
	check(preview._assassin.visible and not preview._actor.visible,"unsaved assassin idle")
	preview.preview_pose(slam,7)
	var head := preview._elite._head.global_transform
	var foot := preview._assassin.toe_edge(&"slam")
	preview.preview_pose(slam,Lotus.IMPACT)
	check(preview._elite._chest.global_basis.y.y<-.98,"Timeline holds inversion at contact")
	preview.preview_pose(slam,Lotus.IMPACT+Lotus.RELEASE)
	preview.preview_pose(Iris.graph.node_for(&"idle").definition,0)
	check(not preview._elite.visible and not preview._assassin.visible and preview._actor.visible,"restore Iris")
	preview.preview_pose(slam,7)
	check(preview._elite.visible and preview._elite.position == Lotus.OFFSET and
		head.is_equal_approx(preview._elite._head.global_transform) and
		foot.is_equal_approx(preview._assassin.toe_edge(&"slam")),"two-body seek is stateless")
	preview.free()


func _run() -> void:
	_combat()
	_footwork()
	_throw(false)
	_throw(true)
	_timeline()
	print("ASSASSIN_POSE checks=",checks," failures=",failures)
	quit(1 if failures else 0)
