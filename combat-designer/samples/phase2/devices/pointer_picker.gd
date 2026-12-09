extends RefCounted
## Ray-pick the drawn fighter, including attached weapons. Render and headless
## tests use the same mesh data. The gameplay capsule is intentionally wider
## than some body parts and cannot describe the silhouette of a moving blade.

class SkinSurface:
	var node: MeshInstance3D
	var rig: Skeleton3D
	var vertices: PackedVector3Array
	var indices: PackedInt32Array
	var weights: PackedFloat32Array
	var binds: PackedInt32Array
	var influences: int
	var bone_ids: Dictionary[int, int] = {}
	var bind_boxes: Dictionary[int, AABB] = {}
	var triangles: TriangleMesh
	var rigid_bind: int = -1

	func _init(part: MeshInstance3D, surface_index: int) -> void:
		node = part
		rig = part.get_node(part.skeleton) as Skeleton3D
		var arrays := part.mesh.surface_get_arrays(surface_index)
		vertices = arrays[Mesh.ARRAY_VERTEX]
		indices = arrays[Mesh.ARRAY_INDEX]
		weights = arrays[Mesh.ARRAY_WEIGHTS]
		binds = arrays[Mesh.ARRAY_BONES]
		influences = weights.size() / vertices.size()
		for i in vertices.size():
			for channel in influences:
				var at := i*influences + channel
				if weights[at] <= 0.0: continue
				var bind := binds[at]
				if bind_boxes.has(bind):
					bind_boxes[bind] = bind_boxes[bind].expand(vertices[i])
				else:
					bind_boxes[bind] = AABB(vertices[i], Vector3.ZERO)
					var name := part.skin.get_bind_name(bind)
					bone_ids[bind] = rig.find_bone(name) if name != &"" else part.skin.get_bind_bone(bind)
		if indices.is_empty():
			indices.resize(vertices.size())
			for i in indices.size(): indices[i] = i
		if bone_ids.size() == 1 and part.mesh.get_surface_count() == 1:
			rigid_bind = bone_ids.keys()[0]
			triangles = part.mesh.generate_triangle_mesh()

	func distance(origin: Vector3, end: Vector3) -> float:
		var matrices: Dictionary[int, Transform3D] = {}
		var bounds := AABB()
		var has_bounds := false
		for bind: int in bone_ids:
			var transform := rig.global_transform * rig.get_bone_global_pose(bone_ids[bind]) * node.skin.get_bind_pose(bind)
			if bind == rigid_bind:
				return RigidPart.ray_distance(triangles, transform, origin, end)
			matrices[bind] = transform
			var box := transform * bind_boxes[bind]
			bounds = bounds.merge(box) if has_bounds else box
			has_bounds = true
		# Skinned vertices are convex combinations of their bone positions. This
		# envelope cheaply rejects whole limbs without turning the box into a hit.
		if not has_bounds or bounds.grow(0.001).intersects_segment(origin, end) == null:
			return INF
		var posed := PackedVector3Array()
		posed.resize(vertices.size())
		for i in vertices.size():
			var p := Vector3.ZERO
			var base := i*influences
			for channel in influences:
				var at := base+channel
				if weights[at] > 0.0:
					p += (matrices[binds[at]] * vertices[i]) * weights[at]
			posed[i] = p
		var best := INF
		for i in range(0, indices.size(), 3):
			var point: Variant = Geometry3D.segment_intersects_triangle(origin, end,
					posed[indices[i]], posed[indices[i+1]], posed[indices[i+2]])
			if point != null:
				best = minf(best, origin.distance_to(point))
		return best

class RigidPart:
	var node: MeshInstance3D
	var triangles: TriangleMesh
	var attachment: BoneAttachment3D
	var rig: Skeleton3D
	var rest_transform: Transform3D
	var fixed_in_world: bool

	func _init(part: MeshInstance3D, fixed: bool) -> void:
		node = part
		triangles = part.mesh.generate_triangle_mesh()
		attachment = part.get_parent() as BoneAttachment3D
		if attachment != null: rig = attachment.get_parent() as Skeleton3D
		fixed_in_world = fixed
		if fixed: rest_transform = part.global_transform

	static func ray_distance(mesh: TriangleMesh, transform: Transform3D, origin: Vector3, end: Vector3) -> float:
		if mesh == null: return INF
		var inverse := transform.affine_inverse()
		var hit := mesh.intersect_segment(inverse * origin, inverse * end)
		return INF if hit.is_empty() else origin.distance_to(transform * Vector3(hit.position))

	func distance(origin: Vector3, end: Vector3) -> float:
		if attachment != null and rig != null:
			var bone := rig.get_bone_global_pose(attachment.bone_idx)
			return ray_distance(triangles, rig.global_transform * bone * node.transform, origin, end)
		return ray_distance(triangles, rest_transform if fixed_in_world else node.global_transform, origin, end)

class FighterGeometry:
	var rigid_parts: Array[RigidPart] = []
	var surfaces: Array[SkinSurface] = []

	func _init(view: Node3D) -> void:
		for child: Node in view.find_children("*", "MeshInstance3D", true, false):
			var part := child as MeshInstance3D
			if part.mesh == null: continue
			if part.skin == null:
				rigid_parts.append(RigidPart.new(part, false))
			else:
				for surface in part.mesh.get_surface_count():
					surfaces.append(SkinSurface.new(part, surface))

	func distance(origin: Vector3, end: Vector3) -> float:
		var best := INF
		for part: RigidPart in rigid_parts:
			if part.node.is_visible_in_tree(): best = minf(best, part.distance(origin, end))
		for surface: SkinSurface in surfaces:
			if surface.node.is_visible_in_tree(): best = minf(best, surface.distance(origin, end))
		return best

var player: FighterGeometry
var opponent: FighterGeometry
var terrain: Array[RigidPart] = []

func _init(player_view: Node3D, opponent_view: Node3D, environment: Node3D) -> void:
	player = FighterGeometry.new(player_view)
	opponent = FighterGeometry.new(opponent_view)
	for child: Node in environment.find_children("*", "MeshInstance3D", true, false):
		var part := child as MeshInstance3D
		if part.mesh != null: terrain.append(RigidPart.new(part, true))

func hits_opponent(camera: Camera3D, pixel: Vector2) -> bool:
	if not camera.get_viewport().get_visible_rect().has_point(pixel): return false
	var origin := camera.project_position(pixel, camera.near)
	var direction := camera.project_ray_normal(pixel)
	var distance := opponent.distance(origin, camera.project_position(pixel, camera.far))
	if not is_finite(distance): return false
	# Only check foreground geometry if an actual enemy triangle was hit.
	var end := origin + direction * maxf(0.0, distance - 0.001)
	if is_finite(player.distance(origin, end)): return false
	for part: RigidPart in terrain:
		if part.node.is_visible_in_tree() and is_finite(part.distance(origin, end)): return false
	return true

