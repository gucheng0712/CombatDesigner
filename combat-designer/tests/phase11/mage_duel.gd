extends "res://tests/phase9/play_check.gd"
## A reproducible capture of the K -> B -> P route in the playable scene.
## --manual replays the same presses through the keyboard/mouse controller.
const Pilot = preload("res://samples/freestyle/mage_route.gd")
const CONTROL := {&"ward":KEY_F,&"dodge":KEY_SHIFT,&"qte":KEY_X,&"finish":KEY_Z,
	&"release":KEY_E,&"weave":KEY_3,&"infuse":KEY_C,&"breaker":KEY_2,&"pierce":KEY_1,&"jump":KEY_SPACE}

func _tap(code: Key) -> void:
	key(code)
	key(code,false)

func _run() -> void:
	await _play(KEY_P,Pilot.TAPS)

func _play(demo: Key, taps: Dictionary, directions: Dictionary={}, holds: Dictionary={}, expected_types:=4) -> void:
	var flags := OS.get_cmdline_user_args()
	movie=flags.has("--movie")
	var manual := flags.has("--manual")
	trial=Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	await physics_frame
	_tap(KEY_K)
	_tap(KEY_B)
	if not manual:_tap(demo)
	await physics_frame
	var g:=trial.game
	check(g.config==g.MAGE and g.duel!=null,"mage duel started")
	if failures:
		quit(1)
		return
	var start:=Engine.get_physics_frames()
	print("START ",start)
	var actions: Array[StringName]=[]
	var chain: Array[StringName]=[]
	var types: Array[StringName]=[]
	var end:=0
	var release_at:=-1
	for step in range(1,1250):
		if movie:await physics_frame
		var keys: Array[Key]=[]
		if manual and directions.has(step):
			var direction: Vector3=directions[step]
			if direction.x!=0:keys.append(KEY_D if direction.x>0 else KEY_A)
			if direction.z!=0:keys.append(KEY_S if direction.z>0 else KEY_W)
			for code in keys:key(code)
		if manual and step==release_at:button(false,false)
		if manual and taps.has(step):
			var press: StringName=taps[step]
			if press in [&"light",&"heavy"]:
				button(press==&"light",true)
				if holds.has(step):release_at=step+holds[step]
				else:button(press==&"light",false)
			else:_tap(CONTROL[press])
		tick()
		for code in keys:key(code,false)
		if movie and not DisplayServer.window_can_draw():RenderingServer.force_draw(false,1./60.)
		if end>0:
			if step>=end+115:break
			continue
		if g.frame==0 and not g._frozen and g.action!=&"idle":
			actions.append(g.action)
			print("step=",step," ",g.action," runes=",g.mage.slots," hp=",g.world.values.health(P),"/",g.world.values.health(E))
		if g.mage.earned_step==step:
			var rune: StringName=g.mage.slots.back()
			if rune not in types:types.append(rune)
		for event: Dictionary in g.report.events:
			if event.kind=="hit" and event.source==P:chain.append(event.id)
		_observe(step)
		if not g.duel.result.is_empty():end=step
	check(g.duel.result==&"win" and g.world.values.health(E)==0,"victory vs 450 HP")
	check(end>0 and g.world.world_step==end,"settlement stops simulation")
	check(types.size()==expected_types,"earned %d distinct affinities"%expected_types)
	_verify(actions,chain)
	check(g.world.values.stamina(P)==0,"no stamina")
	print("END ",end," hp=",g.world.values.health(P)," checks=",checks," failures=",failures)
	await physics_frame
	trial.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _observe(_step: int) -> void:
	pass

func _verify(actions: Array[StringName],chain: Array[StringName]) -> void:
	for move in [&"riposte",&"whorl",&"flare",&"flow",&"stone",&"gale",&"bolt_fire",&"weave",&"finish"]:
		check(move in chain,"confirmed "+String(move))
	check(&"infuse" in actions and trial.game.mage.form.mask==15,"infuse and four-affinity spell")
