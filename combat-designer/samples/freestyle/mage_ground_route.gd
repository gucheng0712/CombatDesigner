extends "flow_route.gd"
## I plays only key presses against the same full-health B opponent.
## Each direction is sampled on the input tick, including buffered cancels.
const TAPS := {
	63:&"light", 74:&"ward", 84:&"qte", 103:&"pierce", 120:&"light",
	132:&"light", 144:&"heavy", 187:&"dodge", 200:&"qte", 216:&"release",
	232:&"pierce", 255:&"heavy", 275:&"light", 290:&"light", 330:&"light",
	# Cancel the heavy windup into ice before the first flurry punch.
	343:&"light", 356:&"heavy", 414:&"heavy", 422:&"release", 435:&"breaker", 523:&"ward",
	536:&"qte", 554:&"pierce", 570:&"light", 582:&"light", 596:&"light",
	608:&"light", 626:&"release", 727:&"dodge", 744:&"qte", 761:&"heavy",
	782:&"heavy", 810:&"release", 827:&"pierce", 853:&"light", 865:&"light",
	880:&"ward", 895:&"qte", 911:&"release", 940:&"finish",
}
const MOVES := {
	84:Vector3.RIGHT, 120:Vector3.LEFT, 144:Vector3.RIGHT,
	200:Vector3.BACK, 330:Vector3.BACK, 343:Vector3.BACK,
	356:Vector3.RIGHT, 536:Vector3.LEFT, 570:Vector3.BACK+Vector3.RIGHT,
	582:Vector3.BACK+Vector3.RIGHT, 596:Vector3.BACK+Vector3.RIGHT, 608:Vector3.LEFT,
	744:Vector3.LEFT,
}
var direction := Vector3.ZERO

func tick(game: Match) -> StringName:
	var step:=game.world.world_step+1
	direction=MOVES.get(step,Vector3.ZERO)
	if step>1100:complete=true
	return TAPS.get(step,&"")
