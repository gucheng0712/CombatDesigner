@tool
class_name CDExtensionType
extends RefCounted

## Context and parameters are snapshots. Only committed effects may own host state.
func validate(_parameters: Dictionary) -> String:
	return ""

func evaluate(_context: Dictionary, _parameters: Dictionary) -> Dictionary:
	return {"passed": true}

func on_event(_context: Dictionary, _parameters: Dictionary) -> Dictionary:
	return {}

func on_begin(_context: Dictionary, _parameters: Dictionary) -> Variant:
	return null

func on_end(_context: Dictionary, _parameters: Dictionary, _token: Variant) -> void:
	pass
