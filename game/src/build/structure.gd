class_name Structure
extends RefCounted
## One building of the player: pieces in the slots of a grid (16 §3). The
## grid's cells are 2 m x 3 m x 2 m; cell (i, j, k) spans local x 2i..2i+2,
## z 2j..2j+2 and y 3k..3k+3, and the top of the foundations is y = 0. The
## south side of a cell is the north edge of the next one, so every wall,
## tile and pillar has exactly one key. What a piece rests on is Support's
## business, looks and collision are the owner's.

## What a key's fourth number says: which place of the cell it is.
enum Place { TILE, NORTH, WEST, CORNER, ROOF, STAIRS, HANGS_NORTH, HANGS_WEST }

const CELL := Vector3(2.0, 3.0, 2.0)
const MAX_PIECES := 600
## Directions 0..3 of roofs and stairs: they rise north, east, south, west.
const WAYS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
## The slots of the piece table and the places they may take.
const PLACES := {
	&"cell_floor": [Place.TILE],
	&"edge": [Place.NORTH, Place.WEST],
	&"corner": [Place.CORNER],
	&"cell_roof": [Place.ROOF],
	&"cell_stairs": [Place.STAIRS],
	&"door": [Place.HANGS_NORTH, Place.HANGS_WEST],
	&"window": [Place.HANGS_NORTH, Place.HANGS_WEST],
}


## A piece in its slot.
class Piece:
	var uid := 0
	var def: PieceDef
	## (i, j, k, Place).
	var key := Vector4i.ZERO
	var dir := 0
	var hp := 0.0
	var stage := 0
	var ready_gmin := 0.0
	## What was paid for it: [{"item", "qty"}, ...].
	var paid: Array = []
	var state := {}


var uid := 0
## Where the grid's corner (local zero) is, and which way it faces.
var xform := Transform3D.IDENTITY
## Key -> Piece.
var pieces := {}


## Whether a piece of `def` may take the kind of place `key` names.
static func fits(def: PieceDef, key: Vector4i) -> bool:
	return key.w in (PLACES.get(def.slot, []) as Array)


## The local place of `key`: the middle of its lower side, turned so that a
## wall runs along x (direction 1: from its other end) and what has a
## direction rises towards -z.
static func place(key: Vector4i, dir := 0) -> Transform3D:
	var at := Vector3(key.x, key.z, key.y) * CELL
	match key.w:
		Place.TILE:
			return Transform3D(Basis.IDENTITY, at + Vector3(1.0, 0.0, 1.0))
		Place.NORTH, Place.HANGS_NORTH:
			return Transform3D(Basis(Vector3.UP, PI * dir), at + Vector3(1.0, 0.0, 0.0))
		Place.WEST, Place.HANGS_WEST:
			return Transform3D(Basis(Vector3.UP, PI * (0.5 + dir)), at + Vector3(0.0, 0.0, 1.0))
		Place.ROOF, Place.STAIRS:
			return Transform3D(Basis(Vector3.UP, -PI * 0.5 * dir), at + Vector3(1.0, 0.0, 1.0))
	return Transform3D(Basis.IDENTITY, at)


## The place of `key` in the world.
func world_place(key: Vector4i, dir := 0) -> Transform3D:
	return xform * place(key, dir)


## All keys a piece at `key` keeps for itself: stairs also fill the next cell.
static func covered(key: Vector4i, dir := 0) -> Array[Vector4i]:
	if key.w != Place.STAIRS:
		return [key]
	var way := WAYS[dir]
	return [key, key + Vector4i(way.x, way.y, 0, 0)]


## The piece that fills the place `key`, or null.
func at(key: Vector4i) -> Piece:
	return pieces.get(key)


## Why `def` cannot go to `key`: "" when it can, "full", "slot" or "taken".
## The ground, what holds it and who pays are for others to ask.
func refusal(def: PieceDef, key: Vector4i, dir := 0) -> String:
	if pieces.size() >= MAX_PIECES:
		return "full"
	# Foundations lie on the ground, every other tile above it.
	if not fits(def, key) or (key.w == Place.TILE and (key.z == 0) != (def.support_base > 0.0)):
		return "slot"
	for k in covered(key, dir):
		if pieces.has(k):
			return "taken"
	if key.w == Place.STAIRS:
		for k in covered(key, dir):  # the way up needs its opening
			if pieces.has(Vector4i(k.x, k.y, k.z + 1, Place.TILE)):
				return "taken"
	if key.w == Place.TILE and _stairs_below(key):
		return "taken"
	return ""


## Puts a new piece of `def` at `key`; null when refusal() has a reason.
func put(def: PieceDef, key: Vector4i, dir := 0, paid: Array = [], piece_uid := 0) -> Piece:
	if refusal(def, key, dir) != "":
		return null
	var p := Piece.new()
	p.uid = piece_uid
	p.def = def
	p.key = key
	p.dir = dir
	p.hp = def.hp
	p.stage = def.stages
	p.paid = paid
	for k in covered(key, dir):
		pieces[k] = p
	return p


## Takes `p` out of the structure.
func remove(p: Piece) -> void:
	for k in covered(p.key, p.dir):
		if pieces.get(k) == p:
			pieces.erase(k)


## Every piece once (stairs have two keys).
func all() -> Array[Piece]:
	var out: Array[Piece] = []
	for key: Vector4i in pieces:
		var p: Piece = pieces[key]
		if p.key == key:
			out.append(p)
	return out


func to_save() -> Array:
	var out := []
	for p in all():
		(
			out
			. append(
				{
					"uid": p.uid,
					"def": String(p.def.id),
					"at": [p.key.x, p.key.y, p.key.z, p.key.w],
					"dir": p.dir,
					"hp": p.hp,
					"stage": p.stage,
					"ready_gmin": p.ready_gmin,
					"paid": p.paid,
					"state": p.state,
				}
			)
		)
	return out


## Fills an empty structure from `saved`; `def_of` is Callable(id) -> PieceDef
## (null: unknown). Returns what was paid for pieces that found no place, so
## that nothing is lost (16 §15).
func load_save(saved: Array, def_of: Callable) -> Array:
	var lost := []
	for d: Dictionary in saved:
		var def: PieceDef = def_of.call(StringName(d.def))
		var k: Array = d.at
		var key := Vector4i(int(k[0]), int(k[1]), int(k[2]), int(k[3]))
		var p := put(def, key, int(d.dir), d.paid, int(d.uid)) if def != null else null
		if p == null:
			lost.append_array(d.paid)
			continue
		p.hp = float(d.hp)
		p.stage = int(d.stage)
		p.ready_gmin = float(d.ready_gmin)
		p.state = d.state
	return lost


## Whether stairs of the level below come up through tile `key`.
func _stairs_below(key: Vector4i) -> bool:
	return pieces.has(Vector4i(key.x, key.y, key.z - 1, Place.STAIRS))
