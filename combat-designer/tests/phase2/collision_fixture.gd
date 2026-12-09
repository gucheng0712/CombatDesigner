extends RefCounted

static func wall(parent: Node, position: Vector3, size: Vector3) -> StaticBody3D:
	var solid := StaticBody3D.new()
	solid.collision_layer = 1
	solid.collision_mask = 2
	solid.position = position
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	solid.add_child(collider)
	parent.add_child(solid)
	return solid


static func floor_body(parent: Node) -> StaticBody3D:
	return wall(parent, Vector3(0, -0.5, 0), Vector3(100, 1, 100))


static func actor(parent: Node, position: Vector3, facing: Vector3 = Vector3.FORWARD, solid: bool = true) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.position = position
	body.rotation.y = atan2(-facing.x, -facing.z)
	body.collision_layer = 2 if solid else 0
	body.collision_mask = 3 if solid else 1
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.65
	var collider := CollisionShape3D.new()
	collider.shape = capsule
	collider.position.y = 0.825
	body.add_child(collider)
	parent.add_child(body)
	return body
