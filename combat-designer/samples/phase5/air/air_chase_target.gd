@tool
extends CDExtensionType
## Manual lock wins. Without one, use only confirmed hits of this execution.
var lock_for_actor: Callable

func validate(parameters: Dictionary) -> String:
	return "missing attack segment" if String(parameters.get("segment", "")).is_empty() else ""

const Selector = preload("res://addons/combat_designer/target_selector.gd")

func evaluate(context: Dictionary, parameters: Dictionary) -> Dictionary:
	var ctx := context.duplicate()
	ctx.manual_target = lock_for_actor.call(context.actor) if lock_for_actor.is_valid() else &""
	var policy := parameters.duplicate()
	policy.airborne = true
	var result := Selector.choose(ctx,policy)
	if context.get("target_states",{}).size() <= 2: result.erase("candidates")
	return result
