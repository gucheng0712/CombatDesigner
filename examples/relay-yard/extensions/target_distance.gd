@tool
extends "res://addons/combat_designer/extension_type.gd"

func validate(parameters: Dictionary) -> String:
	var limit: Variant = parameters.get("maximum")
	if typeof(limit) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(limit)) or float(limit) < 0:
		return "maximum 必须为非负有限距离"
	if String(parameters.get("target_actor", "")).is_empty():
		return "需要指定 target_actor"
	return ""

func evaluate(context: Dictionary, parameters: Dictionary) -> Dictionary:
	var target := StringName(parameters.target_actor)
	var positions: Dictionary = context.positions
	var limit := float(parameters.maximum)
	if not positions.has(target):
		return {"passed": false, "target_actor": target, "maximum": limit, "reason": "missing_actor"}
	var origin: Vector3 = context.position
	var actual := origin.distance_to(positions[target])
	return {"passed": actual <= limit, "target_actor": target, "distance": actual, "maximum": limit}
