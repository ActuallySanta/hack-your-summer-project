extends AudioStreamPlayer2D

class Song:
	var volume : float
	var position : float
	var stream : AudioStream
	
	func _init(player: AudioStreamPlayer2D) -> void:
		volume = player.volume_db
		position = player.get_playback_position()
		stream = player.stream
	
	func play_at(player: AudioStreamPlayer2D) -> void:
		player.volume_db = volume
		player.stream = stream
		player.play( position )
	
	static func copy_from_to(start: AudioStreamPlayer2D, reciver: AudioStreamPlayer2D) -> void:
		reciver.volume_db = start.volume_db
		reciver.stream = start.stream
		reciver.play( start.get_playback_position() )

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

# The "goal" volume for the music; assuming no effects / muting are involved
static var music_volume : float

@onready var fadeout := $Fadeout

var default := DEBUG
var list_of_pausers : Array[ String ]

var ignore_cell_groups_flag : bool
var allow_auto_swap : bool

func _ready() -> void:
	MetSys.room_changed.connect(update_ignore)
	music_volume = volume_db
	await get_tree().process_frame
	set_background_track_from_room_instance()

func _process(delta: float) -> void:
	if volume_db == music_volume: return
	print("Main: ", volume_db, " db")
	var sum = volume_db + delta * FADE_SPEED_SECONDS
	if sum > music_volume:
		volume_db = music_volume
		return
	volume_db = sum

#region FadeoutHelpers

# Plays the current song at the fadeout
func _move_curr_to_fadeout() -> void:
	Song.copy_from_to( self, fadeout )

# Swaps all the needed values to make it so the music 
func _swap_with_fadeout() -> void:
	var fadeout_track = Song.new( fadeout )
	Song.copy_from_to( self, fadeout )
	fadeout_track.play_at( self )

#endregion

#region Playing Audio
## Switches the background track
func play_background_track(track: AudioStream, force_swap: bool = false) -> void:
	# If track and fadeout track are the same, swap the two
	# If they aren't move the current track to the fadeout
	# - Yes, this does mean rapidly switching between 3 tracks
	#   overrides the 1st, I don't have a solution for that; but it
	#   can also be worked around, so why bother?
	if track == null: return
	if stream == track and playing: return
	
	if force_swap or not playing:
		stream = track
		play()
		return
	
	if playing and track == fadeout.stream:
		_swap_with_fadeout()
	else:
		_move_curr_to_fadeout()
		stream = track
		volume_db = -80.0
		play()

func get_current_room_instance_groups() -> PackedInt32Array:
	if MetSys.current_room == null: return []
	
	var current_cells := MetSys.current_room.cells
	if current_cells.is_empty(): return []
	
	var groups := MetSys.get_cell_groups(current_cells[0])
	return PackedInt32Array([]) if groups.is_empty() else groups 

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

func set_background_track_from_name(type: String, ost_name: String) -> void:
	if type == "NONE":
		play_background_track( NONE )
		return
	
	var dictionary = osts[ type ]
	if dictionary == null: return
	
	var track = dictionary[ ost_name ]
	if track == null: return
	
	play_background_track( track )

## Takes a MetSys cell groups and determines what song should play
func set_background_track(location: PackedInt32Array) -> void:
	if ignore_cell_groups_flag: return
	play_background_track( _get_current_cell_group_music( location ) )

## Determines the music to play VIA the current active MetSys RoomInstance.
## Only works on rooms that have uniform groupings between cells.
func set_background_track_from_room_instance() -> void:
	if ignore_cell_groups_flag: return
	
	var groups := MSGroups.get_current_room_groups()
	if groups.is_empty(): return
	
	var track = _get_current_cell_group_music( groups )
	play_background_track( track )

func _get_current_cell_group_music(groups: PackedInt32Array) -> AudioStream:
	if ignore_cell_groups_flag:
		return NONE
		
	var best_guess: AudioStream
	for group in groups:
		var group_name = MetSys.get_group_name(group)
		var type = MSGroups.parse_special( group_name )
		if type.is_empty(): continue
		# "_NONE" has no second half, so this has to come before type[1] is read.
		if type.size() < 2 or type[ 0 ] == "NONE": return NONE
		return _parse_special_room(type[ 0 ], type[ 1 ])
	
	best_guess = location_ost.get(MSGroups.get_region_from_groups( groups ))
	if best_guess == null:
		printerr("Music Manager (_get_current_cell_group_music) cannot find an ost for this zone, there is probably no entry in the regions dictionary.")
	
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

func override_automatic_assignment(restore_when_leaving_room) -> void:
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
	set_volume( -80 )
	return true

func try_unmute_volume(requester: String) -> bool:
	if not list_of_pausers.has( requester ): return false
	list_of_pausers.erase( requester )
	
	if list_of_pausers.size() <= 0: _propagate_volume_change()
	return true

func muted() -> bool:
	return list_of_pausers.size() > 0
#endregion

#region Volume

func set_volume(db: float) -> void:
	music_volume = db
	if muted(): return
	_propagate_volume_change()

# Resets the music tracks volumes to their default
func _propagate_volume_change() -> void:
	volume_db = music_volume

#endregion
