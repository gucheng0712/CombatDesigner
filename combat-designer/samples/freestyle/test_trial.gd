extends "flow_trial.gd"
## Editor-only entry into the same courtyard. The packaged game never reads
## the editor's pending selection or overwrites the last combat trace.
const REQUEST := "user://combat_designer_timeline_request.json"
const BLADE_CONFIG := preload("iris.tres")
const MageReplay = preload("mage_replay.gd")
var _poses:=preload("res://addons/combat_designer/rule_trace.gd").new()
var _bones: Array[Node3D]=[]
var _selection: CDCharacterConfig
var _revision := ""
var _paused := false
var _step_once := false
var _opening: StringName
var _auto_guard := -1
var _auto_evade := false
var _second_guard := false
var _pause_after := 37
var _watch_opening := false
var _opening_started := false
const ENCOUNTERS := [Match.MIXED, Match.PAIR, Match.FIST, Match.BELL]
const ENEMY_IDS := {&"fist":&"fist_1", &"bell":&"bell_1", &"captain":&"captain", &"warden":&"warden"}
const BOSS_HP := [1000, 501, 500]
const CourtTape = preload("court_tape.gd")
var _tape: CourtTape
var _hp_index := 0
var _first_move: StringName
var _selected_move: StringName


func _ready() -> void:
	var problem := _resolve_selection()
	if not problem.is_empty():
		set_process_input(false)
		set_physics_process(false)
		# The parent adds these nodes to the tree only on a successful launch.
		camera.free()
		sounds.free()
		bell_view.free()
		var message := Label.new()
		message.text = problem
		add_child(message)
		push_error(problem)
		return
	super()
	hud.draw.connect(_encounter_hints)
	_title()


func _resolve_selection() -> String:
	var request: Dictionary = {}
	if FileAccess.file_exists(REQUEST):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(REQUEST))
		if data is Dictionary and str(data.get("project_path", "")).simplify_path().trim_suffix("/") == _root_path():
			request = data
	return _select_request(request)


func _select_request(request: Dictionary) -> String:
	_opening = &""
	_selected_move = &""
	var graph_path := str(request.get("graph_path", BLADE_CONFIG.graph.resource_path))
	var role_path := str(request.get("character_path", BLADE_CONFIG.resource_path))
	for path: String in [graph_path, role_path]:
		if not path.begins_with("res://") or not ResourceLoader.exists(path):
			return "找不到试招资源，请重新在编辑器中发起试招。\n" + path
	var role := load(role_path) as CDCharacterConfig
	var graph := load(graph_path) as CDBehaviorGraph
	if not role or not graph:
		return "所选资源缺少角色配置或连招图。"
	if role.graph != graph:
		return "所选连招图不属于该角色。"
	_selection = role.duplicate() as CDCharacterConfig
	_selection.graph = graph
	var errors := _selection.validation_errors()
	if not errors.is_empty():
		return "\n".join(errors)
	_revision = graph.revision()
	if str(request.get("revision", _revision)) != _revision:
		return "连招图已更改，请重新载入后试招。"
	var source := str(request.get("resource_path", ""))
	if not source.is_empty() and not graph.nodes.any(func(n: CDBehaviorNode) -> bool:
		return n.definition.resource_path == source):
		return "所选行为不在试招连招图中。\n" + source
	if graph.graph_id in [&"assassin",&"mage"]:
		_opening = &"ram"
	elif graph.graph_id in ENEMY_IDS:
		for node: CDBehaviorNode in graph.nodes:
			if node.definition.resource_path == source:
				_selected_move = node.node_id
		return Match.Encounter.problem(_selection)
	elif role == Match.ELITE:
		var problem := Match.Duel.problem(_selection)
		if not problem.is_empty():return problem
		_opening = &"ram"
		for id: StringName in Match.Duel.LOCK_LEAD:
			if graph.node_for(id).definition.resource_path == source:
				_opening = id
	return ""


func _components() -> void:
	super()
	hud.editor_test = true
	if _selection.graph.graph_id in ENEMY_IDS:
		# An enemy graph goes into its own slots. Iris remains playable.
		game.encounter_opening = ENEMY_IDS[_selection.graph.graph_id]
		game.encounter_configs[game.encounter_opening] = _selection
		if _selection.graph.graph_id == &"fist":game.encounter_configs[&"fist_2"] = _selection
		_first_move = _selected_move
	elif _selection.graph.graph_id in [&"assassin",&"mage"]:
		game.loadout = _selection
		game.trial_opening = _opening
	elif _opening.is_empty():
		game.loadout = _selection
	else:
		game.elite_config = _selection
		game.trial_opening = _opening


func _reset(mode: int, demo := false) -> void:
	if not game.world and not game.encounter_configs.is_empty():
		mode = {&"captain":Match.SQUAD, &"warden":Match.BOSS}.get(game.encounter_opening,Match.MIXED)
		demo = false
	if mode != Match.BOSS or demo:_hp_index = 0
	if demo and mode >= Match.MIXED:
		game.encounter_opening = &""
		_first_move = &""
	_watch_opening = false
	_opening_started = false
	# P needs the flurry used by the practice route. Do not replace G's
	# configured opener or leave the demonstration active on a reset.
	var opening := game.trial_opening
	if demo and game.loadout.graph.graph_id == &"assassin":
		game.trial_opening = &"flurry"
	if demo and game.loadout.graph.graph_id == &"mage":game.trial_opening = &""
	super(mode, demo)
	game.trial_opening = opening
	_tape = CourtTape.new() if game.encounter else null
	if game.encounter and not demo:
		if game.encounter_opening not in game.targets:
			game.encounter_opening = game.targets[0]
			game.encounter.opening = game.encounter_opening
		var moves := _openers()
		if _first_move not in moves:_first_move = moves[0]
		if mode == Match.BOSS and _hp_index == 2:_first_move = &"bell"
		if game.encounter_opening in [&"warden", &"captain"]:
			game.encounter.first_move = _first_move
		if mode == Match.BOSS and _hp_index > 0:
			game.world.values.commit(&"warden",0,BOSS_HP[_hp_index] - game.world.values.health(&"warden"))
			game.report = game.world.snapshot()
	game.world.trace_capacity = 32768 if game.duel or game.encounter else 8192
	_poses.clear()
	_bones.clear()
	if game.mage and game.duel:
		_poses.capacity=1500
		_bones=MageReplay.parts(_views[HERO].mage,_views[Match.Duel.ID].target)
	_auto_guard = -1
	_step_once = false


func _openers() -> Array:
	match game.encounter_opening:
		&"warden":return Match.Encounter.WARDEN_MOVES
		&"captain":return Match.Duel.LOCK_LEAD.keys()
		&"bell_1":return [&"bell"]
		_:return [&"punch"]


func _enemy_state(id: StringName) -> String:
	var cue: Dictionary = game.encounter.cues.get(id, {})
	if not cue.is_empty():
		var state := "锁定" if cue.locked else "蓄势"
		if cue.frame >= cue.first:state = "判定中"
		return "%s  f%d / %d" % [state, cue.frame, cue.first]
	var reason: StringName = game.encounter.decisions.get(id, {}).get("reason", &"")
	return Match.Encounter.REASONS.get(reason, "待命")


func _encounter_hints() -> void:
	if not game.encounter or route or not hud.tips or not game.outcome().is_empty():return
	var zoom := minf(hud.size.x / 1280., hud.size.y / 720.)
	if zoom <= 0.:return
	var x := hud.size.x * .5 / zoom
	var id := game.encounter_opening
	var stat := "暂停" if _paused else "试招"
	var setup := "[ ] 遭遇    N 先手 " + String(id)
	if game.drill == Match.SQUAD:setup = "N 先手 " + String(id)
	if game.drill == Match.BOSS:setup = "H 开局 %d HP" % BOSS_HP[_hp_index]
	if game.drill == Match.BOSS and _hp_index == 2:
		setup += "    二阶段悬钟"
	elif id in [&"warden", &"captain"]:
		var node: CDBehaviorNode = game.encounter.configs[id].graph.node_for(_first_move)
		setup += "    M " + (node.display_name if node else "自动")
	hud._txt("%s W%d    %s    G 复测    F6 暂停    F7 单步    F8 保存" % [
			stat, game.world.world_step, setup], Vector2(x, 102), 15, HUD.MILK, true)
	var states := PackedStringArray()
	for actor in game.targets:
		states.append("%s  %s" % [game.enemy_label(actor), _enemy_state(actor)])
	if game.boss:
		states.append("架势 %d  %s" % [game.boss.posture, "霸体" if game.boss.armored() else ("失衡" if game.boss.broken() else "")])
	hud._txt("    /    ".join(states), Vector2(x, 126), 14 if game.drill == Match.SQUAD else 16, HUD.ICE, true)


func _encounter_test(code: Key) -> bool:
	if not game.encounter and code not in [KEY_7, KEY_8, KEY_9]:return false
	var mode := game.drill
	match code:
		KEY_7, KEY_8, KEY_9, KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
			if code in [KEY_7, KEY_8, KEY_9]:
				mode = {KEY_7:Match.MIXED, KEY_8:Match.SQUAD, KEY_9:Match.BOSS}[code]
				_hp_index = 0
			else:
				var delta := 1 if code == KEY_BRACKETRIGHT else -1
				mode = ENCOUNTERS[posmod(ENCOUNTERS.find(mode) + delta, ENCOUNTERS.size())]
			game.encounter_opening = ENEMY_IDS.get(_selection.graph.graph_id,&"fist_1")
			_first_move = _selected_move
		KEY_N:
			var i := game.targets.find(game.encounter_opening)
			game.encounter_opening = game.targets[(i + 1) % game.targets.size()]
			_first_move = _selected_move if game.encounter_opening == _selection.graph.graph_id else &""
		KEY_H:
			if mode != Match.BOSS:return false
			_hp_index = (_hp_index+1) % BOSS_HP.size()
		KEY_M:
			var moves := _openers()
			if moves.size() <= 1 or _hp_index == 2:return false
			_first_move = moves[(moves.find(_first_move)+1)%moves.size()]
		KEY_G:
			pass
		_:
			return false
	_reset(mode)
	_watch_opening = code == KEY_G
	_paused = false
	_title()
	return true


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if _encounter_test(event.keycode):return
		if event.keycode == KEY_P and event.ctrl_pressed:
			# Keep the selected role and revision. G still owns its original opener.
			game.trial_opening = &""
			game.practice_opening = &""
			_duel_demo()
			game.trial_opening = _opening
			_paused = false
			_title()
			return
		match event.keycode:
			KEY_Y:
				if game.mage:
					_paused=false
					super(event)
					_title()
					return
			KEY_G:
				if game.duel and not _opening.is_empty():
					_reset(Match.DUEL)
					_prepare_inputs(event.shift_pressed)
					_paused = false
					_title()
					return
			KEY_F6:
				_paused = not _paused
				_step_once = false
				_title()
				return
			KEY_F7:
				_paused = true
				_step_once = true
				return
			KEY_F8:
				_save_trace()
				return
	# A release during F6/F7 must clear the held edge. Otherwise the F used
	# to launch swallows the next F that starts the aerial pursuit.
	if not _paused or ((event is InputEventMouseButton or event is InputEventKey) and not event.pressed):
		super(event)


func _prepare_inputs(alternate: bool) -> void:
	var opening := game.trial_opening
	var definition := game.elite_config.graph.node_for(opening).definition
	var first := Match.Duel.strike(definition)
	_auto_evade = alternate and opening in [&"leap",&"sweep"]
	_second_guard = alternate and opening == &"flurry"
	_pause_after = maxi(37,first.start_frame+7)
	if game.mage:
		_auto_guard = first.start_frame - (9 if alternate else 4)
		return
	if game.is_assassin():
		_auto_guard = 18 if alternate else 14
		return
	if opening == &"ram":
		# Fixed reference press for the original six-frame edit comparison.
		_auto_guard = 13 if alternate else 7
		return
	_pause_after = first.end_frame + 8
	_auto_guard = maxi(1,first.start_frame - 10)
	if _second_guard:
		_auto_guard = 1
		_pause_after = Match.Duel.strike(definition,first.end_frame).end_frame + 10
	elif _auto_evade:
		_auto_guard = maxi(1,first.start_frame - 2)


func _physics_process(delta: float) -> void:
	if _paused and not _step_once:
		return
	# Replay a normal held press relative to the first attack. The world
	# determines the contact and the transition. Pause after thawing.
	if _auto_guard >= 0 and not game.duel.decision.is_empty():
		var offset := game.world.world_step + 1 - int(game.duel.decision.world_step)
		if offset == _auto_guard:
			if game.mage:
				_send(&"ward")
			elif game.is_assassin():
				_send(&"substitute")
			elif _auto_evade:
				_send(&"dodge")
			else:
				game.guard_held = true
				_send(&"guard")
		if _second_guard and game.was_blocked:
			_release_guard()
		if _second_guard and game.duel.segment_from > 0 and game.duel.frame == game.duel.segment.start_frame - 9:
			_send(&"guard")
			_second_guard = false
		if offset == _pause_after:
			_release_guard()
			_auto_guard = -1
			_paused = true
	var before:=game.world.world_step
	super(delta)
	if _tape and before != game.world.world_step:_tape.capture(game)
	if _watch_opening and game.encounter:
		# Pause on the real contact (a ground skill samples after birth).
		# A miss or interruption still stops the test once its warning clears.
		var id := game.encounter_opening
		var cue_active := game.encounter.cues.has(id)
		var ended := _opening_started and not cue_active
		_opening_started = _opening_started or cue_active
		for event: Dictionary in game.report.events:
			if event.actor == HERO and event.kind in ["hit","block"] and event.source == id:
				ended = true
		if ended or not game.outcome().is_empty():
			_watch_opening = false
			_paused = true
	if game.world.world_step!=before and not _bones.is_empty() and game.world.trace_capacity>0:
		_poses.append(MageReplay.capture(game,_bones,_views[HERO].mage,_views[Match.Duel.ID].target))
	if _step_once or _paused:
		_step_once = false
		_title()


func _title() -> void:
	if game.encounter:hud.queue_redraw()
	if not Engine.is_embedded_in_editor():
		var status := "暂停 · 第 %d 步" % game.world.world_step if _paused else "试招"
		get_window().title = "%s · %s · F6 暂停 / 继续   F7 单步   F8 保存追踪" % [status, _revision.left(8)]


func _save_trace() -> void:
	if not is_instance_valid(game) or not game.world or game.world.world_step == 0:
		return
	var report := _trace_report()
	var path := str(ProjectSettings.get_setting("combat_designer/authoring/trace_file", "user://combat_designer_graph_trace.json"))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("试招追踪保存失败 " + path)
		return
	file.store_string(JSON.stringify(report))


func _trace_report() -> Dictionary:
	var data:=build_trace(_selection.graph, _revision)
	if game.encounter:
		data.encounter_test = {"mode":game.drill, "opening":game.encounter_opening, "first_move":_first_move}
		if game.boss:data.encounter_test.initial_hp = BOSS_HP[_hp_index]
		_tape.attach(data)
	if not _bones.is_empty():data.mage_poses=_poses.records()
	return data


func _exit_tree() -> void:
	_save_trace()
