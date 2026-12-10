@tool
extends "res://addons/combat_designer/extension_type.gd"

## Every source owns one token, even when several tracks display the same marker.
var active: Dictionary = {}
var history: Array[Dictionary] = []
var next_token: int = 0

func validate(parameters: Dictionary) -> String:
	return "" if not String(parameters.get("label", "")).is_empty() else "需要指定标记名称"

func on_begin(context: Dictionary, parameters: Dictionary) -> Variant:
	next_token += 1
	active[next_token] = {"actor": context.actor, "execution": context.execution, "track": context.track, "label": parameters.label}
	history.append({"kind": "begin", "token": next_token, "step": context.world_step,
			"source": active[next_token].duplicate()})
	return next_token

func on_end(context: Dictionary, _parameters: Dictionary, token: Variant) -> void:
	var owned := active.has(token)
	history.append({"kind": "end", "token": token, "step": context.world_step, "owned": owned})
	active.erase(token)
