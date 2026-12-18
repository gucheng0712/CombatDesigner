@tool
extends Node3D
## Sample the same poses as the playable cast. Seeking must not blend
## from the previous frame selected in the editor.

const Air := preload("air_preview.gd")
const MageReplay := preload("mage_replay.gd")
var _pair: MageReplay
const FlowCamera = preload("flow_camera.gd")
const Assassin = preload("assassin_view.gd")
const Ram = preload("actions/ram.tres")
const Flurry = preload("actions/flurry.tres")
const Clash = preload("flow_fx.gd")
const Swap = preload("actions/assassin/swap.tres")
const Golem = preload("training_golem.gd")
const CourtReplay = preload("court_replay.gd")
var _court: CourtReplay

class ScrubView extends "flow_view.gd":
	var _state: Dictionary

	func _sample_hero(_action: StringName, clip: StringName, time: float, tilt: float, yaw: float, bank: float) -> void:
		_body.rotation = Vector3(tilt, yaw, bank)
		var seconds := clampf(time, 0., 1.) * _player.get_animation(clip).length
		_player.play(clip, 0.0)
		_player.seek(seconds, true, true)
		# AnimationPlayer clears current_animation when seeking to the last key.
		_state = {"clip": clip, "time": seconds}

	func sample(action: StringName, frame: int, duration: int) -> Dictionary:
		_clock = frame
		_stride = fposmod(.08 + frame * .035, 1.)
		_old_action = action
		var air := action in [&"chase", &"air1", &"air2", &"air3", &"step", &"fall", &"double_jump", &"plunge",
			&"kick1", &"kick2", &"kick3", &"grab"] or (action==&"slam" and frame<Assassin.Lotus.IMPACT) or (assassin and action==&"jump")
		if mage:
			air=action in [&"jump",&"fall",&"sky_chase",&"sky_arc",&"sky_spin",&"sky_sting"] or (action==&"meteor" and frame<18)
		pose(action, frame, duration, Vector3.FORWARD, air)
		if assassin or mage: return {"clip":action, "time":frame/60.}
		return _state

var _actor := ScrubView.new()
var _assassin: ScrubView
var _mage: ScrubView
var _elite := Golem.new()
var _guards: Dictionary[StringName, Golem] = {}
var _bell_ring: MeshInstance3D
var _clash: Clash


func build(_is_player: bool) -> void:
	add_child(_actor)
	_actor.build(true, 0)
	add_child(_elite)
	_elite.build(0)
	_elite.make_elite()
	_elite.visible = false


func reset_pose(_at: Vector3) -> void:
	_hide_guards()
	if _pair:_pair.hide()
	_clear_clash()
	if _mage: _mage.visible = false
	if _assassin: _assassin.visible = false
	_elite.visible = false
	_actor.visible = true
	_actor.sample(&"idle", 0, 1)


func _prepare_assassin() -> void:
	if _mage:_mage.hide()
	if not _assassin:
		_assassin = ScrubView.new()
		add_child(_assassin)
		_assassin.build(true,0,true)
		_assassin.assassin.scrub = true
	_assassin.visible = true
	_assassin.transform = Transform3D.IDENTITY
	_assassin.set_hidden_stance(false)
	if _assassin.assassin._log: _assassin.assassin._log.hide()
	_actor.visible = false


func anchor_preview_end(definition: CDBehaviorDef, track: CDBehaviorTrack) -> int:
	if definition.behavior_id in [&"guard",&"guard_hold"] and track == Clash.clash_track(definition):
		var punch := Flurry.attack_for(&"flurry_right" if definition.behavior_id == &"guard" else &"flurry_left")
		if not punch or punch.regions.is_empty() or not punch.regions[0]:return -1
		return maxi(18,track.anchor_hold_frames)
	if definition.behavior_id == &"substitute" and track == definition.find_window(&"counter"):
		return track.anchor_hold_frames + Assassin.Log.FALL + Assassin.Log.FADE
	return -1


func _clear_clash() -> void:
	if not _clash:return
	_clash.reset()
	_actor.transform = Transform3D.IDENTITY
	_actor._deflected = false
	_actor._guard_contact = -100


func _preview_clash(definition: CDBehaviorDef, track: CDBehaviorTrack, age: int) -> Dictionary:
	if not _clash:
		_clash = Clash.new()
		add_child(_clash)
	_clash.reset()
	if _mage:_mage.visible = false
	if _assassin:_assassin.visible = false
	_actor.visible = true
	_elite.visible = true
	_elite.transform = Transform3D.IDENTITY
	var perfect := definition.behavior_id == &"guard"
	var punch := Flurry.attack_for(&"flurry_right" if perfect else &"flurry_left")
	var tick := maxi(0,age - punch.regions[0].target_freeze)
	_elite.sample(Flurry,mini(Flurry.frame_count-1,punch.start_frame+tick),1.7)
	if perfect and tick>0:_elite.pose(&"stagger",tick-1,40,Vector3.FORWARD,false)
	_actor.position = Vector3.FORWARD * 1.7
	_actor._deflected = perfect
	_actor._guard_contact = 1
	var pose := _actor.sample(definition.behavior_id,tick,definition.frame_count)
	_actor.rotation.y = PI
	# Same initial distance and capsule contact as the flurry Test.
	var anchor := to_global(_actor.position+Vector3(0.,.90,.43))
	_clash.clash(anchor,global_basis.z,perfect,track,age)
	_clash.tick()
	pose.merge({"age":age, "anchor":anchor,"bounds":AABB(Vector3(-.65,0.,-2.45),Vector3(1.3,2.3,3.1))})
	return pose


func preview_anchor(definition: CDBehaviorDef, track: CDBehaviorTrack, age: int) -> Dictionary:
	_hide_guards()
	if _pair:_pair.hide()
	if track.kind == &"effect":return _preview_clash(definition,track,age)
	_clear_clash()
	# Match Test's unobstructed ram. Age zero is the actual block, followed
	# by six swap poses. Reconstruct both bodies on every seek.
	_prepare_assassin()
	var start := Vector3.FORWARD * 1.7
	var end := Vector3.BACK * 1.15
	var steps: int = Swap.frame_count
	_elite.visible = true
	_elite.transform = Transform3D.IDENTITY
	var strike: int = Ram.attack_for(&"ram_strike").start_frame
	_elite.sample(Ram,mini(strike+age,Ram.frame_count-1))
	_assassin.position = start.lerp(end,smoothstep(0,steps,age))
	_assassin.set_hidden_stance(age > 0)
	_assassin.sample(&"swap" if age <= steps else &"idle",maxi(0,age-1) if age <= steps else age-steps,steps)
	_assassin.rotation.y = PI if _assassin.position.z < 0 else 0.
	_assassin.assassin.decoy(to_global(start),-global_basis.z,track.anchor_hold_frames,age)
	return {"clip":&"swap", "time":age/60., "anchor":to_global(start), "age":age,
			"bounds":AABB(Vector3(-.6,0.,-2.8), Vector3(1.2,2.,4.55))}


func pair_options(definition: CDBehaviorDef) -> PackedStringArray:
	if String(definition.pose_profile).begins_with("mage/") and definition.attack_for(definition.behavior_id):
		return ["F8 实战 · 首次命中","F8 实战 · 末次命中"]
	if not Air.NAMES.has(definition.behavior_id):return []
	return ["直接抱摔","一段收尾","二段收尾","三段收尾"]


func replay_options(report: Dictionary) -> PackedStringArray:
	if _court:_court.free()
	_court = CourtReplay.new()
	add_child(_court)
	_court.hide()
	return _court.load_trace(report,ScrubView)


func replay_samples(choice: int) -> Array[Dictionary]:
	return _court.samples(choice)


func pair_help(definition: CDBehaviorDef) -> String:
	if not String(definition.pose_profile).begins_with("mage/"):return ""
	return "先在试招中按 Y 或手动打出本招，按 F8 保存同版本实战。选择首项返回草稿。"


func pair_samples(definition: CDBehaviorDef, choice: int) -> Array[Dictionary]:
	if String(definition.pose_profile).begins_with("mage/"):
		return MageReplay.read(definition.behavior_id,choice)
	return Air.build(definition,choice)


func _sample_air(action: StringName, frame: int, duration: int) -> Dictionary:
	var pose := _assassin.sample(action,frame,duration)
	# In combat the smoke replaces the body for the crossing. Keep its
	# dark silhouette available for inspecting limb placement in Timeline.
	_assassin.assassin.rig.visible = true
	return pose


func preview_pair(sample: Dictionary) -> Dictionary:
	_hide_guards()
	_clear_clash()
	if sample.has("court"):
		_actor.hide()
		_elite.hide()
		if _pair:_pair.hide()
		if _mage:_mage.hide()
		if _assassin:_assassin.hide()
		_court.show()
		return _court.seek(sample)
	if sample.has("pose"):
		if not _pair:
			_pair=MageReplay.new()
			add_child(_pair)
			_pair.build()
		_actor.hide()
		_elite.hide()
		if _mage:_mage.hide()
		if _assassin:_assassin.hide()
		_pair.show()
		return _pair.seek(sample)
	if _pair:_pair.hide()
	_prepare_assassin()
	_elite.visible = true
	# Rotate the entire plane once, keeping the elite fixed at the centre
	# of the grid and the standard Timeline camera broadside to the action.
	var plane := Basis(Vector3.UP,PI*.5)
	var action: StringName = sample.clip
	var pose := _sample_air(action,sample.frame,sample.length)
	_assassin.position = plane * sample.hero
	_assassin.rotation.y = PI*.5 + sample.yaw
	_elite.sample_air(plane * sample.foe,sample.facing+PI*.5,sample.reaction,sample.age)
	pose.merge({"target":&"elite","frame":sample.frame,"cue":sample.cue,
			"label":"精英  ·  %s  f%d  %s" % [Air.NAMES[action],sample.frame,sample.cue],
			"bounds":AABB(Vector3(-.42,0,-2.9),Vector3(.84,4.3,5.8))})
	return pose


func _hide_guards() -> void:
	if _court:_court.hide()
	for rig: Golem in _guards.values():rig.hide()
	if _bell_ring:_bell_ring.hide()


# The ground target in this single-action preview is a fixed reference.
# Read the draft on every seek. The independent entity acts after birth.
func _bell_warning(definition: CDBehaviorDef, frame: int, sample: Dictionary) -> void:
	var lock := 0
	var cast: CDBehaviorTrack
	for track: CDBehaviorTrack in definition.tracks:
		if track.track_id == &"lock":lock = track.start_frame
		if track.track_id == &"emit_bell":cast = track
	if not cast or not cast.skill or cast.skill.regions.is_empty():return
	var region := cast.skill.regions[0] as CDAttackRegion
	if not region or region.radius <= 0:return
	if not _bell_ring:
		var material := ShaderMaterial.new()
		material.shader = preload("bell_warning.gdshader")
		material.set_shader_parameter("bell", true)
		var plane := PlaneMesh.new()
		plane.size = Vector2.ONE * 2.4
		_bell_ring = preload("courtyard.gd").mesh(self,plane,material,Vector3(0.,.057,-2.3))
		_bell_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var warning := _bell_ring.material_override as ShaderMaterial
	var active := cast.start_frame + 1 + cast.skill.active_from
	_bell_ring.visible = frame < active + 12
	_bell_ring.scale = Vector3.ONE * region.radius
	warning.set_shader_parameter("locked",frame >= lock)
	warning.set_shader_parameter("charge",clampf(float(frame)/maxi(1,active),0.,1.))
	warning.set_shader_parameter("impact",(frame-active)/12.)
	sample.bounds = sample.bounds.merge(_bell_ring.transform * _bell_ring.get_aabb())


func _preview_guard(definition: CDBehaviorDef, frame: int) -> Dictionary:
	_actor.hide()
	var id := &"warden" if String(definition.pose_profile).begins_with("warden/") else definition.behavior_id
	if not _guards.has(id):
		var rig := Golem.new()
		add_child(rig)
		rig.build(0)
		if id == &"warden":rig.make_warden()
		else:rig.make_guard(definition)
		_guards[id] = rig
	var guard := _guards[id]
	guard.show()
	var sample := guard.sample(definition, frame, 2.08)
	sample.bounds = AABB(Vector3(-1, 0, -1.85), Vector3(2, 3.25, 2.65))
	if definition.behavior_id == &"bell":_bell_warning(definition, frame, sample)
	return sample


func preview_pose(definition: CDBehaviorDef, frame: int) -> Dictionary:
	_hide_guards()
	if _pair:_pair.hide()
	_clear_clash()
	frame = clampi(frame, 0, definition.frame_count - 1)
	var action := definition.pose_profile if not definition.pose_profile.is_empty() else definition.behavior_id
	if _mage: _mage.visible = false
	if _assassin: _assassin.visible = false
	_elite.transform = Transform3D.IDENTITY
	if String(action).begins_with("warden/"):
		_elite.hide()
		return _preview_guard(definition, frame)
	_elite.visible = preload("elite_duel.gd").LOCK_LEAD.has(definition.behavior_id)
	_actor.visible = not _elite.visible
	if _elite.visible:
		return _elite.sample(definition, frame)
	if definition.behavior_id in [&"punch", &"bell"]:
		return _preview_guard(definition, frame)
	# A Timeline draft is a deep copy. Shared action names retain their
	# character through pose_profile even if resource_path is empty.
	if String(action).begins_with("mage/"):
		if not _mage:
			_mage = ScrubView.new()
			add_child(_mage)
			_mage.build(true,0,false,true)
		_actor.hide()
		_mage.show()
		return _mage.sample(StringName(String(action).trim_prefix("mage/")),frame,definition.frame_count)
	if action in Assassin.ACTIONS or String(action).begins_with("assassin/"):
		action = StringName(String(action).trim_prefix("assassin/"))
		_prepare_assassin()
		if action==&"launch" or action in Air.KICKS:
			# Single-action editing keeps the attacking root aligned to
			# its local attack volumes. The sequence view moves both roots.
			var samples := Air.build(definition,3,true)
			for step in samples:
				if step.clip!=action or step.frame!=frame:continue
				# Keep the strike axis fixed when the assassin turns back.
				var axis := -PI*.5 if action==&"kick2" else PI*.5
				var at: Vector3 = Basis(Vector3.UP,-axis) * (step.foe-step.hero)
				_elite.visible = true
				_elite.sample_air(at,step.facing-axis,step.reaction,step.age)
				var pose := _sample_air(action,frame,definition.frame_count)
				_assassin.rotation.y = step.yaw-axis
				pose.merge({"cue":step.cue,"bounds":AABB(Vector3(-.55,-.53,-2.7),Vector3(1.1,4.38,5.4))})
				return pose
		if action in [&"grab", &"slam"]:
			_elite.visible = true
			_elite.sample_throw(frame if action==&"slam" else 0)
		return _assassin.sample(action,frame,definition.frame_count)
	return _actor.sample(action,frame,definition.frame_count)


func preview_camera_impulse(action: StringName, segment: StringName, outcome: StringName, custom: CDCameraImpulse) -> CDCameraImpulse:
	return FlowCamera.profile(action, segment, outcome, custom)
