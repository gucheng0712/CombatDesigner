@tool
class_name CDSkillDef
extends Resource
## Read-only after registration. Each spawn snapshots this resource.
const Region = preload("spatial/attack_region.gd")
const Operation = preload("variable_operation.gd")
enum Mode { LINE, GROUND, HOMING }
@export var skill_id: StringName = &"wave"
@export var segment: StringName = &"cut"
@export_enum("直线","地面定点","水平追踪") var mode: int = Mode.LINE
@export var lifetime: int = 40
@export var active_from: int = 0
@export var active_until: int = 40
@export var interval: int = 40
## Sample a ground hazard throughout each pulse, sharing one victim ledger.
@export var continuous_ground := false
@export var speed: float = 12.0
@export var reach: float = 8.0
@export var turn_degrees: float = 3.0
@export var height: float = 1.0
@export var max_targets: int = 2
@export var regions: Array[Resource] = []
@export var end_with_source := false
@export var end_on_loss := false
@export var freeze_source := false
@export var notify_hit: Operation:
	set(value):
		notify_hit = value
		notify_property_list_changed()
@export var tint := Color("29dafe")
@export var visual: PackedScene


func problem() -> String:
	if not String(skill_id).is_valid_identifier(): return "skill_id"
	if not String(segment).is_valid_identifier(): return "segment"
	if mode < 0 or mode > 2: return "mode"
	if lifetime <= 0: return "lifetime"
	if active_from < 0 or active_until <= active_from or active_until > lifetime: return "active_from / active_until"
	if interval <= 0: return "interval"
	if max_targets < 1: return "max_targets"
	if not is_finite(reach) or reach <= 0: return "reach"
	if not is_finite(speed) or (speed <= 0 and mode != Mode.GROUND): return "speed"
	if not is_finite(height) or height < 0: return "height"
	if not is_finite(turn_degrees) or turn_degrees < 0 or turn_degrees > 180: return "turn_degrees"
	if regions.is_empty(): return "regions"
	var seen := {}
	for item: Resource in regions:
		var r := item as Region
		if not r: return "regions 只能引用攻击区，禁止递归生成"
		if r.region_id.is_empty() or seen.has(r.region_id): return "regions.region_id"
		seen[r.region_id] = true
		if r.impact_mode not in [0,1,2]: return "regions.impact_mode"
		if r.reference_mode != 0 or not r.offset.is_finite() or not r.motion.is_zero_approx(): return "regions.offset / motion"
		if not is_finite(r.radius) or r.radius <= 0: return "regions.radius"
		if r.damage < 0 or r.block_cost < 0 or r.target_freeze < 0 or r.attacker_freeze < 0: return "regions.damage / block_cost / freeze"
		if not r.knockback.is_finite() or r.reaction_type not in [0,1,2,3]: return "regions.knockback / reaction_type"
	return ""


# Variable operations normally get their operand from the graph editor.
# Expose the same stored value when authoring a standalone skill.
func _get_property_list() -> Array[Dictionary]:
	var fields: Array[Dictionary] = []
	if notify_hit:
		fields.append({"name":"integer_operand","type":TYPE_BOOL,"usage":PROPERTY_USAGE_EDITOR})
		fields.append({"name":"notification_value","type":typeof(notify_hit.value),"usage":PROPERTY_USAGE_EDITOR})
	return fields


func _get(property: StringName) -> Variant:
	if notify_hit and property == &"integer_operand": return notify_hit.value is int
	if notify_hit and property == &"notification_value": return notify_hit.value
	return null


func _set(property: StringName, value: Variant) -> bool:
	if not notify_hit or property not in [&"integer_operand",&"notification_value"]: return false
	if property == &"integer_operand":
		if value: notify_hit.value = 1
		else: notify_hit.value = true
		notify_property_list_changed()
	else:
		notify_hit.value = value
	notify_hit.emit_changed()
	emit_changed()
	return true
