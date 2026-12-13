extends Node3D
## This host owns teams, input order and practice staging. Contacts come from ArenaSpace.
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Controls = preload("res://samples/phase2/devices/arena_input.gd")
const Fighter = preload("res://samples/phase2/fighter_view.gd")
const Art = preload("res://samples/phase2/courtyard.gd")
const Overlay = preload("res://samples/phase2/debug_view.gd")
const LabPanel = preload("lab_panel.gd")
const Recorder = preload("res://samples/phase2/devices/session_recorder.gd")
const PRESETS := ["横扫与格挡","定向追击","双人空战","九击练习","交叉移动","墙体遮挡","浮空起步","濒死互击","离场与重入","夹击打断"]
const MODES := ["静止","接近","格挡","周期攻击","无敌","横移"]
const LOCK_REACH := 6.5
const HERO := &"player"
const TRACE := "user://combat_designer_graph_trace.json"
const TORSO = preload("res://samples/phase2/actions/rival_torso.tres")

class PracticeRules extends "res://addons/combat_designer/value_rules.gd":
	var modes := {}
	func evaluate_contact(contact: Dictionary, available: int, effects: Dictionary) -> Dictionary:
		var simulated := effects.duplicate()
		match modes.get(contact.target,0):
			2: simulated[&"guard"]=true
			4: simulated[&"invulnerable"]=true
		return super.evaluate_contact(contact,available,simulated)

@export var config: CDCharacterConfig = preload("fighter.tres")
var world: World
var space: Space
var devices := Controls.new()
var camera := Camera3D.new()
var ui := LabPanel.new()
var overlay := Overlay.new()
var terrain := Node3D.new()
var cast: Node3D
var views := {}
var markers := {}
var tags := {}
var pickers := {}
var foes: Array[StringName] = []
var modes := {}
var preset := 0
var fallback_demo := false
var locked: StringName
var chosen: StringName
var capture_input := false
var single := false
var debug := false
var third := false
var slow := false
var half_tick := false
var reason := ""
var last_contact := "—"
var credit := "—"
var counts := {}
var segments := {}
var last_report := {}
var commands: Array[Dictionary] = []
var contact_names := PackedStringArray()
var order := 0
var last_lock_pixel := Vector2.ZERO
var jump_intent := &"jump"
var attack_intent := &"attack"
var generation := 0
var recorded_until := 0
var stop_detail := {}
var pending_leave := false
var session: FileAccess
var wall: StaticBody3D

func _ready() -> void:
	add_child(terrain)
	Art.courtyard(terrain)
	add_child(camera)
	camera.current=true
	add_child(overlay)
	add_child(ui)
	for param in OS.get_cmdline_user_args():
		if param.begins_with("--device-capture="):
			var path := param.trim_prefix("--device-capture=")
			DirAccess.make_dir_recursive_absolute(path)
			session=FileAccess.open(path.path_join("multi.jsonl"),FileAccess.WRITE)
	reset_trial()

func ids() -> Array:
	return [HERO]+foes

func display(id: StringName) -> String:
	if id == HERO: return "玩家"
	if id.is_empty(): return "—"
	return "甲" if String(id).begins_with("a") else "乙"

func _register(id: StringName, pos: Vector3, hp: int) -> void:
	var body := CharacterBody3D.new()
	body.collision_layer=2
	body.collision_mask=3
	cast.add_child(body)
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius=0.32
	capsule.height=1.65
	collision.shape=capsule
	collision.position.y=0.825
	body.add_child(collision)
	var hero := id==HERO
	var view := Fighter.new()
	body.add_child(view)
	view.build(hero)
	views[id]=view
	var tint := Art.material("#69e3ce" if hero else ("#f6c25b" if id==&"a" else "#ff9671"))
	tint.cull_mode=BaseMaterial3D.CULL_DISABLED
	var marker := Art.ring(cast,0.46,0.035,tint,0.016)
	markers[id]=marker
	if hero:
		Art.facing_indicator(marker,tint)
	else:
		var tag := Label3D.new()
		tag.billboard=BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test=true
		tag.font_size=44
		tag.outline_size=12
		tag.position.y=2.02
		body.add_child(tag)
		tags[id]=tag
		pickers[id]=Controls.PointerPicker.new(views[HERO],view,terrain)
	space.register_actor(id,body)
	space.set_hurt_region(id,TORSO)
	if config.pose_rig: space.bind_pose_rig(id,config.pose_rig)
	if not world.add_graph_actor(id,config,100,hp):
		set_physics_process(false)
		ui.title.text="配置无效，请查看错误列表"
		return
	var direction := Vector3.RIGHT if hero else (space.bodies[HERO].position-pos).normalized()
	space.teleport(id,pos,direction)
	view.reset_pose(pos)

func reset_trial() -> void:
	if cast: cast.free()
	if is_instance_valid(wall): wall.free()
	ui.impacts.bursts.clear()
	ui.impacts.queue_redraw()
	cast=Node3D.new()
	add_child(cast)
	foes.assign([&"a",&"b"])
	modes={&"a":0,&"b":0}
	for table: Dictionary in [views,markers,tags,pickers,counts,segments,stop_detail]: table.clear()
	commands.clear()
	last_report={}
	locked=&""
	chosen=&""
	last_contact="—"
	credit="—"
	reason=""
	order=0
	generation=0
	single=false
	pending_leave=false
	half_tick=false
	jump_intent=&"jump"
	attack_intent=&"attack"
	recorded_until=0
	ui.monitor.actor_id=HERO
	devices.reset(Vector3.RIGHT)
	devices.input_lifetime=12
	var issues := config.validation_errors()
	if not issues.is_empty():
		set_physics_process(false)
		set_process_input(false)
		ui.title.text=issues[0]
		printerr(issues)
		return
	var rules := PracticeRules.new()
	rules.modes=modes
	world=World.new(rules)
	space=Space.new()
	space.limited_jump_actions.assign([&"jump", &"double_jump"])
	world.trace_capacity=32000
	world.detailed_targets=true
	world.observe_detail=_observe
	world.manual_target=_manual
	world.occluded=space.obstructed
	world.spatial_step=_spatial
	world.impact_step=space.set_velocity
	space.can_contact=func(x: StringName,y: StringName)->bool: return x==HERO or y==HERO
	var start := Vector3(-0.65,0.008,0)
	var a := Vector3(0.56,0.008,0.41)
	var b := Vector3(0.60,0.008,-0.41)
	match preset:
		0:
			modes.b=2
			a=Vector3(0.94,0.008,0.56)
			b=Vector3(1.16,0.008,-0.54)
		1:
			if not fallback_demo:
				a.z=0.96
				b.z=-0.96
		3: b=Vector3(3.5,0.008,-2.8)
		4:
			modes.a=5
			modes.b=5
			b.x+=0.85
		5:
			wall=StaticBody3D.new()
			terrain.add_child(wall)
			wall.position=Vector3(0.0,1.1,0.53)
			var size := Vector3(0.18,2.2,0.90)
			var shape := BoxShape3D.new()
			shape.size=size
			var blocker := CollisionShape3D.new()
			blocker.shape=shape
			wall.add_child(blocker)
			var mesh := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size=size
			mesh.mesh=box
			mesh.material_override=Art.material("#516677")
			wall.add_child(mesh)
		6:
			a.y=2.0
			b.y=1.5
		7:
			modes.b=3
		9:
			a=Vector3(-1.86,0.008,0)
			b=Vector3(0.55,0.008,0)
			modes.a=3
			modes.b=3
	_register(HERO,start,8 if preset==7 else (30 if preset==9 else 100))
	_register(&"a",a,8 if preset==7 else 100)
	_register(&"b",b,8 if preset==7 else 100)
	_update_camera()
	overlay.draw_shapes([])

func _manual(id: StringName) -> StringName:
	return locked if id == HERO else &""

func _spatial(step: int, actors: Dictionary) -> Dictionary:
	var result := space.advance(step,actors)
	for hit: Dictionary in result.contacts:
		# Preset reactions modify real contacts only. No scripted hit or relocation.
		if preset==9 and hit.target==HERO:
			var launch: bool=hit.segment==&"lift"
			hit.damage=4 if launch else 12
			hit.impact_velocity=Vector3(-1,4,0) if launch else Vector3(3,0,0)
			hit.target_freeze=4 if launch else 7
		if not fallback_demo or hit.source != HERO: continue
		if preset==1 and hit.target==&"a" and hit.segment==&"lift":
			hit.impact_velocity=Vector3(0,1.6,0)
			hit.target_float_frames=0
		if preset==2 and hit.target==&"a" and hit.segment==&"third_cut":
			hit.impact_velocity=Vector3(17,3.0,2)
	return result

func _observe(row: Dictionary) -> void:
	if row.actor != HERO: return
	if row.phase=="contact" and row.reason in ["hit","immune","block"]:
		contact_names.append(display(row.target_actor)+{"hit":"命中","immune":"无效","block":"格挡"}[row.reason])
		if row.reason=="hit":
			counts[row.target_actor]=counts.get(row.target_actor,0)+1
			segments[str(row.attack_instance)+"/"+str(row.segment)]=true
	if row.reason=="hit_check":
		var providers := PackedStringArray()
		for id: StringName in row.get("contributors",[]): providers.append(display(id))
		credit="、".join(providers) if not providers.is_empty() else "—"
	if row.phase=="candidate" and row.input_sequence>0 and row.reason!="qualified":
		reason=row.reason
	if row.phase=="commit":
		reason=""
		if row.rule in ["launch","swing"]:
			chosen=&""
			last_contact="—"
			credit="—"
			segments.clear()
			counts.clear()
		if row.get("motion_target",&"")!=&"": chosen=row.motion_target

func _eligible() -> Array[StringName]:
	var alive: Array[StringName]=[]
	for id: StringName in foes:
		if world.values.health(id)>0: alive.append(id)
	alive.sort_custom(func(x:StringName,y:StringName)->bool:
		var here := space.bodies[HERO].position
		var dx := here.distance_squared_to(space.bodies[x].position)
		var dy := here.distance_squared_to(space.bodies[y].position)
		return String(x)<String(y) if dx==dy else dx<dy)
	return alive

func _under(pixel: Vector2) -> StringName:
	var best := INF
	var target: StringName
	for id: StringName in _eligible():
		var picker: Controls.PointerPicker=pickers[id]
		if not picker.hits_opponent(camera,pixel): continue
		var distance := picker.opponent.distance(camera.project_position(pixel,camera.near),camera.project_position(pixel,camera.far))
		if distance<best:
			best=distance
			target=id
	return target

func _record(action: String, target: StringName) -> void:
	order+=1
	commands.append({"step":world.world_step+1,"order":order,"action":action,"target":target,"lock":locked})
	if commands.size()>2048: commands.pop_front()

func _input(event: InputEvent) -> void:
	if world==null: return
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key=event.keycode
		if key==KEY_N and ui.monitor.visible:
			var actors := ids()
			ui.monitor.actor_id=actors[(actors.find(ui.monitor.actor_id)+1)%actors.size()]
			ui.monitor.page=0
			return
		if ui.monitor.handle_key(key): return
		match key:
			KEY_G:
				get_tree().change_scene_to_file.call_deferred("res://samples/phase2/arena.tscn")
				return
			KEY_F1:
				if preset in [1,2]:
					fallback_demo=not fallback_demo
					reset_trial()
				return
			KEY_TAB,KEY_R:
				if key==KEY_TAB:
					preset=(preset+1)%PRESETS.size()
					fallback_demo=false
				reset_trial()
				return
			KEY_F6: world.set_paused(not world.paused); return
			KEY_F7: single=world.paused; return
			KEY_F2: capture_input=not capture_input; return
			KEY_F8: save_trace(); return
			KEY_F3: debug=not debug; return
			KEY_C: third=not third; _update_camera(); return
			KEY_T: slow=not slow; return
			KEY_1,KEY_2:
				if foes.size()>int(key-KEY_1):
					var who := foes[int(key-KEY_1)]
					modes[who]=(modes[who]+1)%MODES.size()
				return
			KEY_X: pending_leave=true; return
	if world.paused and not capture_input: return
	var alive := _eligible().filter(_in_lock_range)
	if event is InputEventMouse: last_lock_pixel=event.position
	var pixel := last_lock_pixel if not last_lock_pixel.is_zero_approx() else get_viewport().get_mouse_position()
	if event is InputEventKey and event.keycode==KEY_Q:
		if event.pressed and not event.echo:
			if locked != &"": locked=&""
			elif not alive.is_empty():
				locked=_under(pixel)
				if locked==&"": locked=alive[0]
				elif locked not in alive: locked=&""
			_record("lock",locked)
		return
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		if event.pressed and locked in alive:
			locked=alive[(alive.find(locked)+1)%alive.size()]
			_record("cycle",locked)
		return
	var target := locked
	if target==&"" and (event is InputEventMouse or event is InputEventKey and event.pressed):
		target=_under(pixel)
	devices.locked=locked!=&""
	devices._picker=pickers.get(target)
	var here := space.bodies[HERO].position
	var point := space.bodies[target].position if target!=&"" else here+Vector3.RIGHT
	var before := devices._edges.size()
	devices.ingest(event,camera,here,point,target)
	if before==devices._edges.size(): return
	var edge: Dictionary=devices._edges.back()
	edge.locked_at_press=locked
	if target!=&"":
		edge.target_id=target
		edge.target_direction=Vector3(point.x-here.x,0,point.z-here.z).normalized()
		edge.aim_target=target
		edge.aim_direction=edge.target_direction
	if edge.intent==&"attack" and preset==0:
		if edge.pressed:
			var grounded: bool = last_report.is_empty() or last_report.spatial.movement[HERO].grounded
			attack_intent=&"sweep" if grounded else &"attack"
		edge.intent=attack_intent
	if edge.intent==&"jump":
		if edge.pressed:
			var node := config.graph.node_for(world.node_for(HERO))
			jump_intent=&"air_jump" if node.rules.any(func(r:Resource)->bool:return r.intent==&"air_jump") else &"jump"
		edge.intent=jump_intent
	_record(str(edge.intent)+("+" if edge.pressed else "-"),target)

func _notification(what: int) -> void:
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT and devices: devices.release_all()

func _leave() -> void:
	pending_leave=false
	if foes.size()==2:
		var id: StringName=foes.pop_front()
		if locked==id: locked=&""
		if chosen==id:
			chosen=&""
			reason="target_invalid"
			stop_detail[world.world_step+1]=reason
		if ui.monitor.actor_id==id: ui.monitor.actor_id=HERO
		world.remove_actor(id)
		space.bodies[id].free()
		space.unregister_actor(id)
		markers[id].free()
		for data: Dictionary in [markers,views,tags,pickers,modes]: data.erase(id)
		_record("leave",id)
	else:
		generation+=1
		var id := StringName("a_%d"%generation)
		foes.push_front(id)
		modes[id]=0
		_register(id,Vector3(1.2,0.008,1.5),100)
		_record("join",id)

func _opponents(inputs: Array, next: int) -> void:
	for id: StringName in foes:
		var delta := space.bodies[HERO].position-space.bodies[id].position
		var move := Vector3.ZERO
		match modes[id]:
			1: if delta.length()>1.25: move=delta.normalized()
			3:
				if (next-1)%85==0:
					inputs.append({"actor":id,"intent":&"attack" if id==&"b" else &"sweep","aim_target":HERO})
			5: move=Vector3.BACK*(1.0 if (next/35)%2==1 else -1.0)*(1.0 if id==&"a" else -1.0)
		space.drive(id,move,delta)

func guarding(id: StringName, node: StringName) -> bool:
	return modes.get(id, 0) == 2 and node == &"idle"

func _contact_feedback(event: Dictionary) -> void:
	var id := StringName(event.actor)
	var view: Fighter = views[id]
	var blocked: bool = event.kind == "block"
	var heavy: bool = world.node_for(id) == &"stagger"
	var point := space.bodies[id].position + Vector3.UP * 1.05
	if blocked:
		view.block_impact()
		view.pose("guard", 0, false, space.bodies[id].position)
		point = view.motion_landmarks().shield_hand
	ui.impacts.flash(id, point, world.world_step, blocked, heavy)

func advance(inputs: Array, move: Vector3, aim: Vector3) -> Dictionary:
	if pending_leave: _leave()
	_check_lock()
	space.trace_enabled=debug
	space.drive(HERO,move,aim)
	_opponents(inputs,world.world_step+1)
	contact_names.clear()
	var report := world.single_step(inputs) if world.paused else world.step(inputs)
	if not contact_names.is_empty(): last_contact="  ".join(contact_names)
	if locked!=&"" and world.values.health(locked)<=0:
		_record("defeated",locked)
		locked=&""
	if space.assist_stops.has(HERO):
		stop_detail[world.world_step]=space.assist_stops[HERO]
		if not report.events.any(func(e: Dictionary)->bool: return e.actor==HERO and e.kind=="transition"):
			chosen=&""
			reason=space.assist_stops[HERO]
	for event: Dictionary in report.events:
		if event.kind=="frame":
			var id := StringName(event.actor)
			var node := StringName(event.get("node",event.id))
			if guarding(id, node):
				views[id].pose("guard", event.frame, false, space.bodies[id].position)
			else:
				views[id].pose(str(event.id),event.frame,false,space.bodies[id].position,
						report.spatial.movement[id].get("motion_direction",Vector3.ZERO),world.definition_for_node(id,node))
		elif event.kind in ["block","hit"]:
			_contact_feedback(event)
		elif event.kind=="transition" and event.actor==HERO and event.reason in ["death","forced_hit"]: reason=event.reason
	for id: StringName in ids():
		var body := space.bodies[id]
		markers[id].position=Vector3(body.position.x,0.023,body.position.z)
		markers[id].rotation.y=body.rotation.y
		if id==HERO: continue
		var flash: Dictionary = ui.impacts.bursts.get(id, {})
		var cue := ""
		if flash.get("blocked",false): cue = " · 格挡"
		elif flash.get("heavy",false): cue = " · 重击"
		tags[id].text=("◎ " if locked==id else "")+display(id)+cue
		tags[id].modulate=Color("#85eeff") if flash.get("blocked",false) else (Color("#ffd887") if locked==id else Color.WHITE)
		markers[id].scale=Vector3.ONE*(1.28 if locked==id else 1.0)
	_update_camera()
	ui.impacts.update_points(camera, world.world_step)
	overlay.draw_shapes(space.debug_shapes if debug else [])
	last_report=report
	return report

func _physics_process(_delta: float) -> void:
	if world.paused and not single:
		ui.refresh(self,world.snapshot().actors)
		return
	if slow and not single:
		half_tick=not half_tick
		if half_tick: return
	single=false
	var here := space.bodies[HERO].position
	devices.locked=locked!=&""
	var other := space.bodies[locked].position if devices.locked else here+Vector3.RIGHT
	var packet := devices.sample(HERO,camera,here,other,locked,world.world_step+1)
	var report := advance(packet.inputs,packet.move,packet.aim)
	ui.refresh(self,report.actors)
	if session:
		var pixels := {}
		for id: StringName in foes:
			pixels[id]=camera.unproject_position(space.bodies[id].position+Vector3.UP*1.05)/get_viewport().get_visible_rect().size
		session.store_line(JSON.stringify(Recorder.portable({"preset":preset,"fallback_demo":fallback_demo,"report":report,"packet":packet,
				"chosen":chosen,"lock":locked,"reason":reason,"credit":credit,"counts":counts,"segments":segments.size(),
				"pixels":pixels,"stops":space.assist_stops,"faults":space.faults,"saved":recorded_until})))
		session.flush()

func hint() -> String:
	if not space.faults.is_empty(): return "查询覆盖不足    "+space.faults[0]
	if recorded_until>world.world_step: return "已保存战报    "+ProjectSettings.globalize_path(TRACE)
	var node := world.node_for(HERO)
	if node==&"launcher" and not last_report.is_empty():
		var frame := int(last_report.actors.player.frame)
		if preset==1 and fallback_demo and locked==&"" and last_report.spatial.movement.has(&"a") and last_report.spatial.movement.a.grounded and not last_report.spatial.movement.b.grounded:
			return "甲已落地，乙仍浮空    现在按 E 追击    ·    再试 Q 锁甲，或滚轮切乙"
		if frame>=15:
			if _in_reach(node, &"chase"): return "现在按 E 追击    ·    左键三刀    ·    空格踩敌或 E 下砸"
			return "追击需要挑空命中的目标仍在空中且路径畅通    ·    Q 解除锁定"
	if node==&"air_third":
		if last_report.actors.player.variables.get("air_steps_left",0)<=0: return "踩敌次数用完    ·    E 下砸    Shift 取消"
		if _in_reach(node, &"step"): return "第三刀命中    ·    现在按空格踩敌 → 左键继续    ·    E 下砸"
		return "第三刀命中后可按空格踩敌    ·    需要靠近浮空目标"
	if node==&"pursuit": return "左键接空中一刀    ·    空格二段跳"
	if node==&"enemy_step": return "踩敌成功    ·    左键重新起连    E 下砸"
	if node in [&"air_first",&"air_second",&"air_delay"]: return "左键接下一刀    ·    命中后空格踩敌    E 下砸    Shift 取消"
	if preset==0:
		if node==&"sweep" and counts.size()>0 and int(last_report.actors.player.frame)<43:
			return "横扫命中    ·    现在按 E 突刺，造成重受击和击退"
		return "左键横扫 → 命中后按 E 突刺    ·    蓝色为格挡，金色为命中    ·    F8 保存追踪"
	if preset==1 and not fallback_demo: return "点甲或乙挑空 → E 追击同一人 → 左键三刀 → 命中按空格踩敌"
	if preset==8: return "X 让甲离场或重新入场    ·    观察原锁定和旧输入"
	if preset==9: return "甲乙同时出招    ·    观察主受击动作与击飞方向"
	return "左键挑空 → E 追击 → 左键连击    ·    空格踩敌    E 下砸    ·    建议按 T 半速练习"

func _in_reach(node: StringName, rule_id: StringName) -> bool:
	var hero: Dictionary = last_report.actors.player
	for rule: Resource in config.graph.node_for(node).rules:
		if rule.rule_id != rule_id or hero.stamina < rule.cost: continue
		var window_open := false
		for track: Resource in world.definition_for_node(HERO,node).tracks:
			if track.track_id==rule.window_id and hero.frame>=track.start_frame and hero.frame<track.end_frame:
				window_open=true
		if not window_open: continue
		var hits := world.segment_outcomes(HERO,rule.required_hit)
		for id: StringName in foes:
			if locked!=&"" and locked!=id: continue
			if hits.get(id,{}).get("outcome","")!="hit" or world.values.health(id)<=0: continue
			if last_report.spatial.movement[id].grounded: continue
			var gap := space.bodies[id].position-space.bodies[HERO].position
			if absf(gap.y)>rule.target_height or Vector2(gap.x,gap.z).length()>rule.target_distance: continue
			if not rule.target_clear_path or not space.obstructed(HERO,id): return true
	return false

func _in_lock_range(id: StringName) -> bool:
	return space.bodies.has(id) and space.bodies[HERO].position.distance_to(space.bodies[id].position)<=LOCK_REACH

func _check_lock() -> void:
	if locked!=&"" and not _in_lock_range(locked):
		world.expire_lock(HERO,locked)
		_record("lock_range",locked)
		locked=&""

func _update_camera() -> void:
	_check_lock()
	var focus := space.bodies[HERO].position
	var zoom := 0.0
	if locked!=&"":
		var other := space.bodies[locked].position
		zoom = smoothstep(3.4, LOCK_REACH, focus.distance_to(other))
		focus = focus.lerp(other,0.5)
	focus += Vector3.UP*0.85
	if third:
		camera.projection=Camera3D.PROJECTION_PERSPECTIVE
		camera.fov=48
		camera.position=focus+Vector3(-1,0.55,0.68)*lerpf(6.4,8.0,zoom)
	else:
		camera.projection=Camera3D.PROJECTION_ORTHOGONAL
		camera.size=lerpf(7.4,9.2,zoom)
		camera.position=focus+(Vector3(3.9,9.4,7.7) if preset==0 else Vector3(2.6,7.8,8.5))
	camera.look_at(focus)

func save_trace() -> void:
	var log := world.trace_report()
	log.merge({"graph_path":config.graph.resource_path,"revision":config.graph.revision(),"preset":preset,"fallback_demo":fallback_demo,
			"commands":commands,"assist_stops":stop_detail,"states":world.snapshot(),"counts":counts,"segments":segments})
	var file := FileAccess.open(TRACE,FileAccess.WRITE)
	if file==null:
		reason="战报写入失败"
		return
	file.store_string(JSON.stringify(Recorder.portable(log),"  "))
	file.close()
	recorded_until=world.world_step+80
