class_name PlayerWeapons
extends RefCounted
## Hunting tools the player draws and lets go (Q-260): a held item with a
## "weapon" object. "shoot": Primary held draws, letting go sends one piece
## of ammunition from the inventory; too short a draw sends nothing.
## "throw": the item itself flies when Drop is held and let go. How far it
## is drawn sets the speed, and the way the tool is held in the view.

## Something left the hands.
signal released(shot: Projectile)

const SHOOT := "shoot"
const THROW := "throw"
## Seconds in which an unfinished draw goes back.
const BACK_S := 0.2
## Sent from this far ahead of the eye.
const AHEAD_M := 0.45

## How far it is drawn, 0 to 1.
var draw := 0.0
var drawing := false

## The moving parts of what is held (null: none, or not held yet).
var look: WeaponLook

var _p: Player


func _init(player: Player) -> void:
	_p = player


## The "weapon" object of what the right hand holds ({}: none).
func weapon() -> Dictionary:
	return _p.held_stack.def.weapon if _p.held_stack != null else {}


## Whether the held item is drawn with Primary.
func shoots() -> bool:
	return str(weapon().get("kind", "")) == SHOOT


## What the held item shoots now (null: it does not shoot).
func ammunition() -> ItemDef:
	return ContentDB.item(choose_ammo(weapon(), _p.inventory.count_of))


## The first of the "better_ammo" of the weapon `w` that is carried, else its
## "ammo". `count`: how many of an item id are carried.
static func choose_ammo(w: Dictionary, count: Callable) -> StringName:
	for id: String in w.get("better_ammo", []):
		if int(count.call(StringName(id))) > 0:
			return StringName(id)
	return StringName(w.get("ammo", ""))


## Whether the view shows the draw (else the tool swings as any other).
func armed() -> bool:
	return shoots() or draw > 0.0


## Primary pressed: starts to draw; false when the held item does not shoot.
func press() -> bool:
	if not shoots():
		return false
	var ammo := ammunition()
	if ammo == null or _p.inventory.count_of(ammo.id) <= 0:
		_p.message.emit("msg.no_ammo", {"item": _p.tr(ammo.name_key) if ammo != null else ""})
		return true
	drawing = true
	return true


## Let go: the shot, when it was drawn far enough.
func release() -> void:
	if not drawing:
		return
	drawing = false
	var w := weapon()
	if not shoots() or draw < float(w.least_draw):
		return
	var ammo := ammunition()
	if ammo == null or _p.inventory.take_out(ammo.id, 1) < 1:
		return
	_wear()
	send(ItemStack.of(ammo, 1, _p.clock_now.call()), w, draw)
	draw = 0.0


## No more drawing (the held item changed).
func cancel() -> void:
	drawing = false
	draw = 0.0


## Draws on by `delta`; `charge_s`: how long a throw is held (< 0: none).
func tick(delta: float, charge_s: float) -> void:
	var w := weapon()
	_show(w, delta)
	if w.is_empty():
		draw = 0.0
		return
	var full_s := maxf(float(w.draw_s), 0.05)
	if str(w.kind) == THROW and charge_s >= 0.0:
		draw = clampf(charge_s / full_s, 0.0, 1.0)
	elif drawing:
		var tired := _p.stamina != null and _p.stamina.value <= 0.0
		draw = minf(draw + delta / full_s * (0.5 if tired else 1.0), 1.0)
		if _p.stamina != null:
			_p.stamina.spend(float(w.get("stamina_s", 0.0)) * delta)
	else:
		draw = move_toward(draw, 0.0, delta / BACK_S)


## Gives the held visual its moving parts and shows the draw.
func _show(w: Dictionary, delta: float) -> void:
	var held := _p.hands.held if _p.hands != null else null
	if held == null or not w.has("look"):
		look = null
		return
	var ammo := ammunition()
	if not is_instance_valid(look) or look.get_parent() != held:
		look = WeaponLook.new()
		look.setup(held, w.look, ammo)
	look.load_ammo(ammo)
	var loaded := ammo != null and _p.inventory.count_of(ammo.id) > 0
	look.show_draw(motion().x, loaded and drawing, delta)


## The tool's motion in the view (as ToolSwing.motion): eased, so the draw
## starts quickly and gets heavier.
func motion() -> Vector2:
	return Vector2(1.0 - (1.0 - draw) * (1.0 - draw), 0.0)


## Throws the held weapon itself; false when it is not for throwing.
func throw_it(hold_s: float) -> bool:
	var w := weapon()
	if str(w.get("kind", "")) != THROW:
		return false
	var s := _p.held_stack
	var slot := _p.held_slot
	_p.release_held()
	if slot >= 0:
		_p.inventory.remove(slot)
	if s.dur > 0:
		s.dur = maxi(s.dur - 1, 1)
	send(s, w, clampf(hold_s / float(w.draw_s), 0.0, 1.0))
	return true


## Sends `stack` off along the view, drawn `drawn` (0..1).
func send(stack: ItemStack, w: Dictionary, drawn: float) -> Projectile:
	var speeds: Array = w.speed_ms
	var speed := lerpf(float(speeds[0]), float(speeds[1]), drawn)
	var frame := _p.cam.global_transform
	var spread := deg_to_rad(float(w.get("spread_deg", 0.0))) * (2.0 - drawn)
	var way := (-frame.basis.z).rotated(frame.basis.y, randf_range(-spread, spread))
	way = way.rotated(frame.basis.x, randf_range(-spread, spread))
	var shot := Projectile.new()
	shot.exclude = [_p.motor.get_rid()]
	shot.water = _p.motor.water
	shot.place_item = _p.place_item
	shot.setup(
		stack,
		frame.origin + way * AHEAD_M,
		way * speed + _p.motor.velocity,
		float(w.damage) * float(stack.def.flight.get("damage_mult", 1.0)),
		float(speeds[1]),
		_p.clock_now.call()
	)
	_p.get_parent().add_child(shot)
	_p.cam.kick.push(Vector3(float(w.get("kick_deg", 0.0)), 0.0, 0.0))
	released.emit(shot)
	return shot


## One use of the bow or sling.
func _wear() -> void:
	if _p.tools.use.wear_hit(_p.held_stack):
		_p.tools.broke(_p.held_stack)
