extends RefCounted

const Definition = preload("behavior_def.gd")
const Graph = preload("behavior_graph.gd")
const BehaviorNode = preload("behavior_node.gd")

var id: StringName
var behavior: Definition
var graph: Graph
var node: BehaviorNode
var revision: String
var entry_press: int = 0
var held_by_intent: Dictionary = {}
var release_pairs: Dictionary = {}
var extension_tokens: Dictionary = {}
var script_requests: Array[Dictionary] = []
var segment_results: Dictionary = {}
var execution: int = 0
var frame: int = 0
var freeze: int = 0
var reaction: StringName
var death: StringName
var defeated: bool = false
var terminal_finished: bool = false
var position := Vector3.ZERO
var velocity := Vector3.ZERO
var facing := Vector3.FORWARD
var execution_move_direction := Vector3.ZERO
var execution_aim_direction := Vector3.ZERO
var execution_aim_target: StringName
var grounded: bool = true
var just_landed: bool = false
var hit_segments: Dictionary = {}
var observed_segments: Dictionary = {}
var finished_segments: Dictionary = {}
var inputs: Array[Dictionary] = []
var effects: Dictionary[StringName, bool] = {}
var cooldowns: Dictionary[StringName, int] = {}

# Each segment keeps its settled targets for the lifetime of this execution.
var settled: Dictionary = {}

# Scratch data belongs to this actor and is replaced at the start of each step.
var frozen_this_step: bool = false
var started_this_step: bool = false
var attack_segments: Dictionary[StringName, bool] = {}
var new_cooldowns: Dictionary[StringName, bool] = {}


func begin_step() -> void:
	script_requests.clear()
	just_landed = false
	frozen_this_step = freeze > 0
	started_this_step = false
	attack_segments.clear()
	new_cooldowns.clear()


func begin_behavior(definition: Definition) -> void:
	behavior = definition
	entry_press = 0
	segment_results.clear()
	execution += 1
	execution_move_direction = Vector3.ZERO
	execution_aim_direction = Vector3.ZERO
	execution_aim_target = &""
	frame = 0
	effects.clear()
	attack_segments.clear()
	settled.clear()
	hit_segments.clear()
	observed_segments.clear()
	finished_segments.clear()


func snapshot(stamina: int, health: int) -> Dictionary:
	var active_effects: Array = effects.keys()
	active_effects.sort()
	return {
		"behavior": behavior.behavior_id, "execution": execution, "frame": frame,
		"stamina": stamina, "health": health, "freeze": freeze,
		"position": [position.x, position.y, position.z],
		"inputs": inputs.duplicate(true), "effects": active_effects,
		"cooldowns": cooldowns.duplicate(), "defeated": defeated,
	}
