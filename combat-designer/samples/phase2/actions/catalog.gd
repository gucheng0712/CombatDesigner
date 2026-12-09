extends RefCounted
## Authored assets shared by the arena, physical scenarios and both device adapters.
const World = preload("res://addons/combat_designer/world.gd")
const Definition = preload("res://addons/combat_designer/behavior_def.gd")
const PLAYABLE_ACTIONS: Array[Resource] = [
	preload("res://samples/phase2/actions/playable/light_attack.tres"),
	preload("res://samples/phase2/actions/playable/light_follow.tres"),
	preload("res://samples/phase2/actions/playable/light_third.tres"),
	preload("res://samples/phase2/actions/playable/air_attack.tres"),
	preload("res://samples/phase2/actions/playable/air_land.tres"),
]
## The approved multi-hit rule cases exercise two independent segments in a single execution.
const MULTI_HIT_EXAMPLE: Array[Resource] = [
	preload("res://samples/phase2/actions/light_attack.tres"),
	preload("res://samples/phase2/actions/light_follow.tres"),
	preload("res://samples/phase2/actions/air_attack.tres"),
]
const SHARED_ACTIONS: Array[Resource] = [
	preload("res://samples/phase2/actions/idle.tres"),
	preload("res://samples/phase2/actions/special.tres"),
	preload("res://samples/phase2/actions/guard.tres"),
	preload("res://samples/phase2/actions/dodge.tres"),
	preload("res://samples/phase2/actions/jump.tres"),
	preload("res://samples/phase2/actions/fall.tres"),
	preload("res://samples/phase2/actions/land.tres"),
	preload("res://samples/phase2/actions/hurt.tres"),
	preload("res://samples/phase2/actions/dead.tres"),
]


static func register(world: World, moves: Array[Resource] = PLAYABLE_ACTIONS) -> void:
	for action: Definition in SHARED_ACTIONS:
		world.add_behavior(action)
	for action: Definition in moves:
		world.add_behavior(action)


static func new_world(moves: Array[Resource] = PLAYABLE_ACTIONS) -> World:
	var world := World.new()
	register(world, moves)
	return world
