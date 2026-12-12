extends SceneTree
## Run with --headless --path combat-designer --script <absolute script> -- --out=<directory>.
## --main-pack <candidate.pck> can replace --path. Pass --legacy only for builds without air hold.
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Fixture = preload("res://tests/phase2/collision_fixture.gd")
const Death = preload("res://samples/phase2/actions/dead.tres")
const AirLab = preload("res://samples/phase5/air/air_lab.gd")
const LAST_STEP := 125


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var folder := ""
	var legacy := false
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			folder = arg.trim_prefix("--out=")
		elif arg == "--legacy":
			legacy = true
	if folder.is_empty() or DirAccess.make_dir_recursive_absolute(folder) != OK:
		quit(2)
		return
	var cases := {}
	for name: String in ["rising", "falling", "mid_freeze", "terminal", "ground", "air_hold"]:
		if name == "air_hold" and legacy:
			continue
		cases[name] = _trial(name)
		print("air death ", name, " ", cases[name].passed, " landed=", cases[name].landed)
	cases.arena = await _arena()
	print("air death arena ", cases.arena.passed, " landed=", cases.arena.landed)
	var passed := cases.values().all(func(result: Dictionary) -> bool: return result.passed)
	var file := FileAccess.open(folder.path_join("death.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"engine":Engine.get_version_info().string, "legacy":legacy,
			"passed":passed, "cases":cases}, "  ") + "\n")
	file.close()
	quit(int(not passed))


## Exercise a real light hit from the timed opponent, including the visible character.
func _arena() -> Dictionary:
	var lab := AirLab.new()
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process_input(false)
	# Flush the courtyard's static body transforms before manually stepping the arena.
	await physics_frame
	await physics_frame
	lab.preset = 2
	lab.world.values.commit(&"player", 0, -99)
	var killed := -1
	var landed: Array[int] = []
	var samples: Array[Dictionary] = []
	var checks := {"lethal_contact":false, "airborne":false, "dead":true, "follows_body":true}
	for n in range(1, LAST_STEP + 1):
		if n == 28:
			lab.space.teleport(&"player", lab.PLAYER_START + 0.7 * Vector3.UP, Vector3.RIGHT)
			lab.space.set_velocity(&"player", Vector3.UP * 1.5)
		lab._physics_process(Space.DT)
		var actor: World.Actor = lab.world._actors.player
		if actor.defeated and killed == -1:
			killed = n
			checks.airborne = not actor.grounded and actor.position.y > 0.5
			checks.lethal_contact = lab.world._events.any(func(e: Dictionary) -> bool:
				return e.kind == "hit" and e.actor == &"player" and e.source == &"rival")
		if killed < 0:
			continue
		checks.dead = checks.dead and actor.defeated and lab.world.node_for(&"player") == &"dead"
		var view: Node3D = lab.views.player
		checks.follows_body = checks.follows_body and view.global_position.is_equal_approx(actor.position)
		if actor.just_landed:
			landed.append(n)
		if n < killed + 7 or actor.just_landed or n == LAST_STEP:
			samples.append({"step":n, "freeze":actor.freeze, "foot_y":actor.position.y, "view_y":view.global_position.y})
	checks.grounded = landed.size() == 1 and absf(lab.space.bodies.player.position.y) < 0.02
	lab.free()
	return {"passed":not checks.values().has(false), "checks":checks, "killed":killed, "landed":landed, "samples":samples}


func _trial(name: String) -> Dictionary:
	var terminal := name == "terminal"
	var ground := name == "ground"
	var during_stop := name == "mid_freeze"
	var height := 0.0 if ground else (13.0 if terminal else 3.0)
	var surface := 1.5 if name == "falling" else 0.0
	var floor_body := Fixture.wall(root, Vector3(0, surface - 0.5, 0), Vector3(30, 1, 30))
	var player := Fixture.actor(root, Vector3.UP * (surface + height))
	var space := Space.new()
	space.register_actor(&"player", player)
	if not ground:
		space.set_velocity(&"player", Vector3(1.0, -3.0 if name == "falling" else 5.0, 0.0))
	var world := World.new()
	var skill := World.Definition.new()
	skill.behavior_id = &"skill"
	skill.frame_count = 30
	skill.loop = true
	if name == "air_hold":
		# Frame 0 receives the incoming impulse, frame 1 starts the hold before the hit.
		skill.set("air_hold_start", 1)
		skill.set("air_hold_frames", 20)
	var death := Death.duplicate(true) as World.Definition
	if terminal:
		death.loop = false
		death.frame_count = 2
		death.end_behavior = &"skill"
		death.gravity_scale = 0.0
	var emitter := World.Definition.new()
	emitter.behavior_id = &"emitter"
	emitter.frame_count = 2
	emitter.loop = true
	for i in 2:
		var track := World.Track.new()
		track.track_id = &"first" if i == 0 else &"fatal"
		track.kind = &"attack"
		track.start_frame = i
		track.end_frame = i+1
		emitter.tracks.append(track)
	for definition: World.Definition in [skill, death, emitter]:
		world.add_behavior(definition)
	world.add_actor(&"player", &"skill", 10, 100, &"skill")
	world.add_actor(&"other", &"emitter", 10, 100, &"skill")
	var freeze := 3 if during_stop else 2
	world.spatial_step = func(n: int, actors: Dictionary) -> Dictionary:
		var result := space.advance(n, {&"player":actors.player})
		if n == 1 and during_stop:
			result.contacts.append({"source":&"other", "target":&"player", "segment":&"first",
					"damage":1, "target_freeze":4})
		if n == 2:
			result.contacts.append({"source":&"other", "target":&"player", "segment":&"fatal",
					"damage":100, "interrupt":true, "target_freeze":1 if during_stop else 2})
		return result
	var landed: Array[int] = []
	var death_position := Vector3.ZERO
	var death_velocity := Vector3.ZERO
	var checks := {"dead":true, "no_control":true, "frozen":true, "gravity":true, "grounded":true,
			"setup":true, "terminal":true, "collision":true}
	var samples: Array[Dictionary] = []
	for n in range(1, LAST_STEP + 1):
		space.drive(&"player", Vector3.LEFT, Vector3.BACK)
		var previous := player.position
		var row := world.step([{"actor":&"player", "intent":&"jump"}] if n > 2 else [])
		var actor: Dictionary = row.actors.player
		var pose: Dictionary = row.spatial.movement.player
		if n == 2:
			death_position = player.position
			death_velocity = player.velocity
			checks.setup = actor.freeze == freeze and pose.grounded == ground
			if name == "air_hold":
				checks.setup = checks.setup and previous.y > height and is_equal_approx(player.position.y, previous.y) and is_zero_approx(player.velocity.y)
			if during_stop:
				checks.setup = checks.setup and world._actors.player.frozen_this_step
		if n >= 2:
			checks.dead = checks.dead and actor.defeated and actor.behavior == &"dead" and actor.health == 0
			checks.no_control = checks.no_control and actor.inputs.is_empty() and is_equal_approx(player.position.x, death_position.x)
		if n > 2 and n <= 2 + freeze:
			checks.frozen = checks.frozen and player.position == death_position and player.velocity == death_velocity
		if pose.landed:
			landed.append(n)
		if n > 2 + freeze and not ground and not pose.grounded:
			var speed := minf(0.0, death_velocity.y) - (n - 2 - freeze) * Space.GRAVITY * Space.DT
			checks.gravity = checks.gravity and player.position.y < previous.y and absf(player.velocity.y - speed) < 0.001
		if terminal and n == 2 + freeze + 5:
			checks.terminal = world._actors.player.terminal_finished and not pose.grounded and player.position.y < previous.y
		if ground or not landed.is_empty() or n == LAST_STEP:
			checks.grounded = checks.grounded and pose.grounded and absf(player.position.y - surface) < 0.02 and player.velocity.is_zero_approx()
		checks.collision = checks.collision and space.faults.is_empty() and player.position.y >= surface - 0.002
		if n <= 10 or n % 10 == 0 or pose.landed or n == LAST_STEP:
			samples.append({"step":n, "behavior":actor.behavior, "frame":actor.frame, "freeze":actor.freeze,
					"foot_y":player.position.y, "velocity_y":player.velocity.y, "grounded":pose.grounded})
	checks.landing_count = landed.size() == (0 if ground else 1)
	player.free()
	floor_body.free()
	return {"passed":not checks.values().has(false), "checks":checks, "landed":landed, "samples":samples}
