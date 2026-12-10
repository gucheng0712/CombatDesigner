extends Control

const World = preload("res://addons/combat_designer/world.gd")
const Config = preload("res://addons/combat_designer/character_config.gd")
const Courier: Config = preload("res://actions/courier.tres")
const Beacon: Config = preload("res://actions/beacon.tres")
const TRACE_PATH := "user://combat_designer_graph_trace.json"
var active_config: Config = Courier
var world := World.new()
var instances: Dictionary = {}
var inputs: Array[Dictionary] = []
var horizontal: int = 0
var held: Dictionary = {}
var hit_pending: bool = false
var status: String = ""
var inspect_mode: bool = false

func _ready() -> void:
	world.trace_capacity = 4096
	var registry: Dictionary = ProjectSettings.get_setting("combat_designer/authoring/extensions", {})
	for type_id: String in registry:
		if ResourceLoader.exists(registry[type_id]):
			var script := load(registry[type_id]) as Script
			if script != null and script.can_instantiate():
				instances[type_id] = script.new()
				world.register_extension(StringName(type_id), instances[type_id])
	var request_path := "user://combat_designer_timeline_request.json"
	if FileAccess.file_exists(request_path):
		var request: Variant = JSON.parse_string(FileAccess.get_file_as_string(request_path))
		if request is Dictionary and request.get("project_path") == ProjectSettings.globalize_path("res://"):
			var path := str(request.get("graph_path", ""))
			if path.begins_with("res://") and FileAccess.file_exists(path):
				active_config = Courier.duplicate()
				active_config.graph = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var problems := active_config.validation_errors(instances)
	if not problems.is_empty():
		status = "\n".join(problems)
		set_physics_process(false)
		return
	world.add_graph_actor(&"courier", active_config)
	world.add_graph_actor(&"beacon", Beacon)
	reset_yard()

func reset_yard() -> void:
	world.reset()
	inputs.clear()
	hit_pending = false
	horizontal = 0
	held.clear()
	world.step([], [], {&"beacon": Vector3(2, 0, 0)})
	status = "使用空格扫描，然后按 Enter 发送"

func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	var code := key.keycode
	if code not in [KEY_LEFT, KEY_RIGHT, KEY_SPACE, KEY_ENTER, KEY_H, KEY_R, KEY_T, KEY_P, KEY_PERIOD]:
		return
	if key.pressed == bool(held.get(code, false)):
		return
	held[code] = key.pressed
	horizontal = int(bool(held.get(KEY_RIGHT, false))) - int(bool(held.get(KEY_LEFT, false)))
	if code == KEY_SPACE or code == KEY_ENTER:
		inputs.append({"actor": &"courier", "intent": &"signal" if code == KEY_SPACE else &"confirm",
				"pressed": key.pressed, "device": &"keyboard"})
	if not key.pressed:
		return
	match code:
		KEY_H:
			hit_pending = true
		KEY_T:
			save_trace()
		KEY_R:
			reset_yard()
		KEY_P:
			inspect_mode = not inspect_mode
		KEY_PERIOD:
			if inspect_mode:
				advance()
	queue_redraw()

func _physics_process(_delta: float) -> void:
	if not inspect_mode:
		advance()

func advance() -> Dictionary:
	var contacts: Array = []
	if hit_pending:
		contacts.append({"source": &"beacon", "target": &"courier", "segment": &"pulse",
				"interrupt": true, "damage": 18})
	hit_pending = false
	var result := world.step(inputs, contacts, {&"courier": Vector3(horizontal * 0.075, 0.0, 0.0)})
	inputs.clear()
	for item: Dictionary in result.get("events", []):
		if item.actor == &"courier" and item.kind in ["transition", "request_rejected", "hit"]:
			status = "%s / %s / %s" % [item.kind, item.id, item.get("reason", "")]
	queue_redraw()
	return result

func save_trace() -> bool:
	var file := FileAccess.open(TRACE_PATH, FileAccess.WRITE)
	if file == null:
		status = "记录写入失败"
		return false
	var report := world.trace_report()
	report["graph_path"] = active_config.graph.resource_path
	report["project_path"] = ProjectSettings.globalize_path("res://")
	report["revision"] = active_config.graph.revision()
	file.store_string(JSON.stringify(report, "\t"))
	file.close()
	status = "已保存本次裁决记录 · 在行为图中选择「最近试招」"
	return true

func _draw() -> void:
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(42, 55), "中继站   /   Relay Yard", HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color("#e8faf1"))
	if world.node_for(&"courier").is_empty():
		draw_multiline_string(font, Vector2(42, 112), status)
		return
	var state: Dictionary = world.snapshot().actors.courier
	var distance := absf(2.0 - float(state.position[0]))
	draw_string(font, Vector2(44, 97), "%s    帧 %02d    生命 %d    距离 %.2f m" % [world.node_for(&"courier"), state.frame, state.health, distance], HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
	var left: float = clampf(310.0 + float(state.position[0]) * 72.0, 35.0, 790.0)
	draw_line(Vector2(42,267), Vector2(778,267), Color("#52727b"), 2, true)
	var avatar := Vector2(left, 240)
	draw_circle(avatar, 19, Color("#6adbb4"))
	if not instances.relay_marker.active.is_empty():
		draw_arc(avatar, 30, 0.0, TAU, 48, Color("#d4e977"), 3, true)
	draw_rect(Rect2(441,213,28,54), Color("#f3b369"))
	draw_arc(Vector2(455,213), 21, PI, TAU, 40, Color("#f3b369"), 2, true)
	draw_string(font, Vector2(42,322), status)
	draw_string(font, Vector2(42,369), "← → 移动     空格  扫描     Enter  发送     H  受击     R  重置")
	draw_string(font, Vector2(42,401), "P  暂停 / 继续     .  单步     T  保存裁决记录")
	if inspect_mode:
		draw_string(font, Vector2(650,55), "暂停", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color("#f3b369"))
