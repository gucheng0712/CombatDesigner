extends SceneTree
## Instrument the identical public step and pose calls on both release packs.
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Attack = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Segment = preload("res://addons/combat_designer/behavior_track.gd")
const Rig = preload("res://samples/phase5/poses/training_pose.tres")
const Body = preload("res://tests/phase2/collision_fixture.gd")

class TimedPoses extends "res://addons/combat_designer/spatial/region_poses.gd":
	var elapsed := 0
	func update(id: StringName, actor: RefCounted) -> void:
		var start := Time.get_ticks_usec()
		super.update(id, actor)
		elapsed += Time.get_ticks_usec() - start

class TimedWorld extends "res://addons/combat_designer/world.gd":
	var elapsed := 0
	func _detail(actor: Actor, phase: String, reason: String, rule: Transition = null, input: Dictionary = {}, extra: Dictionary = {}) -> void:
		var start := Time.get_ticks_usec()
		super._detail(actor, phase, reason, rule, input, extra)
		elapsed += Time.get_ticks_usec() - start

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var file := FileAccess.open(args[0],FileAccess.WRITE)
	var warnings := []
	var n := int(args[1])
	var stress := n == 4
	n = mini(n,3)
	for i in 4:
		var mode := (i + int(args[2])) % 4
		var host := Node3D.new()
		root.add_child(host)
		var space := Space.new()
		var poses := TimedPoses.new()
		space._poses = poses
		var world := TimedWorld.new()
		world.trace_capacity = 50000 if mode >= 2 else 0
		space.trace_enabled = mode >= 2
		world.spatial_step = space.advance
		for idx in n:
			var id := StringName("body_%d" % idx)
			var pos := Vector3.ZERO if idx == 0 else Vector3(0.43 if idx == 1 else -0.43,0,-1.35)
			space.register_actor(id,Body.actor(host,pos,Vector3.FORWARD,false))
			space.bind_pose_rig(id,Rig)
			var action := Def.new()
			action.behavior_id = id
			action.frame_count = 4
			action.end_behavior = id
			action.gravity_scale = 0.0
			action.animation_clip = &"Swing" if idx == 0 else &"Rest"
			if idx == 0:
				var tr := Segment.new()
				tr.track_id = &"arc"
				tr.kind = &"attack"
				tr.end_frame = 4
				for k in (2 if stress else 1):
					var edge := Attack.new()
					edge.region_id = StringName("edge%d" % k)
					edge.sweep = bool(mode & 1)
					edge.offset = Vector3(k * 0.12,0.95,-1.3)
					edge.radius = 0.78
					edge.damage = 1
					edge.interrupt = false
					edge.target_freeze = 0
					edge.attacker_freeze = 0
					tr.regions.append(edge)
				action.tracks.append(tr)
			if stress:
				var head := Hurt.new()
				head.part = &"head"
				head.offset.y = 1.4
				space.set_hurt_regions(id,[Hurt.new(),head])
			if not world.add_behavior(action) or not world.add_actor(id,id,10,10000,id,id):
				quit(2)
				return
		await physics_frame
		for step in 1260:
			poses.elapsed = 0
			world.elapsed = 0
			var start := Time.get_ticks_usec()
			var report := world.step()
			var elapsed := Time.get_ticks_usec() - start
			if step < 60: continue
			var stats := space.stats
			var hp := []
			for idx in range(1,n):
				hp.append(world.values.health(StringName("body_%d" % idx)))
			file.store_line(JSON.stringify({"step":step-59,"mode":mode,"actors":n,"areas":stats.shapes-n*(2 if stress else 1),
					"candidates":stats.candidates,"queries":stats.queries,"contacts":report.spatial.contacts.size(),
					"faults":space.faults.size(),"hp":hp,"rule_us":elapsed-stats.query_us-stats.movement_us-world.elapsed,
					"query_us":stats.query_us,"pose_us":poses.elapsed,"trace_us":world.elapsed,"step_us":elapsed}))
		if stress:
			space.max_candidates = 1
			world.step()
			warnings.append_array(space.get("uncovered"))
		host.free()
	file.close()
	var extra := FileAccess.open(args[0]+".json",FileAccess.WRITE)
	extra.store_string(JSON.stringify({"engine":Engine.get_version_info().string,"cpu":OS.get_processor_name(),"warnings":warnings}))
	extra.close()
	quit()
