@tool
extends CDExtensionType
## Manual lock wins. Without one, use only confirmed hits of this execution.
var lock_for_actor: Callable

func validate(parameters: Dictionary) -> String:
	return "missing attack segment" if String(parameters.get("segment", "")).is_empty() else ""

func evaluate(context: Dictionary, parameters: Dictionary) -> Dictionary:
	var target := StringName(lock_for_actor.call(context.actor)) if lock_for_actor.is_valid() else &""
	var segment := StringName(parameters.segment)
	var targets: Dictionary = context.get("target_states", {})
	var hits: Dictionary = context.get("normal_hit_targets", {}).get(segment, {})
	var manual := not target.is_empty()
	if not manual and not hits.is_empty():
		# Prefer a target already in the combo, then the one originally aimed at.
		# The fallback uses a stable actor ID, independent of physics hit order.
		var ids := hits.keys()
		ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
		for preferred: StringName in [context.get("motion_target", &""), context.get("aim_target", &"")]:
			if hits.has(preferred):
				target = preferred
				break
		if target.is_empty():
			target = ids[0]
			for id: StringName in ids:
				if targets.has(id) and not targets[id].defeated and not targets[id].grounded:
					target = id
					break
	var reason := "ready"
	if target.is_empty():
		reason = "no_hit"
	elif not targets.has(target) or targets[target].defeated:
		reason = "target_invalid"
	elif not hits.has(target):
		reason = "different_target"
	elif targets[target].grounded:
		reason = "target_grounded"
	return {"passed":reason == "ready", "reason":reason, "segment":segment,
			"target_actor":target, "motion_target":target, "manual_lock":manual}
