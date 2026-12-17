@tool
class_name CDCameraImpulse
extends Resource
## Optional visual response for a settled strike. A null profile delegates to
## the host. Percentages use display units (1.2 means 1.2% of viewport height).
enum Direction { FORWARD, BACK, LEFT, RIGHT, UP, DOWN, SWEEP, RISE }

@export var enabled := true
@export var direction: Direction = Direction.FORWARD
@export_range(0, 1.4, 0.01, "suffix:%") var strength := 0.35
@export_range(3, 18, 1) var steps := 5
@export_range(0, 2.0, 0.01, "suffix:%") var zoom := 0.0


## The impact step is local step zero. Return signed displacement and zoom
## weights, shared by the live camera and the editor's one-shot simulation.
static func sample(age: int, duration: int) -> Vector2:
	if age < 0 or age >= duration or duration < 3:
		return Vector2.ZERO
	var rebound := float(roundi(float(duration) / 3.0))
	var shift := lerpf(1.0, -0.3, smoothstep(0.0, rebound, age)) if age <= rebound else \
			lerpf(-0.3, 0.0, smoothstep(rebound, duration, age))
	var push := 0.0 if age == 0 else 1.0 - smoothstep(1.0, duration, age)
	return Vector2(shift, push)


## Resolve a strike in the source actor's basis, before any visual offsets.
static func axis(direction_id: int, actor_basis: Basis, local_tangent := Vector3.ZERO) -> Vector3:
	match direction_id:
		Direction.BACK: return actor_basis.z.normalized()
		Direction.LEFT: return -actor_basis.x.normalized()
		Direction.RIGHT: return actor_basis.x.normalized()
		Direction.UP: return Vector3.UP
		Direction.DOWN: return Vector3.DOWN
		Direction.SWEEP: return (actor_basis * local_tangent).normalized()
		Direction.RISE: return (actor_basis.x + Vector3.UP).normalized()
	return -actor_basis.z.normalized()


## Screen-space content direction (+Y down). The camera moves against it.
static func project_axis(world_axis: Vector3, camera_basis: Basis, fallback := Vector3.ZERO) -> Vector2:
	for candidate: Vector3 in [world_axis, fallback]:
		var projected := Vector2(candidate.dot(camera_basis.x), -candidate.dot(camera_basis.y))
		if projected.length_squared() > 0.000001:
			return projected.normalized()
	return Vector2.RIGHT


func diagnostics() -> Dictionary:
	var issues := {}
	if direction < Direction.FORWARD or direction > Direction.RISE:
		issues.direction = "镜头反馈方向无效"
	if not is_finite(strength) or strength < 0.0 or strength > 1.4:
		issues.strength = "位移须在画面高度的 0%～1.4% 范围内"
	if steps < 3 or steps > 18:
		issues.steps = "镜头回正须为 3～18 个世界步"
	if not is_finite(zoom) or zoom < 0.0 or zoom > 2.0:
		issues.zoom = "镜头推近须在 0%～2% 范围内"
	return issues
