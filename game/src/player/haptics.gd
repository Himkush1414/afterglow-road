class_name Haptics
extends Node
## Short buzzes of a phone in the hand (18 §3.4): a tick for what is taken,
## hit and put down, a longer one for harm and for a fish that bites. Only
## while touch is the active device and the setting is on.

const TICK_MS := 20
const LONG_MS := 80
## Harm that goes on (burning) buzzes again only after this many seconds.
const AGAIN_S := 0.6

## What makes the buzz of so many milliseconds; tests put their own here.
static var buzz: Callable = Input.vibrate_handheld

var _player: Player
var _hurts := 0
var _wait_s := 0.0


## Feels what `player` does from now on; the node belongs to the player.
static func follow(player: Player) -> Haptics:
	var out := Haptics.new()
	out.name = "Haptics"
	out._player = player
	out._hurts = player.vitals.hurts
	player.add_child(out)
	player.tools.landed.connect(out._on_hit)
	player.message.connect(out._on_message)
	player.put_down.connect(func() -> void: pulse(TICK_MS))
	return out


static func pulse(ms: int) -> void:
	if InputRouter.device != InputRouter.Device.TOUCH:
		return
	if Settings.get_value("controls", "haptics") == true:
		buzz.call(ms)


func _process(delta: float) -> void:
	_wait_s = maxf(_wait_s - delta, 0.0)
	if _player.vitals.hurts != _hurts and _wait_s <= 0.0:
		_hurts = _player.vitals.hurts
		_wait_s = AGAIN_S
		pulse(LONG_MS)


func _on_hit(touched: Dictionary, _target: ToolTarget, _outcome: StringName) -> void:
	if not touched.is_empty():
		pulse(TICK_MS)


func _on_message(key: String, _args: Dictionary) -> void:
	if key == "msg.gain":
		pulse(TICK_MS)
	elif key == "msg.fish_bites":
		pulse(LONG_MS)
