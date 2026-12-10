@tool
class_name CDBehaviorTrack
extends Resource
## One event or one half-open interval owned by a behavior definition.

@export var track_id: StringName
## The event or effect consumed by the game can outlive the identifier of this row.
@export var signal_id: StringName
@export var kind: StringName = &"event"
@export var start_frame: int = 0
@export var end_frame: int = 1
@export var on_enter: bool = false
@export var regions: Array[Resource] = []
@export var extension: Resource


func signal_key() -> StringName:
	return track_id if signal_id.is_empty() else signal_id
