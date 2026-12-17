@tool
class_name CDBehaviorTrack
extends Resource
## One event or one half-open interval owned by a behavior definition.

@export var track_id: StringName
## The event or effect consumed by the game can outlive the identifier of this row.
@export var signal_id: StringName
@export var kind: StringName = &"event"
## Response window follows this attack, including the first frame after its last contact.
@export var follow_attack: StringName
@export var start_frame: int = 0
@export var end_frame: int = 1
@export var on_enter: bool = false
@export var regions: Array[Resource] = []
## Suppress further attacker hit stop after this segment's first settled step.
@export var attacker_freeze_once := false
## Optional visual anchored when the host confirms this track. Independent
## of the gameplay interval. A negative value means no anchored presentation.
@export_range(-1, 120) var anchor_hold_frames := -1
@export var extension: Resource
const Skill = preload("skill_def.gd")
@export var skill: Skill
@export var spawn_offset := Vector3(0, 0.95, 0)
@export var socket: StringName
@export_enum("出招朝向", "按下时方向", "指向原目标") var direction_policy: int = 0


func revision_default_fields() -> Dictionary:
	return {&"anchor_hold_frames":-1, &"attacker_freeze_once":false, &"follow_attack":&"", &"skill": null, &"spawn_offset": Vector3(0, 0.95, 0), &"socket": &"", &"direction_policy": 0}


func signal_key() -> StringName:
	return track_id if signal_id.is_empty() else signal_id
