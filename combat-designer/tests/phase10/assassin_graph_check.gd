extends SceneTree
## Test the shipped Graph, then edit and replay actual Timeline windows.
const Match = preload("res://samples/freestyle/flow_match.gd")
const Timeline = preload("timeline_case.gd")
const World = preload("res://addons/combat_designer/world.gd")
const Role = Match.SHADOW
const P := Match.HERO
const E := Match.Duel.ID
var game := Match.new()
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func registry() -> void:
	var graph := Role.graph
	check(Role.validation_errors().is_empty(), "valid character and graph")
	check(graph.reachability_warnings([Role.initial_node, Role.hurt_node, Role.death_node]).is_empty(),
			"no disconnected actions or unreachable hit windows")
	var world := World.new()
	for role in CDCharacterConfig.configured_characters() + [Match.FOE]:
		check(world.add_graph_actor(role.graph.graph_id, role), "shared world: " + role.graph.graph_id)
	check(world.configuration_error().is_empty(), "all reaction mappings")
	for node: CDBehaviorNode in graph.nodes:
		check(CDCharacterConfig.for_action(node.definition.resource_path) == Role, "Test resolves " + node.node_id)
		for rule: CDBehaviorTransition in node.rules:
			check(rule.rule_id == rule.target, "same cooldown across entrances: " + rule.target)
			if node.node_id in [&"launch", &"kick1", &"kick2", &"kick3"]:
				check(rule.required_hit == node.node_id and rule.target_alive and rule.target_airborne
						and rule.target_scope == 1 and rule.target_clear_path and not rule.target_fallback,
						"confirmed original airborne target: %s -> %s" % [node.node_id,rule.target])
	check(graph.node_for(&"kick3").rules.size() == 1 and graph.node_for(&"kick3").rules[0].target == &"grab",
			"third kick has only the slam exit")


func tick(input := &"") -> void:
	if input != &"":game.queue(input)
	game.advance(Vector3.ZERO, Vector3.ZERO)


func replay(role: CDCharacterConfig, airborne: int, first: StringName, second_frame := -1, second := &"") -> void:
	game.loadout = role
	game.practice_opening = &"ram"
	game.reset(Match.DUEL)
	game.world.trace_capacity = 8192
	await physics_frame
	# The first ram starts on step 1. Submit the counter 14 frames later.
	for i in 14:tick()
	tick(&"substitute")
	for i in 16:tick()
	tick(&"attack")
	var submitted := false
	var reached_second := false
	for i in 130:
		var hero: Dictionary = game.report.actors[P]
		var input := &""
		if not hero.freeze:
			match hero.behavior:
				&"backstab":
					if hero.frame == 11:input = &"launch"
				&"launch":
					if not submitted and game.assassin.air_steps + 1 == airborne:
						input = first
						submitted = true
				&"kick2":
					if hero.frame == second_frame:
						input = second
						reached_second = true
				&"kick3":
					if second_frame>0 and hero.frame == 9:input = &"attack"
		tick(input)
		if submitted and (game.world.node_for(P) == &"idle" or game.world.node_for(P) == &"slam" and game.frame > Match.Assassin.FALL_STEPS):
			break
	check(submitted and (second_frame < 0 or reached_second), "reached specified input boundary")


func first_choice() -> void:
	var shorter := Timeline.with_end(Role, &"launch", &"airborne", 26)
	check(shorter != null and shorter.graph.revision() != Role.graph.revision(), "edit changes graph revision")
	if not shorter:return
	for input in [&"attack", &"launch"]:
		var cost := 3 if input == &"attack" else 0
		var damage := 54 if input == &"attack" else 32
		for trial in [[Role,26,true], [shorter,26,false], [shorter,25,true]]:
			await replay(trial[0], trial[1], input)
			var allowed: bool = trial[2]
			check(game.world.values.stamina(P) == (3-cost if allowed else 3)
					and game.world.values.health(E) == 416 - (damage if allowed else 0),
					"first choice %s on air step %d accepted=%s" % [input,trial[1],allowed])


func second_choice() -> void:
	var shorter := Timeline.with_end(Role, &"kick2", &"grab", 13)
	check(shorter != null and shorter.graph.revision() != Role.graph.revision(), "independent kick2 grab revision")
	if not shorter:return
	var restored := Timeline.with_end(shorter, &"kick2", &"grab", 14)
	check(restored != null and restored.graph.revision() == Role.graph.revision(), "restoring the original window restores revision")
	if not restored:return
	# A valid grab wins over the automatic edge on the last tick. Closing
	# only the grab window still permits the third strike and its finisher.
	for trial in [[Role,13,&"attack",72], [shorter,13,&"attack",86], [shorter,12,&"attack",72],
			[shorter,13,&"launch",86], [restored,13,&"attack",72]]:
		await replay(trial[0], 8, &"launch", trial[1], trial[2])
		var damage: int = trial[3]
		var commits: Array = game.world.trace_report().records.filter(func(row: Dictionary) -> bool:
			return row.actor == P and row.phase == "commit" and row.target == &"grab")
		check(game.world.values.health(E) == 416 - damage and game.world.values.stamina(P) == 0
				and commits.size() == 1, "kick2 f%d %s damage=%d, single cost" % [trial[1],trial[2],damage])


func _run() -> void:
	registry()
	root.add_child(game)
	await first_choice()
	await second_choice()
	print("ASSASSIN GRAPH checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
