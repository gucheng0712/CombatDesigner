extends Node3D
## World-space feedback. The host owns the combat clock, including single steps.

const CAPACITY := 8
const GOLD := Color("#ffb33b")
const MINT := Color("#36efdb")
const CORAL := Color("#ff5530")

class Impact:
	var origin: Vector3
	var kind: StringName
	var age := 0
	var lifetime := 11
	var tint := GOLD
	var rays: Array[Vector3] = []

var _active: Array[Impact] = []
var _mesh := ImmediateMesh.new()
var _ink := ShaderMaterial.new()


func _ready() -> void:
	# Keep an emitted burst where the contact happened, even if the parent moves.
	top_level = true
	global_transform = Transform3D.IDENTITY
	var display := MeshInstance3D.new()
	display.mesh = _mesh
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(display)
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
void fragment() {
	ALBEDO = COLOR.rgb * 2.6;
	ALPHA = COLOR.a;
}
"""
	_ink.shader = shader


func burst(point: Vector3, direction: Vector3, kind: StringName) -> void:
	var hit := Impact.new()
	hit.origin = point
	hit.kind = kind
	var forward := Vector3(direction.x, 0.0, direction.z).normalized()
	if forward.is_zero_approx():
		forward = Vector3.FORWARD
	var side := forward.cross(Vector3.UP)
	var radial := kind in [&"enemy_step", &"slam_land"]
	if kind == &"enemy_step":
		hit.tint = MINT
		hit.lifetime = 14
	elif kind in [&"slam_cut", &"slam_land"]:
		hit.tint = CORAL
		hit.lifetime = 15
	elif kind == &"third_cut":
		hit.lifetime = 13
	var count := 14 if radial else 10
	for i in count:
		var angle := TAU * float(i) / count
		var ray := forward * cos(angle) + side * sin(angle)
		if radial:
			ray.y = (0.2 + 0.18 * (i % 3)) * (-1.0 if kind == &"enemy_step" else 1.0)
		else:
			# Alternate short and long facets. A vertical bias reads in both cameras.
			ray.y = 1.3 * sin(angle * 3.0 + 0.45)
			ray += forward * 0.32
			if kind in [&"lift", &"launch", &"delay_cut"]:
				ray.y += 1.35
			elif kind == &"slam_cut":
				ray.y -= 1.8
		hit.rays.append(ray.normalized() * (0.78 + 0.17 * (i * 3 % 5)))
	if _active.size() == CAPACITY:
		_active.pop_front()
	_active.append(hit)
	_draw_bursts()


func advance() -> void:
	if _active.is_empty():
		return
	for i in range(_active.size() - 1, -1, -1):
		_active[i].age += 1
		if _active[i].age >= _active[i].lifetime:
			_active.remove_at(i)
	_draw_bursts()


func clear_all() -> void:
	_active.clear()
	_mesh.clear_surfaces()


func _draw_bursts() -> void:
	_mesh.clear_surfaces()
	if _active.is_empty():
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _ink)
	for hit: Impact in _active:
		var t := float(hit.age) / hit.lifetime
		var fade := 1.0 - t * t
		var color := Color(hit.tint.srgb_to_linear(), fade)
		var head := Color(color.lerp(Color.WHITE, 0.65), fade)
		var travel := 0.21 + (1.0 - (1.0 - t) * (1.0 - t)) * 0.86
		for ray: Vector3 in hit.rays:
			var tip := hit.origin + travel * ray - Vector3.UP * (0.16 * t * t)
			var tail := tip - ray * (0.27 * (1.0 - t))
			var axis := ray.cross(Vector3.UP).normalized() * (0.036 * (1.0 - t))
			var other := ray.normalized().cross(axis)
			var base := tip.lerp(tail, 0.68)
			# Crossed tapered blades retain their silhouette when viewed edge-on.
			_blade(tail, tip, base, axis, color, head)
			_blade(tail, tip, base, other, color, head)
		if hit.kind in [&"enemy_step", &"slam_land"]:
			var radius := travel * (1.32 if hit.kind == &"slam_land" else 0.93)
			var center := hit.origin + Vector3.UP * (0.035 if hit.kind == &"slam_land" else -0.23 * t)
			_ring(center, radius, 0.078 * (1.0 - t), color, head)
	_mesh.surface_end()


func _blade(tail: Vector3, tip: Vector3, base: Vector3, width: Vector3, edge: Color, light: Color) -> void:
	_mesh.surface_set_color(light)
	_mesh.surface_add_vertex(tail)
	_mesh.surface_set_color(edge)
	_mesh.surface_add_vertex(base + width)
	_mesh.surface_add_vertex(tip)
	_mesh.surface_add_vertex(tip)
	_mesh.surface_add_vertex(base - width)
	_mesh.surface_set_color(light)
	_mesh.surface_add_vertex(tail)


func _ring(center: Vector3, radius: float, width: float, edge: Color, light: Color) -> void:
	var a := Vector3.RIGHT
	for i in 40:
		var angle := TAU * (i + 1) / 40.0
		var b := Vector3(cos(angle), 0, sin(angle))
		var inner := center + Vector3.UP * width * 0.72
		_mesh.surface_set_color(edge)
		_mesh.surface_add_vertex(center + a * radius)
		_mesh.surface_add_vertex(center + b * radius)
		_mesh.surface_set_color(light)
		_mesh.surface_add_vertex(inner + a * (radius - width))
		_mesh.surface_add_vertex(inner + a * (radius - width))
		_mesh.surface_add_vertex(inner + b * (radius - width))
		_mesh.surface_set_color(edge)
		_mesh.surface_add_vertex(center + b * radius)
		a = b
