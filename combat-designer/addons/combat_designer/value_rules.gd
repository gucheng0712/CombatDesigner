extends RefCounted

## Replace this object to supply project-owned stamina, health and damage rules.
## Trial operations must have no side effects. Only the world requests commits.
var _balances: Dictionary = {}


func reset() -> void:
	_balances.clear()


func add_actor(id: StringName, stamina: int, health: int) -> void:
	_balances[id] = {"stamina": stamina, "health": health}


func remove_actor(id: StringName) -> void:
	_balances.erase(id)


func stamina(id: StringName) -> int:
	return int(_balances[id].stamina)


func health(id: StringName) -> int:
	return int(_balances[id].health)


func can_pay(_id: StringName, available: int, cost: int) -> bool:
	return available >= cost


## A settled result may supply health_loss separately from the damage reported
## on hit and block events. By default the full damage is deducted.
func evaluate_contact(contact: Dictionary, available: int, effects: Dictionary) -> Dictionary:
	if effects.has(&"invulnerable"):
		return {"kind": "immune", "settles": false}
	var block_cost := maxi(0, int(contact.get("block_cost", 0)))
	var blocked: bool = contact.get("blocked", false) or effects.has(&"guard")
	blocked = blocked and available >= block_cost and bool(contact.get("guardable", true)) and bool(contact.get("guard_front", true))
	var damage := maxi(0, int(contact.get("damage", 0)))
	if blocked:
		damage = maxi(0, int(contact.get("guard_damage", 0)))
	return {
		"kind": "block" if blocked else "hit", "settles": true,
		"stamina_cost": block_cost if blocked else 0, "damage": damage,
		"interrupt": not blocked and bool(contact.get("interrupt", false)),
	}


func commit(id: StringName, stamina_delta: int, health_delta: int) -> void:
	var balance: Dictionary = _balances[id]
	balance.stamina = maxi(0, int(balance.stamina) + stamina_delta)
	balance.health = maxi(0, int(balance.health) + health_delta)
