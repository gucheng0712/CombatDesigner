extends "flow_route.gd"
## P plays ordinary button presses against the unmodified default B opponent.
const TAPS := {
	73:&"ward", 84:&"qte", 96:&"light", 108:&"light", 121:&"heavy",
	145:&"release", 191:&"heavy", 212:&"heavy", 256:&"infuse", 289:&"heavy",
	307:&"light", 323:&"light", 357:&"light", 369:&"light", 381:&"light",
	393:&"light", 440:&"dodge", 454:&"qte", 520:&"ward", 530:&"qte",
	550:&"heavy", 572:&"heavy", 617:&"light", 630:&"light", 645:&"heavy",
	698:&"heavy", 718:&"light", 734:&"light", 781:&"ward", 794:&"qte",
	819:&"weave", 889:&"breaker", 941:&"heavy", 959:&"light", 975:&"light",
	1010:&"finish",
}

func tick(game: Match) -> StringName:
	var step := game.world.world_step+1
	if step>1140:complete=true
	return TAPS.get(step,&"")
