extends RefCounted

const Fixtures = preload("res://tests/phase1/fixtures.gd")
const World = preload("res://addons/combat_designer/world.gd")
const STEP_COUNT: int = 180

var world: World
var tick: int = 0


func _init() -> void:
	reset()


func reset() -> void:
	# Preserve the signed T10 scenario's order across executables.
	world = Fixtures.new_world([], [&"dummy", &"hero"])
	world.add_actor("hero", "idle")
	world.add_actor("dummy", "idle")
	tick = 0


func advance() -> Dictionary:
	tick += 1
	var inputs: Array = []
	var contacts: Array = []
	match tick:
		1:
			inputs.append(Fixtures.input("hero", "attack"))
		11:
			contacts.append(Fixtures.touch("hero", "dummy", "strike_a", {"damage": 1, "attacker_freeze": 4}))
		13:
			inputs.append(Fixtures.input("hero", "dodge", 30))
	return world.step(inputs, contacts)


static func check_run(steps: Array) -> Array[String]:
	var errors: Array[String] = []
	if steps.size() != STEP_COUNT:
		errors.append("Expected %d complete world steps, got %d" % [STEP_COUNT, steps.size()])
		return errors
	for index in range(steps.size()):
		var row: Dictionary = steps[index]
		if row.get("step") != index + 1:
			errors.append("Missing or disordered world step at %d" % (index + 1))
			return errors
	if Fixtures.frames(steps.slice(0, 1), "hero", "frame", "light_attack") != [0]:
		errors.append("Expected free start on world step 1")
	if Fixtures.events(steps.slice(10, 11), "dummy", "hit", "strike_a").size() != 1:
		errors.append("Expected hit on world step 11")
	if not Fixtures.events(steps.slice(11, 15), "hero", "frame").is_empty():
		errors.append("Expected no hero frame on frozen world steps 12 through 15")
	if Fixtures.events(steps.slice(12, 13), "hero", "input", "dodge").size() != 1:
		errors.append("Expected buffered dodge on frozen world step 13")
	if Fixtures.events(steps.slice(24, 25), "hero", "input_consume", "dodge").size() != 1:
		errors.append("Expected dodge cancel on world step 25 after attack frame 20")
	if Fixtures.frames(steps.slice(25, 26), "hero", "frame", "dodge") != [0]:
		errors.append("Expected dodge frame 0 on world step 26")
	return errors
