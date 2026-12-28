class_name SpotNotes
extends RefCounted
## Spots a developer marks while walking: the first mark sets one corner, the
## second the other one; the note names the middle, the size and the height
## of the place in map coordinates. Notes go to a text file and to the
## clipboard, one line each.

const PATH := "user://spots.txt"
## A second mark this near to the first notes a point, not an area.
const POINT_M := 2.0

var path := PATH
## Map position of the first corner, or null.
var from: Variant = null
var count := 0


## Compass bearing in degrees (0 north, 90 east) of the view angle `yaw`.
static func bearing(yaw: float) -> float:
	return fposmod(-rad_to_deg(yaw), 360.0)


static func compass(deg: float) -> String:
	return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][posmod(roundi(deg / 45.0), 8)]


## Marks map position `at` looking along `deg`; the finished line, or "" when
## this was the first corner.
func mark(at: Vector3, deg: float) -> String:
	if from == null:
		from = at
		return ""
	var line := describe(count + 1, from, at, deg)
	from = null
	count += 1
	_write(line)
	return line


static func describe(n: int, a: Vector3, b: Vector3, deg: float) -> String:
	var mid := (a + b) * 0.5
	var size := Vector2(absf(a.x - b.x), absf(a.z - b.z))
	var area := "point" if size.length() < POINT_M else "%.0f x %.0f m" % [size.x, size.y]
	return (
		"spot %d: x %.0f  z %.0f  height %.0f  area %s  facing %.0f %s"
		% [n, mid.x, mid.z, mid.y, area, deg, compass(deg)]
	)


func _write(line: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		Log.warn("dev", "cannot write %s" % path)
		return
	f.seek_end()
	f.store_line(line)
