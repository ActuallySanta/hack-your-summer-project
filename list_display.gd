class_name ListDisplayName extends TextDisplay

const hover_sfx := preload("res://Sounds/UI/menuHover.wav")
const click_sfx := preload("res://Sounds/UI/menuSelect.wav")

## The panel has finished sliding away and handed the world clock back
signal on_fully_hidden

## Pixels the list travels per notch of the mouse wheel
@export_group("Scrolling")
@export var scroll_speed : float = 20.0
@export var scroll_update_speed : float = 400.0
@export_group("Rest Positions")
@export var hidden_pos : float = -410
@export var shown_pos : float = 0
@export var panel_move_speed : float = 1800.0

const WIDTH := 15
## How many lines of text fit on screen at once
const DISPLAY_HEIGHT := 28
const MAX_REAL_DELTA := 0.1

enum MenuState { MENU_REST_HIDDEN, MENU_REST_SHOWN, MENU_MOVE_TO_HIDDEN, MENU_MOVE_TO_SHOWN }

@onready var audio_source : AudioStreamPlayer2D = $AudioStreamPlayer2D

var am_i_enabled : bool:
	set( new_value ):
		am_i_enabled = new_value
		enabled = new_value	# TileMapLayer's own switch: stops the list's tiles rendering while it is away
		set_process( new_value )
		set_process_input( new_value )
		# update_state() hands the Seperater its do_update a frame behind, so the frame the panel
		# lands hidden leaves it at true. Switch its process off directly instead.
		$Seperater.set_process( new_value )

var stream_playback : AudioStreamPlaybackPolyphonic

## One line of the list in screen pixels, the node's scale included
var line_height : float:
	get():
		return tile_set.tile_size.y * scale.y

## The furthest up the list may travel, which is the point where its last line rests on the bottom
## row of the screen. Never positive: a list shorter than the screen has nowhere to go.
var scroll_lower_bound : float:
	get():
		return minf(0.0, -(root.total_height - DISPLAY_HEIGHT) * line_height)

var scroll_offset : float:
	set(new_value):
		scroll_offset = clampf(new_value, scroll_lower_bound, 0.0)

var scroll_actual : float:
	get():
		return scroll_offset# - line_height * 2

var root : TextListItem
var menu_goal : MenuState:
	set(new_value):
		menu_goal = (new_value % 2) as MenuState
var goal_pos : float:
	get(): return hidden_pos if menu_goal == MenuState.MENU_REST_HIDDEN else shown_pos
var goal_dir : float:
	get(): return -1 if menu_goal == MenuState.MENU_REST_HIDDEN else 1

var menu_state : MenuState:
	set(new_value):
		menu_state = new_value
		if menu_state == MenuState.MENU_REST_HIDDEN:
			position.x = hidden_pos
		elif menu_state == MenuState.MENU_REST_SHOWN:
			position.x = shown_pos

var menu_open_percent : float:
	get(): return 1 - position.x / hidden_pos
var inverse_percent : float:
	get(): return clamp(1 - menu_open_percent, 0.01, 0.9)

## Whether the list is taking the cursor. Any part of the panel being on screen is enough: what
## the mouse is over is worked out from where the panel actually is, so a row half way in is still
## a row the player can see and point at, and making them wait out the slide would read as the
## menu ignoring them. Only a panel fully away has nothing to click.
var touchable : bool:
	get(): return menu_state != MenuState.MENU_REST_HIDDEN

## Whether the menu is the one currently slowing the world down. It takes the clock on the way out
## and gives it back the moment it is fully away, so a world nobody is holding is left alone.
var _owns_world_clock : bool = false
## Whether the world was already stopped when the menu took it, so it stays stopped as the panel comes in
var _took_stopped_world : bool = false
## How far in the panel has to be for the world to be fully stopped. All the way, unless it closes
## before it got there with a world it took stopped: time then eases back from where it turned round
var _full_stop_percent : float = 1.0
## Whether the menu is holding the player's controls, and what canMove was before it took them
var _holding_player_controls : bool = false
var _player_could_move : bool = true
## The real clock, read straight rather than through a delta the menu itself is shrinking
var _real_time_usec : int

## Whether time is running normally and the menu is not about to change that, so another screen may
## stop the world
var is_world_clock_free : bool:
	get(): return not _owns_world_clock and is_equal_approx(Engine.time_scale, 1.0)

## Whether the panel is away with the world clock given back, so nothing it does per frame matters.
## A panel whose open was refused never left, so it counts as hidden too.
var fully_hidden : bool:
	get(): return menu_state == MenuState.MENU_REST_HIDDEN and not _owns_world_clock

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	menu_state = MenuState.MENU_REST_HIDDEN
	menu_goal = MenuState.MENU_REST_HIDDEN
	_real_time_usec = Time.get_ticks_usec()
	_open_audio_mixer()

	var options = TextListItem.new("Options", WIDTH, [
		["Visuals", ["General","Special Effects"]],
		"Audio",
		"Controls",
		"Difficulty",
		])
	var map = TextListItem.new("Map", WIDTH)
	var logbook = TextListItem.new("Log Book", WIDTH)
	root = TextListItem.new("C:/Users/Ash Jerock/ana4Tl", WIDTH, [ map, options, logbook, TextListItem.new("Shut Down", WIDTH, ["Confirm:", "Yes", "No"])])
	root.show_children()
	root.parse_path("Shut Down/Yes").on_click.connect( _on_shut_down_confirmed )
	root.parse_path("Shut Down/No").on_click.connect( _on_shut_down_declined )
	root.display_list( self )
	
func __debug_test() -> void:
	var arr :=  root.find_youngest_node_on_invalid_path(".../Log Book/Regions/Doomsbay/Goon bay")
	root.insert_new_list_item_at(".../Log Book/Regions/Doomsbay/Goon bay")

## Time is global, and this node is one of the two things that takes it away, so a menu going down
## with the game still stopped would leave the world frozen with nothing left to thaw it.
func _exit_tree() -> void:
	if _owns_world_clock:
		Engine.time_scale = 1.0
		PhysicsServer2D.set_active(true)
	_hold_player_controls( false )

func _process(_delta: float) -> void:
	var delta := RealDelta.get_capped()
	update_scroll( delta )
	update_state( delta )
	update_world_time()
	update_hover()
	if not root.dirty: return
	root.dirty = false
	root.display_clear( self )
	root.display_list( self )
	scroll_offset = scroll_offset	# The list just changed height, so re-clamp in case it shrank out from under us

func update_state(delta: float) -> void:
	$Seperater.do_update = true if touchable else false
	if menu_goal == menu_state:
		return
		
	menu_state = MenuState.MENU_MOVE_TO_HIDDEN if menu_state == MenuState.MENU_REST_HIDDEN else MenuState.MENU_MOVE_TO_SHOWN
	var d = delta * panel_move_speed
	d *= goal_dir * inverse_percent
	if abs(d) > abs(position.x - goal_pos):
		position.x = goal_pos
		menu_state = menu_goal
		return
	position.x += d

#region Opening and closing
## Sets the panel coming in, and answers whether it is coming. It will not take the world clock off
## a room transition that is still easing it, so it stays put until the fade has handed time back.
func open_menu() -> bool:
	if menu_goal == MenuState.MENU_REST_SHOWN: return true
	if not _owns_world_clock and not is_equal_approx(Engine.time_scale, 1.0): return false

	menu_goal = MenuState.MENU_REST_SHOWN
	_owns_world_clock = true
	hold_player_attacks( true )
	return true

## Takes over a world another screen has already stopped, without letting it run again in between.
## Call it before open_menu(), which would otherwise wait for time to be back to normal.
func take_stopped_world() -> void:
	_owns_world_clock = true
	_took_stopped_world = true

func close_menu() -> void:
	if menu_goal == MenuState.MENU_REST_HIDDEN: return
	menu_goal = MenuState.MENU_REST_HIDDEN
	if _took_stopped_world: _full_stop_percent = maxf(menu_open_percent, 0.01)
	_took_stopped_world = false

func update_world_time() -> void:
	if not _owns_world_clock: return
	set_world_speed( 0.0 if _took_stopped_world else clampf(1.0 - menu_open_percent / _full_stop_percent, 0.0, 1.0) )
	if menu_state != MenuState.MENU_REST_HIDDEN: return

	_owns_world_clock = false
	_full_stop_percent = 1.0
	hold_player_attacks( false )
	on_fully_hidden.emit()

## Runs the world at [param speed], from 1 for normal down to 0 for stopped. Any screen that pauses
## the game goes through here, so they all stop it the same safe way.
func set_world_speed(speed: float) -> void:
	Engine.time_scale = speed
	# The physics server still steps at a time scale of zero, just with a step of zero, and a
	# moving AnimatableBody2D works its velocity out as motion / step. That is 0 / 0 = NaN,
	# which a player riding it (the elevators) picks up as platform velocity and never sheds.
	PhysicsServer2D.set_active(speed > 0.0)
	_hold_player_controls( speed == 0.0 )

# Held only while the world is fully stopped. At a time scale of zero the player's physics still
# runs, so input read then turns them on the spot and queues jumps that go off on resume, with
# nothing moving to show for it. Either side of that the world is merely slowed and the controls
# are live, so a direction pressed as the menu slides away carries the player off with it. Nothing
# held is cleared: the pose they were stopped in is the pose they resume in.
func _hold_player_controls(held: bool) -> void:
	if held == _holding_player_controls: return
	_holding_player_controls = held
	# Borrowed and handed back rather than set to true, as the room transition does, since
	# anything else holding the flag is entitled to still be holding it afterwards
	if held: _player_could_move = PlayerManager.canMove
	PlayerManager.canMove = false if held else _player_could_move

# Attacks share the mouse buttons with the list, so every click on a row would otherwise queue a
# swing or a shot. They stay held back until the list stops taking clicks, when it is fully away.
func hold_player_attacks(held: bool) -> void:
	PlayerManager.canAttack = not held
#endregion

## Picks the label at [param path] the way a click would, opening the headers above it and scrolling
## until it is on screen
func go_to(path: String) -> void:
	var item := root.parse_path( path )
	if item == null:
		printerr("WARNING (list_display go_to): there is no '", path, "' in the list")
		return
	item.reveal()
	item.click()
	scroll_offset = (DISPLAY_HEIGHT / 2.0 - item.vertical_offset) * line_height

func update_scroll(delta: float) -> void:
	var p_y = position.y
	if position.y == scroll_actual: return
		
	var d = scroll_update_speed * delta * (-1 if p_y > scroll_actual else 1)
	if abs(d) > abs(position.y - scroll_actual):
		position.y = scroll_actual
		return
	d *= max(0.1, abs(position.y - scroll_actual)/20)
	position.y += d

## Whether the cursor is inside the list's panel on screen, which is not the same question as whether
## a list line sits under it: scrolled to the bottom the last lines still leave empty rows below them,
## and the wheel has to keep working there. Claiming the wheel by panel is also what lets the pop-up
## beside the list scroll on its own without either one counter-scrolling the other.
func mouse_over_display(tile_coords: Vector2i) -> bool:
	if tile_coords.x < 0 or tile_coords.x >= WIDTH:
		return false
	var top_row : int = floori(-position.y / line_height)
	return tile_coords.y >= top_row and tile_coords.y < top_row + DISPLAY_HEIGHT

func mouse_tile_coords() -> Vector2i: return local_to_map( to_local( get_global_mouse_position() ) )

func update_hover() -> void:
	if not touchable:
		root.on_mouse_exited()
		root.cancel_press()
		return

	var was_hovering := root.hovered_item
	var tile_coords := mouse_tile_coords()
	if mouse_over_display( tile_coords ): root.on_mouse_moved( tile_coords )
	else: root.on_mouse_exited()

	if root.hovered_item != null and root.hovered_item != was_hovering: play_sfx( hover_sfx )

func _input(event: InputEvent) -> void:
	if not touchable or not event is InputEventMouseButton: return

	var tile_coords := mouse_tile_coords()
	if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		if root.on_mouse_released( tile_coords ): play_sfx( click_sfx )
		return

	if not event.pressed or not mouse_over_display( tile_coords ): return

	if event.button_index == MOUSE_BUTTON_WHEEL_UP: scroll_offset += scroll_speed
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: scroll_offset -= scroll_speed
	elif event.button_index == MOUSE_BUTTON_LEFT: root.on_mouse_pressed( tile_coords )

#region Audio
func _open_audio_mixer() -> void:
	audio_source.play()
	stream_playback = audio_source.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if stream_playback == null: printerr("WARNING (list_display _open_audio_mixer): ", audio_source.name, " needs an AudioStreamPolyphonic as its stream, so the list will be silent")

func play_sfx(sfx: AudioStream) -> void:
	if not audio_source.playing: _open_audio_mixer()	# Something stopped the player, so the old playback is deaf now
	if stream_playback == null: return
	stream_playback.play_stream( sfx )
#endregion

#region List actions
func _on_shut_down_confirmed() -> void: get_tree().quit()

func _on_shut_down_declined() -> void:
	root.parse_path("Shut Down").hide_children()
	root.dirty = true
#endregion
