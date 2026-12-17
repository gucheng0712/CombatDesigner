@tool
extends Node3D
## The hit fixes the horizontal origin. Sample by actor age so pausing,
## Hit Stop and scrubbing in either direction all produce the same drop.
const FALL := 13
const FADE := 6
const HEIGHT := .58
const RADIUS := .175
const START := .98
var trunk := MeshInstance3D.new()
var shadow := MeshInstance3D.new()
var age := 0
var hold := 0


func _init() -> void:
	top_level = true
	var wood := CylinderMesh.new()
	wood.radial_segments = 14
	wood.rings = 0
	wood.top_radius = RADIUS*.94
	wood.bottom_radius = RADIUS
	wood.height = HEIGHT
	trunk.mesh = wood
	var bark := ShaderMaterial.new()
	bark.shader = preload("substitute_log.gdshader")
	bark.set_shader_parameter("radius", RADIUS)
	trunk.material_override = bark
	add_child(trunk)
	# The actor's contact shadow moves away with the real body.
	var disk := CylinderMesh.new()
	disk.height = .006
	disk.top_radius = .225
	disk.bottom_radius = .225
	shadow.mesh = disk
	var matte := StandardMaterial3D.new()
	matte.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	matte.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow.material_override = matte
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shadow)


func place(at: Vector3, away: Vector3, duration: int, step := 0) -> void:
	# Local +Z points along the blow regardless of the caster's facing.
	var axis := Vector3(away.x,0,away.z).normalized()
	global_transform = Transform3D(Basis.looking_at(-axis, Vector3.UP) if not axis.is_zero_approx() else Basis.IDENTITY, at)
	hold = duration
	seek(step)


func seek(step: int) -> void:
	age = step
	visible = step < FALL + hold + FADE
	if not visible: return
	# Accelerate from waist height. One short, low rebound on the deck.
	var t := minf(1., float(step) / FALL)
	var bounce := clampf(float(step - FALL) / 5., 0., 1.)
	var lift := (START - HEIGHT*.5) * (1. - t*(.24 + .76*t))
	lift += .045 * 4. * bounce * (1. - bounce)
	var tilt := (.18 + .26 * sin(PI*t)) * (1.-t) - .07 * sin(PI*bounce)
	trunk.rotation = Vector3(tilt,.63*t,0.)
	trunk.position.y = HEIGHT*.5 + lift
	var alpha := 1.-smoothstep(FALL + hold,FALL + hold + FADE,step)
	trunk.material_override.set_shader_parameter("opacity",alpha)
	shadow.position.y = .025
	shadow.scale = Vector3.ONE * (1. + lift*.37)
	shadow.material_override.albedo_color = Color(.052,.064,.069,(.29-.26*lift)*alpha)
