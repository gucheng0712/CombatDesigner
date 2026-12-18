extends SceneTree
## Pose continuity through actual cancel points and a concurrent airborne cast.
const View=preload("res://samples/freestyle/flow_view.gd")
const Mage=preload("res://samples/freestyle/mage.tres")
var checks:=0
var failures:=0

func _initialize() -> void:call_deferred("_run")

func check(ok: bool,note: String) -> void:
	checks+=1
	if ok:return
	failures+=1
	printerr("FAIL ",note)

func _pose(actor: View,action: StringName,tick: int,air:=false) -> void:
	actor.pose(action,tick,Mage.graph.node_for(action).definition.frame_count,Vector3.FORWARD,air)

func _ground(actor: View,move: StringName,tick: int,bolt: StringName) -> void:
	var m:=actor.mage
	_pose(actor,move,tick)
	var point:=m.blade_tip()
	var wrist:=m.palm()
	var toe:=m.boots[0].global_position
	_pose(actor,bolt,0)
	check(point.distance_to(m.blade_tip())<.12 and wrist.distance_to(m.palm())<.04
		and toe.distance_to(m.boots[0].global_position)<.02,"carry into "+String(bolt))
	for i in range(1,4):_pose(actor,bolt,i)
	wrist=m.palm()
	check(wrist.z< -1. and m.torso.rotation.y< -.8,"open palm and turn into "+String(bolt))
	check(m.arms[0].basis.y.length()<.34 and m.sleeves[0].basis.y.length()<.34,"natural reach")
	for i in range(4,8):_pose(actor,bolt,i)
	check(m.palm().z>wrist.z+.1 and m.blade_tip().z>1.,"recoil with the point behind")
	point=m.blade_tip()
	wrist=m.palm()
	_pose(actor,&"point",0)
	check(wrist.distance_to(m.palm())<.04 and point.distance_to(m.blade_tip())<.12,"cancel cast back to jab")
	for i in range(1,7):_pose(actor,&"point",i)
	check(m.blade_tip().z< -1.5,"follow-up reaches full extension")

func _air(actor: View,base: View,move: StringName,at: int) -> void:
	var m:=actor.mage
	base._clock=actor._clock # Sample the same breathing phase.
	m.begin_release()
	for i in 14:
		_pose(actor,move,at+i,true)
		_pose(base,move,at+i,true)
		check(m.blade_tip().is_equal_approx(base.mage.blade_tip())
			and m.boots[0].transform.is_equal_approx(base.mage.boots[0].transform),"spear and legs keep moving")
		if i==4:
			check(m.palm().distance_to(base.mage.palm())>.2 and m.release_age==4,"cast visible in "+String(move))
	check(m.palm().is_equal_approx(base.mage.palm()) and m.torso.transform.is_equal_approx(base.mage.torso.transform),
		"grip returns on "+String(move))

func _run() -> void:
	var actor:=View.new()
	var base:=View.new()
	for view: View in [actor,base]:
		root.add_child(view)
		view.build(true,0,false,true)
	_ground(actor,&"weight",8,&"bolt_water")
	_ground(actor,&"whorl",12,&"bolt_fire")
	_ground(actor,&"stone",24,&"bolt_wind")
	_ground(actor,&"riposte",12,&"bolt_earth")
	_pose(actor,&"bolt_wind",22)
	for i in 4:_pose(actor,&"idle",0)
	check(actor.mage._cast_start.is_empty(),"single-frame idle clears the cast transition")
	_air(actor,base,&"sky_spin",5)
	_air(actor,base,&"sky_arc",3)
	actor.free()
	base.free()
	print("MAGE_CAST_POSE checks=",checks," failures=",failures)
	quit(1 if failures else 0)
