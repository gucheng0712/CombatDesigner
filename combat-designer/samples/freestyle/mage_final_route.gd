extends "flow_route.gd"
## Y is shared by the playable duel and Editor Test. Inputs only.
const TAPS := {
	34:&"heavy",54:&"heavy",111:&"ward",120:&"qte",137:&"qte",153:&"light",
	168:&"light",174:&"release",197:&"pierce",227:&"heavy",244:&"release",
	316:&"pierce",328:&"light",340:&"light",352:&"light",364:&"light",
	381:&"dodge",395:&"qte",435:&"heavy",469:&"qte",487:&"light",501:&"light",
	508:&"release",529:&"qte",547:&"light",563:&"light",580:&"light",596:&"heavy",
	622:&"light",650:&"heavy",670:&"light",684:&"light",721:&"dodge",750:&"dodge",
	813:&"ward",823:&"qte",840:&"qte",856:&"light",
	861:&"release",881:&"heavy",908:&"pierce",946:&"finish",
}
const MOVES := {120:Vector3.RIGHT,227:Vector3.RIGHT,381:Vector3.BACK+Vector3.RIGHT,
	395:Vector3.LEFT,721:Vector3.LEFT,750:Vector3.LEFT,823:Vector3.RIGHT}
const HOLDS := {435:17}
var direction:=Vector3.ZERO
var release_at:=-1

func tick(game: Match) -> StringName:
	var step:=game.world.world_step+1
	direction=MOVES.get(step,Vector3.ZERO)
	if HOLDS.has(step):release_at=step+HOLDS[step]
	game.mage.air.heavy_held=step<release_at
	if step>1100:complete=true
	return TAPS.get(step,&"")
