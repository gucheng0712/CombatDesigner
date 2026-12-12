extends "res://samples/phase2/arena.gd"

const AirFighter = preload("fighter.tres")
const Chase = preload("air_chase_target.gd")
const MIXED_SCENE := "res://samples/phase5/mixed/air_lab.tscn"
@export var mixed_fighter: CDCharacterConfig
var _chase := Chase.new()
const AIR_NAMES := {&"launcher":"挑空斩", &"pursuit":"追击起跳", &"air_first":"空中一刀", &"air_second":"空中二刀"}

func _init() -> void:
	fighter_config = AirFighter
	_chase.lock_for_actor = _lock_for_actor
	world.register_extension(&"air_chase_target", _chase)
	world.trace_capacity = 4096

func _ready() -> void:
	if mixed_fighter != null:
		fighter_config = mixed_fighter
	super._ready()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F9:
		get_tree().change_scene_to_file.call_deferred("res://samples/phase5/motion/motion_lab.tscn")
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F5:
		get_tree().change_scene_to_file.call_deferred("res://samples/phase5/air/air_lab.tscn" if mixed_fighter != null else MIXED_SCENE)
		get_viewport().set_input_as_handled()
		return
	super._input(event)

func _commands(commands: Array) -> bool:
	if &"capture" in commands and recorder.active:
		var trace := world.trace_report()
		trace.merge({"schema":1, "revision":trace.revision_by_actor.get(&"player", ""), "graph_path":fighter_config.graph.resource_path,
				"project_path":ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/")})
		_write("user://combat_designer_graph_trace.json", trace)
		_write(recorder.output_dir.path_join("graph-trace.json"), trace)
	return super._commands(commands)

func _is_air_lab() -> bool:
	return true

func _config_for(id: StringName) -> CDCharacterConfig:
	return fighter_config if id == &"player" else FIGHTER_CONFIG

func _lock_for_actor(id: StringName) -> StringName:
	return &"rival" if id == &"player" and devices.locked else &""

func _chase_hint(frame: int) -> String:
	var launcher := fighter_config.graph.node_for(&"launcher")
	for rule: CDBehaviorTransition in launcher.rules:
		if rule.rule_id != &"chase": continue
		var window := launcher.definition.find_window(rule.window_id)
		if window != null and (frame < window.start_frame or frame >= window.end_frame):
			return ""
		if not world.variable_check(&"player", rule): return ""
		var context := world.condition_snapshot(&"player")
		for condition: CDExtensionRef in rule.extensions:
			if condition.type_id != &"air_chase_target": continue
			var result := _chase.evaluate(context, condition.parameters)
			var segment: StringName = result.segment
			var outcome: String = context.segment_results.get(segment, {}).get("outcome", "")
			if outcome == "block" and not context.normal_hit_targets.has(segment):
				return "挑空被格挡，无法追击"
			if not context.normal_hit_targets.has(segment):
				return "挑空未命中" if context.finished_segments.has(segment) else ""
			match result.reason:
				"target_invalid": return "目标已失效"
				"different_target": return "锁定目标未被挑空"
				"target_grounded": return "目标已落地"
			if not result.passed: return ""
			if not rule.required_hit.is_empty() and not context.normal_hit_targets.has(rule.required_hit): return ""
			if context.cooldowns.has(rule.rule_id): return "追击冷却中"
			if not world.values.can_pay(&"player", world.values.stamina(&"player"), rule.cost): return "精力不足"
			return "E 追击" if result.manual_lock else "E 追击 · 软锁定"
	return ""

func _jump_hint(label: String) -> String:
	var options := PackedStringArray()
	if _air_rule(&"attack", true): options.append(label)
	if has_air_jump(): options.append("空格 二段跳")
	return "    ·    ".join(options)

func _draw_hud(states: Dictionary) -> void:
	super._draw_hud(states)
	var state: Dictionary = states[&"player"]
	var node := world.node_for(&"player")
	hud.arena_label.text = ("混合空战    F5 标准配置" if fighter_config.pose_rig != null else "空战试验场    F5 混合配置") + "    /    " + MODES[preset]
	hud.play.state.text = AIR_NAMES.get(node, hud.play.state.text)
	if hud.page_open:
		hud.controls.text = "左键 挑空 → E 追击命中目标 → 左键 空一 → 左键 空二    Q 手动锁定    空格 起跳 / 二段跳"
		hud.assists.text = "WASD 移动    Shift 闪避    R 复位    Tab 陪练    C 机位    F3 判定    F4 演武庭    F5 混合配置    F6 暂停    F7 单步    F9 位移对照"
	if node == &"launcher":
		var hint := _chase_hint(state.frame)
		if not hint.is_empty(): hud.feedback.text = hint
		return
	if node in [&"jump", &"double_jump", &"fall"]:
		hud.feedback.text = _jump_hint("左键 空中一刀")
		return
	var bindings := {&"pursuit":[&"first_window", "左键 空中一刀"], &"air_first":[&"second_window", "左键 空中二刀"]}
	if bindings.has(node):
		var instruction: Array = bindings[node]
		var action := world.definition_for_node(&"player", node)
		var window := action.find_window(instruction[0])
		if window != null and state.frame >= window.start_frame and state.frame < window.end_frame:
			for rule: CDBehaviorTransition in fighter_config.graph.node_for(node).rules:
				if rule.window_id == instruction[0] and rule.intent == &"attack" and world.variable_check(&"player", rule):
					hud.feedback.text = str(instruction[1])
					break
