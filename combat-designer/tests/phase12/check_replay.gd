extends "check_editor.gd"
## Test a real boss opener, wait for the delayed echo, then restore it from
## the F8 report. Run a separate long survival fixture to force tape eviction.
const WARDEN := Match.Encounter.WARDEN
const CAPTAIN := Match.Encounter.CAPTAIN
var view := Preview.new()


func inspect(data: Dictionary, tag: String, foe: String) -> void:
	var options := view.replay_options(data)
	var clips: Array = data.encounter_replay.clips
	check(options.size() == clips.size(), "all saved clips available")
	if options.is_empty():return
	var at := clips.find_custom(func(clip: Dictionary):return clip.segment == tag and clip.actor == foe)
	check(at >= 0, "real contact from "+foe+" / "+tag)
	if at < 0:return
	var samples := view.replay_samples(at)
	var hit := samples.find_custom(func(sample: Dictionary):return sample.focus)
	check(hit > 0 and hit < samples.size()-1, "pre- and post-contact samples")
	if hit <= 0:return
	var pose := view.preview_pair(samples[hit])
	check(pose.step == clips[at].step and pose.target == foe and view._court.visible,"selected pair at contact")
	var rig: Node3D = view._court._rigs[foe]
	var contact := rig.transform
	view.preview_pair(samples[hit-1])
	var rewind := view.preview_pair(samples[hit])
	check(rewind.step == pose.step and rig.transform.is_equal_approx(contact), "rewind is deterministic")
	check(view._court._markers.size() == data.encounter_replay.roles.size(), "all participants represented")
	check(view._court._rings.any(func(ring):return ring.visible), "recorded warning at impact")
	view.reset_pose(Vector3.ZERO)
	check(not view._court.visible and view._actor.visible, "return to draft")
	var old: String = data.revision_by_actor.player
	data.revision_by_actor.player = "changed"
	check(view.replay_options(data).is_empty(), "reject stale participant revision")
	data.revision_by_actor.player = old


func _run() -> void:
	var path := "user://court-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	ProjectSettings.set_setting(TRACE,path)
	root.add_child(view)
	view.build(true)
	for move in Match.Encounter.WARDEN_MOVES:
		var definition := WARDEN.graph.node_for(move).definition
		check(CDCharacterConfig.for_action(definition.resource_path) == WARDEN, "resolve warden "+str(move))
		view.preview_pose(definition,24)
		check(view._guards.warden.visible and not view._elite.visible,"Boss uses its own rig")
	trial.role = WARDEN
	trial.move = &"sweep"
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.set_process_input(false)
	await physics_frame
	await physics_frame
	var g := trial.game
	check(g.drill == Match.BOSS and g.encounter.first_move == &"sweep", "Warden Test starts selected move")
	press(KEY_M)
	check(g.encounter.first_move == &"crush", "cycle to shatter")
	press(KEY_M)
	check(g.encounter.first_move == &"bell", "cycle to bell")
	press(KEY_M)
	press(KEY_G)
	await physics_frame
	tick(46)
	check(trial._paused and g.world.world_step == 31, "ram first contact")
	press(KEY_H)
	check(g.world.values.health(&"warden") == 501, "one HP before transition")
	await physics_frame
	tick()
	check(g.encounter.phase == 1, "phase one at 501")
	press(KEY_H)
	await physics_frame
	tick(208)
	check(g.encounter.phase == 2 and g.encounter.phase_at == 1, "phase two at 500")
	var report := export_trace("echo")
	var echo: Array = report.records.filter(func(row):return row.get("segment") == "bell_echo" and Trace.resolved_contact(row))
	check(echo.size() == 1 and echo[0].source == "bell" and echo[0].track == "emit_echo"
			and echo[0].world_step - echo[0].birth == 97, "echo points at original spawn")
	inspect(report,"bell_echo","warden")
	press(KEY_9)
	check(g.world.values.health(&"warden") == 1000 and g.encounter.phase == 1 and g.encounter.echo.is_empty(),
			"full restart clears threshold, echoes and phase")
	press(KEY_H)
	for i in Match.Encounter.WARDEN_MOVES.size():
		if g.encounter.first_move != &"ram":press(KEY_M)
	check(g.encounter.first_move == &"ram","start long test during shoulder windup")
	await physics_frame
	# Raise only player health and shrink the recorder for a deterministic
	# endurance check, preserving all combat actions and decisions.
	g.world.values.commit(Match.HERO,0,3000)
	trial._tape.capacity = 8
	tick(10)
	g.world.values.commit(&"warden",0,-1)
	tick(1580)
	var tape: Dictionary = trial._trace_report().encounter_replay
	check(g.world.world_step == 1590 and tape.truncated and tape.omitted>0 and tape.clips.size() == 8,
			"bounded highlights beyond 1500 steps")
	check(tape.chapters.size() == 2 and tape.chapters[1].step == g.encounter.phase_at and tape.chapters[1].step>11,
			"transition waits for active attack, indexed after overflow")
	check(tape.frames.has("1") and tape.frames.has(str(g.encounter.phase_at)) and tape.clips.back().step > 1400,
			"keep opening, phase change and recent action")
	print("P12 LONG steps=",tape.last_step," clips=",tape.clips.size()," omitted=",tape.omitted," phase=",g.encounter.phase_at)
	press(KEY_8)
	check(g.drill == Match.SQUAD and g.targets.size() == 3, "squad")
	press(KEY_N)
	press(KEY_N)
	check(g.encounter_opening == &"captain", "choose leader")
	press(KEY_M)
	press(KEY_M)
	check(g.encounter.first_move == &"sweep", "force sweep")
	await physics_frame
	tick(170)
	report = export_trace("squad")
	var hits: Array = report.records.filter(Trace.resolved_contact)
	check(not hits.is_empty() and hits[0].actor == "captain" and hits[0].source == "sweep", "leader strikes first")
	if not hits.is_empty():inspect(report,hits[0].segment,"captain")
	for role in [Match.BLADE,Match.SHADOW,Match.MAGE]:
		g.loadout = role
		press(KEY_8)
		await physics_frame
		g.queue(&"light" if g.mage else &"attack")
		tick(50)
		var saved: Dictionary = JSON.parse_string(JSON.stringify(trial._trace_report()))
		var contacts: Array = saved.records.filter(func(row):return row.actor == "player" and Trace.resolved_contact(row))
		check(not contacts.is_empty(), "record player attack for "+str(role.graph.graph_id))
		if contacts.is_empty():continue
		var row: Dictionary = contacts[0]
		check(not view.replay_options(saved).is_empty(), "load "+str(role.graph.graph_id))
		var sequence := view.replay_samples(row.replay_clip)
		var selected := sequence.find_custom(func(frame: Dictionary):return frame.focus)
		check(selected>0 and view.preview_pair(sequence[selected]).target == row.target_actor,
				"play actual target for "+str(role.graph.graph_id))
	root.remove_child(trial)
	trial.free()
	view.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	print("P12 REPLAY checks=",checks," failures=",failures)
	quit(1 if failures else 0)
