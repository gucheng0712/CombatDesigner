@tool
extends Control
## One integer boundary per column. The resource changes only on mouse release.
const Def = preload("../behavior_def.gd")
const Track = preload("../behavior_track.gd")
const GUTTER := 145.0
const HEADER := 29.0
const ROW := 27.0
const COLORS := {&"attack":Color("#dd916a"), &"event":Color("#d7bd78"),
	&"window":Color("#72bab1"), &"effect":Color("#9c9ed1")}
signal seek(frame:int)
signal select_track(index:int)
signal interval_changed(index:int, start:int, end:int)

var definition: Def
var cursor := 0
var selected := -1
var drag_mode := ""
var origin_frame := 0
var start := 0
var end := 0
var drag_start := 0
var drag_end := 0

func _ready() -> void:
	focus_mode = FOCUS_ALL
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_default_cursor_shape = CURSOR_CROSS

func set_data(value:Def, selection:int, frame:int) -> void:
	if definition != value:
		drag_mode = ""
	definition = value
	selected = selection
	cursor = frame
	custom_minimum_size = Vector2(380, HEADER + ROW * (1 if value == null else maxi(value.tracks.size(),1)) + 4)
	queue_redraw()

func boundary_x(frame:int) -> float:
	return GUTTER + (size.x-GUTTER-10.0)*frame/maxi(1,definition.frame_count)

func at_frame(x:float) -> int:
	return roundi((x-GUTTER)*maxi(1,definition.frame_count)/maxf(1.0,size.x-GUTTER-10.0))

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("#1f262a"))
	if definition == null: return
	var length := maxi(1,definition.frame_count)
	var font := get_theme_default_font()
	var skip := maxi(1,ceili(32.0/(boundary_x(1)-boundary_x(0))))
	if skip > 2: skip = 5*ceili(float(skip)/5.0)
	for frame:int in range(0,length+1,skip):
		var x := boundary_x(frame)
		draw_line(Vector2(x,HEADER-5),Vector2(x,size.y),Color("#394548"))
		draw_string(font,Vector2(x-4,18),str(frame),HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("#b1c0be"))
	for i:int in definition.tracks.size():
		var track := definition.tracks[i] as Track
		if track == null: continue
		var y := HEADER+i*ROW
		if i == selected: draw_rect(Rect2(0,y,size.x,ROW),Color("#a3d9d815"))
		var title := track.resource_name if not track.resource_name.is_empty() else String(track.track_id)
		draw_string(font,Vector2(7,y+18),title,HORIZONTAL_ALIGNMENT_LEFT,int(GUTTER-15),13,Color("#e4eae9"))
		var first := drag_start if i == selected and drag_mode in ["left","right","body"] else track.start_frame
		var last := drag_end if i == selected and drag_mode in ["left","right","body"] else track.end_frame
		var box := Rect2(boundary_x(first),y+5,maxf(3,boundary_x(last)-boundary_x(first)),ROW-10)
		draw_rect(box,COLORS.get(track.kind,Color.GRAY))
		if i == selected: draw_rect(box,Color("#fbffe8"),false,1.5)
	var line := boundary_x(cursor)
	draw_line(Vector2(line,2),Vector2(line,size.y),Color("#efddb2"),2)

func _gui_input(event:InputEvent) -> void:
	if definition == null: return
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			drag_mode = ""
			queue_redraw()
			accept_event()
		elif event.keycode == KEY_LEFT or event.keycode == KEY_RIGHT:
			seek.emit(clampi(cursor + (-1 if event.keycode == KEY_LEFT else 1),0,definition.frame_count-1))
			accept_event()
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			grab_focus()
			var i := floori((event.position.y-HEADER)/ROW)
			origin_frame = at_frame(event.position.x)
			if i >= 0 and i < definition.tracks.size():
				select_track.emit(i)
				var track := definition.tracks[i] as Track
				if track == null: return
				start = track.start_frame
				end = track.end_frame
				drag_start = start
				drag_end = end
				var x:float = event.position.x
				if x < GUTTER: return
				if track.kind != &"event" and absf(x-boundary_x(start)) <= 5.0: drag_mode = "left"
				elif track.kind != &"event" and absf(x-boundary_x(end)) <= 5.0: drag_mode = "right"
				elif x >= boundary_x(start) and x <= boundary_x(end): drag_mode = "body"
				else: drag_mode = "seek"
			else: drag_mode = "seek"
			if drag_mode == "seek": seek.emit(clampi(origin_frame,0,definition.frame_count-1))
		else:
			var changed := drag_mode in ["left","right","body"] and (drag_start != start or drag_end != end)
			drag_mode = ""
			if changed: interval_changed.emit(selected,drag_start,drag_end)
		queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and not drag_mode.is_empty():
		var frame := at_frame(event.position.x)
		match drag_mode:
			"left": drag_start = clampi(start+frame-origin_frame,0,end-1)
			"right": drag_end = clampi(end+frame-origin_frame,start+1,definition.frame_count)
			"body":
				drag_start = clampi(start+frame-origin_frame,0,definition.frame_count-(end-start))
				drag_end = drag_start+end-start
			"seek": seek.emit(clampi(frame,0,definition.frame_count-1))
		queue_redraw()
		accept_event()

func _notification(what:int) -> void:
	if what == NOTIFICATION_FOCUS_EXIT and not drag_mode.is_empty():
		drag_mode = ""
		queue_redraw()
