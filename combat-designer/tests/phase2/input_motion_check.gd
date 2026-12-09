extends Node3D
## Run real movement curves through the rule world and Jolt using button-edge snapshots.
const Catalog = preload("res://samples/phase2/actions/catalog.gd")
const ArenaSpace = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Fixture = preload("collision_fixture.gd")
const Recorder = preload("res://samples/phase2/devices/session_recorder.gd")
const HERO := &"hero"
const RIVAL := &"rival"
const DISTANCE := 2.4
const TOLERANCE := 0.001

var world := Catalog.new_world(Catalog.MULTI_HIT_EXAMPLE)
var space := ArenaSpace.new()
var hero: CharacterBody3D
var checks: Array[Dictionary] = []


func _ready() -> void:
	Fixture.floor_body(self)
	Fixture.wall(self, Vector3(-1.2, 1, 0), Vector3(0.16, 2, 4))
	hero = Fixture.actor(self, Vector3(0, 0.002, 0))
	space.register_actor(HERO, hero)
	space.register_actor(RIVAL, Fixture.actor(self, Vector3(6, 0.002, 0)))
	world.add_actor(HERO, &"idle", 100, 100)
	world.add_actor(RIVAL, &"idle", 100, 100)
	world.spatial_step = space.advance
	await get_tree().physics_frame
	_measure_curve("back", Vector3.BACK)
	_measure_curve("diagonal_partial_stick", Vector3(0.3, 0, 0.3))
	_measure_curve("neutral", Vector3.ZERO)
	_measure_curve("wall", Vector3.LEFT)
	_measure_buffered(false)
	_measure_buffered(true)
	_measure_clicks()
	_measure_target_click(HERO,RIVAL,false)
	_measure_target_click(RIVAL,HERO,false)
	_measure_target_click(HERO,RIVAL,true)
	_finish()


func _reset(rival_position := Vector3(6, 0.002, 0)) -> void:
	world.reset()
	space.teleport(HERO, Vector3(0, 0.002, 0))
	space.teleport(RIVAL, rival_position)
	space.drive(HERO, Vector3.ZERO, Vector3.FORWARD)
	world.step([])


func _press(intent: StringName, direction: Vector3, aim := Vector3.ZERO) -> Dictionary:
	return {"actor":HERO, "intent":intent, "pressed":true, "world_direction":direction,
			"aim_direction":aim, "ttl":13}


func _horizontal(value: Vector3) -> Vector3:
	return Vector3(value.x, 0, value.z)


func _check(label: String, passed: bool, evidence: Dictionary) -> void:
	checks.append({"check":label, "passed":passed, "evidence":evidence})


func _measure_curve(label: String, direction: Vector3) -> void:
	_reset()
	var start := hero.position
	var first := world.step([_press(&"dodge", direction)])
	var expected := Vector3.FORWARD if direction.is_zero_approx() else direction.normalized()
	var first_axis: Vector3 = first.spatial.movement[HERO].get("motion_direction", Vector3.ZERO)
	space.drive(HERO, Vector3.LEFT, Vector3.RIGHT)
	var report: Dictionary
	for tick in 15: report = world.step([])
	var travel := _horizontal(hero.position-start)
	var far_side_of_wall := -1.2 + 0.08 + 0.32
	var final_facing := -hero.global_basis.z
	var ok := travel.distance_to(expected*DISTANCE) < TOLERANCE
	if label == "wall": ok = absf(travel.x-far_side_of_wall) < TOLERANCE and absf(travel.z)<TOLERANCE
	_check(label, ok and first_axis.is_equal_approx(expected)
			and final_facing.dot(Vector3.RIGHT)>0.999 and report.actors[HERO].behavior==&"idle",
			{"input":direction,"first_axis":first_axis,"actual_displacement":travel,"distance_m":travel.length(),
			"end_facing":final_facing,"post_start_controls":{"move":Vector3.LEFT,"aim":Vector3.RIGHT}})


func _measure_buffered(during_freeze: bool) -> void:
	_reset(Vector3(0,0.002,-1.5) if during_freeze else Vector3(6,0.002,0))
	var report := world.step([_press(&"attack",Vector3.ZERO)])
	var pressed_step := -1
	var was_frozen := false
	for tick in 40:
		var actor: Dictionary = report.actors[HERO]
		if actor.behavior == &"dodge": break
		var inputs: Array = []
		if pressed_step < 0 and ((during_freeze and actor.freeze>0) or (not during_freeze and actor.frame==18)):
			was_frozen = actor.freeze>0
			inputs.append(_press(&"dodge", Vector3.BACK))
			pressed_step = world.world_step+1
		space.drive(HERO, Vector3.RIGHT, Vector3.FORWARD)
		report = world.step(inputs)
	var committed: bool = report.actors[HERO].behavior==&"dodge" and report.actors[HERO].frame==0
	var commit_step := world.world_step
	var origin := hero.position
	var last_axis := Vector3.ZERO
	var executed := 0
	for tick in 24:
		space.drive(HERO, Vector3.LEFT, Vector3.RIGHT)
		report = world.step([])
		if report.spatial.movement[HERO].has("motion_direction"):
			last_axis = report.spatial.movement[HERO].motion_direction
			executed += 1
		if report.actors[HERO].behavior==&"idle": break
	var travel := _horizontal(hero.position-origin)
	_check("freeze_buffered_cancel" if during_freeze else "buffered_cancel", committed and pressed_step>0
			and pressed_step<commit_step and during_freeze==was_frozen and executed==16
			and last_axis.is_equal_approx(Vector3.BACK) and travel.distance_to(Vector3.BACK*DISTANCE)<TOLERANCE,
			{"pressed_step":pressed_step,"was_frozen":was_frozen,"commit_step":commit_step,
			"executed_steps":executed,"actual_displacement":travel,"last_axis":last_axis})


func _measure_clicks() -> void:
	_reset()
	space.drive(HERO, Vector3.ZERO, Vector3.LEFT)
	var result := world.step([_press(&"attack", Vector3.LEFT, Vector3.RIGHT)])
	var initial_facing := -hero.global_basis.z
	for tick in 12:
		if result.actors[HERO].frame >= 12: break
		result = world.step([])
	# Buffered follow-up receives a new click while the old attack holds its facing.
	result = world.step([_press(&"attack", Vector3.LEFT, Vector3.BACK)])
	for tick in 8:
		result = world.step([])
		if result.actors[HERO].behavior == &"light_follow" and result.actors[HERO].frame == 1: break
	var follow_facing := -hero.global_basis.z
	_check("press_aim_free_and_buffered",initial_facing.dot(Vector3.RIGHT)>0.999
			and follow_facing.dot(Vector3.BACK)>0.999 and result.actors[HERO].behavior==&"light_follow",
			{"current_pointer":Vector3.LEFT,"initial_facing":initial_facing,"follow_facing":follow_facing})


func _measure_target_click(source: StringName, target: StringName, defeat_target: bool) -> void:
	_reset(Vector3(0,0.002,-3.8))
	var attacker := space.bodies[source]
	var opponent := space.bodies[target]
	var at_press := _horizontal(opponent.position-attacker.position).normalized()
	space.drive(source,Vector3.ZERO,at_press)
	var opening := _press(&"attack",Vector3.ZERO,at_press)
	opening.actor=source
	var report := world.step([opening])
	for tick in 12:
		if report.actors[source].frame >= 12: break
		report=world.step([])
	var buffered := opening.duplicate()
	buffered.aim_target=target
	world.step([buffered])
	space.teleport(target,attacker.position-at_press*3.8)
	if defeat_target: world.values.commit(target,0,-100)
	space.drive(source,Vector3.ZERO,Vector3.LEFT)
	for tick in 8:
		report=world.step([])
		if report.actors[source].behavior==&"light_follow": break
	# The opponent moves during the startup step. Its position at step start
	# must win even if its ID is sorted earlier than the attacker's.
	space.drive(target,Vector3.RIGHT,Vector3.RIGHT)
	var at_start := _horizontal(opponent.position-attacker.position).normalized()
	report=world.step([])
	var facing := -attacker.global_basis.z
	var expected := at_press if defeat_target else at_start
	space.teleport(target,attacker.position+Vector3.RIGHT*3.8)
	world.step([])
	var name_suffix := "unavailable" if defeat_target else String(source)+"_attacks"
	_check("buffered_clicked_target_"+name_suffix,
			report.actors[source].behavior==&"light_follow" and report.actors[source].frame==1
			and report.actors[target].defeated==defeat_target and at_start.dot(at_press)<-0.99
			and facing.distance_to(expected)<0.0001 and (-attacker.global_basis.z).distance_to(expected)<0.0001,
			{"target_at_press":at_press,"target_direction_at_start":at_start,"target_unavailable":defeat_target,
			"facing_at_start":facing,"facing_after_second_target_move":-attacker.global_basis.z})


func _finish() -> void:
	var failed := 0
	for check: Dictionary in checks:
		if not check.passed: failed += 1
	var output := "user://phase2-controls"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="): output=arg.trim_prefix("--evidence-dir=")
	var target := ProjectSettings.globalize_path(output).path_join("directional-motion.json")
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var file := FileAccess.open(target,FileAccess.WRITE)
	if file == null:
		get_tree().quit(2)
		return
	var data := {"passed":failed==0,"checks":checks,"tolerance_m":TOLERANCE,"physics_hz":Engine.physics_ticks_per_second,
			"executable":OS.get_executable_path(),"editor_build":OS.has_feature("editor"),"engine":Engine.get_version_info().string}
	file.store_line(JSON.stringify(Recorder.portable(data),"\t"))
	file.close()
	print("DIRECTIONAL_MOTION checks=",checks.size()," failed=",failed," path=",target)
	get_tree().quit(1 if failed else 0)
