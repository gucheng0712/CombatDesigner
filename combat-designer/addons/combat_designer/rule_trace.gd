extends RefCounted
## Bounded ring of actual runtime decisions, in insertion order.
var capacity: int = 0:
	set(value):
		var keep := records()
		capacity = maxi(value, 0)
		clear()
		for entry: Dictionary in keep:
			append(entry)
var truncated := false
var _rows: Array[Dictionary] = []
var _head := 0

func append(entry: Dictionary) -> void:
	if capacity <= 0:
		return
	if _rows.size() < capacity:
		_rows.append(entry)
	else:
		truncated = true
		_rows[_head] = entry
		_head = (_head + 1) % capacity

func records() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for index: int in _rows.size():
		result.append(_rows[(index + _head) % _rows.size()].duplicate(true))
	return result

func clear() -> void:
	_rows.clear()
	_head = 0
	truncated = false
