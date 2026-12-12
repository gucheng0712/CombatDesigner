extends SceneTree
## Run against the GD-SNG source project, with -- --out=<report.json>.

const F = preload("res://tests/phase1/fixtures.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Attack = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Fighter = preload("res://samples/phase4/fighter.tres")
var rows: Array[Dictionary] = []
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func check(description: String, actual: Array, expected: Array) -> void:
	rows.append({"check":description, "actual":actual, "expected":expected, "passed":actual == expected})
	if actual != expected:
		failures += 1
		printerr(description, ": ", actual, " != ", expected)


func frame_order(result: Dictionary) -> Array:
	var frames := []
	for event: Dictionary in result.events:
		if event.kind == "frame":
			frames.append(event.actor)
	return frames


func _run() -> void:
	for ids: Array in [[&"player", &"rival", &"ally"], [&"ally", &"rival", &"player"]]:
		var expected := [&"rival", &"player", &"ally"]
		var graph_world := F.new_world()
		for id: StringName in ids:
			graph_world.add_graph_actor(id, Fighter)
		check("graph registration %s" % str(ids), frame_order(graph_world.step()), expected)
		graph_world.reset()
		check("graph after reset %s" % str(ids), frame_order(graph_world.step()), expected)

		# All three actors trade at the same position. Check the real adapter's
		# query order before the settlement batch applies its own hit tie-break.
		var common := F.emitter()
		var attack := Attack.new()
		attack.offset = Vector3(0, 0.9, 0)
		attack.interrupt = false
		common.tracks[0].regions.append(attack)
		var world := F.new_world([common])
		var space := Space.new()
		var bodies: Array[CharacterBody3D] = []
		for id: StringName in ids:
			var body := CharacterBody3D.new()
			body.collision_layer = 0
			body.collision_mask = 0
			root.add_child(body)
			bodies.append(body)
			space.register_actor(id, body)
			world.add_actor(id, &"emitter")
		world.spatial_step = space.advance
		var result := world.step()
		check("legacy registration %s" % str(ids), frame_order(result), expected)
		var pairs := []
		for contact: Dictionary in result.spatial.contacts:
			pairs.append("%s>%s" % [contact.source,contact.target])
		check("simultaneous physical contacts %s" % str(ids), pairs, [
			"rival>player", "rival>ally", "player>rival", "player>ally", "ally>rival", "ally>player"])
		for body: CharacterBody3D in bodies:
			body.free()

	var replay := F.new_world([], [&"ally"])
	for id: StringName in [&"player", &"ally", &"rival"]:
		replay.add_actor(id, &"idle")
	check("declared replay order before unlisted actors", frame_order(replay.step()), [&"ally", &"rival", &"player"])
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].begins_with("--out="):
		quit(2)
		return
	var file := FileAccess.open(args[0].trim_prefix("--out="), FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks":rows, "passed":failures == 0, "engine":Engine.get_version_info().string}, "  ") + "\n")
	print("Actor schedule: ", rows.size(), " checks, ", failures, " failures")
	quit(int(failures != 0))
