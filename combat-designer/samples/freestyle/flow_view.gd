@tool
extends "cast_view.gd"
## Contact poses from the baked 60 Hz clips.
const CONTACT_POSES := {
	&"roles/blade_first":Vector2i(13,17), &"roles/blade_second":Vector2i(13,17),
	&"roles/blade_third":Vector2i(18,23), &"roles/blade_stab":Vector2i(7,13),
	&"roles/blade_rush":Vector2i(13,19), &"roles/blade_air":Vector2i(9,14),
	&"roles/blade_air_second":Vector2i(8,13), &"roles/blade_air_third":Vector2i(10,15),
	&"roles/blade_lift":Vector2i(11,16),
}
const CUTS := {
	&"cut1": "first", &"cut2": "second", &"cut3": "third",
	&"air1": "air", &"air2": "air_second", &"air3": "air_third",
	&"rise": "lift", &"dash": "rush",
}
const CONTACT := {
	&"cut1": 9, &"cut2": 10, &"cut3": 15, &"break_cut": 17, &"rise": 12,
	&"air1": 8, &"air2": 9, &"air3": 12, &"chase": 10, &"dash": 8, &"plunge": 14,
}
var _last_frame := 1
var _jump: Animation
var _legs_in_flight: Array[Vector2i] = []
var _guard_contact := -100
var _deflected := false
var _silhouette: ShaderMaterial


func show_silhouette(amount: float) -> void:
	if not _silhouette:
		_silhouette = ShaderMaterial.new()
		_silhouette.shader = preload("silhouette.gdshader")
		for part: MeshInstance3D in _rig.find_children("*","MeshInstance3D",true,false):
			part.material_overlay = _silhouette
	_silhouette.set_shader_parameter("amount", amount)


func guard_impact(perfect: bool) -> void:
	_guard_contact=_clock
	_deflected=perfect

func build(is_hero: bool, index: int = 0) -> void:
	super(is_hero,index)
	if not is_hero: return
	_jump = _player.get_animation(&"Jump_Idle")
	for leg in ["upperleg.l","lowerleg.l","foot.l","upperleg.r","lowerleg.r","foot.r"]:
		var track := _jump.find_track(NodePath("Rig/Skeleton3D:"+leg),Animation.TYPE_ROTATION_3D)
		var bone := _rig.find_bone(leg)
		if track>=0 and bone>=0: _legs_in_flight.append(Vector2i(bone,track))

func pose(action: StringName, frame: int, duration: int, direction: Vector3, airborne: bool) -> void:
	_last_frame = maxi(1,duration-1)
	super(action,frame,duration,direction,airborne)

func _pose_hero(action: StringName, frame: int, f: float, airborne: bool) -> void:
	_body.position=Vector3.ZERO
	# The player can release RMB before contact. Carry the successful beat
	# across the guard/idle seam without delaying any follow-up input.
	if action == &"victory":
		var salute := sin(PI * f)
		_sample_hero(action, &"roles/parry", .06 + .34*salute, -.11*salute, -.28*salute, 0.)
		return
	var age := _clock-_guard_contact
	if _deflected and age<=22 and action in [&"guard",&"guard_hold",&"idle"]:
		_deflect(action,age)
		return
	if action==&"counter":
		if _deflected and age<=8 and frame<6:
			_deflect(action,age)
			return
		_guard_contact=-100
		_riposte(frame)
		return
	if action in [&"guard",&"guard_hold"]:
		var raise := smoothstep(-1,6,frame) if action==&"guard" else 1.0
		var impact := smoothstep(0,3,age)*(1.0-smoothstep(4,16,age))
		var phase := .025+.39*raise-.13*impact
		var tilt := -.085*raise+.36*impact
		var yaw := .11*raise+.26*impact
		_sample_hero(action,&"roles/parry",phase,tilt,yaw,-.16*impact)
		return
	_guard_contact=-100
	if action==&"fall":
		_sample_hero(action,&"Jump_Idle",.5*f,-.085*f,0,0)
		return
	if action in [&"step",&"double_jump"]:
		_rebound(action,frame,f)
		return
	if not CONTACT.has(action):
		super(action,frame,f,airborne)
		return
	var contact: int = CONTACT[action]
	if action in [&"break_cut",&"plunge"]:
		_downstroke(action,frame,contact)
		return

	var clip: StringName
	if action==&"chase":
		clip = &"roles/blade_stab"
	else:
		clip = StringName("roles/blade_"+CUTS[action])
	var through := 8 if action==&"dash" else 4
	var time := _strike_time(clip,frame,contact,through)
	var load := sin(PI*smoothstep(0,contact,frame))
	var follow := smoothstep(contact-4,contact+2,frame)*(1.0-smoothstep(contact+through,_last_frame,frame))
	var side := -1.0 if action in [&"cut2",&"air2"] else 1.0
	var yaw := side*(.23*load-.24*follow)
	var bank := -.055*side*follow
	var tilt := .06*load-.105*follow
	match action:
		&"cut3",&"air3":
			yaw *= 1.35
			tilt -= .087*follow
		&"rise":
			tilt = -.175*load+.165*follow
			yaw *= .55
		&"chase":
			tilt = -.26*load+.063*follow
			yaw = -.21*follow
		&"dash":
			tilt = -.14*load-.18*follow
			yaw *= .53
	_sample_hero(action,clip,time,tilt,yaw,bank)
	# Keep the upper-body cut while drawing the legs up off the ground.
	if airborne and action in [&"chase",&"air1",&"air2",&"air3"]:
		var tuck := .55*smoothstep(0,5,frame)
		for pair in _legs_in_flight:
			var bent := _jump.rotation_track_interpolate(pair.y,_jump.length*f)
			_rig.set_bone_pose_rotation(pair.x,_rig.get_bone_pose_rotation(pair.x).slerp(bent,tuck))

func _deflect(action: StringName, age: int) -> void:
	var brace := 1.-smoothstep(2,8,age)
	var beat := smoothstep(1,7,age)*(1.-smoothstep(11,22,age))
	var lift := smoothstep(5,14,age)
	_body.position=Vector3(-.13*beat,-.07*brace,.13*brace-.065*beat)
	_sample_hero(action,&"roles/blade_counter",.04+.18*beat+.53*lift,
			.16*brace-.18*beat,.24*brace-.83*beat,.19*beat)

func _riposte(frame: int) -> void:
	# Wind up over the shoulder, cut across the target at 14, then settle.
	var wind := smoothstep(0,9,frame)
	var strike := smoothstep(9,18,frame)
	var settle := smoothstep(20,43,frame)
	var time := .12+.20*wind+.27*smoothstep(10,14,frame)+.21*smoothstep(14,19,frame)+.20*settle
	_body.position.y=-.085*wind*(1.-settle)
	_sample_hero(&"counter",&"roles/blade_third",time,
			.09*wind-.34*strike+.25*settle,(.64*wind-1.39*strike)*(1.-settle),.15*(strike-settle))

# Keep the authored contact poses from the 60 Hz role library. Compress the
# release, not the pause before it. Do not ease to a stop at the hit itself.
func _strike_time(clip: StringName, frame: int, contact: int, through: int) -> float:
	var marks: Vector2i = CONTACT_POSES[clip]
	var ticks := 60.0*_player.get_animation(clip).length
	var wind := maxf(1.0,marks.x-4.0)
	if frame < contact-3:
		return wind*smoothstep(0,contact-3,frame)/ticks
	if frame < contact:
		return remap(frame,contact-3,contact,wind,marks.x)/ticks
	if frame <= contact+through:
		return remap(frame,contact,contact+through,marks.x,marks.y)/ticks
	var tail := inverse_lerp(contact+through,_last_frame,frame)
	return lerpf(marks.y/ticks,1.0,tail*(1.6-.6*tail))

func _downstroke(action: StringName, frame: int, contact: int) -> void:
	# The source chop loads until 50%, then crosses horizontal at 58%.
	var plunge := action==&"plunge"
	var load := smoothstep(0,contact-6,frame)
	var drop := smoothstep(contact-4,contact+1,frame)
	var settle := smoothstep(contact+4,_last_frame,frame)
	var time := .46*load+.04*smoothstep(contact-6,contact-3,frame)
	time += .08*clampf((frame-contact+3)/3.0,0.0,1.0)
	time += .05*smoothstep(contact,contact+4,frame)+.37*settle
	var rebound := sin(PI*smoothstep(contact+1,contact+10,frame))
	var tilt := .14*load*(1.0-drop)-(.40 if plunge else .29)*drop*(1.0-settle)+.16*rebound
	var yaw := -.23*load*(1.0-drop)
	_sample_hero(action,&"1H_Melee_Attack_Chop",time,tilt,yaw,.055*rebound)

func _rebound(action: StringName, frame: int, f: float) -> void:
	var step := action==&"step"
	var push := smoothstep(0,4 if step else 7,frame)
	var time := .38+.34*push+.28*smoothstep(.35,1.0,f)
	var tilt := -.21*(1.0-push)+.14*push*(1.0-f)
	var bank := -1.0*(.14 if step else .31)*sin(PI*f)
	_sample_hero(action,&"Jump_Start",time,tilt,.64*bank,bank)
