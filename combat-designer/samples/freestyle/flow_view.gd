@tool
extends "cast_view.gd"
## Contact poses from the baked 60 Hz clips.
# Fractional clip ticks at contact and release. The action timeline stays
# integer-valued. Sample the crossing between keys, not the nearest wrist pose.
const CONTACT_POSES := {
	&"roles/blade_first":Vector2(13.65,17), &"roles/blade_second":Vector2(13.75,17),
	&"roles/blade_third":Vector2(18.60,23), &"roles/blade_stab":Vector2(7,13),
	&"roles/blade_rush":Vector2(13.60,19), &"roles/blade_air":Vector2(10.65,14),
	&"roles/blade_air_second":Vector2(8.85,13), &"roles/blade_air_third":Vector2(10.75,15),
	&"roles/blade_lift":Vector2(10.1,16),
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
var _force := Vector3.ZERO
var _mage_struck_at := -100


func show_silhouette(amount: float, occluded_only := false) -> void:
	if not _silhouette:
		_silhouette = ShaderMaterial.new()
		var model: Node3D = mage if mage else (assassin if assassin else _rig)
		for part: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			part.material_overlay = _silhouette
	var shader := preload("court_contour.gdshader") if occluded_only else preload("silhouette.gdshader")
	if _silhouette.shader != shader:_silhouette.shader = shader
	_silhouette.set_shader_parameter("amount", amount)


func guard_impact(perfect: bool) -> void:
	_guard_contact=_clock
	_deflected=perfect


func hit() -> void:
	_force = Vector3.ZERO
	super()


func impact(action: StringName, force: Vector3) -> void:
	if target:
		target.impact(action,force)
		return
	var heavy := action in [&"leap", &"crush"]
	_guard_contact = -100
	_force = force.normalized() * (1. if heavy else .67)
	if mage:_mage_struck_at = _clock
	_flash = 3
	_surface.set_shader_parameter("flash",.35 if heavy else .23)


func build(is_hero: bool, index: int = 0, is_assassin := false, is_mage := false) -> void:
	super(is_hero,index,is_assassin,is_mage)
	if not is_hero or assassin or mage: return
	_jump = _player.get_animation(&"Jump_Idle")
	for leg in ["upperleg.l","lowerleg.l","foot.l","upperleg.r","lowerleg.r","foot.r"]:
		var track := _jump.find_track(NodePath("Rig/Skeleton3D:"+leg),Animation.TYPE_ROTATION_3D)
		var bone := _rig.find_bone(leg)
		if track>=0 and bone>=0: _legs_in_flight.append(Vector2i(bone,track))

func pose(action: StringName, frame: int, duration: int, direction: Vector3, airborne: bool) -> void:
	_last_frame = maxi(1,duration-1)
	if mage:
		# The clock advances on sampled frames only. Hit Stop holds the pose that
		# made contact, then the first unfrozen frame starts the reaction.
		if action != &"ward" or frame == 0:_guard_contact = -100
		mage.guard_age = _clock + 1 - _guard_contact
		mage.deflected = _deflected
		mage.hit_age = _clock + 1 - _mage_struck_at
		mage.hit_push = basis.orthonormalized().inverse() * _force
		if _old_action!=action:
			mage.cast_transition(_old_action,action)
	super(action,frame,duration,direction,airborne)

func _pose_hero(action: StringName, frame: int, f: float, airborne: bool) -> void:
	_body.position=Vector3.ZERO
	if not _force.is_zero_approx():
		if action==&"hurt":
			var facing := global_basis if is_inside_tree() else basis
			var push := facing.orthonormalized().inverse() * _force
			_force = _force.move_toward(Vector3.ZERO,.10)
			_body.position = .09*push
			_sample_hero(action,&"Hit_A",f,.23*push.z+.20*push.y,.28*push.x,-.18*push.x)
			return
		_force=Vector3.ZERO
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
		var impact := smoothstep(0,3,age)*(1.0-smoothstep(5,15,age))
		_body.position = Vector3(0.,-.065,.135) * impact
		var phase := .025+.545*raise-.105*impact
		var tilt := -.085*raise+.33*impact
		var yaw := -.26*raise+.15*impact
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
		&"cut2",&"air2":
			tilt = .16*follow
		&"cut3",&"air3":
			yaw *= 1.35
			tilt -= .087*follow
		&"rise":
			tilt = -.175*load+.165*follow
			yaw *= .55
		&"chase":
			tilt = -.26*load+.063*follow
			yaw = .14*follow
		&"dash":
			tilt = -.14*load+.04*follow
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
	_body.position=Vector3(-.15*beat,-.065*brace+.04*beat,.11*brace-.14*beat)
	_sample_hero(action,&"roles/blade_counter",.04+.18*beat+.53*lift,
			.16*brace-.18*beat,.24*brace-.83*beat,.19*beat)

func _riposte(frame: int) -> void:
	# Wind up over the shoulder, cut across the target at 14, then settle.
	var wind := smoothstep(0,9,frame)
	var strike := smoothstep(9,18,frame)
	var settle := smoothstep(20,43,frame)
	var time := .12+.16*wind+.118*smoothstep(10,14,frame)+.30*smoothstep(14,21,frame)+.302*settle
	_body.position.y=-.085*wind*(1.-settle)
	_sample_hero(&"counter",&"roles/blade_third",time,
			.09*wind-.34*strike+.25*settle,(.64*wind-1.39*strike)*(1.-settle),.15*(strike-settle))

# Preserve velocity through the contact tick while compressing the release.
func _strike_time(clip: StringName, frame: int, contact: int, through: int) -> float:
	var marks: Vector2 = CONTACT_POSES[clip]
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
	# The tip crosses chest height just after the overhead windup.
	var plunge := action==&"plunge"
	var load := smoothstep(0,contact-6,frame)
	var drop := smoothstep(contact-4,contact+1,frame)
	var settle := smoothstep(contact+4,_last_frame,frame)
	var time := .46*load+.04*smoothstep(contact-6,contact-3,frame)
	var crossing := .032 if plunge else .048
	time += crossing*clampf((frame-contact+3)/3.0,0.0,1.0)
	time += (.13-crossing)*smoothstep(contact,contact+4,frame)+.37*settle
	var rebound := sin(PI*smoothstep(contact+1,contact+10,frame))
	var tilt := .14*load*(1.0-drop)-(.40 if plunge else .29)*drop*(1.0-settle)+.16*rebound
	var yaw := -.23*load*(1.0-drop)+(.68 if plunge else .37)*drop*(1.-settle)
	_sample_hero(action,&"1H_Melee_Attack_Chop",time,tilt,yaw,.055*rebound)

func _rebound(action: StringName, frame: int, f: float) -> void:
	var step := action==&"step"
	var push := smoothstep(0,4 if step else 7,frame)
	var time := .38+.34*push+.28*smoothstep(.35,1.0,f)
	var tilt := -.21*(1.0-push)+.14*push*(1.0-f)
	var bank := -1.0*(.14 if step else .31)*sin(PI*f)
	_sample_hero(action,&"Jump_Start",time,tilt,.64*bank,bank)
