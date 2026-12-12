extends PanelContainer
## Read-only overlay for the arena, gameplay samples and graph playtests.
## Never captures the pointer or submits a combat intent.
const World = preload("res://addons/combat_designer/world.gd")
const PER_PAGE := 4
const TEXT := Color("#f0eee3")
const MUTED := Color("#b0c0bd")
const ACCENT := Color("#78ddd4")
const RECENT := Color("#ffce86")
const REASONS := {
	"land": "落地", "enter": "进入", "exit": "退出", "event": "事件",
	"hit": "命中", "interrupted": "打断", "commit": "转移"
}
var actor_id: StringName = &"player"
var changed_only := false
var page := 0
var title: Label
var subtitle: Label
var footer: Label
var rows: Array[Dictionary] = []


func _label(parent: Control, size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label


func setup(style: StyleBoxFlat) -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", style)
	anchor_left = 1
	anchor_right = 1
	offset_left = -334
	offset_right = -22
	offset_top = 120
	offset_bottom = 120
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 5)
	add_child(stack)
	title = _label(stack, 16, ACCENT)
	subtitle = _label(stack, 13, MUTED)
	for i in PER_PAGE:
		var item := VBoxContainer.new()
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_theme_constant_override("separation", 1)
		stack.add_child(item)
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(line)
		var caption := _label(line, 15, TEXT)
		var value := _label(line, 15, ACCENT)
		value.custom_minimum_size.x = 80
		value.size_flags_horizontal = Control.SIZE_SHRINK_END
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		rows.append({"item":item, "caption":caption, "value":value, "source":_label(item, 12, MUTED)})
	footer = _label(stack, 12, MUTED)


func handle_key(code: Key) -> bool:
	if code == KEY_M:
		visible = not visible
		return true
	if not visible: return false
	match code:
		KEY_N:
			actor_id = &"rival" if actor_id == &"player" else &"player"
			page = 0
		KEY_H:
			changed_only = not changed_only
			page = 0
		KEY_PAGEUP: page -= 1
		KEY_PAGEDOWN: page += 1
		_: return false
	return true


func _display(graph: CDBehaviorGraph, id: StringName) -> String:
	var node := graph.node_for(id) if graph != null else null
	return node.display_name if node != null and not node.display_name.is_empty() else str(id)


func _value(value: Variant) -> String:
	if value is bool: return "是" if value else "否"
	return str(value)


func refresh(world: World, states: Dictionary, config: CDCharacterConfig) -> void:
	if not visible: return
	var graph := config.graph if config != null else null
	var values: Dictionary = states.get(actor_id, {}).get("variables", {})
	var history := world.variable_history(actor_id)
	var shown: Array[Resource] = []
	if graph != null:
		for definition: Resource in graph.variables:
			var id: StringName = definition.variable_id
			var edit: Dictionary = history.get(id, {})
			if values.has(id) and (not changed_only or (edit.get("before") != null and edit.before != edit.after)):
				shown.append(definition)
	var pages := maxi(1, ceili(float(shown.size()) / PER_PAGE))
	page = clampi(page, 0, pages - 1)
	title.text = "变量  ·  %s  ·  世界步 %d" % ["练习者" if actor_id == &"player" else "陪练", world.world_step]
	subtitle.text = "%s    %s%s" % [_display(graph, world.node_for(actor_id)),
			"仅看变化" if changed_only else "全部", "    %d / %d" % [page + 1, pages] if pages > 1 else ""]
	if shown.is_empty(): subtitle.text += "    暂无变量" if values.is_empty() else "    暂无变化"
	for i in PER_PAGE:
		var row := rows[i]
		var index := page * PER_PAGE + i
		row.item.visible = index < shown.size()
		if index >= shown.size(): continue
		var definition := shown[index]
		var key: StringName = definition.variable_id
		row.caption.text = definition.display_name if not definition.display_name.is_empty() else str(key)
		row.value.text = _value(values[key])
		var change: Dictionary = history.get(key, {})
		var recent := false
		if change.get("before") == null:
			row.source.text = "初始值"
		else:
			recent = world.world_step - int(change.world_step) < 18
			var reason: String = REASONS.get(String(change.reason), String(change.reason))
			row.source.text = "步 %d    %s → %s    %s %s" % [change.world_step, _value(change.before),
					_value(change.after), reason, _display(graph, StringName(change.source))]
		row.value.add_theme_color_override("font_color", RECENT if recent else ACCENT)
	footer.text = "N 切换角色    H 筛选    M 关闭" + ("    PgUp/Dn 翻页" if pages > 1 else "")
	# A character switch or the change filter can reduce the number of rows.
	size.y = get_combined_minimum_size().y
