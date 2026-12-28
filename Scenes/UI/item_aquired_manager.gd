class_name ItemAcquiredManager extends Control

const ITEM_ACQUSITION := preload("res://Sounds/Music/OST/0 Item collected.ogg")

@export var text_portion : TextDisplay
@export var fade_in_seconds : float
static var instance : ItemAcquiredManager

var fade_time : float
var fade_mode : int = 0
var _take_input : bool = false

func _ready() -> void:
	instance = self
	modulate.a = 0
	fade_time = 1.0 / fade_in_seconds
	# Testing call
	display( "Stun Gun" )

func _process(delta: float) -> void:
	if fade_mode > 0: _fade_in( delta )
	elif fade_mode < 0: _fade_out( delta )
	
	#TODO: Change this so it tests against "Esc" to close
	#      Then add another test for "Attack" which should open
	#      The collected Item entry in the logbookManager.
	#      Since we're testing with the Stun gun, it should use that log entry
	#      but I will also test a "Wrench" item.
	if _take_input and Input.is_anything_pressed(): close()

#TODO: You're going to need to adjust Pickup to have two @export that
#      are used for this placement, and also the logbook entry to open
#      (If the logbook is not hooked up with item collection like it should
#      finish up the connections so one is saved at item collection just like
#      region logs are added)
static func display(item_name: StringName) -> void:
	#TODO: This needs to pause the game like opening the pause menu,
	#      but without opening it; the item collected display should
	#      fade in a pause, and if the player "Esc." out, fade back
	#      out of a pause. Otherwise (logbook opened) give the
	#      pause duties to the pause menu.
	MusicManager.try_pause_music( "Item Jingle" )
	instance.fade_mode = 1
	instance.text_portion.place_deep_fresh( item_name )
	instance.text_portion.flush_to_end()

func _fade_in(delta: float) -> void:
	modulate.a = move_toward( modulate.a, 1, delta * fade_time )
	if modulate.a >= 1: _fade_in_finished()

func _fade_in_finished() -> void:
	MusicManager.play_stinger( ITEM_ACQUSITION )
	instance._take_input = true
	fade_mode = 0

static func close() -> void:
	instance._take_input = false
	instance.fade_mode = -1

func _fade_out(delta: float) -> void:
	modulate.a = move_toward( modulate.a, 0, delta * fade_time )
	if modulate.a <= 0:
		_fade_out_finished()
		fade_mode = 0

func _fade_out_finished() -> void:
	MusicManager.try_resume_music( "Item Jingle" )
