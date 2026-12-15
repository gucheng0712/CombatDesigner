extends RefCounted
## Authored fixtures for collision and timeline tests.
const World = preload("res://addons/combat_designer/world.gd")
const Definition = preload("res://addons/combat_designer/behavior_def.gd")
const PLAYABLE_ACTIONS: Array[Resource] = [
	preload("res://tests/fixtures/actions/playable/light_attack.tres"),
	preload("res://tests/fixtures/actions/playable/light_follow.tres"),
	preload("res://tests/fixtures/actions/playable/light_third.tres"),
	preload("res://tests/fixtures/actions/playable/air_attack.tres"),
	preload("res://tests/fixtures/actions/playable/air_land.tres"),
]
## The approved multi-hit rule cases exercise two independent segments in a single execution.
const MULTI_HIT_EXAMPLE: Array[Resource] = [
	preload("res://tests/fixtures/actions/light_attack.tres"),
	preload("res://tests/fixtures/actions/light_follow.tres"),
	preload("res://tests/fixtures/actions/air_attack.tres"),
]
const SHARED_ACTIONS: Array[Resource] = [
	preload("res://tests/fixtures/actions/idle.tres"),
	preload("res://tests/fixtures/actions/special.tres"),
	preload("res://tests/fixtures/actions/guard.tres"),
	preload("res://tests/fixtures/actions/dodge.tres"),
	preload("res://tests/fixtures/actions/jump.tres"),
	preload("res://tests/fixtures/actions/fall.tres"),
	preload("res://tests/fixtures/actions/land.tres"),
	preload("res://tests/fixtures/actions/hurt.tres"),
	preload("res://tests/fixtures/actions/dead.tres"),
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
