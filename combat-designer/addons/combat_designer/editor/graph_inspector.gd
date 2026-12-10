@tool
extends VBoxContainer

const I18n = preload("timeline_i18n.gd")
const Rule = preload("../behavior_transition.gd")
const NodeDef = preload("../behavior_node.gd")
const Def = preload("../behavior_def.gd")
const Extension = preload("../extension_ref.gd")

signal applied
signal timeline_requested
signal definition_requested

const NODE_FIELDS := [
	["node_id","Stable node ID","稳定节点标识"], ["display_name","Display name","显示名"],
	["definition","Behavior resource","行为资源"], ["end_target","Natural end","自然结束去向"],
	["landing_target","Landing","落地去向"], ["blocked_globals","Blocked global IDs","屏蔽全局标识"]
]
const RULE_FIELDS := [
	["rule_id","Stable rule ID","稳定规则标识"], ["target","Target node","目标节点"],
	["window_id","Window","窗口"], ["intent","Input intent","操作意图"],
	["required_hit","Required normal hit","正常命中攻击段"], ["priority","Priority","优先级"],
	["order","Tie-break order","显式次序"], ["cost","Stamina cost","精力费用"],
	["cooldown_steps","Cooldown steps","冷却步数"], ["consume_same_batch","Consume input batch","消费同批输入"],
	["on_release","Trigger on release","松开触发"], ["pair_with_entry","Pair with entry press","匹配进入时的按下"],
	["required_direction","Direction filter","方向条件"], ["direction_at_decision","Sample at decision","裁决时取方向"],
	["footing","Footing  0 / 1 / 2","地面条件  任意0／地面1／空中2"],
	["chord_intent","Chord intent","组合意图"], ["chord_steps","Chord interval","组合步差"],
	["wait_steps","Wait for chord","组合等待步数"], ["overrides_global","Named global override","覆盖的全局规则"],
	["replace_global","Fully replace","完全替换"], ["extensions","Extension conditions (JSON)","扩展条件（JSON）"]
]

var fields: Dictionary = {}
var active: Resource
var form_error := ""


static func t(en: String, zh: String) -> String:
	return zh if I18n.is_zh() else en


static func button(parent: Control, title: String, action: Callable, key: String = "") -> Button:
	var value := Button.new()
	value.text = title
	if not key.is_empty():
		value.name = key
	value.pressed.connect(action)
	parent.add_child(value)
	return value


func present(resource: Resource, node_ids: Array, source: NodeDef) -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	active = resource
	fields.clear()
	if resource == null:
		return
	var actions := HBoxContainer.new()
	add_child(actions)
	button(actions, t("Apply", "应用"), func() -> void: applied.emit(), "Apply")
	button(actions, t("Timeline", "定位时间轴"), func() -> void: timeline_requested.emit(), "Timeline")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(grid)
	for spec: Array in RULE_FIELDS if resource is Rule else NODE_FIELDS:
		var key := str(spec[0])
		var label := Label.new()
		label.text = t(spec[1], spec[2])
		grid.add_child(label)
		var value: Variant = resource.get(key)
		var control: Control
		if key == "extensions":
			var refs: Array = []
			for ref: Extension in value:
				refs.append({"type_id":str(ref.type_id), "parameters":ref.parameters})
			var edit := TextEdit.new()
			edit.text = JSON.stringify(refs)
			edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			edit.custom_minimum_size = Vector2(140, 65)
			control = edit
		elif key == "definition":
			var picker := button(grid, value.resource_path.get_file() if value != null else t("Choose…","选择…"), func() -> void: definition_requested.emit())
			picker.tooltip_text = value.resource_path if value != null else ""
			fields[key] = picker
			continue
		elif key in ["target","end_target","landing_target","required_hit","window_id"]:
			var choices := OptionButton.new()
			choices.fit_to_longest_item = false
			var ids := [""]
			if key in ["target","end_target","landing_target"]:
				ids.append_array(node_ids)
			elif source != null and source.definition != null:
				for track: Resource in source.definition.tracks:
					if str(track.kind) == ("window" if key == "window_id" else "attack"):
						ids.append(str(track.track_id))
			elif key in ["required_hit","window_id"]:
				# Global edges may refer to a track common to more than one source.
				var typed := LineEdit.new()
				typed.text = str(value)
				control = typed
			if control == null:
				if not ids.has(str(value)):
					ids.append(str(value))
				for id: String in ids:
					choices.add_item("—" if id.is_empty() else id)
					choices.set_item_metadata(choices.item_count - 1, id)
				choices.select(ids.find(str(value)))
				control = choices
			else:
				choices.free()
		elif value is bool:
			var flag := CheckBox.new()
			flag.button_pressed = value
			control = flag
		elif value is int:
			var num := SpinBox.new()
			num.min_value = -100000 if key in ["order","priority"] else 0
			num.max_value = 2 if key == "footing" else 100000
			num.value = value
			control = num
		else:
			var entry := LineEdit.new()
			entry.text = ", ".join(value) if key == "blocked_globals" else str(value)
			control = entry
		control.name = key
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(control)
		fields[key] = control


func write_into(target: Resource) -> bool:
	form_error = ""
	for key: String in fields:
		var c: Control = fields[key]
		if c is OptionButton:
			var opt := c as OptionButton
			target.set(key, StringName(opt.get_item_metadata(opt.selected)))
		elif c is SpinBox:
			target.set(key, int((c as SpinBox).value))
		elif c is CheckBox:
			target.set(key, (c as CheckBox).button_pressed)
		elif c is TextEdit:
			var parsed: Variant = JSON.parse_string((c as TextEdit).text)
			if not parsed is Array:
				form_error = t("Expected a JSON array of conditions", "扩展条件需要 JSON 数组")
				return false
			var refs: Array[Resource] = []
			for row: Variant in parsed:
				if not row is Dictionary or not row.get("parameters", {}) is Dictionary or str(row.get("type_id","")).is_empty():
					form_error = t("Each condition needs type_id and parameters", "每项需要 type_id 和 parameters")
					return false
				var ref := Extension.new()
				ref.type_id = StringName(row.type_id)
				ref.parameters = row.get("parameters", {})
				refs.append(ref)
			target.set(key, refs)
		elif c is LineEdit:
			var content := (c as LineEdit).text.strip_edges()
			if key == "blocked_globals":
				var ids: Array[StringName] = []
				for id: String in content.split(",", false):
					ids.append(StringName(id.strip_edges()))
				target.set(key, ids)
			else:
				target.set(key, content)
	return true
