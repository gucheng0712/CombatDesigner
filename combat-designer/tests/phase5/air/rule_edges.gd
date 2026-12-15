extends SceneTree
## Predetermined three-actor contacts isolate conflicts on a precise world step.
const World = preload("res://addons/combat_designer/world.gd")
const Fighter = preload("res://tests/fixtures/air/fighter.tres")
const Chase = preload("res://tests/fixtures/air/air_chase_target.gd")
var selected: StringName
var scenario := ""

func _initialize() -> void:
	var result := run()
	for name: String in result.cases:
		if not result.cases[name].passed:
			printerr("FAIL ",name)
	print("AIR CONFLICTS ",result.passed," ",result.cases.size()," cases")
	quit(0 if result.passed else 1)

func run() -> Dictionary:
	var cases := {}
	var passed := true
	for name: String in ["cancel_wins", "hurt_wins", "death_wins", "third_hit_frozen", "target_swap", "two_targets"]:
		var rows := _case(name)
		var check := _check(name, rows)
		cases[name] = {"passed":check, "steps":rows}
		passed = passed and check
	return {"passed":passed, "source":"fixed-step combat world with three actors and scripted fixture contacts", "cases":cases}

func _case(name: String) -> Array[Dictionary]:
	scenario = name
	selected = &"rival"
	var world := World.new()
	var ext := Chase.new()
	ext.lock_for_actor = func(_actor: StringName) -> StringName: return selected
	world.register_extension(&"air_chase_target", ext)
	world.trace_capacity = 1024
	var player := Fighter.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CDCharacterConfig
	var target_case := name in ["two_targets", "target_swap"]
	player.initial_node = &"launcher" if target_case else &"air_first"
	var third := Fighter.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CDCharacterConfig
	third.initial_node = &"air_first"
	var blade := third.graph.node_for(&"air_first").definition.tracks.back() as CDBehaviorTrack
	blade.start_frame = 0
	blade.end_frame = 30
	world.add_graph_actor(&"player", player, 100, 100)
	world.add_graph_actor(&"rival", Fighter, 100, 100)
	world.add_graph_actor(&"third", third, 100, 100)
	world.spatial_step = _fixture_step
	var rows: Array[Dictionary] = []
	for n in range(1, 28):
		var inputs: Array = []
		if target_case and n == 20:
			selected = &"third" if name == "target_swap" else &"rival"
			inputs.append({"actor":&"player", "intent":&"special"})
		elif not target_case:
			if n == 21: inputs.append({"actor":&"player", "intent":&"dodge"})
			if name == "third_hit_frozen" and n in [12, 14]:
				inputs.append({"actor":&"player", "intent":&"special" if n == 12 else &"attack"})
		var tick := world.step(inputs)
		rows.append({"step":n, "events":tick.events, "player":tick.actors.player})
	return rows

func _fixture_step(n: int, actors: Dictionary) -> Dictionary:
	var motion := {}
	for id: StringName in actors:
		motion[id] = {"position":Vector3.UP, "velocity":Vector3.ZERO, "facing":Vector3.FORWARD, "landed":false, "grounded":false}
	var contacts: Array = []
	if scenario in ["two_targets", "target_swap"] and n == 14:
		contacts.append({"source":&"player", "target":&"rival", "segment":&"lift", "damage":8})
		if scenario == "two_targets":
			contacts.append({"source":&"player", "target":&"third", "segment":&"lift", "damage":8})
	if scenario == "third_hit_frozen" and n == 11:
		contacts.append({"source":&"player", "target":&"rival", "segment":&"first_cut", "damage":9, "attacker_freeze":4})
	if (scenario in ["hurt_wins","death_wins"] and n == 21) or (scenario == "third_hit_frozen" and n == 13):
		contacts.append({"source":&"third", "target":&"player", "segment":&"first_cut", "damage":110 if scenario == "death_wins" else 7,
				"interrupt":true, "target_freeze":6})
	return {"movement":motion,"contacts":contacts}

func _check(name: String, rows: Array[Dictionary]) -> bool:
	var target: Dictionary = rows[19].player
	var conflict: Dictionary = rows[20].player
	match name:
		"cancel_wins":
			return conflict.behavior == &"fall" and conflict.stamina == 96
		"hurt_wins", "death_wins":
			return conflict.stamina == 100 and conflict.inputs.is_empty() and conflict.behavior == (&"dead" if name == "death_wins" else &"hurt")
		"third_hit_frozen":
			var hit: Dictionary = rows[12].player
			return rows[11].player.freeze == 3 and rows[11].player.inputs.size() == 1 and hit.health == 93 and hit.freeze == 6 and hit.behavior == &"hurt" and hit.inputs.is_empty() and rows[13].player.inputs.size() == 1 and rows[13].player.inputs[0].intent == &"attack"
		"target_swap":
			return target.behavior == &"launcher" and target.stamina == 100 and target.inputs.size() == 1
		"two_targets":
			return target.behavior == &"pursuit" and target.stamina == 96
	return false
