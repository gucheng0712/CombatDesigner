extends SceneTree
## Regenerate the sample's derived resources from the current source moves in a working copy.
const Config = preload("res://addons/combat_designer/character_config.gd")
const Source = preload("res://samples/phase5/air/fighter.tres")
const Rig = preload("res://samples/phase5/poses/knight_pose.tres")
const Lunge = preload("res://samples/phase5/mixed/lunge.tres")
const Motion = preload("res://addons/combat_designer/motion_asset.gd")
const DIR := "res://samples/phase5/mixed/"


func _initialize() -> void:
	var fighter := Source.duplicate() as Config
	fighter.graph = Source.graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	fighter.graph.graph_id = &"mixed_air_combo"
	fighter.pose_rig = Rig
	var sampler := Rig.create_sampler()
	for id: StringName in [&"launcher", &"pursuit", &"air_first"]:
		var node := fighter.graph.node_for(id)
		var def := node.definition.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as CDBehaviorDef
		if id in [&"launcher", &"pursuit"]:
			def.root_animation = Lunge
			def.root_track = NodePath("Root:Origin")
			def.motion_source = 1
		if id == &"pursuit":
			def.extracted_motion = Motion.extract(def)
			def.motion_source = 2
		else:
			for track: CDBehaviorTrack in def.tracks:
				if track.kind != &"attack":
					continue
				for area: CDAttackRegion in track.regions:
					area.socket_id = &"weapon_hand"
					var pose := sampler.sample(def, area.socket_id, track.start_frame)
					if pose.has("error"):
						printerr(pose.error)
						quit(1)
						return
					var mount: Transform3D = pose.transform
					area.offset = mount.affine_inverse() * area.offset
					area.reference_mode = 1
					if id == &"air_first":
						var proposal := Rig.extract_trajectory(def, area.socket_id)
						if not proposal.errors.is_empty():
							printerr(proposal.errors)
							quit(1)
							return
						area.trajectory = proposal.trajectory
						area.reference_mode = 2
		if not _save(def, str(id)):
			return
		node.definition = def
	if _save(fighter.graph, "air_graph") and _save(fighter, "fighter"):
		quit()


func _save(value: Resource, file: String) -> bool:
	var path := DIR + file + ".tres"
	var error := ResourceSaver.save(value, path)
	if error != OK:
		printerr(file, ": ", error_string(error))
		quit(1)
	else:
		value.take_over_path(path)
	return error == OK
