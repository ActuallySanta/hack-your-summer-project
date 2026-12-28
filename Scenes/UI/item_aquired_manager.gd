class_name ItemAcquiredManager extends Control

const ITEM_ACQUSITION := preload("res://Sounds/Music/OST/0 Item collected.ogg")

@export var text_portion : TextDisplay
@export var fade_in_seconds : float
static var instance : ItemAcquiredManager

var fade_time : float
var fade_mode : int = 0
var _take_input : bool = false

## The log book entry Attack opens, or blank if the item has none
var _log_entry : StringName = &""
## An item was collected while something else had the world clock (a room fading in, the menu sliding
## away), so the screen waits until time is back to normal
var _waiting : bool = false
## Whether this screen is what is stopping the world. It is not while it waits, nor once the pause
## menu has taken over
var _owns_world_clock : bool = false

func _ready() -> void:
	instance = self
	modulate.a = 0
	fade_time = 1.0 / fade_in_seconds

# Time is global, so this screen going away must not leave the world stopped
func _exit_tree() -> void:
	if _owns_world_clock: _release_world()

func _process(_delta: float) -> void:
	if _waiting: _try_open()

	# On the real clock, because this fade is what slows the game's own one down
	var delta := RealDelta.get_capped()
	if fade_mode > 0: _fade_in( delta )
	elif fade_mode < 0: _fade_out( delta )
	if _owns_world_clock: ListDisplay.panel.set_world_speed( 1.0 - modulate.a )

	if not _take_input: return
	if Input.is_action_just_pressed( "pause" ): close()
	elif Input.is_action_just_pressed( "Attack" ): _open_log_entry()

## Shows the item screen and pauses the game behind it. [param log_entry] is the log book entry that
## Attack opens from there; left blank, Attack only closes the screen.
static func display(item_name: StringName, log_entry: StringName = &"") -> void:
	instance._log_entry = log_entry
	instance._waiting = true
	instance.text_portion.place_deep_fresh( item_name )
	instance.text_portion.flush_to_end()

## Whether the item screen has the game paused, and so has the pause key to itself
static func is_pausing_game() -> bool:
	return is_instance_valid( instance ) and instance._owns_world_clock

func _try_open() -> void:
	if not _owns_world_clock and not ListDisplay.panel.is_world_clock_free: return
	_waiting = false
	_owns_world_clock = true
	ListDisplay.panel.hold_player_attacks( true )
	MusicManager.try_pause_music( "Item Jingle" )
	fade_mode = 1

func _fade_in(delta: float) -> void:
	modulate.a = move_toward( modulate.a, 1, delta * fade_time )
	if modulate.a >= 1: _fade_in_finished()

func _fade_in_finished() -> void:
	MusicManager.play_stinger( ITEM_ACQUSITION, 10 )
	instance._take_input = true
	fade_mode = 0

static func close() -> void:
	instance._take_input = false
	instance.fade_mode = -1
	MusicManager.cancel_stinger()

# The pause menu takes the stopped world over as it is, so this screen only has to fade off the top
func _open_log_entry() -> void:
	if LogBookManager.open_item_log( _log_entry ): _owns_world_clock = false
	close()

func _fade_out(delta: float) -> void:
	modulate.a = move_toward( modulate.a, 0, delta * fade_time )
	if modulate.a <= 0:
		_fade_out_finished()
		fade_mode = 0

func _fade_out_finished() -> void:
	if _owns_world_clock: _release_world()
	MusicManager.try_resume_music( "Item Jingle" )

func _release_world() -> void:
	_owns_world_clock = false
	ListDisplay.panel.set_world_speed( 1.0 )
	ListDisplay.panel.hold_player_attacks( false )
