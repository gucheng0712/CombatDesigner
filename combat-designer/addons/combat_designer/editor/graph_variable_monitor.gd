@tool
extends VBoxContainer
## Read-only variable state from an imported trace. Do not invent a change
## when the record starts after a write or the trace buffer was truncated.
const UI = preload("graph_inspector.gd")
const Form = preload("graph_variable_form.gd")

signal locate(record: Dictionary, timeline: bool)

var actor := OptionButton.new()
var step := OptionButton.new()
var changes := CheckBox.new()
var list := ItemList.new()
var empty := Label.new()
var _by_actor: Dictionary = {}
var _steps: Array[int] = []
var _previous: Button
var _next: Button


func _ready() -> void:
	var row := Form.line(self)
	actor.name = "MonitorActor"
	actor.tooltip_text = UI.t("Actor", "观察角色")
	actor.fit_to_longest_item = false
	actor.size_flags_horizontal = SIZE_EXPAND_FILL
	actor.item_selected.connect(func(_i: int) -> void: _pick_actor())
	row.add_child(actor)
	_previous = Form.button(row, "PreviousStep", "‹", _advance.bind(-1), UI.t("Previous recorded step", "上一记录步"))
	step.name = "MonitorStep"
	step.fit_to_longest_item = false
	step.size_flags_horizontal = SIZE_EXPAND_FILL
	step.item_selected.connect(func(_i: int) -> void: _refresh())
	row.add_child(step)
	_next = Form.button(row, "NextStep", "›", _advance.bind(1), UI.t("Next recorded step", "下一记录步"))
	changes.text = UI.t("Only changes in this step", "仅本步改动")
	changes.toggled.connect(func(_on: bool) -> void: _refresh())
	add_child(changes)
	empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(empty)
	list.name = "VariableHistory"
	list.size_flags_vertical = SIZE_EXPAND_FILL
	list.item_activated.connect(_locate)
	add_child(list)
	Form.caption(self, UI.t("Last sample per recorded step. Double-click to locate its last write.",
			"显示该步最后一条记录的值。双击变量定位最近一次修改。"))


func present(records: Array, selected: Dictionary) -> void:
	_by_actor.clear()
	actor.clear()
	for row: Dictionary in records:
		if row.get("variables", {}).is_empty(): continue
		var key := str(row.actor)
		if not _by_actor.has(key):
			_by_actor[key] = []
			actor.add_item(key)
		_by_actor[key].append(row)
	if not selected.is_empty():
		for i: int in actor.item_count:
			if actor.get_item_text(i) == str(selected.get("actor", "")): actor.select(i)
	_pick_actor(int(selected.get("world_step", -1)))


func _pick_actor(requested: int = -1) -> void:
	step.clear()
	_steps.clear()
	var active := -1
	if actor.selected >= 0:
		for record: Dictionary in _by_actor[actor.get_item_text(actor.selected)]:
			var tick := int(record.world_step)
			if _steps.is_empty() or _steps.back() != tick:
				if tick == requested: active = _steps.size()
				_steps.append(tick)
				step.add_item("W%d" % tick)
	if not _steps.is_empty(): step.select(active if active >= 0 else _steps.size() - 1)
	_refresh()


func _advance(delta: int) -> void:
	if _steps.is_empty(): return
	step.select(clampi(step.selected + delta, 0, _steps.size() - 1))
	_refresh()


func _refresh() -> void:
	list.clear()
	_previous.disabled = step.selected < 1
	_next.disabled = step.selected < 0 or step.selected >= _steps.size() - 1
	empty.visible = true
	empty.text = UI.t("No variable samples. Load a graph trace above.", "没有变量采样。请从上方载入实战记录。")
	if step.selected < 0: return
	var tick := _steps[step.selected]
	var last: Dictionary = {}
	var sample: Dictionary = {}
	for row: Dictionary in _by_actor[actor.get_item_text(actor.selected)]:
		if int(row.world_step) > tick: break
		sample = row
		if row.get("phase") == "variable": last[row.variable_id] = row
	var changed := 0
	for id: Variant in sample.variables:
		var write: Dictionary = last.get(id, {})
		var updated := int(write.get("world_step", -1)) == tick
		if updated: changed += 1
		if changes.button_pressed and not updated: continue
		var source := UI.t("No recorded write", "无已记录的修改")
		if not write.is_empty():
			source = "W%d · %s · %s" % [int(write.world_step), write.source, Form.trigger_label(write.reason)]
		var title := "%s = %s    ·    %s" % [id, sample.variables[id], source]
		var index := list.add_item(title)
		list.set_item_metadata(index, write)
		list.set_item_tooltip(index, title)
		if updated: list.set_item_custom_fg_color(index, get_theme_color("accent_color", "Editor"))
	empty.text = UI.t("W%d · %s · %d changed", "W%d · %s · %d 项修改") % [tick, sample.source, changed]


func _locate(index: int) -> void:
	var write: Dictionary = list.get_item_metadata(index)
	if not write.is_empty(): locate.emit(write, false)

