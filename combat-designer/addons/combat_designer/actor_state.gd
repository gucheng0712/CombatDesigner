extends RefCounted

const Definition = preload("behavior_def.gd")
const Graph = preload("behavior_graph.gd")
const BehaviorNode = preload("behavior_node.gd")

const VariableState = preload("variable_state.gd")

var variables: VariableState
var id: StringName
## A scenario may declare a simulation order. Unlisted actors use stable ID text.
var schedule_rank: int = 0x7fffffff
var behavior: Definition
var graph: Graph
var node: BehaviorNode
var revision: String
var entry_press: int = 0
var held_by_intent: Dictionary = {}
var release_pairs: Dictionary = {}
var extension_tokens: Dictionary = {}
var script_requests: Array[Dictionary] = []
var target_results: Dictionary = {}
var segment_results: Dictionary = {}
var normal_hit_targets: Dictionary = {}
var execution: int = 0
var entered_from_impact: bool = false
var keep_impact_velocity: bool = false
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
var motion_target: StringName
var apex_remaining: int = 0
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


func precedes(other: RefCounted) -> bool:
	if schedule_rank != other.schedule_rank:
		return schedule_rank < other.schedule_rank
	# Descending text preserves the signed arena's rival-before-player order.
	# Godot sorts StringName values by their process-local intern address.
	return String(id) > String(other.id)


func begin_step() -> void:
	script_requests.clear()
	just_landed = false
	frozen_this_step = freeze > 0
	started_this_step = false
	attack_segments.clear()
	new_cooldowns.clear()


func begin_behavior(definition: Definition) -> void:
	behavior = definition
	entered_from_impact = false
	keep_impact_velocity = false
	entry_press = 0
	target_results.clear()
	segment_results.clear()
	normal_hit_targets.clear()
	execution += 1
	execution_move_direction = Vector3.ZERO
	execution_aim_direction = Vector3.ZERO
	execution_aim_target = &""
	motion_target = &""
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
	var result := {
		"behavior": behavior.behavior_id, "execution": execution, "frame": frame,
		"stamina": stamina, "health": health, "freeze": freeze,
		"position": [position.x, position.y, position.z],
		"inputs": inputs.duplicate(true), "effects": active_effects,
		"cooldowns": cooldowns.duplicate(), "defeated": defeated,
	}
	if variables != null:
		result["variables"] = variables.values.duplicate()
	return result
