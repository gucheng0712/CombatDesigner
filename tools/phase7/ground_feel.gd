extends SceneTree
## Phase 7 / 01. Drive the real graph, rig, contacts and body slide.
const Lab = preload("res://samples/phase7/multi_lab.gd")
const HERO := &"player"
var lab: Lab
var checks := {}
var trials := {}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	lab = Lab.new()
	root.add_child(lab)
	lab.set_physics_process(false)
	var role := lab.config.duplicate() as CDCharacterConfig
	role.heavy_reaction = &""
	checks.mapping = "reaction_type" in str(role.validation_errors())
	for name: String in ["standard", "both_guard", "no_target", "far", "close", "removed", "moving", "wall", "locked", "late_e"]:
		await _trial(name)
	var passed := not checks.values().has(false)
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":passed,"checks":checks,"trials":trials}, "  "))
	file.close()
	print(checks)
	quit(0 if passed else 1)

func _trial(name: String) -> void:
	lab.preset = 5 if name == "wall" else 0
	lab.reset_trial()
	await physics_frame
	var start := lab.space.bodies[HERO].position
	if name == "both_guard": lab.modes.a = 2
	if name == "locked": lab.locked = &"a"
	if name in ["far", "close", "moving", "no_target", "removed"]:
		var distance := 4.2 if name in ["far", "no_target"] else (0.82 if name == "close" else 1.9)
		lab.space.teleport(&"a", start + Vector3.RIGHT*distance, Vector3.LEFT)
		lab.space.teleport(&"b", start + Vector3(1.8, 0, -2.2), Vector3.LEFT)
	var rows := []
	var impacts := []
	var locked_steps := 0
	var guard_ticks := 0
	var victim_at_hit := Vector3.ZERO
	var assisted := []
	var before_release := Vector3.ZERO
	for tick in range(1, 102):
		var inputs := []
		if tick == 4 or (name in ["standard", "locked", "both_guard", "late_e"] and tick == (45 if name=="late_e" else 28)):
			var target := &"" if name == "no_target" else &"a"
			inputs.append({"actor":HERO, "intent":&"sweep" if tick==4 else &"special", "ttl":12,
				"aim_target":target,"locked_at_press":lab.locked, "target_id":target,"aim_direction":Vector3.RIGHT})
		if tick == 9 and name == "removed": lab.pending_leave = true
		if tick == 8 and name == "moving": lab.space.set_velocity(&"a", Vector3(0,0,1.6))
		var report := lab.advance(inputs, Vector3.ZERO, Vector3.RIGHT)
		var pos := lab.space.bodies[HERO].position
		var step := {"tick":tick,"player":pos,"inputs":inputs,"movement":report.spatial.movement[HERO]}
		for id: StringName in lab.foes:
			var state: Dictionary = report.actors[id]
			var clip: StringName = lab.views[id].animation_state().clip
			step[id] = {"clip":clip,"action":state.behavior,"frame":state.frame,"freeze":state.freeze,
				"hp":state.health,"stamina":state.stamina,"position":lab.space.bodies[id].position}
			if id == &"a" and state.behavior == &"stagger": locked_steps += 1
			if id == &"b" and clip == &"Block_Hit": guard_ticks += 1
		for event: Dictionary in report.events:
			if event.kind in ["hit","block"]:
				impacts.append([tick,event.actor,event.kind,event.id])
		if step.movement.has("ground_target"): assisted.append(tick)
		rows.append(step)
		if tick == 17: before_release = pos
		if name == "standard":
			if tick == 3: checks.guard_ready = step.b.clip == &"Blocking"
			if tick == 17:
				checks.dual = step.a.hp == 92 and step.b.hp == 100 and step.b.stamina == 97
				checks.guard_impact = step.b.clip == &"Block_Hit" and lab.ui.impacts.bursts.b.blocked
				checks.approach = pos.distance_to(start) > 0.67 and pos.distance_to(start) < 1.051
			if tick == 20: checks.freeze = pos == before_release
			if tick == 36:
				victim_at_hit = step.a.position
				checks.thrust = pos.distance_to(before_release) > 0.2 and step.a.hp == 72
				checks.stagger = step.a.action == &"stagger" and step.a.freeze == 6
			if tick == 43: checks.reaction_pose = step.a.clip == &"Hit_A"
			if tick == 66: checks.advantage = report.actors.player.behavior == &"idle" and step.a.action == &"stagger"
			if tick == 76:
				checks.recovery = step.a.action == &"idle" and step.b.clip == &"Blocking"
				checks.push = step.a.position.distance_to(victim_at_hit) > 0.8
	var travel := Vector2(before_release.x-start.x, before_release.z-start.z).length()
	match name:
		"standard":
			checks.hold = locked_steps == 39 and guard_ticks >= 15
			checks.once = impacts.size() == 3
		"both_guard":
			checks.no_confirm = locked_steps == 0 and impacts.size() == 2 and rows.back().a.hp == 100
		"far","no_target":
			checks[name] = assisted.is_empty() and absf(travel - 0.47) < 0.005 and impacts.is_empty()
		"close": checks.stop = travel < 0.005
		"removed": checks.lost = not assisted.is_empty() and assisted.max() < 9
		"moving": checks.track = before_release.z > 0.04 and travel <= 1.051
		"wall": checks.barrier = assisted.is_empty() and before_release.x < -0.31
		"locked","late_e": checks[name] = locked_steps == 39 and rows.back().a.hp == 72
	print(name," ",travel," ",impacts," ",locked_steps)
	trials[name] = {"impacts":impacts,"approach":travel,"assisted":assisted,"stagger_steps":locked_steps,"rows":rows}
