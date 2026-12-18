extends "flow_route.gd"
## U runs a 450 HP duel. A held heavy uses the same input and charge window
## as a physical right mouse button. No launch, hit or resource is scripted.
const TAPS := {
	49:&"heavy", 81:&"qte", 101:&"light", 116:&"light", 132:&"light",
	147:&"heavy", 194:&"light", 213:&"ward", 222:&"qte", 235:&"light",
	246:&"light", 258:&"light", 270:&"light", 307:&"heavy", 341:&"qte",
	360:&"light", 374:&"light", 382:&"release", 402:&"qte", 419:&"light",
	435:&"light", 453:&"light", 469:&"heavy", 514:&"heavy", 532:&"light",
	547:&"light", 559:&"dodge", 604:&"heavy", 635:&"qte", 655:&"light",
	661:&"release", 683:&"heavy", 727:&"heavy", 745:&"heavy", 796:&"heavy",
	826:&"qte", 846:&"light", 851:&"release", 902:&"light", 915:&"light",
	927:&"heavy", 998:&"jump", 1004:&"light", 1009:&"release",
}
const HOLDS := {49:17, 307:17, 604:17, 796:17}
var release_at := -1

func tick(game: Match) -> StringName:
	var step:=game.world.world_step+1
	if HOLDS.has(step):release_at=step+HOLDS[step]
	game.mage.air.heavy_held=step<release_at
	if step>1100:complete=true
	return TAPS.get(step,&"")
