extends SceneTree
## External driver for the released spatial adapter. No benchmark code is shipped in the PCK.
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Attack = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const Actor = preload("res://addons/combat_designer/actor_state.gd")
const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Rig = preload("res://samples/phase5/poses/training_pose.tres")
const Body = preload("res://tests/phase2/collision_fixture.gd")
const WARMUP := 60
const SAMPLES := 300
const ROUNDS := 4

func _initialize() -> void:
	call_deferred("_profile")

func _profile() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(2)
		return
	var log_file := FileAccess.open(args[0].path_join("pose-query-steps.jsonl"),FileAccess.WRITE)
	var max_faults := 0
	for round_index in ROUNDS:
		for group in 4:
			var mode := (group + round_index) % 4
			var sweep := bool(mode & 1)
			var trace := bool(mode & 2)
			var host := Node3D.new()
			root.add_child(host)
			var space := Space.new()
			space.trace_enabled = trace
			var actors: Dictionary = {}
			for id: StringName in [&"source",&"target"]:
				var position := Vector3.ZERO if id == &"source" else Vector3.FORWARD*1.5
				space.register_actor(id,Body.actor(host,position,Vector3.FORWARD,false))
				space.bind_pose_rig(id,Rig)
				var actor := Actor.new()
				actor.id = id
				var action := Def.new()
				action.behavior_id = id
				action.frame_count = 2
				action.gravity_scale = 0.0
				action.animation_clip = &"Swing" if id == &"source" else &"Rest"
				actor.begin_behavior(action)
				actors[id] = actor
			var edge := Attack.new()
			edge.reference_mode = 1
			edge.socket_id = &"weapon_hand"
			edge.offset = Vector3.FORWARD * 1.5
			edge.radius = 0.08
			edge.sweep = sweep
			var track := Track.new()
			track.kind = &"attack"
			track.track_id = &"swing"
			track.end_frame = 2
			track.regions.append(edge)
			actors.source.behavior.tracks.append(track)
			actors.source.attack_segments[&"swing"] = true
			var hurt := Hurt.new()
			hurt.part = &"hand"
			hurt.reference_mode = 1
			hurt.socket_id = &"weapon_hand"
			hurt.offset = Vector3.ZERO
			hurt.radius = 0.08
			space.set_hurt_region(&"target",hurt)
			await physics_frame
			for step in WARMUP + SAMPLES:
				actors.source.frame = step % 2
				actors.target.frame = step % 2
				var start := Time.get_ticks_usec()
				var result := space.advance(step+1, actors)
				var elapsed := Time.get_ticks_usec()-start
				if step < WARMUP:
					continue
				max_faults = maxi(max_faults,space.faults.size())
				log_file.store_line(JSON.stringify({"round":round_index,"step":step-WARMUP,"sweep":sweep,"trace":trace,
						"shapes":space.stats.shapes,"candidates":space.stats.candidates,"queries":space.stats.queries,
						"query_us":space.stats.query_us,"movement_us":space.stats.movement_us,"advance_us":elapsed,
						"contacts":result.contacts.size(),"faults":space.faults.duplicate()}))
			host.free()
	log_file.close()
	var environment := FileAccess.open(args[0].path_join("pose-query-host.json"),FileAccess.WRITE)
	environment.store_string(JSON.stringify({"engine":Engine.get_version_info().string,"processor":OS.get_processor_name(),
			"os":OS.get_name()+" "+OS.get_version(),"arch":Engine.get_architecture_name(),
			"warmup_per_run":WARMUP,"measured_per_run":SAMPLES,"rounds":ROUNDS,"driver":"alternating fixed poses, no input events",
			"trace_scope":"CDArenaSpace.trace_enabled (shape overlay, collision path and contact detail recording)"},"\t"))
	environment.close()
	quit(0 if max_faults == 0 else 1)
