@tool
extends "res://samples/phase5/air/air_chase_target.gd"
## One instance per world. Eligibility is pure. Charge only on committed entry.
const LIMIT := 2
const REACH := 1.75
const HEIGHT := 1.25
var _used: Dictionary[StringName, int] = {}

func validate(parameters: Dictionary) -> String:
	if parameters.has("operation"):
		return "" if parameters.operation in ["reset_steps", "spend_step"] else "unknown air step operation"
	return super.validate(parameters)

func remaining(id: StringName) -> int:
	return maxi(0, LIMIT - _used.get(id, 0))

func reset() -> void:
	_used.clear()

func on_begin(context: Dictionary, parameters: Dictionary) -> Variant:
	var id: StringName = context.actor
	if parameters.get("operation") == "reset_steps":
		_used.erase(id)
	elif parameters.get("operation") == "spend_step":
		_used[id] = _used.get(id, 0) + 1
	return null

func evaluate(context: Dictionary, parameters: Dictionary) -> Dictionary:
	var result := super.evaluate(context, parameters)
	if not result.passed:
		return result
	var gap: Vector3 = context.positions[result.target_actor] - context.position
	if remaining(context.actor) == 0:
		result.reason = "step_limit"
	elif Vector2(gap.x, gap.z).length() > REACH:
		result.reason = "out_of_range"
	elif absf(gap.y) > HEIGHT:
		result.reason = "height_gap"
	result.passed = result.reason == "ready"
	return result
