@tool
class_name CDAttackRegion
extends "region_reference.gd"

const Impulse = preload("../camera_impulse.gd")

## Spherical local volume. motion is the local travel over the owning track.
@export var region_id: StringName = &"weapon"
@export var offset := Vector3(0.0, 0.95, -0.9)
@export_range(0.001, 10.0) var radius: float = 0.48
@export var motion := Vector3.ZERO
## Local angle of the weapon about the character's vertical axis, in degrees.
@export var yaw_start_degrees: float = 0.0
@export var yaw_travel_degrees: float = 0.0
@export_flags_3d_physics var layer: int = 4
@export_flags_3d_physics var mask: int = 8
@export var sweep: bool = false
@export var damage: int = 10
@export var block_cost: int = 3
@export var interrupt: bool = true
@export var attacker_freeze: int = 3
@export var target_freeze: int = 4
@export var camera_impulse: Impulse
@export_enum("Default", "Normal", "Launch", "Heavy") var reaction_type: int = 0
@export var priority: int = 0
## Legacy resources did not distinguish an unset impulse from a zero vector.
## SET replaces even a pending impulse with zero. KEEP ignores the stored vector.
enum ImpactMode { AUTO, SET, KEEP }
@export var impact_mode: ImpactMode = ImpactMode.AUTO
## Local velocity set by the winning hit reaction (-Z is forward).
@export var knockback := Vector3.ZERO


func sets_impact_velocity() -> bool:
	return impact_mode == ImpactMode.SET or (impact_mode == ImpactMode.AUTO and not knockback.is_zero_approx())


func revision_default_fields() -> Dictionary:
	var defaults := super.revision_default_fields()
	defaults[&"reaction_type"] = 0
	defaults[&"impact_mode"] = ImpactMode.AUTO
	defaults[&"camera_impulse"] = null
	return defaults


func local_center(progress: float) -> Vector3:
	return local_offset(progress).rotated(Vector3.UP, yaw_at(progress))


func local_offset(progress: float) -> Vector3:
	return offset + motion * progress


func yaw_at(progress: float) -> float:
	return deg_to_rad(yaw_start_degrees + progress * yaw_travel_degrees)
