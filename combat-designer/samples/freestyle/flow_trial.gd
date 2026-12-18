extends Node3D
## The live trial and the recorded route share the same physics and presentation.
const Match = preload("flow_match.gd")
const DuelRoute = preload("duel_route.gd")
const CourtRoute = preload("court_route.gd")
const BellRoute = preload("bell_route.gd")
var bell_view := preload("bell_view.gd").new()
const ShadowRoute = preload("assassin_route.gd")
const MageRoute = preload("mage_route.gd")
const ChaserRoute = preload("mage_chaser_route.gd")
const GroundRoute = preload("mage_ground_route.gd")
const AirRoute = preload("mage_air_route.gd")
const FinalRoute = preload("mage_final_route.gd")
const MAGE_KEYS := {KEY_1:&"pierce",KEY_2:&"breaker",KEY_F:&"ward",KEY_SHIFT:&"dodge",KEY_SPACE:&"jump",
	KEY_E:&"release",KEY_C:&"infuse",KEY_3:&"weave",KEY_X:&"qte",KEY_Z:&"finish"}
const SHADOW_KEYS := {KEY_1:&"stealth",KEY_2:&"substitute",KEY_F:&"launch",
	KEY_SHIFT:&"dodge",KEY_SPACE:&"jump"}
const Route = preload("flow_route.gd")
const View = preload("flow_view.gd")
const FX = preload("flow_fx.gd")
const ImpactCamera = preload("flow_camera.gd")
const HUD = preload("flow_hud.gd")
const HERO := Match.HERO
const Lotus = preload("lotus_pose.gd")
const KEYS := {KEY_1:&"dash",KEY_2:&"pull",KEY_3:&"burst",KEY_E:&"storm",
	KEY_F:&"rise",KEY_SHIFT:&"dodge",KEY_SPACE:&"jump"}
## 训练魔像开局拥有无限生命。练习中按 H 切换，只影响魔像。
@export var start_with_infinite_golem_health := false
## 高韧性魔像仍可格挡，但不会被弹开或开放反击。
@export var golem_resists_parry := false
var game: Match
var camera := Camera3D.new()
const Court := preload("courtyard.gd")
var _markers := {}
var fx: FX
const RuneFX = preload("mage_fx.gd")
var rune_fx: RuneFX
var sounds := preload("strikes.gd").new()
var hud: HUD
var route: Route
var reel := false
var _views := {}
var _shadows := {}
var _deaths := {}
var _look := Vector3.ZERO
var impact_camera := ImpactCamera.new()
var _last_accent := {}
var _finish_hold := 0
var _finish_age := 0
var _overlap := 0.
var _air_focus := 0.
var _leap_room := 0.
var _high_arc := 0.
var _danger: Node3D
var _warning := StandardMaterial3D.new()
var _closing: MeshInstance3D
var _fan: MeshInstance3D
var _fan_mat := ShaderMaterial.new()
var _landing_mark: Node3D
var _locked := true
var _ignore_held := {}
var _pressed := {}

func _root_path() -> String:
	return ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/")


func build_trace(graph: CDBehaviorGraph, revision: String) -> Dictionary:
	var report := game.world.trace_report()
	for row: Dictionary in report.records:
		if row.actor == HERO:
			row["graph_path"] = game.config.graph.resource_path
		elif game.encounter and game.encounter.configs.has(row.actor):
			var enemy: CDCharacterConfig = game.encounter.configs[row.actor]
			row["graph_path"] = enemy.graph.resource_path
		else:
			row["graph_path"] = game.elite_config.graph.resource_path if game.duel else Match.FOE.graph.resource_path
		if row.get("phase") == "contact" and not row.has("track"):
			row["track"] = row.get("segment", "")
	if game.duel:
		game.duel.append_trace(report, game.elite_config.graph.resource_path)
	if game.encounter:
		game.encounter.append_trace(report)
	impact_camera.append_trace(report)
	if game.is_assassin():game.assassin.append_trace(report)
	if game.mage:game.mage.append_trace(report)
	report.merge({"schema": 1, "project_path": _root_path(),
		"graph_path": graph.resource_path, "revision": revision}, true)
	return report


func _components() -> void:
	game = Match.new()
	fx = FX.new()
	hud = HUD.new()

func _ready() -> void:
	if not Engine.is_embedded_in_editor():get_window().title="CombatDesigner  ·  演武庭  ·  自由连段"
	_components()
	get_viewport().msaa_3d = Viewport.MSAA_4X
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 12.7
	impact_camera.mount(camera)
	add_child(game)
	add_child(fx)
	add_child(sounds)
	add_child(bell_view)
	_danger = Node3D.new()
	add_child(_danger)
	_warning.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_warning.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	Court.ring(_danger, 1., .034, _warning, 0.)
	_closing = Court.ring(_danger, 1., .018, _warning, .004)
	_landing_mark = Node3D.new()
	_danger.add_child(_landing_mark)
	for i in 4:
		var tick := Court.box(_landing_mark, Vector3(.18,.006,.024),Vector3.RIGHT.rotated(Vector3.UP,i*PI*.5)*.82,_warning)
		tick.rotation.y = i*PI*.5
		tick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fan_mat.shader = preload("sweep_warning.gdshader")
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.,2.)
	_fan = Court.mesh(self,plane,_fan_mat,Vector3.ZERO)
	_fan.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var layer := CanvasLayer.new()
	add_child(layer)
	hud.game = game
	layer.add_child(hud)
	var flags := OS.get_cmdline_user_args()
	reel = flags.has("--reel")
	if not hud.editor_test and not reel and flags.has("--role=assassin"):
		game.loadout = Match.SHADOW
	if not hud.editor_test and not reel and flags.has("--role=mage"):
		game.loadout = Match.MAGE
	# The automated route checks that the final blow clears the arena.
	game.training.infinite_golem_health = start_with_infinite_golem_health and not reel
	game.golem_resists_parry = golem_resists_parry
	get_window().focus_exited.connect(_release_guard)
	var duel_start := (flags.has("--duel") or not game.trial_opening.is_empty()) and not reel
	if (flags.has("--bell") or flags.has("--squad") or flags.has("--boss")) and not hud.editor_test and not reel:
		var mode := Match.BOSS if flags.has("--boss") else (Match.SQUAD if flags.has("--squad") else Match.MIXED)
		_reset(mode,flags.has("--demo"))
	else:
		_reset(Match.DUEL if duel_start else 0, reel or (flags.has("--demo") and not duel_start))

func _reset(mode: int, demo := false) -> void:
	_pressed.clear()
	for code: Key in [KEY_W,KEY_A,KEY_S,KEY_D,KEY_F,KEY_SHIFT,KEY_1,KEY_2,KEY_SPACE]:
		if Input.is_key_pressed(code):_ignore_held[code] = true
	for view: View in _views.values(): view.queue_free()
	for mark: MeshInstance3D in _shadows.values(): mark.queue_free()
	_views.clear()
	_shadows.clear()
	_deaths.clear()
	route = Route.new() if demo else null
	if demo and mode in [Match.SQUAD,Match.BOSS]:
		route = CourtRoute.new()
	elif demo and mode == Match.MIXED:
		route = BellRoute.new()
	elif demo and game.loadout.graph.graph_id == &"assassin":
		mode = Match.DUEL
		game.practice_opening = &"flurry"
		route = ShadowRoute.new()
	elif demo and game.loadout.graph.graph_id == &"mage":
		mode = Match.DUEL
		game.practice_opening = &""
		route = MageRoute.new()
	if game.drill >= Match.DUEL or mode >= Match.DUEL:
		_locked = true
		hud.auto_aim = true
	_finish_age = 0
	_overlap = 0.
	_air_focus = 0.
	_leap_room = 0.
	_high_arc = 0.
	_danger.visible = false
	_fan.visible = false
	fx.duel = mode >= Match.DUEL
	_look = Vector3.UP*.65
	impact_camera.reset()
	_finish_hold = 0
	_last_accent.clear()
	game.reset(mode)
	if game.encounter:
		game.encounter.visible = _enemy_on_screen
	if rune_fx:
		rune_fx.hide()
		rune_fx.queue_free()
		rune_fx=null
	if game.mage:
		rune_fx=RuneFX.new()
		add_child(rune_fx)
	game.space.sample_impacts = true
	_markers.clear()
	fx.reset()
	sounds.reset()
	sounds.trim_db = -3.8 if game.mage else 0.0
	hud.watch = demo
	hud.reset()
	for id: StringName in game.space.bodies:
		var view := View.new()
		add_child(view)
		view.build(id==HERO,game.targets.find(id)+1,game.is_assassin(), game.mage != null)
		if id == Match.Duel.ID:
			view.target.make_elite()
		view.position = game.pos(id)
		view.pose(&"idle",0,1,-game.space.bodies[id].basis.z,false)
		_views[id] = view
		var mark := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.height = .006
		mesh.top_radius = .5
		mesh.bottom_radius = .5
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(.052,.064,.069,.22)
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mark.mesh = mesh
		mark.material_override = mat
		add_child(mark)
		_shadows[id] = mark
		var marker := Node3D.new()
		mark.add_child(marker)
		var paint := Court.material("60e5d7" if id==HERO else "efb46c")
		paint.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		Court.ring(marker,.53 if id==HERO else .49,.028,paint,.01)
		if game.encounter and id!=HERO:
			var selected := Court.material("ffcd67")
			selected.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
			Court.ring(marker,.38,.38,selected,.016).visible=false
		if id==HERO or (mode in [0,1] and game.fixed_facing):Court.facing_indicator(marker,paint)
		_markers[id]=marker
	bell_view.reset(game,_views)
	_camera()

func _enemy_on_screen(id: StringName) -> bool:
	var point := game.pos(id) + Vector3.UP
	var base := impact_camera.base
	return not base.is_position_behind(point) and get_viewport().get_visible_rect().has_point(base.unproject_position(point))

func _send(intent: StringName) -> void:
	game.queue(intent)
	hud.key(intent)

func _duel_demo() -> void:
	_reset(Match.DUEL)
	route = MageRoute.new() if game.mage else DuelRoute.new()
	hud.watch = true


func _demo() -> void:
	if game.encounter:
		_reset(game.drill,true)
		return
	if game.mage:
		_reset(Match.DUEL,true)
		return
	if game.duel and game.trial_opening.is_empty():
		if game.duel.opening.is_empty() or (game.duel.opening == &"flurry" and not game.is_assassin()):
			_duel_demo()
			return
	_reset(0 if game.duel else mini(game.drill,1),true)


func _take_over() -> void:
	if not route:return
	game.release_demo_inputs()
	route = null
	hud.watch = false

func _release_guard() -> void:
	if not route:game.guard_held=false
	_pressed.clear()

func _switch_role(to_mage := false) -> void:
	if game.duel or game.encounter or route or hud.editor_test:
		hud.notice("返回手动训练后用 J / K 换职")
		return
	game.loadout = Match.MAGE if to_mage else (Match.BLADE if game.is_assassin() or game.mage else Match.SHADOW)
	_reset(game.drill)

func _held(code: Key) -> bool:
	return not _ignore_held.has(code) and Input.is_key_pressed(code)

func _input(event: InputEvent) -> void:
	if reel or event.is_echo():return
	if event is InputEventKey:
		if not event.pressed:
			_ignore_held.erase(event.keycode)
		elif _ignore_held.has(event.keycode):
			return
		if event.keycode in [KEY_J,KEY_K] and event.pressed:
			_switch_role(event.keycode==KEY_K)
			return
	if event is InputEventMouseButton and game.encounter and game.targets.size()>1 and event.pressed:
		var cycle := {MOUSE_BUTTON_WHEEL_UP:-1,MOUSE_BUTTON_WHEEL_DOWN:1,MOUSE_BUTTON_MIDDLE:0}
		if cycle.has(event.button_index):
			_take_over()
			game.switch_target(cycle[event.button_index])
			return
	var button := -1
	if event is InputEventMouseButton:button = -int(event.button_index)-1
	elif event is InputEventKey and event.keycode in [KEY_F,KEY_1,KEY_2]:button = event.keycode
	if button != -1:
		if event.is_pressed():
			if (game.is_assassin() or game.mage) and _pressed.has(button):return
			_pressed[button] = true
		else:_pressed.erase(button)
	if not game.outcome().is_empty():
		if not event is InputEventKey or event.keycode not in [KEY_B, KEY_R, KEY_T, KEY_TAB, KEY_7, KEY_8, KEY_9, KEY_P, KEY_O, KEY_I, KEY_U, KEY_Y, KEY_F1]:
			return
	if event is InputEventMouseButton:
		if event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:return
		var guard: bool = event.button_index == MOUSE_BUTTON_RIGHT
		if guard and game.is_assassin():return
		if not event.pressed:
			if guard and not route:game.guard_held = false
			return
		_take_over()
		if game.mage:
			_send(&"heavy" if guard else &"light")
			return
		if guard:game.guard_held = true
		_send(&"guard" if guard else &"attack")
	elif event is InputEventKey and event.pressed:
		var code: Key = event.keycode
		match code:
			KEY_4, KEY_5, KEY_6:
				if game.training.practice and not route and game.trial_opening.is_empty():
					game.practice_opening = {KEY_4:&"sweep", KEY_5:&"leap", KEY_6:&"flurry"}[event.keycode]
					_reset(Match.DUEL)
			KEY_V:
				if game.drill in [0,1] and not route:
					game.fixed_facing = not game.fixed_facing
					for id in game.targets:
						var marker: Node3D = _markers[id]
						if game.fixed_facing:
							var paint := Court.material("efb46c")
							paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
							Court.facing_indicator(marker,paint)
						else:
							for i in range(1,marker.get_child_count()):marker.get_child(i).queue_free()
					hud.notice("固定朝向" if game.fixed_facing else "恢复跟随")
			KEY_7,KEY_8,KEY_9:
				if not hud.editor_test:_reset({KEY_7:Match.MIXED,KEY_8:Match.SQUAD,KEY_9:Match.BOSS}[code])
			KEY_B:_reset(0 if game.duel else Match.DUEL)
			KEY_R:_reset(game.drill)
			KEY_T:
				game.lineup=true
				_reset(2)
			KEY_TAB:_reset(0 if game.duel or game.encounter else (game.drill+1)%Match.SETS.size())
			KEY_P:_demo()
			KEY_Y:
				if game.mage:
					_reset(Match.DUEL,true)
					route=FinalRoute.new()
			KEY_O, KEY_I, KEY_U:
				if game.mage and not hud.editor_test:
					_reset(Match.DUEL,true)
					if code==KEY_U:route=AirRoute.new()
					else:route=ChaserRoute.new() if code==KEY_O else GroundRoute.new()
			KEY_H:
				if game.duel or game.encounter:
					hud.practice_notice = game.world.world_step + 100
					hud.queue_redraw()
					return
				game.training.infinite_golem_health = not game.training.infinite_golem_health
				if game.training.infinite_golem_health and game.alive()==0:
					_reset(game.drill)
			KEY_Q:
				_take_over()
				_locked = not _locked
				hud.auto_aim = _locked
			KEY_F1:hud.tips = not hud.tips
			KEY_F2:
				impact_camera.cycle()
				hud.camera_setting(impact_camera.level, impact_camera.final_zoom)
			KEY_F3:
				impact_camera.final_zoom = not impact_camera.final_zoom
				hud.camera_setting(impact_camera.level, impact_camera.final_zoom)
			KEY_W,KEY_A,KEY_S,KEY_D:_take_over()
			_:
				var keys := MAGE_KEYS if game.mage else (SHADOW_KEYS if game.is_assassin() else KEYS)
				if keys.has(code):
					_take_over()
					_send(keys[code])

func _aim(mouse := get_viewport().get_mouse_position()) -> Vector3:
	if _locked:return Vector3.ZERO
	var input_camera := impact_camera.base
	var point = Plane(Vector3.UP,0).intersects_ray(input_camera.project_ray_origin(mouse),input_camera.project_ray_normal(mouse))
	if point==null:return Vector3.ZERO
	return Match.flat(point-game.pos(HERO)).normalized()

func _physics_process(_delta: float) -> void:
	if not game.outcome().is_empty():
		# Let the impact and fall finish without advancing the settled world.
		if _finish_age < 90:
			_finish_age += 1
			hud.finish_age = _finish_age
			hud.queue_redraw()
			_present()
			fx.tick(_finish_age <= _finish_hold)
			if rune_fx:rune_fx.render(game,_views[HERO],camera,sounds,_finish_age)
			_camera()
		return
	var move := Vector3.ZERO
	var axes := Vector3.ZERO
	var aim := Vector3.ZERO
	game.hold_rise=not game.mage and not game.is_assassin() and not route and _held(KEY_F)
	if game.mage:game.mage.air.heavy_held=_pressed.has(-int(MOUSE_BUTTON_RIGHT)-1)
	if route:
		var key := route.tick(game)
		if route is DuelRoute or route is GroundRoute or route is FinalRoute or route is BellRoute or route is CourtRoute:
			axes = route.direction.limit_length(1)
		if not key.is_empty():_send(key)
		if route.complete:
			print("FREESTYLE step=",game.world.world_step," hits=",game._hits,
				" alive=",game.alive()," error=",route.failure)
			if reel:
				if not route.failure.is_empty() or game.alive()>0: get_tree().quit(1)
				else:get_tree().quit()
				return
			_take_over()
	else:
		axes = Vector3(float(_held(KEY_D))-float(_held(KEY_A)),0,
			float(_held(KEY_S))-float(_held(KEY_W))).limit_length(1)
		aim = _aim()
	move = _screen_move(axes)
	if game.mage and hud.pressed_at==game.world.world_step:hud.last_axes=axes
	var report := game.advance(move,aim)
	if game.mage and game.mage.air.fired==game._step:
		_views[HERO].mage.begin_release()
	if game.is_assassin():
		_views[HERO].set_hidden_stance(game.assassin.hidden or (game.action == &"swap" and game.assassin.swap_ok))
	var actions := {}
	var blocked := false
	for event: Dictionary in report.events:
		var id: StringName = event.actor
		var view: View = _views[id]
		if event.kind=="frame" and not _deaths.has(id):
			view.position = game.pos(id)
			var def := game.world.definition_for_node(id,event.get("node",event.id))
			var action: StringName = event.id
			actions[id] = action
			if id==HERO:
				if game.mage:
					view.mage.contact_distance = Match.flat(game.pos(game.target)-game.pos(HERO)).length() if game._live(game.target) else INF
					view.mage.contact_height = game.pos(game.target).y-game.pos(HERO).y if game._live(game.target) else 0.
					view.mage.step_direction=game.mage.step_direction()
				_effects(action,event.frame,event.execution)
				if not move.is_zero_approx() and (action==&"idle" or (action==&"dodge" and event.frame>=14)):
					action=&"run"
			elif game.push.velocity.has(id):
				action=&"tumble"
			elif game.encounter and (action in [&"punch",&"bell"] or (id in [&"captain",&"warden"] and action in [&"ram",&"sweep",&"flurry",&"crush",&"leap"])):
				var cue: Dictionary = game.encounter.cues.get(id,{})
				view.target.prepare_strike(def,event.frame,game.pos(HERO).distance_to(game.pos(id)),not cue.get("locked",true))
			elif game.duel and Match.Duel.LOCK_LEAD.has(action):
				var segment := Match.Duel.strike(def, event.frame)
				var braced := game.action in [&"guard",&"guard_hold",&"ward"] or game.world.world_step-game.block_step <= 12
				view.target.prepare_strike(def,event.frame,game.pos(HERO).distance_to(game.pos(id)) if braced else INF)
				if event.frame == segment.start_frame - Match.Duel.LOCK_LEAD[action]:
					sounds.play(&"windup")
				_enemy_effects(action,event.frame,segment)
			var tick: int = event.frame
			var duration := def.frame_count
			var chaser: Array=game.mage.chaser_pose(id) if game.mage and id!=HERO else []
			if not chaser.is_empty():
				action=chaser[0]
				tick=chaser[1]
				duration=chaser[2]
			elif game.mage and id!=HERO and game.mage.stunned(id) and game.mage.victim(id).broken!=game._step+Match.Mage.BREAK_STEPS:
				# Broken posture has its own clock. AI idle and recovery
				# clips can loop several times during the same opening.
				action=&"mage_stagger"
				duration=Match.Mage.BREAK_STEPS
				tick=clampi(duration+game._step-game.mage.victim(id).broken,0,duration-17 if id==game.mage._executing else duration-1)
			if game.is_assassin():
				if id==HERO and action==&"swap" and not game.assassin.swap_ok:
					action = &"idle"
				elif id==HERO and action==&"grab":duration = game.assassin.grab_steps
				elif id!=HERO and game.assassin.held(id):
					var pose := game.assassin.pose(id)
					action = pose[0]
					tick = pose[1]
					duration = pose[2]
			view.pose(action,tick,duration,-game.space.bodies[id].basis.z,game.pos(id).y>.09)
			if id==HERO:
				fx.follow_wake(event.execution,game.pos(id))
				_trace_sword(view,event)
		elif event.kind=="hit":
			var action: StringName = actions.get(event.source, &"")
			if game.mage and event.source==HERO:action=event.id
			var direction := ImpactCamera.contact_direction(game,event)
			view.impact(action,direction)
			var contact: Vector3 = event.get("surface_point",game.pos(id)+Vector3.UP*.88)
			var first := _accent_once(event)
			_impact(event,action,contact,direction,first)
			if game.world.values.health(id)<=0 and id!=HERO and not _deaths.has(id):
				var away := Match.flat(game.pos(id)-game.focus).normalized()
				if game.mage:
					away=Match.flat(game.pos(id)-game.pos(HERO)).normalized()
				elif game.action in [&"burst",&"final"]:
					away=(game.face+.35*away).normalized()
				_deaths[id] = {"step":game.world.world_step, "origin":game.pos(id),
						"away":away, "slam":action==&"slam", "starfall":game.mage!=null and action==&"finish",
						"hold":report.actors[HERO].freeze}
		elif event.kind=="block":
			if game.is_assassin() and id == HERO:
				var counter := game.config.graph.node_for(&"substitute").definition.find_window(&"counter")
				var at := game.pos(id)
				view.decoy(at,at-game.pos(event.source),counter.anchor_hold_frames)
				continue
			var perfect := game.is_parry(event.source)
			if perfect:
				_views[event.source].target.deflect(ImpactCamera.contact_direction(game,event))
			var contact: Vector3 = event.get("surface_point",game.pos(id).lerp(game.pos(event.source),.42)+Vector3.UP*1.03)
			view.guard_impact(perfect)
			blocked=true
			var defense := game.config.graph.node_for(event.behavior).definition
			fx.clash(contact,game.face,perfect,FX.clash_track(defense))
	if blocked:
		if game.parried.is_empty() and not (game.mage and game.mage.perfect_step==game._step):
			sounds.play(&"guard")
		else:
			sounds.play(&"parry")
			fx.cast(&"deflect",game.pos(HERO),game.face)
	if not game.outcome().is_empty():
		route = null
		hud.watch = false
		_finish_hold = mini(5,report.actors[HERO].freeze)
	_push_feedback()
	for id in game.bounced:
		fx.cast(&"rebound",Match.flat(game.pos(id)),game.face)
	_present()
	_camera()
	fx.tick(game._frozen)
	if rune_fx:rune_fx.render(game,_views[HERO],camera,sounds,0)
	hud.tick()

# A segment sweeping successive opponents has one audio accent. Keep the
# contact spark and local reaction for every target, even on the same step.
func _accent_once(event: Dictionary) -> bool:
	var segments: Dictionary = _last_accent.get_or_add(event.source,{})
	if segments.get(event.id) == event.source_execution:return false
	segments[event.id] = event.source_execution
	return true


func _impact(event: Dictionary, action: StringName, point: Vector3, direction: Vector3, first: bool) -> void:
	var forward := -game.space.bodies[event.source].basis.z
	var spark := &"wound" if event.actor == HERO else &"hit"
	if event.actor == HERO and first:
		sounds.play(&"hurt")
	if event.source == HERO:
		if rune_fx:
			if first and action in RuneFX.THRUST:
				# The broad hit volume can report the raised gauntlet.
				# Place this accent on the visible edge of the polearm.
				var tip: Vector3=_views[HERO].mage.blade_tip()
				var axis: Vector3=_views[HERO].mage.blade_axis()
				var edge:=tip-axis*clampf((tip-point).dot(axis),0.,.32)
				point=point.move_toward(edge,.85)
			rune_fx.strike(point,forward,action,first,sounds,game.mage,event.actor)
			if not rune_fx.ground_strike(action):
				fx.cast(&"hit",point,forward,0 if first else 1).force=direction
			return
		if game.is_assassin():
			if action in Match.Assassin.KICKS:
				# The upward sweep enters the collision capsule below the visible
				# contact. Light the same boot we sampled for the trail.
				point = _views[HERO].toe_edge(action)
			fx.assassin_hit(action, point, forward, game.pos(event.actor), first, sounds)
			return
		match action:
			&"final":
				fx.cast(&"finish",point,forward,0 if first else 1)
				if first:sounds.play(&"final")
				return
			&"burst":
				if first:
					fx.cast(&"drive",point,forward)
					sounds.play(&"burst_hit")
			&"counter":
				if first:
					fx.cast(&"drive",point,forward)
					sounds.play(&"riposte")
			&"break_cut":
				fx.cast(&"rebound",Match.flat(game.pos(event.actor)),forward)
				if first:sounds.play(&"hit_heavy")
			&"dash",&"chase":
				if first:sounds.play(&"pierce")
			&"cut3",&"air3",&"rise",&"plunge":
				if first:sounds.play(&"hit_heavy")
			&"storm":
				if first:sounds.play(&"hit_heavy" if event.id == &"storm_46" else &"hit")
			_:
				if first:sounds.play(&"hit")
	fx.cast(spark,point,forward,0 if first else 1).force = direction


func _push_feedback() -> void:
	if not game.push.impacts.is_empty():
		sounds.play(&"bump")
	for bump in game.push.impacts:
		var view: View = _views[bump.target]
		view.impact(&"counter",bump.direction)
		if bump.kind==&"wall":
			fx.cast(&"wall",bump.point,bump.direction)
		else:
			fx.cast(&"hit",bump.point,bump.direction).force = bump.direction


func _enemy_effects(action: StringName, tick: int, attack: CDBehaviorTrack) -> void:
	if tick < attack.start_frame or tick >= attack.end_frame or attack.regions.is_empty():return
	var region := attack.regions[0] as CDAttackRegion
	var body: CharacterBody3D = game.space.bodies[Match.Duel.ID]
	if action == &"sweep":
		if tick == attack.start_frame:sounds.play(&"sweep")
		var u := float(tick+1-attack.start_frame) / (attack.end_frame-attack.start_frame)
		var center := body.transform * region.local_center(u)
		var tangent := Vector3.UP.cross(center-body.position)*signf(region.yaw_travel_degrees)
		fx.cast(&"swipe",center,tangent)
		return
	if tick != attack.start_frame:return
	var heavy := action in [&"crush",&"leap"]
	sounds.play(&"land" if heavy else &"ram")
	var point := Match.flat(body.transform * region.local_center(0.))
	fx.cast(&"danger", point, game.duel.heading, roundi(region.radius*10))
	if action == &"leap":
		fx.cast(&"danger", point, -game.duel.heading, roundi(region.radius*6))


func _telegraph() -> void:
	_danger.visible = false
	_fan.visible = false
	if not game.duel or game.duel.cue.is_empty():return
	if game.mage and game.mage.held(Match.Duel.ID):return
	var segment := game.duel.segment
	if game.duel.frame >= segment.end_frame or segment.regions.is_empty():return
	var region := segment.regions[0] as CDAttackRegion
	if not region:return
	var source: CharacterBody3D = game.space.bodies[Match.Duel.ID]
	var start := game.duel.segment_from
	var progress := float(game.duel.frame+1-start)/maxi(1,segment.start_frame-start)
	var locked := game.duel.frame >= segment.start_frame - int(Match.Duel.LOCK_LEAD[game.duel.cue])
	var radius := region.radius + Match.Space.TORSO.radius
	if game.duel.cue == &"sweep":
		var reach := Match.flat(region.offset).length()
		_fan.position = Match.flat(source.position)+Vector3.UP*.048
		_fan.rotation.y = source.rotation.y
		_fan.scale = Vector3.ONE*(radius+reach+.1)
		_fan_mat.set_shader_parameter("angles",Vector2(region.yaw_at(0.),region.yaw_at(1.)))
		_fan_mat.set_shader_parameter("reach",reach)
		_fan_mat.set_shader_parameter("radius",radius)
		_fan_mat.set_shader_parameter("locked",locked)
		_fan_mat.set_shader_parameter("charge",minf(progress,1.))
		_fan_mat.set_shader_parameter("swing",maxf(0.,float(game.duel.frame+1-segment.start_frame)/(segment.end_frame-segment.start_frame)))
		_fan.visible = true
		return
	_landing_mark.visible = game.duel.cue == &"leap"
	var origin := game.duel.landing if _landing_mark.visible else source.position
	_danger.position = Match.flat(origin + source.basis * region.local_center(0.)) + Vector3.UP*.046
	_danger.scale = Vector3.ONE * radius
	_closing.scale = Vector3.ONE * clampf(progress, .04, 1.)
	_closing.visible = progress < 1.
	_warning.albedo_color = Color("ff481b") if locked else Color("ffab46b0")
	if game.mage:
		if game.duel.cue==&"crush":_warning.albedo_color=Color("ffb627") if locked else Color("ffd166b0")
		if game.duel.cue==&"leap":_warning.albedo_color=Color("ff286e") if locked else Color("fb70b0bb")
	_danger.visible = true


func _recover(view: View, p: Vector3) -> Vector3:
	var age := _finish_age
	if age <= _finish_hold:return p
	var clip := game.config.graph.node_for(game.action).definition
	var angle := game.face.signed_angle_to(Vector3(.74,0,.67).normalized(), Vector3.UP)
	var turn := game.face.rotated(Vector3.UP,angle*smoothstep(22,47,age))
	if age <= 24:
		var tick := roundi(lerpf(game.frame, clip.frame_count - 1, float(age-_finish_hold) / (24-_finish_hold)))
		view.pose(game.action, tick, clip.frame_count, game.face, p.y>.1)
	elif age <= 76:
		view.pose(&"victory", age-25, 52, turn, false)
	else:
		view.pose(&"idle", age-77, 60, turn, false)
	p.y = maxf(0., p.y - 10.*pow(age / 60., 2.))
	return p


func _present() -> void:
	_telegraph()
	for id: StringName in _views:
		var view: View = _views[id]
		var p := game.pos(id)
		if id == HERO and (game.duel or game.encounter) and game.world.values.health(HERO) <= 0:
			p.y = maxf(0., p.y - 10. * pow(_finish_age / 60., 2.))
			view.pose(&"dead", _finish_age, 55, game.face, false)
		elif id == HERO and _finish_age > 0:
			p = _recover(view, p)
		elif _deaths.has(id):
			var fall: Dictionary = _deaths[id]
			var age: int = game.world.world_step-fall.step+_finish_age
			if fall.starfall:
				# Plant the finishing blow through hit stop. The body then
				# skips low across the floor, away from the spear.
				age=maxi(0,age-fall.hold)
				var flight:=clampf((age-4.)/22.,0.,1.)
				var slide:=smoothstep(23.,38.,age)
				p=Match.on_deck(Match.flat(fall.origin)+fall.away*(1.32*flight*(2.-flight)+.32*slide))
				p.y=fall.origin.y*(1.-smoothstep(0.,4.,age))+.94*flight*(1.-flight)
				if age>0:view.pose(&"starfall_defeat",age,56,fall.away,false)
			elif fall.slam:
				# Preserve the inverted contact through hit stop, even when
				# the last hit ends the duel and no more world steps run.
				age = maxi(0,age-fall.hold)
				p = fall.origin
				view.pose(&"slam_defeat",age,56,Vector3.ZERO,false)
			else:
				var t := minf(age/37.0,1)
				p = Match.on_deck(Match.flat(fall.origin)+fall.away*(2.8*t*(2-t)))
				p.y = fall.origin.y*(1-t)+5.7*t*(1-t)
				view.pose(&"dead",age,56,fall.away,true)
			view.visible = age<55
		view.position = p
		var shadow: MeshInstance3D = _shadows[id]
		shadow.position = Match.flat(p)+Vector3.UP*.038
		shadow.scale = Vector3.ONE*maxf(.4,1-p.y*.17)
		shadow.visible = view.visible
		var marker: Node3D = _markers[id]
		marker.visible = ((hud.tips and (id==HERO or id==game.target)) or id==game.manual_target) and not _deaths.has(id) and game.outcome().is_empty()
		if game.encounter and id!=HERO:
			var chosen := id==game.manual_target
			marker.get_child(0).visible=not chosen
			marker.get_child(1).visible=chosen
		if id==HERO:marker.rotation.y=atan2(-game.face.x,-game.face.z)
		elif game.drill in [0,1] and game.fixed_facing:marker.rotation.y=game.space.bodies[id].rotation.y

func _cast(kind: StringName, p: Vector3, variant := 0) -> void:
	fx.cast(kind,p,game.face,variant)
	sounds.play(kind)

func _screen_move(axes: Vector3) -> Vector3:
	# Camera yaw is fixed, so screen up stays consistent throughout a juggle.
	var right := Match.flat(impact_camera.base.basis.x).normalized()
	var back := Match.flat(impact_camera.base.basis.z).normalized()
	return right*axes.x+back*axes.z

# Feed actual posed sword tips only during the moving part of each stroke.
# A frozen attacker has no frame event, so no speculative point is appended.
func _trace_sword(view: View, event: Dictionary) -> void:
	if game.mage:return
	var f: int = event.frame
	if game.is_assassin():
		var track := game.config.graph.node_for(event.id).definition.attack_for(event.id)
		if track and f >= track.start_frame-4 and f <= track.end_frame+1:
			if event.id in Match.Assassin.KICKS:
				fx.sample_kick(event.execution,view.toe_edge(event.id))
			elif event.id in [&"whirl",&"launch"]:
				fx.sample_blade(event.execution,view.toe_edge(event.id))
			elif event.id!=&"slam":
				fx.sample_blade(event.execution,view.sword_edge())
		return
	var strike: int = View.CONTACT.get(event.id,-1)
	var through := 4
	match event.id:
		&"counter":strike = 14
		&"storm":strike = 14 if f<22 else (30 if f<38 else 46)
		&"burst",&"final":
			strike = 16 if event.id==&"burst" else 8
			through = 14
	if strike >= 0 and f >= strike-3 and f <= strike+through:
		fx.sample_blade(event.execution, view.sword_edge())


func _effects(action: StringName, f: int, execution: int) -> void:
	if game.mage:return
	var p:=game.pos(HERO)
	var forward:=game.face
	if game.is_assassin():
		fx.assassin_move(action,f,p,forward,sounds)
		if action==&"slam" and f<Lotus.IMPACT and game.assassin.status(game.target)==&"grabbed":
			if f==2:sounds.play(&"spiral")
			fx.lotus_spin(f,game.pos(game.target),forward)
		return
	if action==&"step":
		if f==0:
			fx.cast(&"step",p+Vector3.UP*.18,forward)
			sounds.play(&"slip")
		return
	if not View.CONTACT.has(action):
		match action:
			&"counter":
				if f==11:sounds.play(&"cut_heavy")
			&"pull":
				if f==13:_cast(&"pull",game.focus)
			&"dodge":
				if f==0:_cast(&"slip",game.start)
			&"storm":
				if f in [12,28]:sounds.play(&"cut")
				elif f==43:sounds.play(&"cut_heavy")
			&"burst":
				if f==14:sounds.play(&"dash")
				if f==16:_wake(execution)
			&"final":
				if f==6:sounds.play(&"cut_heavy")
				if f==8:_wake(execution)
		return
	var active: int=View.CONTACT[action]
	var travel := roundi(game.start.distance_to(game.destination)*10)
	if action==&"chase" and f==1:
		fx.cast(&"climb",game.start,forward,maxi(travel,1))
		sounds.play(&"rise")
	if action==&"dash" and f==2:
		fx.cast(&"dash",game.start,forward,maxi(travel,1))
		sounds.play(&"dash")
	if action==&"plunge" and f==5:sounds.play(&"slip")
	match action:
		&"cut1",&"cut2",&"air1",&"air2":
			if f==active-2:sounds.play(&"cut")
		&"cut3",&"air3",&"break_cut":
			if f==active-3:sounds.play(&"cut_heavy")
		&"rise":
			if f==active-2:sounds.play(&"rise")
	if f!=active:return
	match action:
		&"rise":
			fx.cast(&"rise",game.focus,forward)
		&"plunge":
			fx.cast(&"plunge",Match.flat(p),forward)
			sounds.play(&"land")

func _wake(execution: int) -> void:
	var travel := game.start.distance_to(game.destination)
	if travel > (.4 if game.duel else .08):
		fx.wake(game.start,game.face,execution)

func _camera() -> void:
	if game.encounter:
		bell_view.render(game,_views,camera,sounds,fx,_finish_age)
		impact_camera.apply(game,_finish_age)
		return
	# Stable scale within each drill, with a small vertical follow for aerial play.
	camera.size=8.45 if game.drill==0 or game.duel else 12.7
	var p:=game.pos(HERO)
	var midpoint:=Match.flat(p)*.58
	if game.drill==0 or game.duel:
		midpoint=Match.flat(p)
		if game.duel:
			var gap := Match.flat(game.pos(Match.Duel.ID)) - midpoint
			camera.size = clampf(8.45 + maxf(0, gap.length() - 6.) * .62, 8.45, 15.0)
			midpoint += gap * .5
		elif game.alive()>0:
			midpoint+=(Match.flat(game.pos(game.targets[0]))-midpoint).limit_length(4.6)*.5
	var base:=midpoint+Vector3.UP*(.76+minf(1.55,p.y*.81))
	var close := (game.is_assassin() or game.mage != null) and (game.drill==0 or game.duel)
	if close:
		# Frame the airborne victim as the fixed reference during the three
		# passes. Chasing each side change makes the courtyard swing instead.
		var lift := maxf(p.y,game.pos(game.targets[0]).y)
		if (game.action in Match.Assassin.KICKS or game.action == &"grab") and game.assassin.held(game.target):
			var victim := game.pos(game.target)
			base = Match.flat(victim)
			lift = victim.y
		base.y = 1.03 + minf(1.8,lift*.78)
		if game.mage:
			# During a launch, the grounded half of the pair must stay
			# above the resource strip, especially on the return strike.
			var low:=minf(p.y,game.pos(game.targets[0]).y)
			base.y=.92 + .50*lift+.44*low
			# Preserve the courtyard and a piece of the floor as a height
			# reference on the second ascent. Ease back on the way down.
			_high_arc=move_toward(_high_arc,smoothstep(1.05,3.56,lift),.071)
			camera.size+=1.88*_high_arc
			base.y-=.96*_high_arc*smoothstep(.5,2.9,low)
			if game.action==&"meteor" and game.frame>=9:
				base.y-=minf(.34,low*.16)
			if game.duel:
				# Ease out during the telegraph. Waiting for takeoff puts
				# the raised gauntlets behind the HUD for the first few frames.
				var room:=0.
				if game.duel.cue==&"leap":
					var until: int=game.duel.segment.start_frame-game.duel.frame
					room=2.25*(1.-smoothstep(21.,44.,until))*smoothstep(-8.,10.,until)
				_leap_room=move_toward(_leap_room,room,.145)
				camera.size+=_leap_room
		camera.size = maxf(5.8,camera.size-2.65)
	if game.world.world_step==0:_look=base
	# Keep both bodies in the open area above the hotbar as they
	# accelerate towards the deck. Maintain the same yaw throughout.
	var tracking := .114
	if close:
		tracking = .18
		if game.mage and _look.y>base.y+.12:tracking=.52 if game.action==&"meteor" else .38
		if game.action == &"slam":
			tracking = lerpf(.18,.61,smoothstep(Lotus.INVERT,Lotus.IMPACT-1,game.frame))
			if game.frame<=Lotus.IMPACT and game._live(game.target):
				base += Match.flat(game.pos(game.target)-p)*.38*smoothstep(0,Lotus.INVERT,game.frame)
	_look=_look.lerp(base,tracking)
	var center:=_look
	# Raise the pitch when the foreground golem covers Iris. Keep yaw
	# constant so an evasive input never rotates with the framing.
	if game.duel:
		var gap: Vector3 = _views[Match.Duel.ID].position - _views[HERO].position
		var along := gap.dot(Vector3(2.6,0,8.5).normalized())
		var across := absf(gap.dot(Vector3(8.5,0,-2.6).normalized()))
		var cover := (1. - smoothstep(.24,1.32,across)) * (1. - smoothstep(.94,2.68,along))
		cover *= smoothstep(-.3,.32,along) * (1. - smoothstep(0.,18.,_finish_age))
		# A deliberate crossover is brief. Keep the pitch steady and leave
		# the shadow visible instead of flashing the occlusion outline.
		if game.is_assassin() and (game.action in Match.Assassin.KICKS or game.action in [&"grab",&"slam"]):
			cover = 0.
		_overlap = lerpf(_overlap,cover,.18)
		_views[HERO].show_silhouette(_overlap)
		center.y = lerpf(center.y,.76,smoothstep(1.,32.,_finish_age))
		if game.duel.result == &"win":
			var settle := smoothstep(12.,78.,_finish_age)
			center = center.lerp(Match.flat(p)+Vector3.UP*1.54,settle)
			camera.size = lerpf(camera.size,5.8,settle)
	# Lift the view with the pursuit, keeping the same yaw and screen axes.
	# Keep the horizon still from the last pass through the inversion.
	# The pitch eases back only after both bodies have touched down.
	var pursuit := close and (game.action in Match.Assassin.KICKS or game.action==&"grab")
	if game.mage and close:
		pursuit=game.action in [&"ascend",&"pursue",&"sky_chase",&"sky_arc",&"sky_spin",&"sky_sting",&"meteor"] or game.mage.victim(game.targets[0]).wind_until>game._step
	var turning := game.action==&"slam" and game.frame<=Lotus.IMPACT
	if not turning:
		_air_focus = move_toward(_air_focus,1. if pursuit else 0.,.075 if pursuit else .052)
	var pitch := lerpf(4.,2.64,smoothstep(0.,1.,_air_focus)) if close else 7.8
	if game.mage and close:pitch=lerpf(pitch,4.5,_high_arc)
	camera.position=center+Vector3(2.6,pitch+6.6*_overlap,8.5)
	camera.look_at(center)
	impact_camera.apply(game,_finish_age)
