extends RefCounted
## Shared graybox construction. All static collision and visuals use the same transforms.

const PIER_HEIGHT := .64

static func material(hex: String, metallic: float = 0.0, roughness: float = 0.82) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(hex)
	mat.metallic = metallic
	mat.roughness = roughness
	return mat


static func mesh(parent: Node3D, shape: Mesh, mat: Material, at: Vector3) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = shape
	item.material_override = mat
	parent.add_child(item)
	item.position = at
	return item


static func box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	return mesh(parent, shape, mat, at)


static func cylinder(parent: Node3D, bottom: float, top: float, height: float, at: Vector3,
		mat: Material, sides: int = 12) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.bottom_radius = bottom
	shape.top_radius = top
	shape.height = height
	shape.radial_segments = sides
	return mesh(parent, shape, mat, at)


static func sphere(parent: Node3D, radius: float, height: float, at: Vector3, mat: Material) -> MeshInstance3D:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = height
	shape.radial_segments = 12
	shape.rings = 6
	return mesh(parent, shape, mat, at)


static func ring(parent: Node3D, radius: float, thickness: float, mat: Material, y: float, arc: float = TAU) -> MeshInstance3D:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := maxi(4, ceili(64.0 * arc / TAU))
	for i in count:
		var a := Vector3(cos(arc * i / count), 0, sin(arc * i / count))
		var b := Vector3(cos(arc * (i + 1) / count), 0, sin(arc * (i + 1) / count))
		for v: Vector3 in [a * radius, b * radius, a * (radius - thickness), b * radius, b * (radius - thickness), a * (radius - thickness)]:
			surface.set_normal(Vector3.UP)
			surface.add_vertex(v)
	var instance := mesh(parent, surface.commit(), mat, Vector3.UP * y)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


## A notch on the player's ground ring shows the actor's committed facing,
## including while movement and aim point in different directions.
static func facing_indicator(parent: Node3D, mat: Material) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner: Vector3 in [Vector3(-0.11, 0, -0.44), Vector3(0, 0, -0.65), Vector3(0.11, 0, -0.44)]:
		surface.set_normal(Vector3.UP)
		surface.add_vertex(corner)
	var marker := mesh(parent, surface.commit(), mat, Vector3.UP*0.002)
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func solid(parent: Node3D, at: Vector3, size: Vector3, mat: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 2
	parent.add_child(body)
	body.position = at
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	box(body, size, Vector3.ZERO, mat)
	return body


static func courtyard(root: Node3D) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#263640")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#bbd1db")
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var sky := WorldEnvironment.new()
	sky.environment = env
	root.add_child(sky)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -32, 0)
	sun.light_color = Color("#ffdfb5")
	sun.light_energy = 1.65
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 44
	root.add_child(sun)
	var paving := Shader.new()
	paving.code = """
shader_type spatial;
varying vec3 world_pos;
void vertex() {world_pos=(MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;}
void fragment() {
	vec2 p = world_pos.xz / vec2(1.7,1.05);
	p.x += 0.5*mod(floor(p.y),2.0);
	vec2 d = min(fract(p),1.0-fract(p));
	float seam=smoothstep(0.002,0.015,min(d.x,d.y));
	float tint=fract(sin(dot(floor(p),vec2(127.1,311.7)))*43758.5453);
	vec3 stone=mix(vec3(0.056,0.076,0.082),vec3(0.086,0.106,0.112),tint);
	float wear=smoothstep(0.0,5.8,length(world_pos.xz));
	ALBEDO = mix(stone*0.68,stone,seam)*(1.07-wear*0.13);
	ROUGHNESS=0.96;
}
"""
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = paving
	solid(root, Vector3(0,-0.18,0), Vector3(19,0.36,16), floor_mat)
	var border := material("#536165")
	var cap := material("#939583")
	var bronze := material("#bd9b62",0.25)
	var stripe := material("#cec5a6")
	var iron := material("#464849",0.45)
	var post := material("#76634e")
	var cloth := material("#376564")
	ring(root, 3.92, 0.045, stripe, 0.011)
	ring(root, 4.10, 0.024, bronze, 0.012)
	for i in 8:
		var angle: float = TAU*i/8.0
		var at := Vector3(sin(angle),0,cos(angle))
		var mark := box(root,Vector3(0.055,0.012,0.27),at*3.86+Vector3.UP*0.016,bronze)
		mark.rotation.y=angle
	for side: int in [-1,1]:
		var back := solid(root,Vector3(0,0.35,side*6.7),Vector3(17,0.7,0.5),border)
		box(back,Vector3(17.2,0.12,0.58),Vector3.UP*0.39,cap)
		var edge := solid(root,Vector3(side*8.2,0.35,0),Vector3(0.5,0.7,13.4),border)
		box(edge,Vector3(0.58,0.12,13.4),Vector3.UP*0.39,cap)
		for i in [-2, -1, 0, 1, 2]:
			var pillar := Node3D.new()
			root.add_child(pillar)
			pillar.position=Vector3(i*3.8,0.0,side*7.05)
			box(pillar,Vector3(0.72,1.23,0.72),Vector3.UP*0.615,border)
			box(pillar,Vector3(0.82,0.15,0.82),Vector3.UP*1.28,cap)
			if side<0 and absi(i)==1:
				cylinder(pillar,0.055,0.045,2.3,Vector3.UP*2.39,post)
				box(pillar,Vector3(0.98,0.055,0.075),Vector3(0,3.35,0),bronze)
				box(pillar,Vector3(0.78,1.05,0.045),Vector3(0,2.8,0.04),cloth)
				var badge:=box(pillar,Vector3(0.22,0.22,0.015),Vector3(0,2.9,0.072),bronze)
				badge.rotation.z=PI/4
			else:
				cylinder(pillar,0.28,0.19,0.24,Vector3.UP*1.47,iron,8)
	# Low stone piers give the player two accessible obstructions for lunge checks.
	for x: float in [-5.2,5.2]:
		var pier:=solid(root,Vector3(x,PIER_HEIGHT*.5,-1.0),Vector3(0.95,PIER_HEIGHT,1.8),border)
		box(pier,Vector3(1.02,0.10,1.87),Vector3.UP*(PIER_HEIGHT*.5-.045),cap)
