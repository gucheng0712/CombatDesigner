extends "res://samples/phase5/air/air_lab.gd"

const FreeFighter = preload("fighter.tres")
const StepGate = preload("air_step.gd")
const Impacts = preload("air_impacts.gd")
const TITLES := {&"launcher":"挑空", &"pursuit":"追击", &"air_first":"横斩", &"air_second":"斜掠",
		&"air_delay":"停顿突刺", &"air_third":"回锋", &"enemy_step":"踏空", &"dive_start":"蓄势", &"air_slam":"落星"}
const FOLLOW := {&"first":"左键  横斩", &"second":"左键  斜掠", &"delay":"左键  停顿突刺",
		&"third":"左键  回锋", &"reprise":"左键  重新接横斩"}
var step_gate := StepGate.new()
var _fx := Impacts.new()
var _last_step := -1
var _previous: StringName
var _hits := 0
var _last_hit := -100
var _count: Label
var _path: Label
var _chain := PackedStringArray()
var _practice := false
var _hold_tick := false
var _tempo: Control
var _startup := ColorRect.new()
var _quick := ColorRect.new()
var _delayed := ColorRect.new()
var _cursor := ColorRect.new()

func _init() -> void:
	super()
	fighter_config = FreeFighter
	step_gate.lock_for_actor = _lock_for_actor
	world.register_extension(&"air_step", step_gate)

func _ready() -> void:
	super._ready()
	if not is_instance_valid(hud) or not hud.is_inside_tree(): return
	add_child(_fx)
	_count = _caption(117, 34, Color("#ffce86"))
	_path = _caption(166, 15, Color("#ebfffd"))
	hud.feedback.offset_left = -340
	hud.feedback.offset_right = 340
	_tempo = Control.new()
	hud.feedback.get_parent().add_child(_tempo)
	_tempo.anchor_left = 0.5
	_tempo.position = Vector2(hud.feedback.get_parent().size.x * 0.5 - 119, 106)
	_tempo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for rect: ColorRect in [_startup, _quick, _delayed, _cursor]:
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tempo.add_child(rect)
	_startup.color = Color("#182127cc")
	_startup.size = Vector2(238, 5)
	_quick.color = Color("#76dacd")
	_delayed.color = Color("#ffc274")
	_cursor.color = Color.WHITE
	_tempo.hide()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_T and event.pressed and not event.echo:
		_practice = not _practice
		_hold_tick = false
		get_viewport().set_input_as_handled()
		return
	super._input(event)

func _physics_process(delta: float) -> void:
	# Leave the physical timestep, gravity and input timestamps intact. Input
	# edges collected during a held tick reach the next simulated world step.
	if _practice and not world.paused and not single:
		_hold_tick = not _hold_tick
		if _hold_tick: return
	super._physics_process(delta)

func _show_tempo(node: StringName, frame: int) -> void:
	_tempo.hide()
	if node != &"air_first": return
	var move := world.definition_for_node(&"player", node)
	var early := move.find_window(&"second_window")
	var late := move.find_window(&"delay_window")
	if early == null or late == null or frame >= late.end_frame or late.end_frame <= 0: return
	var unit := 238.0 / late.end_frame
	_quick.position.x = early.start_frame * unit
	_quick.size = Vector2((early.end_frame - early.start_frame) * unit - 1.0, 5)
	_delayed.position.x = late.start_frame * unit
	_delayed.size = Vector2((late.end_frame - late.start_frame) * unit, 5)
	_cursor.position = Vector2(frame * unit, -4)
	_cursor.size = Vector2(3, 13)
	_tempo.show()

func _caption(top: int, size: int, color: Color) -> Label:
	var caption := Label.new()
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.position = Vector2(29, top)
	caption.add_theme_color_override("font_color", color)
	caption.add_theme_color_override("font_outline_color", Color("#102027da"))
	caption.add_theme_constant_override("outline_size", 6 if size > 20 else 4)
	caption.add_theme_font_size_override("font_size", size)
	hud.add_child(caption)
	return caption

func _restart() -> void:
	super._restart()
	if world.variable_value(&"player", &"air_steps_left") == null: step_gate.reset()
	_previous = &""
	_last_step = -1
	_clear_chain()
	_fx.clear_all()

func _clear_chain() -> void:
	_hits = 0
	_last_hit = -100
	_chain.clear()

func _present_step(node: StringName) -> void:
	if world.world_step == _last_step: return
	_last_step = world.world_step
	_fx.advance()
	var a := space.bodies[&"player"].global_position
	var b := space.bodies[&"rival"].global_position
	var axis := (b-a).normalized()
	if node != _previous:
		if node == &"launcher": _clear_chain()
		if node == &"enemy_step":
			_chain.append("踏")
			_fx.burst(a + Vector3.UP * 0.06, axis, &"enemy_step")
		if node == &"air_land" and _previous == &"air_slam":
			_fx.burst(a + Vector3.UP * 0.04, axis, &"slam_land")
	for event: Dictionary in world._events:
		if event.kind == "hit" and event.actor == &"rival" and event.source == &"player":
			_hits += 1
			_last_hit = world.world_step
			_chain.append(TITLES.get(event.behavior, TITLES.get(_previous, "命中")))
			_fx.burst(b + Vector3.UP * 0.97 - axis * 0.31, axis, event.id)
	if node in [&"hurt", &"dead"] or world.world_step - _last_hit > 85:
		_clear_chain()
	_previous = node
	_count.text = "%02d  连击" % _hits if _hits > 0 else ""
	_path.text = "  /  ".join(_chain.slice(maxi(0, _chain.size()-5))) if _hits > 0 else ""

func _options(node: StringName, state: Dictionary) -> String:
	var choices := PackedStringArray()
	var current := fighter_config.graph.node_for(node)
	for rule: CDBehaviorTransition in current.rules:
		var interval := current.definition.find_window(rule.window_id)
		if interval == null or state.frame < interval.start_frame or state.frame >= interval.end_frame:
			continue
		if not world.variable_check(&"player", rule): continue
		if FOLLOW.has(rule.rule_id):
			choices.append(FOLLOW[rule.rule_id])
		elif rule.rule_id == &"step" and state.stamina >= rule.cost:
			for condition: CDExtensionRef in rule.extensions:
				if condition.type_id != &"air_step": continue
				var contact := step_gate.evaluate(world.condition_snapshot(&"player"), condition.parameters)
				if contact.passed:
					var left: Variant = world.variable_value(&"player", &"air_steps_left")
					if left == null and _uses_legacy_steps(): left = step_gate.remaining(&"player")
					choices.append("空格  踩敌 ×%d" % left if left != null else "空格  踩敌")
				break
		elif rule.intent == &"air_jump":
			choices.append("空格  二段跳")
		elif rule.rule_id == &"plunge":
			choices.append("E  下砸")
	return "     ·     ".join(choices)

func _uses_legacy_steps() -> bool:
	var step := fighter_config.graph.node_for(&"enemy_step")
	if step == null: return false
	for track: CDBehaviorTrack in step.definition.tracks:
		if track.extension != null and track.extension.type_id == &"air_step" \
				and track.extension.parameters.get("operation") == "spend_step":
			return true
	return false

func _draw_hud(states: Dictionary) -> void:
	super._draw_hud(states)
	var node := world.node_for(&"player")
	_present_step(node)
	_show_tempo(node, states[&"player"].frame)
	hud.arena_label.text = ("自由空战  ·  半速" if _practice else "自由空战") + "    /    " + MODES[preset]
	if hud.page_open:
		hud.controls.text = "左键挑空 → E 追击 → 左键连斩    青色接斜掠，橙色接突刺    Q 手动锁定    空格 起跳 / 二段跳"
		hud.assists.text = "空格 踩敌续招    E 下砸    Shift 中止    T 半速    R 重置    Tab 陪练    C 机位    F4 演武庭    F6 暂停    F7 单步"
	if TITLES.has(node): hud.play.state.text = TITLES[node]
	if node == &"idle":
		hud.feedback.text = "左键  挑空" if devices.locked else "左键  挑空  ·  命中后可直接按 E"
	elif node in [&"jump", &"double_jump", &"fall"]:
		hud.feedback.text = _jump_hint("左键 横斩")
	elif node != &"launcher" and TITLES.has(node):
		var options := _options(node, states[&"player"])
		hud.feedback.text = options if not options.is_empty() else TITLES[node]
