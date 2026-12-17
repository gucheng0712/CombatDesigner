@tool
extends RefCounted
## Pure world-space motion shared by ArenaSpace and the paired pose sampler.
const Lotus = preload("lotus_pose.gd")
const PASS_REACH := 2.0
const UPPER_REACH := 1.28


static func turns_back(action: StringName, age: int) -> bool:
	return age >= (2 if action == &"kick3" else 5)


static func exit_steps(action: StringName) -> int:
	return 4 if action == &"kick3" else 5


static func pass_point(action: StringName, frame: int, hit: int, axis: Vector3,
		center: Vector3, start_gap: float, entry_y: float) -> Vector3:
	var age := frame-hit
	var upper := action == &"kick3"
	var side := axis.cross(Vector3.UP)
	var reach := .55 if upper else .90
	if age<=0:
		var t := float(frame+1)/(hit+1)
		var point := center + axis*lerpf(start_gap,-reach,t*t)
		if upper:
			# Drop underneath before firing upwards. A low launch must not
			# let the pursuit touch the floor and start a new ground combo.
			point.y += lerpf(entry_y,-.55,t)-.95*sin(PI*t)
			point.y = maxf(.28,point.y)
		else:
			point.y += entry_y*pow(1.-t,1.72)
		return point

	# Continue beyond the strike, then face back towards the original
	# victim. The last pass is steeper and ends closer, ready for a catch.
	var exit_frame := exit_steps(action)
	var t := minf(1.,float(age)/exit_frame)
	var point := center + axis*lerpf(-reach,UPPER_REACH if upper else PASS_REACH,1.-pow(1.-t,1.6))
	point += side*(.36*sin(PI*t))
	if upper:
		point.y += lerpf(-.55,.27,t)
	else:
		point.y += (.33 if action==&"kick1" else -.21)*sin(PI*t)
	return point


static func close_point(p: Vector3, target: Vector3, next_y: float, facing: Vector3, left: int) -> Vector3:
	var toward := (target-p).slide(Vector3.UP)
	var lift := pow((left-1.)/left,1.72)
	var point := p + (toward + facing * Lotus.OFFSET.z) / left
	point.y = next_y - (target.y-p.y)*lift
	return point


static func drop_height(apex: float, frame: int) -> float:
	var fraction := clampf(float(frame-Lotus.INVERT)/(Lotus.IMPACT-Lotus.INVERT),0.,1.)
	return apex*(1.-fraction*fraction)
