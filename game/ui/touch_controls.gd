class_name TouchControls
extends Control
## The controls on a touch screen (18 §3.4), shown while touch is the active
## device: a stick that appears where the left thumb lands, TouchButtons, the
## belt (BeltRow; a long press on a torch takes it in the other hand), and
## dragging elsewhere to look. While something is being placed, two fingers
## there turn it; a finger resting on a thing does what holding it does. Each
## finger keeps the part it began with, so several work at once. Nothing is
## held on while a panel is open or the game is paused.

## What a finger does.
enum Part { STICK, LOOK, BUTTON, TORCH, THING }

## Shares of the safe area: where the thumb may start the stick; on the other
## side for a left hand.
const STICK_ZONE := Rect2(0.0, 0.35, 0.4, 0.65)
## Shares of the screen's height.
const STICK_RADIUS := 0.12
const KNOB_RADIUS := 0.05
## How far the stick is pushed (0..1): nothing, walking below, sprinting
## after SPRINT_S beyond.
const DEAD := 0.12
const WALK_TILT := 0.55
const SPRINT_TILT := 0.9
const SPRINT_S := 0.3
## A finger's way turns the view this much more than that of a mouse.
const LOOK := 1.4
## Two fingers turned by this much are one rotate step: as far as a loose thing
## turns, so it follows them.
const TWIST_STEP := PI / 12.0
## A finger that looks and rests this long points at what is under it; after
## HOLD_S it does what holding that does. It rests while it moves less than
## this share of the height.
const POINT_S := 0.2
const HOLD_S := 0.5
const REST_WAY := 0.02
## Fingers nearer to each other than this share of the height tell no angle.
const TWIST_NEAR := 0.05
const FAINT := Color(1.0, 1.0, 1.0, 0.16)
const CLEAR := Color(1.0, 1.0, 1.0, 0.34)

## Finger index -> Part.
var fingers := {}
## The middle of the stick and how far it is pushed, up to 1.
var stick_at := Vector2.ZERO
var tilt := Vector2.ZERO

var buttons := TouchButtons.new()
var belt: BeltRow

## Finger index -> the intent of the button it is on.
var _on := {}
## Finger index -> where it is, of those that look.
var _looking := {}
## The finger that rests, or -1: where it came down and for how long.
var _resting := -1
var _rest_at := Vector2.ZERO
var _rest_s := 0.0
## How far two fingers have turned since the last rotate step.
var _twist := 0.0
var _full_s := 0.0
## The belt slot of the torch a finger is on, and for how long; below 0 once
## that did something.
var _torch := -1
var _torch_s := -1.0


## The controls among the children of `ui`, made when there are none yet, and
## the belt, for `player`.
static func add_to(ui: Node, player: Player) -> TouchControls:
	var out := ui.get_node_or_null("TouchControls") as TouchControls
	if out == null:
		out = TouchControls.new()
		out.name = "TouchControls"
		ui.add_child(out)
		ui.move_child(out, 0)  # under the panels
	out.buttons.player = player
	out.belt = BeltRow.add_to(ui, player)
	return out


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # to let go when the game is paused
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(buttons)


func _ready() -> void:
	InputRouter.device_changed.connect(_on_device_changed)
	_on_device_changed(InputRouter.device)


func _exit_tree() -> void:
	if InputRouter.device_changed.is_connected(_on_device_changed):
		InputRouter.device_changed.disconnect(_on_device_changed)
	let_go()


func _on_device_changed(device: int) -> void:
	visible = device == InputRouter.Device.TOUCH
	if not visible:
		let_go()


## The part of the screen without notches and round corners.
func safe_area() -> Rect2:
	return safe_part(get_viewport_rect().size)


## The same for a viewport of `size`.
static func safe_part(size: Vector2) -> Rect2:
	var all := Rect2(Vector2.ZERO, size)
	var screen := Vector2(DisplayServer.screen_get_size())
	var free := Rect2(DisplayServer.get_display_safe_area())
	if not OS.has_feature("mobile") or screen.x <= 0.0 or screen.y <= 0.0 or not free.has_area():
		return all
	var scale_by := all.size / screen
	return Rect2(free.position * scale_by, free.size * scale_by).intersection(all)


## The first touch comes here before the router makes touch the device, so it
## counts although nothing is shown yet.
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and not t.canceled:
			down(t.index, t.position)
		else:
			up(t.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		drag(d.index, d.position, d.relative)


func down(finger: int, at: Vector2) -> void:
	if not InputRouter.looking():
		return
	var safe := safe_area()
	buttons.refresh(safe)
	var button := buttons.button_at(at)
	if button != &"":
		if not button in buttons.held:
			fingers[finger] = Part.BUTTON
			_on[finger] = button
			buttons.hold(button, true)
		return
	var slot := belt.slot_at(at) if belt != null else -1
	if slot >= 0:
		_touch_belt(finger, slot)
		return
	if stick_zone(safe, buttons.left_handed).has_point(at) and not Part.STICK in fingers.values():
		fingers[finger] = Part.STICK
		stick_at = at
		_push(at)
	else:
		fingers[finger] = Part.LOOK
		_looking[finger] = at
		_twist = 0.0
		_forget_rest()
		if _looking.size() == 1 and not InputRouter.placing:
			_resting = finger
			_rest_at = at


## Where in `safe` the thumb may start the stick; `left`: for a left hand.
static func stick_zone(safe: Rect2, left: bool) -> Rect2:
	var at := STICK_ZONE.position
	if left:
		at.x = 1.0 - STICK_ZONE.end.x
	return Rect2(safe.position + safe.size * at, safe.size * STICK_ZONE.size)


func _touch_belt(finger: int, slot: int) -> void:
	var s: ItemStack = belt.player.inventory.slots[slot]
	if s == null or not belt.player.torch_rules.is_torch(s.def):
		var intent := StringName("belt_%d" % (slot + 1))
		fingers[finger] = Part.BUTTON
		_on[finger] = intent
		buttons.hold(intent, true)
	elif not Part.TORCH in fingers.values():
		fingers[finger] = Part.TORCH
		_torch = slot
		_torch_s = 0.0


func drag(finger: int, at: Vector2, relative: Vector2) -> void:
	match fingers.get(finger, -1):
		Part.STICK:
			_push(at)
		Part.LOOK:
			_drag_look(finger, at, relative)
		Part.BUTTON:
			if _on[finger] == &"primary":  # aiming while working
				InputRouter.add_look(relative * LOOK)


## One finger turns the view, two turn what is being placed.
func _drag_look(finger: int, at: Vector2, relative: Vector2) -> void:
	var from: Vector2 = _looking[finger]
	_looking[finger] = at
	if finger == _resting and at.distance_to(_rest_at) > get_viewport_rect().size.y * REST_WAY:
		_forget_rest()
	if not InputRouter.placing or _looking.size() != 2:
		InputRouter.add_look(relative * LOOK)
		return
	var fixed := Vector2.ZERO
	for other: int in _looking:
		if other != finger:
			fixed = _looking[other]
	var near := get_viewport_rect().size.y * TWIST_NEAR
	if minf(from.distance_to(fixed), at.distance_to(fixed)) < near:
		return
	_twist += (from - fixed).angle_to(at - fixed)
	while absf(_twist) >= TWIST_STEP:  # y points down: a positive angle is clockwise
		InputRouter.press(&"rotate_cw" if _twist > 0.0 else &"rotate_ccw")
		_twist -= signf(_twist) * TWIST_STEP


## Points at what is under a resting finger, then does what holding it does.
func _rest_on(delta: float) -> void:
	_rest_s += delta
	if buttons.player == null or _rest_s < POINT_S:
		return
	buttons.player.cam.aim = _rest_at
	if _rest_s < HOLD_S:
		return
	var what := buttons.player.interactor.hold_here()
	if what == &"" or what in buttons.held:
		return
	var finger := _resting
	_resting = -1
	_looking.erase(finger)
	fingers[finger] = Part.THING
	_on[finger] = what
	buttons.hold(what, true, true)


func _forget_rest() -> void:
	_resting = -1
	_rest_s = 0.0
	if buttons.player != null and buttons.player.cam != null:
		buttons.player.cam.aim = Vector2.INF


func up(finger: int) -> void:
	_looking.erase(finger)
	if finger == _resting or fingers.get(finger, -1) == Part.THING:
		_forget_rest()
	if fingers.get(finger, -1) == Part.STICK:
		_rest()
	if fingers.get(finger, -1) == Part.TORCH:
		if _torch_s >= 0.0:
			InputRouter.press(StringName("belt_%d" % (_torch + 1)))
		_torch_s = -1.0
	if _on.has(finger):
		buttons.hold(_on[finger], false)
		_on.erase(finger)
	fingers.erase(finger)


## Takes all fingers off.
func let_go() -> void:
	_torch_s = -1.0
	for finger: int in fingers.keys():
		up(finger)
	_rest()


func _process(delta: float) -> void:
	advance(delta)


## Keeps the buttons up to date and counts how long the stick is pushed all
## the way.
func advance(delta: float) -> void:
	buttons.visible = InputRouter.looking()
	if visible and buttons.visible:
		buttons.refresh(safe_area())
	if fingers.is_empty():
		return
	if not InputRouter.looking():
		let_go()
		return
	if _resting >= 0:
		_rest_on(delta)
	if _torch_s >= 0.0:
		_torch_s += delta
		if _torch_s >= InputRouter.HOLD_SECONDS:
			_torch_s = -1.0
			InputRouter.press(&"offhand")
	_full_s = _full_s + delta if tilt.length() >= SPRINT_TILT else 0.0
	if _full_s >= SPRINT_S:
		InputRouter.act(&"sprint", true)


func _push(at: Vector2) -> void:
	tilt = ((at - stick_at) / (get_viewport_rect().size.y * STICK_RADIUS)).limit_length(1.0)
	var far := tilt.length()
	var speed := 0.0
	if far >= WALK_TILT:
		speed = 1.0
	elif far > DEAD:
		speed = remap(far, DEAD, WALK_TILT, 0.4, 1.0)
	InputRouter.touch_move = tilt.normalized() * speed
	InputRouter.act(&"walk", far < WALK_TILT)
	queue_redraw()


func _rest() -> void:
	tilt = Vector2.ZERO
	_full_s = 0.0
	InputRouter.touch_move = Vector2.ZERO
	InputRouter.act(&"walk", false)
	InputRouter.act(&"sprint", false)
	queue_redraw()


func _draw() -> void:
	if not Part.STICK in fingers.values():
		return
	var high := get_viewport_rect().size.y
	var radius := high * STICK_RADIUS
	draw_arc(stick_at, radius, 0.0, TAU, 48, CLEAR, high * 0.003, true)
	draw_circle(stick_at, radius, FAINT * Color(1, 1, 1, 0.5))
	draw_circle(stick_at + tilt * radius, high * KNOB_RADIUS, CLEAR)
