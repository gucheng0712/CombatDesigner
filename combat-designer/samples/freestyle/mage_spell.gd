extends RefCounted
## Index is the presence mask. Amounts tune only the corresponding speciality.
const TYPES := [&"fire",&"water",&"earth",&"wind"]
const LABELS := ["火","水","土","风"]
const INKS := [Color("ff7042"),Color("52caff"),Color("ffcf61"),Color("5ef4b0")]
const TITLES := ["","炎枪阵","回流阵","蒸汽帷幕","岩垒阵","熔岩断带","泥沼域","蒸压炉印",
	"风行廊","爆风冲击","冰晶脆化","沸流长廊","升岩风柱","崩岩风轮","回潮壁垒","四相归衡阵"]
const DAMAGE := [0,50,14,22,18,25,17,22,17,31,18,26,24,45,15,32]
const PRESSURE := [0,18,12,14,23,18,22,25,10,14,9,14,24,26,16,25]
var mask := 0
var count := [0,0,0,0]
var title := ""
var damage := 0
var pressure := 0
var radius := 3.0
var duration := 120
var push := 0.0
var travel := 0.0
var protection := 0.
var ink := Color.WHITE

static func color(key: StringName) -> Color:
	var i := TYPES.find(key)
	return INKS[i] if i >= 0 else Color("9af6ff")

static func label(key: StringName) -> String:
	var i := TYPES.find(key)
	return LABELS[i] if i >= 0 else ""

func _init(slots: Array) -> void:
	if slots.size() != 5:return
	var mix := Color.BLACK
	for key: StringName in slots:
		var i := TYPES.find(key)
		assert(i >= 0)
		mask |= 1 << i
		count[i] += 1
		mix += INKS[i]
	title = TITLES[mask]
	ink = Color.from_hsv(mix.h, .72, 1.) if mask != 15 else Color("c0abff")
	var fire: int = count[0]
	var water: int = count[1]
	var earth: int = count[2]
	var wind: int = count[3]
	damage = DAMAGE[mask]+fire*6
	pressure = PRESSURE[mask]+earth*5
	radius = 2.7 + .36*wind
	duration = 110 + 30*water
	if mask in [4,14,15]:protection = .15+earth*.09
	if mask in [9,13,15]:push = .55+wind*.33
	if mask in [8,11]:travel = 1.5+.48*wind
