extends "flow_route.gd"
## O plays the four releases against the default elite, including one resisted shot.
const TAPS := {
	# Store water during the parry stagger, dodge the overhead and freeze
	# the following sweep. Break ice, dive after wind and pin with earth.
	73:&"ward",84:&"qte",98:&"heavy",116:&"light",129:&"light",
	218:&"dodge",229:&"qte",247:&"light",260:&"light",274:&"light",288:&"light",
	316:&"release",330:&"breaker",364:&"release",378:&"pierce",
	403:&"heavy",421:&"heavy",445:&"release",
	# Catch the outward fire blast before it reaches the edge.
	458:&"light",470:&"light",483:&"heavy",506:&"release",525:&"pierce",
	559:&"ward",570:&"qte",
	# Save wind through the next finisher. Chase with X so the spear
	# contact enables the queued earth shot before the target lands.
	582:&"light",594:&"light",607:&"light",619:&"light",650:&"heavy",
	669:&"heavy",695:&"release",719:&"qte",740:&"release",822:&"ward",
	834:&"qte",844:&"light",856:&"light",870:&"heavy",962:&"release",1000:&"breaker",1030:&"finish",
}

func tick(game: Match) -> StringName:
	var step := game.world.world_step+1
	if step>1110:complete=true
	return TAPS.get(step,&"")
