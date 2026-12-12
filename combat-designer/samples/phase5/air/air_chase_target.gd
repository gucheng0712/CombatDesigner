@tool
extends CDExtensionType
## The host supplies the current lock. Combat state comes from the rule's trial step.
var lock_for_actor: Callable

func validate(parameters: Dictionary) -> String:
	return "missing attack segment" if String(parameters.get("segment", "")).is_empty() else ""

func evaluate(context: Dictionary, parameters: Dictionary) -> Dictionary:
	var target := StringName(lock_for_actor.call(context.actor)) if lock_for_actor.is_valid() else &""
	var segment := StringName(parameters.segment)
	var targets: Dictionary = context.get("target_states", {})
	var hits: Dictionary = context.get("normal_hit_targets", {}).get(segment, {})
	var reason := "ready"
	if target.is_empty():
		reason = "no_lock"
	elif not targets.has(target) or targets[target].defeated:
		reason = "target_invalid"
	elif not hits.has(target):
		reason = "different_target"
	elif targets[target].grounded:
		reason = "target_grounded"
	return {"passed":reason == "ready", "reason":reason, "segment":segment, "target_actor":target}
