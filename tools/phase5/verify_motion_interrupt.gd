extends SceneTree
## Replay a mid-stride forced hit through the real world and movement adapter.

const F = preload("res://tests/phase1/fixtures.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Direct = preload("res://samples/phase5/motion/stride_root.tres")
const Baked = preload("res://samples/phase5/motion/stride_extracted.tres")
const HIT_STEP := 9
const STOP := 2


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var cases := []
	var passed := true
	for source: Resource in [Direct, Baked]:
		for impulse: Vector3 in [Vector3.ZERO, Vector3(1, 0, 2)]:
			var result := _scenario(source, impulse)
			passed = passed and result.passed
			cases.append(result)
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].begins_with("--out="):
		quit(2)
		return
	var file := FileAccess.open(args[0].trim_prefix("--out="), FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":passed,"engine":Engine.get_version_info().string,"cases":cases}, "  ") + "\n")
	print("Forced mid-stride hit: ", passed)
	quit(int(not passed))


func _scenario(source: Resource, impulse: Vector3) -> Dictionary:
	var stride := source.duplicate(true) as F.Behavior
	stride.gravity_scale = 0
	stride.exit_speed = 5
	var hurt := F.behavior("struck", 15)
	hurt.gravity_scale = 0
	hurt.override_horizontal_speed = true
	hurt.entry_horizontal_velocity = Vector2(0, 9)
	var world := F.new_world([stride, hurt, F.emitter()])
	world.add_actor("fighter", stride.behavior_id, 10, 100, "struck")
	world.add_actor("enemy", "emitter")
	var body := CharacterBody3D.new()
	root.add_child(body)
	var space := Space.new()
	space.register_actor(&"fighter", body)
	world.spatial_step = func(n: int, actors: Dictionary) -> Dictionary:
		var result := space.advance(n, {&"fighter":actors.fighter})
		if n == HIT_STEP:
			result.contacts.append(F.touch("enemy", "fighter", "pulse", {
				"damage":1, "interrupt":true, "target_freeze":STOP, "impact_velocity":impulse, "explicit_impact":true}))
		return result
	world.impact_step = space.set_velocity
	var history := []
	var position_at_hit := Vector3.ZERO
	var passed := true
	for n in range(1, HIT_STEP + STOP + 4):
		var row := world.step()
		var state: Dictionary = row.actors.fighter
		var position: Vector3 = row.spatial.movement.fighter.position
		var wanted: Vector3
		if n <= HIT_STEP:
			wanted = stride.local_motion_at_boundary(n)
		else:
			wanted = position_at_hit + impulse * Space.DT * maxi(0, n - HIT_STEP - STOP)
		passed = passed and position.distance_to(wanted) < 0.001
		if n == HIT_STEP:
			position_at_hit = position
			passed = passed and position.length() > 0.01 and state.behavior == "struck" and state.freeze == STOP
			passed = passed and F.events([row], "fighter", "hit", "pulse").size() == 1
		if n > HIT_STEP:
			passed = passed and state.health == 99 and state.behavior == "struck"
		history.append({"step":n, "action":state.behavior,"frame":state.frame,"freeze":state.freeze,
				"actual":[position.x,position.y,position.z], "expected":[wanted.x,wanted.y,wanted.z]})
	body.free()
	return {"passed":passed, "source":source.resource_path, "hit_step":HIT_STEP,
			"impact_velocity":[impulse.x,impulse.y,impulse.z],"steps":history}
