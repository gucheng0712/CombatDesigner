extends MeshInstance3D

var lines := ImmediateMesh.new()
var ink := StandardMaterial3D.new()

func _ready() -> void:
	mesh = lines
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.vertex_color_use_as_albedo = true
	ink.no_depth_test = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _line(a:Vector3, b:Vector3, color:Color) -> void:
	lines.surface_set_color(color)
	lines.surface_add_vertex(a)
	lines.surface_set_color(color)
	lines.surface_add_vertex(b)

func draw_shapes(shapes:Array) -> void:
	lines.clear_surfaces()
	if shapes.is_empty(): return
	lines.surface_begin(Mesh.PRIMITIVE_LINES, ink)
	for item:Dictionary in shapes:
		var kind:String = item.kind
		if kind in ["attack","hurt"]:
			var center:Vector3 = item.pos
			var radius:float = item.radius
			var color := Color("#ff8853") if kind == "attack" else Color("#62f6d6")
			for axis:Vector3 in [Vector3.UP,Vector3.RIGHT,Vector3.FORWARD]:
				var vector := (Vector3.UP if axis==Vector3.RIGHT else Vector3.RIGHT)*radius
				for i in 24:
					_line(center+vector.rotated(axis,TAU*i/24),center+vector.rotated(axis,TAU*(i+1)/24),color)
		elif kind == "break":
			var p:Vector3 = item.pos
			_line(p-Vector3.ONE*0.09,p+Vector3.ONE*0.09,Color.WHITE)
		elif item.has("from") and item.has("to"):
			var color := Color("#ffc644") if kind=="requested" else Color("#83b8ff")
			_line(item.from+Vector3.UP*0.025,item.to+Vector3.UP*0.025,color)
	lines.surface_end()
