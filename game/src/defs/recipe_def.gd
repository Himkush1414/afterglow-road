class_name RecipeDef
extends RefCounted
## One entry of recipes.json (04 §1.2), built from checked data.

## Where the pieces of buildings are listed, apart from what hands make.
const BUILDING := &"build"

var id: StringName
var output: StringName
var qty: int
## &"hand" or a build piece id.
var station: StringName
## Any one of these tool classes is needed; empty = none.
var tool_classes: Array[StringName] = []
## Slots of options; each option is {"item": id, "qty": int} (read-only).
var inputs: Array = []
var time: float
var time_unit: StringName
## Any one entry unlocks: "start", "item:<id>", "station:<id>".
var unlock: PackedStringArray = []
## [{"item": id, "qty": int}] (read-only).
var byproducts: Array = []
## The build piece it sets up instead of making an item (&"": none).
var piece: StringName
## Text key of that piece's name.
var piece_name := ""


## The recipe that sets up `p`: known as soon as anything it costs is met.
static func for_piece(p: PieceDef) -> RecipeDef:
	var r := RecipeDef.new()
	r.id = StringName("piece_" + String(p.id))
	r.piece = p.id
	r.piece_name = p.name_key
	r.qty = 1
	r.station = BUILDING if Structure.PLACES.has(p.slot) else &"hand"
	if p.tool_class != &"":
		r.tool_classes.append(p.tool_class)
	r.inputs = p.cost
	r.time = 1.0
	r.time_unit = &"s"
	for options: Array in p.cost:
		for o: Dictionary in options:
			r.unlock.append("item:" + str(o.item))
	return r


static func from_dict(d: Dictionary) -> RecipeDef:
	var r := RecipeDef.new()
	r.id = d.id
	r.output = d.output
	r.qty = int(d.qty)
	r.station = d.station
	for t: String in d.tool_class:
		r.tool_classes.append(StringName(t))
	r.inputs = d.inputs
	r.time = d.time
	r.time_unit = d.time_unit
	r.unlock = PackedStringArray(d.unlock)
	r.byproducts = d.byproducts
	return r
