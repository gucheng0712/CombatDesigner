@tool
extends RefCounted
## Pure decision over a snapshot. Only the winning transition owns the result.
static func choose(ctx: Dictionary, policy: Dictionary) -> Dictionary:
	var segment := StringName(policy.segment)
	var hits: Dictionary = ctx.get("normal_hit_targets", {}).get(segment, {})
	var states: Dictionary = ctx.get("target_states", {})
	var input: Dictionary = ctx.get("input", {})
	var manual := StringName(ctx.get("manual_target", &""))
	var combo := StringName(ctx.get("motion_target", &""))
	var aim := StringName(ctx.get("aim_target", &""))
	var preferred := combo if not combo.is_empty() else aim
	var strict := manual
	if strict.is_empty() and not policy.get("fallback",true):
		strict = preferred
	var previous := StringName(input.get("locked_at_press", &""))
	var expired: bool = input.get("expired_lock", false) or (not previous.is_empty()
			and (not states.has(previous) or states[previous].defeated))
	var direction: Vector3 = input.get("world_direction",Vector3.ZERO)
	direction.y = 0.0
	var ids := states.keys()
	for key: StringName in [strict,previous,preferred]:
		if key != &"" and not ids.has(key): ids.append(key)
	ids.sort_custom(func(a: StringName,b: StringName)->bool: return String(a)<String(b))
	var rows: Array[Dictionary] = []
	var best: Dictionary = {}
	var reason := "no_hit"
	var reach := float(policy.get("distance",0.0))
	var height := float(policy.get("height",0.0))
	for id: StringName in ids:
		if id == ctx.actor: continue
		var gap: Vector3 = ctx.get("positions",{}).get(id,Vector3.ZERO) - ctx.get("position",Vector3.ZERO)
		var dy := absf(gap.y)
		gap.y = 0.0
		var angle := 0.0 if direction.is_zero_approx() else direction.angle_to(gap)
		var rank := 0 if combo == id else (1 if aim == id else 2)
		var distance := gap.length()
		var why := "ready"
		if expired:
			why = "expired_lock"
		elif not strict.is_empty() and id != strict:
			why = "manual_only" if manual != &"" else "fallback_disabled"
		elif not states.has(id) or states[id].defeated:
			why = "target_invalid"
		elif not hits.has(id):
			why = "different_target"
		elif policy.get("airborne",false) and states[id].grounded:
			why = "target_grounded"
		elif reach > 0.0 and distance > reach:
			why = "out_of_range"
		elif height > 0.0 and dy > height:
			why = "height_gap"
		elif policy.get("clear_path",false) and ctx.get("occluded",{}).has(id):
			why = "occluded"
		var row := {"target_actor":id,"outcome":why,"rank":rank,"angle":angle,"distance":distance,"height":dy}
		rows.append(row)
		if why != "ready":
			if strict == id or (strict.is_empty() and (preferred == id or reason == "no_hit" and hits.has(id))):
				reason = why
			continue
		if best.is_empty() or rank < best.rank or (rank == best.rank and (angle < best.angle or (angle == best.angle and distance < best.distance))):
			best = row
	var chosen := StringName(best.get("target_actor",strict if strict != &"" else preferred))
	for row: Dictionary in rows:
		if row.outcome == "ready":
			row.outcome = "selected" if row.target_actor == chosen else "lower_rank"
	return {"passed":not best.is_empty(),"reason":"ready" if not best.is_empty() else reason,
			"segment":segment,"target_actor":chosen,"motion_target":chosen,"manual_lock":manual!=&"",
			"candidates":rows}
