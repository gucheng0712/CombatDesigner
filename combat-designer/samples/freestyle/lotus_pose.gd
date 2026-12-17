@tool
extends RefCounted
## The match drives both capsules. All rotations are about the victim's belt,
## in attacker space, so the wrists stay locked even when facing diagonally.
const IMPACT := 19
const INVERT := 6
const RELEASE := 8
const OFFSET := Vector3(0, 0, -.75)
const BELT := Vector3(0, .645, -.75)
const CHEST := Vector3(0, .79, 0)
const CONTACT_Y := .875


static func spin(frame: int) -> float:
	var t := clampf(frame / float(IMPACT), 0., 1.)
	return 2. * TAU * t * (.32 + .68 * t)


static func turn(frame: int, victim: bool) -> Transform3D:
	var flip := smoothstep(0, INVERT, frame)
	var roll := PI * flip
	var pivot := BELT
	pivot.y = lerpf(BELT.y, CONTACT_Y + CHEST.y - BELT.y, flip)
	if frame < INVERT:
		pivot.y += .22 * sin(PI * frame / INVERT)
	var anchor := BELT
	if not victim and frame > IMPACT:
		# Cartwheel clear of the helmet, then plant beside the target.
		var release := smoothstep(IMPACT, IMPACT + RELEASE, frame)
		roll += PI * release
		anchor -= OFFSET
		pivot = (pivot - OFFSET).lerp(anchor, release) + Vector3(.16, .22, .42) * sin(PI * release)
	var axes := Basis(Vector3.UP, spin(frame)) * Basis(Vector3.BACK, roll)
	var pair := Transform3D(axes, pivot - axes * anchor)
	if not victim:return pair
	var partner := Transform3D(Basis(Vector3.UP, PI), OFFSET)
	return partner.inverse() * pair * partner


static func topple(age: int, elite: bool) -> Transform3D:
	# Only after contact: spend the remaining half-turn tipping onto the
	# back. Roll the helmet over its bevel instead of swinging it through Y=0.
	var fall := smoothstep(0, RELEASE, age)
	var tip := .5 * PI * fall
	var axes := Basis(Vector3.UP, PI * fall) * Basis(Vector3.BACK, PI) * Basis(Vector3.RIGHT, -tip)
	var depth := .445 if elite else .35
	var at := Vector3(0, CONTACT_Y * cos(tip) + depth * sin(tip) - .085 * sin(2. * tip), .23 * fall)
	return Transform3D(axes, at - axes * CHEST)
