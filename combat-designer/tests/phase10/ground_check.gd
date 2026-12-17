extends "res://tests/phase9/play_check.gd"
## Identical KEY_6 opener for each role. The training fixture only changes
## starting marks and the on-screen cursor. All contacts run through the game.
const Match = Stage.Match
const Trace = preload("res://addons/combat_designer/editor/graph_trace.gd")
const LENGTH := {"iris":144,"backstab":113,"whirl":106,"switch":153}

class GroundTrial extends "res://samples/freestyle/flow_trial.gd":
	var point_at: StringName

	func _aim(mouse := get_viewport().get_mouse_position()) -> Vector3:
		if not point_at.is_empty():
			mouse = impact_camera.base.unproject_position(game.pos(point_at))
		return super(mouse)

var take := ""


func key(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	trial._input(event)


func button(left: bool, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT if left else MOUSE_BUTTON_RIGHT
	event.pressed = down
	trial._input(event)


func tap(code: Key) -> void:
	key(code)
	key(code,false)


func setup_drill() -> void:
	var game := trial.game
	tap(KEY_TAB)
	tap(KEY_V)
	if trial._locked:tap(KEY_Q)
	var marks := [Vector3(1.15,.008,2.), Vector3(-1.79,.008,2.84), Vector3(-3,.008,-3.),
			Vector3(-1,.008,-3.),Vector3(1,.008,-3.),Vector3(3,.008,-3.),
			Vector3(-4.7,.008,-.5),Vector3(4.7,.008,-.5)]
	game.space.teleport(P,Vector3(-.82,.008,2.),Vector3.RIGHT)
	for i in game.targets.size():
		game.space.teleport(game.targets[i],marks[i],Vector3.RIGHT if i==0 else Vector3.BACK)
	trial.point_at = game.targets[0]


func pilot(route: String, step: int) -> void:
	match route:
		"iris":
			match step:
				1:command("hold")
				32:command("lower")
				44:command("guard")
				66:command("attack")
		"backstab", "whirl":
			if step==12:tap(KEY_2)
			if route=="backstab":
				if step==27:command("attack")
				if step==46:tap(KEY_F)
			else:
				if step==27:tap(KEY_1)
				if step==46:tap(KEY_F)
				if step==83:command("attack")
		"switch":
			if step in [23,34]:tap(KEY_1)
			if step==77:
				trial.point_at = trial.game.targets[1]
				tap(KEY_F)
			if step in [86,102,118]:command("attack")


func verify_frame(route: String, step: int) -> void:
	var game := trial.game
	var id: StringName = game.targets[0]
	var foe = trial._views[id].target
	if route=="iris" and step in [20,53]:
		var perfect := step==53
		var effect := &"parry" if perfect else &"guard"
		var tracks := trial.fx._active.filter(func(e):return e.kind == effect)
		check(tracks.size()==1 and tracks[0].life==(17 if perfect else 10),"one contact burst")
		check(game.parried.has(id)==perfect and (game.counter_end>=step)==perfect,"only second punch opens riposte")
		check(foe._hands[1 if perfect else 0].global_position.x > game.pos(P).x+.44,"knuckles stop in front of blade")
	if route in ["backstab","whirl"] and step==45:
		var stun := route=="backstab"
		check(game.assassin.can_launch()==stun,"only the rear stab enables F")
		check((foe._chest.position.y>.70)==stun and (foe._hands[1].position.y>.9)==stun,
				"upright shoulder clutch vs two planted fists")
	if route=="switch" and step in [77,91,109,128,153]:
		check(game.target==game.targets[1] and game.assassin.status(id)==&"paralyzed",
				"switch without waking the first target")


func verify_route(route: String, hits: Array, records: Array) -> void:
	var game := trial.game
	var reactions := []
	var controls := []
	for row: Dictionary in records:
		if row.phase=="exchange":
			reactions.append([row.segment,row.reason])
			if row.reason in ["block","parry","substitute"]:
				check(row.has("camera_fired") and Trace.feedback_line(row,records).contains(row.segment),
						"defense resolves to its incoming segment")
		elif row.phase=="assassin" and row.reason in ["stun","paralyzed","launched","awakened"]:
			check(row.has("summary") and row.has("track"),"control points to origin")
			var origin := game.config.graph.node_for(row.source).definition.attack_for(row.track)
			check(origin != null and Trace.feedback_line(row,records).contains(row.segment),
					"control resolves to a real attack and its hit stop")
			controls.append(row.reason)
		elif row.phase=="assassin" and row.reason=="launch_gate":
			check(row.eligible==(route=="backstab") and row.summary.contains("影舞叶"),"why F can or cannot launch")
			if route != "switch":
				check(row.world_step==46 and row.remaining>0 and row.control==(&"stun" if row.eligible else &"paralyzed"),
						"same input step, different active control")
			controls.append(row.reason)
	check(game.world.values.health(P)==100,"pilot took no damage")
	if route=="iris":
		check(reactions.slice(0,2)==[[&"flurry_left",&"block"],[&"flurry_right",&"parry"]],"block then parry in Trace")
		check(hits.size()==3 and hits[2].slice(1)==[E,&"counter_14","hit",28],"riposte the second punch")
	elif route=="switch":
		check(controls==["paralyzed","launch_gate"],"switch rejects a borrowed launch")
		check(hits.size()==4 and game.world.values.health(game.targets[1])==game.target_health-30,"three knives on B")
	else:
		check(reactions.slice(0,2)==[[&"flurry_left",&"substitute"],[&"flurry_right",&"interrupted"]],"substitute stops the follow-up")
		var stab := route=="backstab"
		check(controls==(["stun","launch_gate","launched"] if stab else ["paralyzed","launch_gate","awakened"]),
				"committed control, F request, outcome")
		check(hits.size()==3 and game.world.values.health(E)==(416 if stab else 431),"damage only on authorized contacts")


func shoot(route: String) -> void:
	var game := trial.game
	trial.point_at = &""
	if game.duel or game.drill!=0:trial._reset(0)
	if game.is_assassin() != (route!="iris"):tap(KEY_J)
	if route=="switch":setup_drill()
	else:tap(KEY_6)
	trial.hud.visible = false
	trial.hud.tips = false
	game.world.trace_capacity = 8192
	await physics_frame
	print("START ",route,"  ",Engine.get_physics_frames())
	var hits := []
	for i in range(1,LENGTH[route]+1):
		if movie:await physics_frame
		clock=i
		pilot(route,i)
		tick()
		# MovieWriter still consumes one image per tick when a macOS window
		# is occluded. Draw offscreen instead of repeating its last frame.
		if movie and not DisplayServer.window_can_draw():
			RenderingServer.force_draw(false,1./60.)
		verify_frame(route,i)
		for ev: Dictionary in game.report.events:
			if ev.kind not in ["hit","block"]:continue
			hits.append([i,ev.actor,ev.id,ev.kind,ev.damage])
			print("CONTACT ",i," ",ev.actor," ",ev.id," ",ev.kind," ",ev.damage," ",ev.behavior,
					" parry=",game.parried," at=",ev.get("surface_point"))
	var records := trial.build_trace(game.config.graph, game.config.graph.revision())
	verify_route(route,hits,records.records)
	print("END ",route," hp=",game.world.values.health(P)," ",game.world.values.health(game.targets[0]))
	if not output.is_empty():
		var log := FileAccess.open(output.path_join(route+".json"),FileAccess.WRITE)
		records.contacts = hits
		log.store_string(JSON.stringify(records)+"\n")


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg=="--movie":movie = true
		if arg.begins_with("--case="):take = arg.trim_prefix("--case=")
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	trial = GroundTrial.new()
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.set_process_input(false)
	if root.focus_exited.is_connected(trial._release_guard):
		root.focus_exited.disconnect(trial._release_guard)
	await physics_frame
	for route: String in LENGTH:
		if take.is_empty() or route==take:await shoot(route)
	trial.sounds.reset()
	trial.free()
	print("GROUND checks=",checks," failures=",failures)
	quit(1 if failures else 0)
