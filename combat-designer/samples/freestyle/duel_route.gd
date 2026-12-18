extends "flow_route.gd"
## Play the B duel with the same ordinary taps, guard holds and screen-relative
## movement used by the independent keyboard/mouse replays in duel_check.gd.
const IRIS := {
	68:&"guard", 89:&"attack", 128:&"attack", 143:&"attack", 144:&"attack",
	162:&"attack", 163:&"attack", 257:&"guard", 278:&"attack",
	389:&"dodge", 413:&"rise", 434:&"storm", 449:&"attack", 450:&"attack",
	465:&"attack", 482:&"attack", 505:&"jump", 511:&"attack", 526:&"attack",
	543:&"attack", 566:&"storm", 592:&"burst", 633:&"burst",
	695:&"hold", 730:&"lower", 749:&"hold", 786:&"lower", 800:&"guard", 818:&"attack",
	854:&"dodge", 938:&"dodge", 1008:&"rise", 1029:&"storm", 1044:&"attack", 1045:&"attack",
	1060:&"attack", 1077:&"attack", 1100:&"jump", 1106:&"attack", 1121:&"attack",
}
# Riposte keeps the enemy in reach. Make space with a retreating roll,
# draw the committed leap, then dodge through and turn to punish.
const IRIS_MOVE := {381:Vector3.RIGHT, 389:Vector3.LEFT, 394:Vector3.ZERO,
	687:Vector3.LEFT, 695:Vector3.ZERO, 854:Vector3.LEFT, 888:Vector3.ZERO,
	938:Vector3.RIGHT, 984:Vector3.LEFT, 1008:Vector3.ZERO}
const SHADOW := {
	69:&"substitute", 91:&"attack", 108:&"launch", 136:&"launch", 186:&"attack",
	239:&"attack", 251:&"attack", 262:&"dodge", 281:&"attack", 294:&"attack", 308:&"attack",
	330:&"dodge", 347:&"stealth", 367:&"stealth", 408:&"attack", 420:&"attack",
	433:&"attack", 455:&"dodge", 558:&"substitute", 578:&"attack", 593:&"attack",
	605:&"launch", 633:&"launch", 660:&"attack", 712:&"attack", 723:&"dodge",
	809:&"dodge", 826:&"stealth", 840:&"attack", 855:&"attack", 867:&"launch",
	895:&"launch", 946:&"attack",
}
const SHADOW_MOVE := {
	262:Vector3.RIGHT, 266:Vector3.ZERO, 330:Vector3.LEFT+Vector3.BACK, 335:Vector3.ZERO,
	478:Vector3.LEFT, 504:Vector3.LEFT+Vector3.FORWARD, 508:Vector3.FORWARD, 523:Vector3.ZERO,
	745:Vector3.RIGHT, 767:Vector3.ZERO, 809:Vector3.LEFT, 813:Vector3.ZERO,
}
const FLURRY := {1:&"hold", 32:&"lower", 44:&"guard", 66:&"attack", 144:&"guard", 164:&"attack"}
var direction := Vector3.ZERO


func tick(game: Match) -> StringName:
	var step := game.world.world_step + 1
	var flurry := game.duel.opening == &"flurry"
	# A modified graph may diverge. Never leave a player watching an idle pilot.
	if step > (180 if flurry else 1200):
		complete = true
		direction = Vector3.ZERO
		return &""
	var taps := FLURRY if flurry else (SHADOW if game.is_assassin() else IRIS)
	var moves := SHADOW_MOVE if game.is_assassin() else IRIS_MOVE
	direction = moves.get(step,direction)
	var intent: StringName = taps.get(step,&"")
	if intent in [&"hold",&"lower"]:
		game.guard_held = intent == &"hold"
		return &"guard" if game.guard_held else &""
	return intent
