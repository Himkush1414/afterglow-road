class_name SleepPlace
extends StaticBody3D
## A place to sleep (13 §6): a bed, a laid-out bedroll or a pitched tent.
## Focusable with the Sleep action; the Player asks the game to sleep here
## with Interact (Player.sleep_requested). The enclosure comes from the
## building or shelter it is in, set by its owner.

@export var kind := ""
@export var enclosure := 0.0
@export var name_key := ""
## Save id of the place (the respawn point refers to it).
@export var uid := 0

var interactable := Interactable.new()


func _ready() -> void:
	interactable.name_key = name_key
	interactable.primary_key = "prompt.sleep"
	add_child(interactable)


## {kind, uid, pos, enclosure} for Game.sleep_at.
func sleep_place() -> Dictionary:
	return {"kind": kind, "uid": uid, "pos": global_position, "enclosure": enclosure}
