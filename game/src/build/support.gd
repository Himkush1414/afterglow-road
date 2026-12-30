class_name Support
extends RefCounted
## What holds a building up (16 §4). Foundations have their own value; every
## other piece has the best of what its neighbours have less its own cost:
## support_v when the neighbour is under it, support_h when it is beside it.
## A piece with nothing left cannot be placed, and falls when it loses what
## held it. A piece that is not finished yet (wet cement) holds nothing.

const P := Structure.Place
## Per kind of place what can hold it from below, as (cell offset, Place).
const UNDER := {
	P.TILE:
	[
		Vector4i(0, 0, -1, P.NORTH),
		Vector4i(0, 1, -1, P.NORTH),
		Vector4i(0, 0, -1, P.WEST),
		Vector4i(1, 0, -1, P.WEST),
		Vector4i(0, 0, -1, P.CORNER),
		Vector4i(1, 0, -1, P.CORNER),
		Vector4i(0, 1, -1, P.CORNER),
		Vector4i(1, 1, -1, P.CORNER),
	],
	P.NORTH: [Vector4i(0, 0, 0, P.TILE), Vector4i(0, -1, 0, P.TILE), Vector4i(0, 0, -1, P.NORTH)],
	P.WEST: [Vector4i(0, 0, 0, P.TILE), Vector4i(-1, 0, 0, P.TILE), Vector4i(0, 0, -1, P.WEST)],
	P.CORNER:
	[
		Vector4i(0, 0, 0, P.TILE),
		Vector4i(-1, 0, 0, P.TILE),
		Vector4i(0, -1, 0, P.TILE),
		Vector4i(-1, -1, 0, P.TILE),
		Vector4i(0, 0, -1, P.CORNER),
	],
	P.ROOF:
	[
		Vector4i(0, 0, 0, P.TILE),
		Vector4i(0, 0, -1, P.NORTH),
		Vector4i(0, 1, -1, P.NORTH),
		Vector4i(0, 0, -1, P.WEST),
		Vector4i(1, 0, -1, P.WEST),
	],
	P.STAIRS: [Vector4i(0, 0, 0, P.TILE)],
	P.HANGS_NORTH: [Vector4i(0, 0, 0, P.NORTH)],
	P.HANGS_WEST: [Vector4i(0, 0, 0, P.WEST)],
}
## Places that also hold each other from the side.
const BESIDE: Array[Vector4i] = [
	Vector4i(0, -1, 0, 0), Vector4i(1, 0, 0, 0), Vector4i(0, 1, 0, 0), Vector4i(-1, 0, 0, 0)
]
## Within a level tiles come first, then what stands on them, then the rest.
const TURNS := {P.TILE: 0, P.ROOF: 2, P.HANGS_NORTH: 2, P.HANGS_WEST: 2}


## The support of every piece of `s` by its key. Pieces that nothing holds are
## missing. Nothing rests on what is above it, so one pass upwards will do.
static func values(s: Structure) -> Dictionary:
	var turns := {}
	for p in s.all():
		var turn: int = p.key.z * 3 + int(TURNS.get(p.key.w, 1))
		if not turns.has(turn):
			turns[turn] = [] as Array[Structure.Piece]
		(turns[turn] as Array[Structure.Piece]).append(p)
	var order := turns.keys()
	order.sort()
	var out := {}
	for turn: int in order:
		var row: Array[Structure.Piece] = turns[turn]
		for p in row:
			var value := _from_below(s, out, p.def, p.key)
			if value > 0.0:
				out[p.key] = value
		_spread(s, out, row)
	return out


## The support a new piece of `def` would have at `key` where the others have
## `have` (values); 0: it cannot stand there.
static func value_at(s: Structure, have: Dictionary, def: PieceDef, key: Vector4i) -> float:
	var best := _from_below(s, have, def, key)
	if _leans(def) and (key.w == P.TILE or key.w == P.ROOF):
		for off in BESIDE:
			best = maxf(best, _gives(s, have, key + off) - def.support_h)
	return best


## The pieces of `s` that nothing holds, in the waves they fall in: what
## rested on a piece falls after it.
static func falling(s: Structure) -> Array[Array]:
	var have := values(s)
	var loose := {}
	for p in s.all():
		if not have.has(p.key):
			loose[p.key] = p
	var out: Array[Array] = []
	while not loose.is_empty():
		var wave := []
		for key: Vector4i in loose:
			if not _rests_on_any(key, loose):
				wave.append(loose[key])
		for p: Structure.Piece in wave:
			loose.erase(p.key)
		out.append(wave)
	return out


## Lets the pieces of one row hold each other from the side.
static func _spread(s: Structure, have: Dictionary, row: Array[Structure.Piece]) -> void:
	var open: Array[Structure.Piece] = []
	for p in row:
		if (p.key.w == P.TILE or p.key.w == P.ROOF) and have.has(p.key):
			open.append(p)
	while not open.is_empty():
		var p: Structure.Piece = open.pop_back()
		var gives := _gives(s, have, p.key)
		if gives <= 0.0:
			continue
		for off in BESIDE:
			var next := s.at(p.key + off)
			if next == null or not _leans(next.def):
				continue
			var value := gives - next.def.support_h
			if value > have.get(next.key, 0.0):
				have[next.key] = value
				open.append(next)


static func _from_below(s: Structure, have: Dictionary, def: PieceDef, key: Vector4i) -> float:
	if def.support_base > 0.0:
		return def.support_base
	var best := 0.0
	for off: Vector4i in UNDER[key.w]:
		best = maxf(best, _gives(s, have, _next(key, off)) - maxf(def.support_v, 0.0))
	return best


## Whether a piece at `key` would rest on something poured that is still wet.
static func waits(s: Structure, key: Vector4i) -> bool:
	for off: Vector4i in UNDER[key.w]:
		var p := s.at(_next(key, off))
		if p != null and p.stage < p.def.stages:
			return true
	return false


## Whether a piece can be held from the side; foundations hold themselves.
static func _leans(def: PieceDef) -> bool:
	return def.support_h > 0.0


## What the piece at `key` has to give to others.
static func _gives(s: Structure, have: Dictionary, key: Vector4i) -> float:
	if not have.has(key):
		return 0.0
	var p := s.at(key)
	return have[key] if p.stage >= p.def.stages else 0.0


static func _rests_on_any(key: Vector4i, others: Dictionary) -> bool:
	for off: Vector4i in UNDER[key.w]:
		if others.has(_next(key, off)):
			return true
	return false


static func _next(key: Vector4i, off: Vector4i) -> Vector4i:
	return Vector4i(key.x + off.x, key.y + off.y, key.z + off.z, off.w)
