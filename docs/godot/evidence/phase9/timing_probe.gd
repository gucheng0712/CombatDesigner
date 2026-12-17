extends SceneTree
## 第九阶段规划实验。使用 1c440896 的迎击模式，只在内存中调整训练魔像。
## 从已导入的工程运行独立 headless 进程，脚本不会保存任何资源。

const Match = preload("res://samples/freestyle/flow_match.gd")
const START_STEP := 48


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var original := await _sample("A", 24, 7, true)
	var delayed := await _sample("B", 30, 7, false)
	var restored := await _sample("A_restored", 24, 7, true)
	var adjusted := await _sample("B_later_input", 30, 13, true)
	var ok := not original.is_empty() and not delayed.is_empty() and original != delayed
	ok = ok and original == restored and delayed == adjusted
	quit(0 if ok else 1)


func _sample(label: String, start: int, press: int, expect_parry: bool) -> String:
	# 先配置，再注册角色。最后一帧接触后，仍须给解冻时的响应留出一帧。
	var graph := Match.FOE.graph
	var attack := graph.node_for(&"cut1").definition
	attack.frame_count = 42
	for track: CDBehaviorTrack in attack.tracks:
		if track.kind == &"attack" or track.track_id == &"reversal":
			track.start_frame = start
			track.end_frame = start + (6 if track.kind == &"attack" else 7)
	var revision := graph.revision()
	var game := Match.new()
	root.add_child(game)
	game.reset(2)
	var foe := game.targets[0]
	await physics_frame

	var contacts := 0
	var first_attack := -1
	var first_guard := -1
	var contact_step := -1
	var state := ""
	for step in range(1, START_STEP + 41):
		if step == START_STEP + press:
			game.guard_held = true
			game.queue(&"guard")
		if step == START_STEP + 37:
			game.guard_held = false
		var result := game.advance(Vector3.ZERO, Vector3.ZERO)
		for event: Dictionary in result.events:
			if event.kind == "frame" and event.frame == 0:
				if event.actor == foe and event.id == &"cut1":
					first_attack = step
				if event.actor == Match.HERO and event.id == &"guard":
					first_guard = step
			if event.kind == "block" and event.actor == Match.HERO and event.source == foe:
				contacts += 1
				contact_step = step
				state = "%s/%s" % [game.action, game.frame]

	var stagger := game.world.node_for(foe) == &"stagger"
	var counter := game.counter_end > game.world.world_step
	var ok := (contacts == 1 and first_attack == START_STEP and first_guard == START_STEP + press
		and contact_step == START_STEP + start and state == ("guard/17" if expect_parry else "guard_hold/0")
		and stagger == expect_parry and counter == expect_parry and game.world.values.health(Match.HERO) == 100)
	print("%s graph=%s S=%d guard_start=%d contact=%d hero=%s stagger=%s counter=%s passed=%s" % [
		label, revision.left(10), first_attack, first_guard, contact_step, state, stagger, counter, ok])
	game.free()
	return revision if ok else ""
