@tool
extends Node3D
## A single visual root for either fighter or the articulated training target.
const KNIGHT = preload("motion/knight.glb")
const ATLAS = preload("motion/knight_knight_texture.png")
const LIBRARY = preload("motion/blade.res")
const SURFACE = preload("cast_surface.gdshader")
const Golem = preload("training_golem.gd")
const Assassin = preload("assassin_view.gd")
var target: Golem
var assassin: Assassin
const MageView = preload("mage_view.gd")
var mage: MageView
var _clock := 0
var _flash := 0
var _body := Node3D.new()
var _surface := ShaderMaterial.new()
var _stride := 0.0
var _last_position := Vector3.ZERO
var _rig: Skeleton3D
var _sword: MeshInstance3D
var _sword_bone: int
var _tip_height: float
var _player: AnimationPlayer
var _model: Node3D
var _old_clip := &""
var _blend: Array[Transform3D] = []
var _blend_steps := 0
var _old_action := &""

func build(is_hero: bool, index: int = 0, is_assassin := false, is_mage := false) -> void:
	add_child(_body)
	if not is_hero:
		target=Golem.new()
		_body.add_child(target)
		target.build(index)
		return
	if is_mage:
		mage = MageView.new()
		_body.add_child(mage)
		mage.build()
		_surface = mage.surface
		pose(&"idle",0,1,Vector3.FORWARD,false)
		return
	if is_assassin:
		assassin = Assassin.new()
		_body.add_child(assassin)
		assassin.build()
		_surface = assassin.surface
		pose(&"idle",0,1,Vector3.FORWARD,false)
		return
	_surface.shader = SURFACE
	_surface.set_shader_parameter("atlas",ATLAS)
	_surface.set_shader_parameter("accent",Color("0edabb"))
	_surface.set_shader_parameter("steel",Color("226274"))
	_make_hero()
	pose(&"idle",0,1,Vector3.FORWARD,false)

func _make_hero() -> void:
	_model = KNIGHT.instantiate()
	_body.add_child(_model)
	_model.rotation.y = PI
	_model.scale = Vector3.ONE*.78
	_player = _model.get_node("AnimationPlayer")
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_player.add_animation_library(&"roles",LIBRARY)
	_rig = _model.get_node("Rig/Skeleton3D")
	for part: MeshInstance3D in _rig.find_children("*","MeshInstance3D",true,false):
		part.material_override = _surface
	_rig.get_node("handslot_l/Badge_Shield").visible = false
	_rig.get_node("chest/Knight_Cape").scale *= Vector3(1.16,1.13,1.07)
	_sword = _rig.get_node("handslot_r/1H_Sword")
	_sword.scale *= Vector3(1.18,1.18,1.18)
	_sword_bone = (_sword.get_parent() as BoneAttachment3D).bone_idx
	_tip_height = _sword.get_aabb().end.y
	var enamel := _surface.duplicate() as ShaderMaterial
	enamel.set_shader_parameter("steel",Color("ccfff4"))
	_sword.material_override = enamel
	var helm: Node3D = _rig.get_node("head/Knight_Helmet")
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color("bcfff5")
	trim.metallic = .48
	trim.emission_enabled = true
	trim.emission = Color("0edabb")*.5
	for sign_x: float in [-1.0,1.0]:
		var crest := MeshInstance3D.new()
		var shape := PrismMesh.new()
		shape.size = Vector3(.12,.55,.17)
		crest.mesh = shape
		crest.material_override = trim
		crest.rotation = Vector3(-.62,0,-sign_x*.42)
		crest.position = Vector3(sign_x*.455,1.032,-.20)
		helm.add_child(crest)

## BoneAttachment3D catches up at render time. Sample the pose just evaluated
## by the physics step, including the blend from the previous clip.
func sword_edge() -> Vector3:
	if mage:return mage.blade_tip()
	if assassin: return assassin.blade_tip()
	var blade := _rig.global_transform * _rig.get_bone_global_pose(_sword_bone) * _sword.transform
	return blade * (Vector3.UP * _tip_height)

func toe_edge(action: StringName) -> Vector3:
	return assassin.toe_tip(action) if assassin else global_position

func set_hidden_stance(active: bool) -> void:
	if assassin: assassin.hidden_stance = active

func decoy(at: Vector3, away: Vector3, hold: int) -> void:
	if assassin: assassin.decoy(at,away,hold)

func hit() -> void:
	if target:
		target.hit()
		return
	_flash = 6
	_surface.set_shader_parameter("flash",1.0)

func pose(action: StringName, frame: int, duration: int, direction: Vector3, airborne: bool) -> void:
	if target:
		target.pose(action,frame,duration,direction,airborne)
		return
	if not direction.is_zero_approx():
		var facing := atan2(-direction.x,-direction.z)
		rotation.y = facing if _clock<2 else rotate_toward(rotation.y,facing,.92 if action==&"dodge" else .63)
	_clock += 1
	if _flash>0:
		_flash -= 1
		_surface.set_shader_parameter("flash",pow(_flash/6.0,1.9))
	var f := clampf(float(frame)/maxi(duration-1,1),0,1)
	if assassin or mage:
		if action == &"run":
			if _old_action != action: _stride = 0.
			_stride = fposmod(_stride + minf(.13,position.distance_to(_last_position)) / 2.2, 1.)
		if mage:mage.pose(action,frame,duration,airborne,_clock,_stride)
		else:assassin.pose(action, frame, duration, airborne, _clock, _stride)
	else:
		_pose_hero(action,frame,f,airborne)
	_last_position = position
	_old_action = action

func _pose_hero(action: StringName, frame: int, f: float, airborne: bool) -> void:
	var clip := &"roles/blade_first"
	var time := f
	var yaw := 0.0
	var tilt := 0.0
	var bank := 0.0
	match action:
		&"idle":
			clip = &"roles/parry"
			time = .014+.011*sin(_clock*.074)
		&"run",&"dodge":
			# Use travelled distance for foot phase. Keep it across the dodge/run seam.
			clip = &"Running_A"
			var step := position-_last_position
			if _old_action not in [&"run",&"dodge"]: _stride = .08
			# Stretch a single stride into a glide instead of cycling the feet at dash speed.
			var stride_cap := .102
			if action==&"dodge":
				stride_cap = .036+.066*smoothstep(7,14,frame)
			_stride = fposmod(_stride+minf(stride_cap,Vector2(step.x,step.z).length())/2.32,1.0)
			time = _stride
			if action==&"dodge":
				var drive := smoothstep(-1,3,frame)*(1.0-smoothstep(11,19,frame))
				tilt = -.42*drive
				yaw = -.18*drive
				bank = -.12*drive
		&"pull":
			clip = StringName("roles/blade_gather")
			yaw = TAU*smoothstep(.16,.78,f)
		&"storm":
			# Wind, swing and follow-through span different parts of each clip.
			if frame<20:
				clip = &"roles/blade_first"
				time = .30*smoothstep(0,14,frame)+.29*smoothstep(14,20,frame)
			elif frame<36:
				clip = &"roles/blade_second"
				time = .31*smoothstep(20,30,frame)+.25*smoothstep(30,36,frame)
			else:
				clip = &"roles/blade_third"
				time = .40*smoothstep(36,46,frame)+.60*smoothstep(46,69,frame)
			yaw = .32*sin(PI*(frame-6)/16.0)*sin(PI*f)
			tilt = -.14*sin(PI*f)
		&"burst":
			clip = &"roles/blade_rush"
			# The pier and the front row can be struck on the first active
			# frame. Reach the blade's forward pose before hit stop starts.
			time = .17*smoothstep(0,11,frame)+.18*smoothstep(11,16,frame)+.42*smoothstep(16,30,frame)+.23*smoothstep(33,64,frame)
			tilt = -.14*smoothstep(16,23,frame)*(1.0-smoothstep(27,47,frame))
			yaw = .46*sin(PI*smoothstep(0,27,frame))-.31*sin(PI*smoothstep(19,60,frame))
		&"final":
			clip = &"roles/blade_second"
			time = .14*smoothstep(0,3,frame)+.153*smoothstep(3,8,frame)+.397*smoothstep(8,22,frame)+.31*smoothstep(22,47,frame)
			tilt = .23*smoothstep(2,8,frame)-.40*smoothstep(8,16,frame)+.17*smoothstep(21,36,frame)
			yaw = -.37*sin(PI*smoothstep(0,17,frame))+.45*sin(PI*smoothstep(12,46,frame))
		&"land": clip = &"Jump_Land"
		&"jump": clip = &"Jump_Idle" if airborne else &"Jump_Start"
		&"guard":
			clip = &"roles/parry"
			time = minf(f,.44)
		&"counter":
			clip = StringName("roles/blade_counter")
			time = _warp(f,.30,.22)
		&"hurt": clip = &"Hit_A"
		&"dead": clip = &"Death_A"
	_sample_hero(action,clip,time,tilt,yaw,bank)

func _sample_hero(action: StringName, clip: StringName, time: float, tilt: float, yaw: float, bank: float) -> void:
	_body.rotation.x = move_toward(_body.rotation.x,tilt,.125)
	_body.rotation.y = rotate_toward(_body.rotation.y,yaw,.28)
	_body.rotation.z = move_toward(_body.rotation.z,bank,.06)
	# Running strides and successful deflections continue across logical states.
	if clip!=_old_clip or (_old_action!=action and clip not in [&"Running_A",&"roles/blade_counter"]):
		_blend.clear()
		if _old_clip!=&"":
			for b in _rig.get_bone_count(): _blend.append(_rig.get_bone_pose(b))
		_blend_steps = 4
		_old_clip = clip
		_player.play(clip,0.0)
	_player.seek(time*_player.get_animation(clip).length,true,true)
	if _blend_steps>0:
		_blend_steps -= 1
		var weight := smoothstep(0.0,4.0,4.0-_blend_steps)
		for b in _blend.size():
			_rig.set_bone_pose(b,_blend[b].interpolate_with(_rig.get_bone_pose(b),weight))

func _warp(value:float, active:float, contact:float) -> float:
	return remap(value,0.0,active,0.0,contact) if value<active else remap(value,active,1.0,contact,1.0)
