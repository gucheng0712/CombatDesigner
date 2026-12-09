@tool
class_name CDHurtRegion
extends Resource

@export var part: StringName = &"torso"
@export var offset := Vector3(0, 0.9, 0)
@export_range(0.001, 10.0) var radius: float = 0.43
@export_flags_3d_physics var layer: int = 8
@export_flags_3d_physics var mask: int = 4
