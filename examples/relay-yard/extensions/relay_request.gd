@tool
extends "res://addons/combat_designer/extension_type.gd"

func validate(parameters: Dictionary) -> String:
	if String(parameters.get("target", "")).is_empty():
		return "需要指定目标节点"
	if typeof(parameters.get("order")) != TYPE_INT or typeof(parameters.get("priority")) != TYPE_INT:
		return "order 与 priority 必须为整数"
	return ""

func on_event(_context: Dictionary, parameters: Dictionary) -> Dictionary:
	return {"target": StringName(parameters.target), "priority": int(parameters.priority),
			"order": int(parameters.order)}
