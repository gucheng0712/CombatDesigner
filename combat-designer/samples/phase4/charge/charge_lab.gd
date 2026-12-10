extends Control
## Host input and a geometric readout; all charge decisions belong to the graph.
const World = preload("res://addons/combat_designer/world.gd")
const ActorConfig = preload("res://addons/combat_designer/character_config.gd")
const TRAINEE: ActorConfig = preload("trainee.tres")
const SPARRING: ActorConfig = preload("sparring.tres")
var world := World.new()
var queue: Array[Dictionary] = []
var held: bool = false
var last_result: String = "等待按下 F"

func _ready() -> void:
	world.trace_capacity = 4096
	world.add_graph_actor(&"trainee", TRAINEE)
	world.add_graph_actor(&"sparring", SPARRING)

func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.echo:
		return
	if key.keycode == KEY_F and key.pressed != held:
		held = key.pressed
		queue.append({"actor": &"trainee", "intent": &"charge", "pressed": held, "device": &"keyboard"})
	elif key.keycode == KEY_P and key.pressed:
		world.set_paused(not world.paused)
	elif key.keycode == KEY_PERIOD and key.pressed and world.paused:
		run_step()
	elif key.keycode == KEY_R and key.pressed:
		world.reset()
		held = false
		queue.clear()
		last_result = "已重置"
	queue_redraw()

func _physics_process(_delta: float) -> void:
	if not world.paused:
		run_step()

func run_step() -> void:
	var data := world.single_step(queue) if world.paused else world.step(queue)
	queue.clear()
	for row: Dictionary in data.get("events", []):
		if row.actor == &"trainee" and row.kind == "transition":
			last_result = "%s → %s    世界步 %s" % [row.id, row.target, data.step]
	queue_redraw()

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var actor: Dictionary = world.snapshot().actors.get(&"trainee", {})
	if actor.is_empty():
		return
	var node: StringName = world.node_for(&"trainee")
	var definition := TRAINEE.graph.node_for(&"charging").definition
	draw_rect(Rect2(Vector2.ZERO, size), Color("#111c26"))
	draw_string(font, Vector2(42,63), "三窗口蓄力", HORIZONTAL_ALIGNMENT_LEFT, -1, 32, Color("#f6f0df"))
	draw_string(font, Vector2(42,116), "%s   帧 %d   %s" % [node, actor.frame, "已暂停" if world.paused else "运行中"], HORIZONTAL_ALIGNMENT_LEFT, -1, 22)
	var width := minf(600.0, size.x - 84.0)
	var colors := [Color("#5981a0"),Color("#bfd273"),Color("#c79762")]
	var i := 0
	for track: Resource in definition.tracks:
		if track.kind != &"window":
			continue
		var x := 42.0 + width * float(track.start_frame) / definition.frame_count
		var length := width * float(track.end_frame - track.start_frame) / definition.frame_count
		draw_rect(Rect2(x,160,length-1,24), colors[i % colors.size()])
		draw_string(font,Vector2(x,211),str(track.start_frame))
		i += 1
	if node == &"charging":
		var pos := 42.0 + width * float(actor.frame) / definition.frame_count
		draw_line(Vector2(pos,150),Vector2(pos,189),Color.WHITE,3)
	draw_string(font, Vector2(42,260), last_result)
	draw_string(font, Vector2(42,315), "F 按住 / 松开     P 暂停 / 继续     . 单步     R 重置")
