extends RefCounted

static func portable(value: Variant) -> Variant:
	if value is Vector3:
		return [value.x, value.y, value.z]
	if value is Vector2:
		return [value.x, value.y]
	if value is Dictionary:
		var converted := {}
		for key: Variant in value:
			converted[str(key)] = portable(value[key])
		return converted
	if value is Array:
		var converted: Array = []
		for item: Variant in value:
			converted.append(portable(item))
		return converted
	return value
