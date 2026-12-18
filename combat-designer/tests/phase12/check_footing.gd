extends SceneTree
## Guard locomotion uses the actual root movement, including side and back
## steps. Test in world space so a boot moving with the root cannot pass.
const Golem := preload("res://samples/freestyle/training_golem.gd")
const Punch := preload("res://samples/freestyle/actions/punch.tres")
const Bell := preload("res://samples/freestyle/actions/bell.tres")
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:return
	failures += 1
	printerr("FAIL ",label)


func walk(rig: Golem, velocity: Vector3) -> void:
	var facing := -rig.basis.z
	var travel := rig.basis * velocity / 60.
	var longest_slip := 0.
	var minimum_spread := INF
	var lift := Vector2.ZERO
	var contacts := 0
	for frame in 90:
		var before := [rig._feet[0].global_position,rig._feet[1].global_position]
		rig.position += travel
		rig.pose(&"idle",frame,90,facing,false)
		for i in 2:
			var p := rig._feet[i].global_position
			lift[i] = maxf(lift[i],p.y)
			if p.y < .001 and before[i].y < .001:
				longest_slip = maxf(longest_slip,p.distance_to(before[i]))
				contacts += 1
		minimum_spread = minf(minimum_spread,rig._feet[1].position.x-rig._feet[0].position.x)
	check(lift.x>.08 and lift.y>.08 and minimum_spread>.33,"feet alternate without crossing")
	check(contacts>=86 and longest_slip<.001,"planted boot drift %s at %s" % [longest_slip,velocity])
	for i in 18:rig.pose(&"idle",i,18,facing,false)
	check(rig._feet[0].position.is_equal_approx(Vector3(-.18,0,0)) and
			rig._feet[1].position.is_equal_approx(Vector3(.18,0,0)),"stand after stopping")


func _run() -> void:
	for role in [&"fist",&"bell",&"captain"]:
		var rig := Golem.new()
		root.add_child(rig)
		rig.build(0)
		if role == &"captain":rig.make_captain()
		else:rig.make_guard(Punch if role==&"fist" else Bell)
		rig.rotation.y = .81
		for v: Vector3 in [Vector3.RIGHT*1.6,Vector3.LEFT*1.4,Vector3.BACK*2.4,Vector3.FORWARD*3.5]:
			walk(rig,v)
		var target := rig.basis.z
		var peak := 0.
		for i in 15:
			var old := rig.rotation.y
			rig.pose(&"idle",i,15,target,false)
			peak = maxf(peak,absf(angle_difference(old,rig.rotation.y)))
		check(peak<.25 and (-rig.basis.z).is_equal_approx(target),"turn over several steps")
		if role == &"fist":
			rig.prepare_strike(Punch,17,INF,true)
			rig.pose(&"punch",17,Punch.frame_count,-target,false)
			check((-rig.basis.z).dot(target)>.8,"windup can pivot")
			rig.prepare_strike(Punch,18)
			rig.pose(&"punch",18,Punch.frame_count,-target,false)
			check(rig.basis.z.is_equal_approx(target),"lock uses exact combat facing")
			rig.sample(Punch,21)
			var pose := rig._feet[0].transform
			rig.sample(Punch,3)
			rig.sample(Punch,21)
			check(rig._feet[0].transform.is_equal_approx(pose),"deterministic Editor seek")
		rig.free()
	print("P12 FOOTING checks=",checks," failures=",failures)
	quit(1 if failures else 0)
