extends SceneTree
## Cold-load the trajectory saved by the editor and query two actual combat actors.
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Actor = preload("res://addons/combat_designer/actor_state.gd")
const Rig = preload("res://samples/phase5/poses/knight_pose.tres")
const Definition = preload("res://addons/combat_designer/behavior_def.gd")

func _initialize() -> void:
	call_deferred("_verify")

func _verify() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(2)
		return
	var edited := load(args[0]) as Definition
	if edited == null:
		quit(2)
		return
	var original := edited.duplicate(true) as Definition
	var track: Resource = original.tracks[2]
	var area: CDAttackRegion = track.regions[0]
	var proposal := Rig.extract_trajectory(original,&"weapon_hand")
	area.trajectory = proposal.trajectory
	var baseline := _try_query(original,Vector3(20,0,20))
	var moved := _try_query(edited,Vector3(20,0,20))
	var delta := Vector3(moved.center) - Vector3(baseline.center)
	var probe: Vector3 = baseline.center + delta.normalized() * (area.radius + 0.05 + delta.length() * 0.5)
	var before := _try_query(original,probe)
	var after := _try_query(edited,probe)
	var result := {"passed":absf(delta.length()-0.25) < 0.001 and before.contacts.is_empty() and after.contacts.size() == 1,
			"input":args[0],"frame":13,"target_position":probe,"radius":area.radius,"original":before,"edited":after}
	var file := FileAccess.open(args[1],FileAccess.WRITE)
	file.store_string(JSON.stringify(result,"\t"))
	file.close()
	print("Edited trajectory query: ",result.passed)
	quit(0 if result.passed else 1)

func _try_query(action: Definition, point: Vector3) -> Dictionary:
	var space := Space.new()
	var host := Node3D.new()
	root.add_child(host)
	var actors := {}
	for id: StringName in [&"source",&"probe"]:
		var body := CharacterBody3D.new()
		host.add_child(body)
		body.position = point if id == &"probe" else Vector3.ZERO
		space.register_actor(id,body)
		var actor := Actor.new()
		actor.id = id
		var def := action
		if id == &"probe":
			def = Definition.new()
			def.gravity_scale = 0.0
		actor.begin_behavior(def)
		actors[id] = actor
	actors.source.frame = 13
	actors.source.attack_segments[&"lift"] = true
	space.set_hurtboxes(&"probe",[{"part":&"finger","offset":Vector3.ZERO,"radius":0.05}])
	var report := space.advance(14,actors)
	var center := Vector3.INF
	for shape in space.debug_shapes:
		if shape.kind == "attack":
			center = shape.pos
	host.free()
	return {"center":center, "contacts":report.contacts, "faults":space.faults.duplicate()}
