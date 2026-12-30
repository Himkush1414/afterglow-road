class_name BookText
extends Control
## One printed page of the book: a heading, then rows. A row is a name with
## a hand-drawn bar and a percentage (a vital), a name with a count or a
## plain line. A page may also be running text, with pictures above it; without a heading it is an
## empty sheet. Ink on paper, in a serif face of the system.

const SIZE := Vector2(900.0, 1260.0)
const INK := Color(0.17, 0.12, 0.08)
const FAINT := Color(0.17, 0.12, 0.08, 0.35)
const LOW := Color(0.55, 0.12, 0.08)
const FACES: Array[String] = ["Georgia", "Palatino", "Liberation Serif", "Noto Serif", "serif"]
const MARGIN := Vector2(95.0, 95.0)
const HEAD_PX := 62
const TEXT_PX := 40
const ROW_PX := 72.0
const HEAD_ROW_PX := 130.0
const BAR := Vector2(240.0, 24.0)
## Room for a percentage or a count at the end of a row.
const END_PX := 130.0
## A vital below this share is written in red.
const LOW_SHARE := 0.25

const LINE_PX := 47.0

const PICTURE_PX := 640.0
const TILES := 3
const TILE_PX := 210.0
const TILE_GAP_PX := 36.0

## Rows that fit below a heading and above the page number.
const ROWS := 13

var heading := ""
## [{name, share (0..1)}] or [{name, count}] or [{name}].
var rows: Array[Dictionary] = []
## Running text below the heading, instead of rows.
var text := ""
## A large picture between the heading and the text.
var picture: Texture2D
## Small pictures in rows of TILES above the text; null: an empty frame.
var tiles: Array[Texture2D] = []
var number := 0
## The spine is at the right edge of a left page.
var left_page := false

var _face: SystemFont


func _init(title := "", lines: Array[Dictionary] = [], page_number := 0) -> void:
	heading = title
	rows = lines
	number = page_number
	left_page = page_number % 2 == 1
	custom_minimum_size = SIZE
	size = SIZE
	_face = SystemFont.new()
	_face.font_names = PackedStringArray(FACES)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), BookUi.PAPER)
	_draw_paper()
	if heading == "":
		return  # an empty sheet
	var wide := SIZE.x - 2.0 * MARGIN.x
	var at := MARGIN + Vector2(0.0, HEAD_PX)
	draw_string(_face, at, heading, HORIZONTAL_ALIGNMENT_CENTER, wide, HEAD_PX, INK)
	var rule := at.y + 26.0
	draw_line(Vector2(MARGIN.x, rule), Vector2(SIZE.x - MARGIN.x, rule), FAINT, 3.0, true)
	at.y = MARGIN.y + HEAD_ROW_PX + ROW_PX * 0.5
	for row in rows:
		_draw_row(row, at, wide)
		at.y += ROW_PX
	if text != "":
		at.y = MARGIN.y + HEAD_ROW_PX + 20.0 + _draw_pictures()
		var most := int((SIZE.y - at.y - MARGIN.y) / LINE_PX)
		draw_multiline_string(
			_face, at, text, HORIZONTAL_ALIGNMENT_LEFT, wide, TEXT_PX - 4, most, INK
		)
	var foot := Vector2(MARGIN.x, SIZE.y - 50.0)
	draw_string(_face, foot, str(number), HORIZONTAL_ALIGNMENT_CENTER, wide, 30, FAINT)


## Draws the picture or the tiles below the heading; the height they take.
func _draw_pictures() -> float:
	var top := MARGIN.y + HEAD_ROW_PX - 10.0
	if picture != null:
		var left := (SIZE.x - PICTURE_PX) * 0.5
		draw_texture_rect(picture, Rect2(left, top, PICTURE_PX, PICTURE_PX), false)
		return PICTURE_PX + 20.0
	var step := TILE_PX + TILE_GAP_PX
	var side := (SIZE.x - TILES * step + TILE_GAP_PX) * 0.5
	for i in tiles.size():
		var box := Rect2(side + i % TILES * step, top + i / TILES * step, TILE_PX, TILE_PX)
		if tiles[i] != null:
			draw_texture_rect(tiles[i], box, false)
		else:
			draw_rect(box.grow(-8.0), FAINT, false, 3.0)
	return ceilf(float(tiles.size()) / TILES) * step


## Darker toward the spine and slightly worn at the edges.
func _draw_paper() -> void:
	var steps := 24
	for i in steps:
		var share := 1.0 - float(i) / steps
		var w := 130.0 / steps
		var x := SIZE.x - (i + 1) * w if left_page else i * w
		draw_rect(Rect2(x, 0.0, w, SIZE.y), Color(0.25, 0.16, 0.08, 0.28 * share * share))
		var edge := Rect2(Vector2.ZERO, SIZE).grow(-i * 2.0)
		draw_rect(edge, Color(0.45, 0.3, 0.12, 0.05 * share), false, 2.0)


func _draw_row(row: Dictionary, at: Vector2, wide: float) -> void:
	var share: float = row.get("share", 1.0)
	var ink := LOW if share < LOW_SHARE else INK
	var name_w := wide - (BAR.x + 20.0 if row.has("share") else 0.0) - END_PX
	var left := HORIZONTAL_ALIGNMENT_LEFT
	draw_string(_face, at, String(row.name), left, name_w, TEXT_PX, ink)
	var text := ""
	if row.has("share"):
		var box := Rect2(at + Vector2(wide - BAR.x - END_PX, -BAR.y - 4.0), BAR)
		draw_rect(box, ink, false, 3.0)
		var fill := box.grow(-5.0)
		fill.size.x *= clampf(share, 0.0, 1.0)
		draw_rect(fill, Color(ink, 0.75))
		text = tr("fmt.percent").format({"n": roundi(share * 100.0)})
	elif row.has("count"):
		text = tr("fmt.count").format({"n": row.count})
	var end := at + Vector2(wide - END_PX, 0.0)
	draw_string(_face, end, text, HORIZONTAL_ALIGNMENT_RIGHT, END_PX, TEXT_PX, ink)
	draw_line(at + Vector2(0.0, 16.0), at + Vector2(wide, 16.0), Color(INK, 0.08), 2.0)
