extends AudioStreamPlayer

## Plays the background music on two players: this node and its [code]Fadeout[/code]
## child. Whichever one holds the current song fades it in, the other fades out the
## song before it, and switching songs swaps which player is which.
##
## A song never moves from one player to the other while it plays. Restarting it on
## the other player can't pick up exactly where it left off, and the few milliseconds
## of gap are heard as a click.
##
## Muting is a switch on the [code]Background Music[/code] bus both players play
## through, and nothing else: the songs keep playing and fading underneath, so
## unmuting brings back exactly what would be playing by then. The [code]Stinger[/code]
## player is on the [code]Music[/code] bus, so muting doesn't silence it.

const DEBUG = preload("res://Sounds/DebugAndTemp/ChargeFire.wav")

const DOCKING_BAY_UNPOWERED = preload("res://Sounds/Music/OST/2 Sleeping Giant.ogg")
const DOCKING_BAY = preload("res://Sounds/Music/Docking Bay Powered.ogg")
const CREW_QUARTERS = preload("res://Sounds/Music/A surprise infusion.ogg")
const INTERNALS = DEBUG
const LABS = preload("res://Sounds/Music/Jetpack Joyride DEMO.ogg")
const BRS = preload("res://Sounds/Music/BRS.ogg")
const LOWER_BRS = preload("res://Sounds/Music/Lower Biological Zone.ogg")
const LIMBO = preload("res://Sounds/Music/Limbo.ogg")

const MAIN_MENU = DEBUG

const BOSS_AMBIANCE = preload("res://Sounds/Music/OST/3 Harbinger.ogg")
const ANDROID = DEBUG
const MATRIX = preload("uid://dlo7hhcd6w44g")
const CONTAINMENT_DRONE = preload("res://Sounds/Music/Containment Drone.ogg")

const MAP = preload("res://Sounds/Music/Uncertainty.ogg")
const SAVE = preload("res://Sounds/Music/Uncertainty.ogg")
const PICKUP = preload("res://Sounds/Music/OST/0 Item collected.ogg")

const NONE = preload("res://Sounds/Music/issue.wav")

const ui_ost := {
	"Main Menu": DEBUG,
}

const location_ost := {
	"Docking Bay": DOCKING_BAY,
	"Crew Quarters": CREW_QUARTERS,
	"Internals": INTERNALS,
	"Maintainence": LABS,
	"BRS": LOWER_BRS,
	"Limbo": LIMBO,
}

const boss_ost := {
	"Ambiance": BOSS_AMBIANCE,
	"Awoken Android": ANDROID,
	"Matrix": MATRIX,
	"Containment Drone": CONTAINMENT_DRONE,
}

const special_ost := {
	"Map": MAP,
	"Save": SAVE,
	"Pickup": PICKUP,
}

const osts := {
	"UI": ui_ost,
	"LOCATION": location_ost,
	"BOSS": boss_ost,
	"SPECIAL": special_ost,
}

const FADE_SPEED_SECONDS := 80
const SILENT_DB := -80.0
const BACKGROUND_BUS := &"Background Music"

static var music_volume : float
static var do_debug : bool = true

@onready var fadeout : AudioStreamPlayer = $Fadeout
@onready var _current : AudioStreamPlayer = self
@onready var _stinger : AudioStingerPlayer = $Stinger

## The Amplify effect on [constant BACKGROUND_BUS] that muting turns down.
var _mute_effect : AudioEffectAmplify

var default := DEBUG
var list_of_pausers : Array[ String ]

var ignore_cell_groups_flag : bool
var allow_auto_swap : bool

func _ready() -> void:
	MetSys.room_changed.connect(update_ignore)
	music_volume = volume_db
	fadeout.volume_db = SILENT_DB
	_mute_effect = _find_mute_effect()
	await get_tree().process_frame
	set_background_track_from_room_instance()
	_stinger.volume_db = music_volume

func _process(delta: float) -> void:
	var step := delta * FADE_SPEED_SECONDS
	_fade( _current, music_volume, step )
	_fade( _other(), SILENT_DB, step )
	
	if (Input.is_action_just_pressed("Alt Toggle")):
		_stinger.play_stinger( PICKUP )

#region Fading

func _fade(player: AudioStreamPlayer, to_db: float, step: float) -> void:
	if player.volume_db == to_db: return
	player.volume_db = move_toward( player.volume_db, to_db, step )

## The player that isn't [member _current]: the one fading out the previous song.
func _other() -> AudioStreamPlayer:
	return fadeout if _current == self else self

#endregion

#region Playing Audio
## Switches the background track. The old song fades out while the new one fades in,
## or starts at full volume if [param sudden] is set.
func play_background_track(track: AudioStream, sudden: bool = false) -> void:
	
	if track == null: return
	if _current.stream == track and _current.playing: return

	var other := _other()
	if other.stream == track and other.playing:
		_current = other
		if sudden: _current.volume_db = music_volume
		return

	if _current.playing: _current = other

	_current.volume_db = music_volume if sudden else SILENT_DB
	_current.stream = track
	_current.play()

func stop_background_track() -> void:
	stop()
	fadeout.stop()

func get_current_room_instance_groups() -> PackedInt32Array:
	if MetSys.current_room == null: return []
	
	var current_cells := MetSys.current_room.cells
	if current_cells.is_empty(): return []
	
	var groups := MetSys.get_cell_groups( current_cells[ 0 ] )
	return PackedInt32Array( [] ) if groups.is_empty() else groups 

## DO NOT USE OUTSIDE OF DEBUG; takes a string and attempts to play it, overwriting the
## current song in use. Super slow and ineffiecient
func _DEBUG_set_background_track_ost_name(ost_name: String) -> void:
	var track : AudioStream
	
	for dict in osts:
		track = dict.get( ost_name )
		if not track == null:
			play_background_track( track )
			return
	
	printerr("No track in game with name: ", ost_name)
	play_background_track( DEBUG )

func set_background_track_from_name(type: String, ost_name: String, sudden: bool = false) -> void:
	if type == "NONE":
		play_background_track( NONE, sudden )
		return

	var dictionary = osts[ type ]
	if dictionary == null: return

	var track = dictionary[ ost_name ]
	if track == null: return

	play_background_track( track, sudden )

## Takes a MetSys cell groups and determines what song should play
func set_background_track(location: PackedInt32Array) -> void:
	if ignore_cell_groups_flag: return
	play_background_track( _get_current_cell_group_music( location ) )

## Determines the music to play VIA the current active MetSys RoomInstance.
## Only works on rooms that have uniform groupings between cells.
func set_background_track_from_room_instance(sudden: bool = false) -> void:
	if ignore_cell_groups_flag: return

	var groups := MSGroups.get_current_room_groups()
	if groups.is_empty(): return

	var track = _get_current_cell_group_music( groups )
	play_background_track( track, sudden )

func _get_current_cell_group_music(groups: PackedInt32Array) -> AudioStream:
	if ignore_cell_groups_flag: return NONE
	
	var best_guess: AudioStream
	for group in groups:
		var group_name = MetSys.get_group_name( group )
		var type = MSGroups.parse_special( group_name )
		if type.is_empty(): continue
		if type.size() < 2 or type[ 0 ] == "NONE": return NONE
		return _parse_special_room(type[ 0 ], type[ 1 ])
	
	best_guess = location_ost.get(MSGroups.get_region_from_groups( groups ))
	if best_guess == null: printerr("Music Manager (_get_current_cell_group_music) cannot find an ost for this zone, there is probably no entry in the regions dictionary.")
	
	return best_guess

func _parse_music_effect(condition: String) -> AudioStream:
	match condition:
		"DockPower": return DOCKING_BAY if SaveManager.is_station_powered() else DOCKING_BAY_UNPOWERED
		_: return NONE

func _parse_special_room(type: String, special_name: String) -> AudioStream:
	match type:
		"NONE": return NONE
		"MUSEFFECT": return _parse_music_effect( special_name)
		_: return osts[ type ].get( special_name )

func override_automatic_assignment(restore_when_leaving_room: bool) -> void:
	ignore_cell_groups_flag = true
	allow_auto_swap = restore_when_leaving_room
	
func restore_automatic_assignment() -> void:
	ignore_cell_groups_flag = false

func update_ignore(_new_room: String) -> void:
	if not ignore_cell_groups_flag or not allow_auto_swap: return
	ignore_cell_groups_flag = false
#endregion

#region Mute Audio
func try_mute_volume(requester: String) -> bool:
	if list_of_pausers.has( requester ): return false

	list_of_pausers.append( requester )
	_apply_mute()
	return true

func try_unmute_volume(requester: String) -> bool:
	if not list_of_pausers.has( requester ): return false
	list_of_pausers.erase( requester )
	_apply_mute()
	return true

func muted() -> bool:
	return list_of_pausers.size() > 0

func _apply_mute() -> void:
	if _mute_effect == null: return
	_mute_effect.volume_db = SILENT_DB if muted() else 0.0

func _find_mute_effect() -> AudioEffectAmplify:
	var bg_bus := AudioServer.get_bus_index( BACKGROUND_BUS )
	for i in AudioServer.get_bus_effect_count( bg_bus ):
		var effect := AudioServer.get_bus_effect( bg_bus, i )
		if effect is AudioEffectAmplify: return effect
	return null
#endregion

#region Volume

func set_volume(db: float) -> void:
	music_volume = db
	_stinger.volume_db = db
	_propagate_volume_change()

# Puts the current song at the music volume, and keeps one fading out from being louder
func _propagate_volume_change() -> void:
	_current.volume_db = music_volume
	var other := _other()
	other.volume_db = minf( other.volume_db, music_volume )

#endregion

func _debug_print(...args: Array) -> void:
	if not do_debug: return
	print(args)
