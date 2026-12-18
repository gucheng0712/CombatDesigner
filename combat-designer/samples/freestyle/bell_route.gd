extends "flow_route.gd"
## Each role sees the same encounter. Screen-relative movement and normal
## one-tap inputs only. All AI, costs, collisions and animations stay live.
var direction := Vector3.ZERO

# Deflect, evade the locked drop, pull both guards into a shared launcher.
const IRIS := {
	19:&"guard",34:&"attack",70:&"dodge",99:&"attack",117:&"attack",144:&"pull",
	179:&"rise",200:&"storm",215:&"attack",233:&"attack",248:&"attack",267:&"storm",
}
# The decoy draws the bell. Leave the stunned fist behind and cut the ringer
# down, then use the second substitution to set up the airborne finisher.
const SHADOW := {
	16:&"substitute",39:&"stealth",88:&"attack",101:&"attack",117:&"attack",
	151:&"attack",164:&"attack",179:&"attack",241:&"attack",253:&"attack",
	267:&"attack",325:&"attack",337:&"attack",351:&"attack",400:&"substitute",
	421:&"attack",438:&"launch",466:&"launch",516:&"attack",
}
# Trade the first bell for a fire collision. Freeze the ringer, then
# deflect the next punch to launch the guard before plunging on the ringer.
const MAGE := {
	1:&"light",15:&"light",31:&"heavy",51:&"release",90:&"heavy",107:&"light",
	125:&"light",147:&"release",216:&"ward",228:&"qte",243:&"qte",259:&"light",
	274:&"light",290:&"light",308:&"heavy",340:&"pierce",363:&"light",
	378:&"light",396:&"heavy",
}

func tick(game: Match) -> StringName:
	var step := game.world.world_step + 1
	# A designer's modified graph can diverge. Return control on timeout.
	if step > 660:complete = true
	direction = Vector3.ZERO
	if game.mage:
		if step == 228:direction = Vector3.LEFT
		return MAGE.get(step,&"")
	if game.assassin:
		if step >= 74 and step < 89:direction = Vector3.RIGHT
		return SHADOW.get(step,&"")
	if step >= 70 and step < 79:direction = Vector3.RIGHT
	return IRIS.get(step,&"")
