@tool
extends "res://samples/phase5/air/air_chase_target.gd"
## The graph owns step counts. Only graphs without air_steps_left can opt
## into the old two-use effect by declaring reset_steps / spend_step.
const REACH := 1.75
const HEIGHT := 1.25
var _legacy_left: Dictionary[StringName, int] = {}

func validate(parameters: Dictionary) -> String:
	if parameters.has("operation"):
		return "" if parameters.operation in ["reset_steps", "spend_step"] else "unknown air step operation"
	return super.validate(parameters)

func on_begin(context: Dictionary, parameters: Dictionary) -> Variant:
	if context.get("variables", {}).has(&"air_steps_left"): return null
	var id: StringName = context.actor
	match parameters.get("operation"):
		"reset_steps": _legacy_left.erase(id)
		"spend_step": _legacy_left[id] = maxi(0, remaining(id) - 1)
	return null

func remaining(id: StringName) -> int:
	return _legacy_left.get(id, 2)

func reset() -> void:
	_legacy_left.clear()

func evaluate(context: Dictionary, parameters: Dictionary) -> Dictionary:
	var result := super.evaluate(context, parameters)
	if not result.passed:
		return result
	var gap: Vector3 = context.positions[result.target_actor] - context.position
	if not context.get("variables", {}).has(&"air_steps_left") and remaining(context.actor) == 0:
		result.reason = "step_limit"
	elif Vector2(gap.x, gap.z).length() > REACH:
		result.reason = "out_of_range"
	elif absf(gap.y) > HEIGHT:
		result.reason = "height_gap"
	result.passed = result.reason == "ready"
	return result
