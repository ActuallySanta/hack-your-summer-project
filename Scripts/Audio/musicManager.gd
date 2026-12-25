extends Node

## Decides which song the background music should be on, and has the [MusicFader]
## child ([code]Fader[/code]) take it there, either straight away with
## [method switch_to] or with a fade, [method fade_to]. How a fade sounds is a
## [MusicFade] resource, and carrying one out is all [MusicFader]'s, so nothing here
## touches a player's volume.
##
## Where the music changes:[br]
## - The player asks every physics frame for the song of the map cell they stand in
##   ([method set_background_track]). Walking into another room or music area fades
##   to its song with [member default_fade].[br]
## - A load or respawn cuts straight to the song where the player appears, since the
##   screen is black anyway.[br]
## - Anything else (a boss, the fusebox) calls [method switch_to], [method fade_to],
##   [method fade_out] or [method stop] with one of the song constants below. A boss
##   holds the rooms' songs off with [method override_automatic_assignment].[br]
## - A stinger pauses the music with [method try_pause_music] and carries it on with
##   [method try_resume_music].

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

## Stands for silence. Switching or fading to it stops the music or fades it out, and a
## cell group or [method get_track] that names NONE gives it.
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

## How the music fades when nothing says otherwise: walking into another room or music
## area, and any [method fade_to] or [method fade_out] called without a fade. Left empty,
## those cut instead.
@export var default_fade : MusicFade

## How loud the music plays, background songs and stingers alike. Starts at the Fader's
## Volume Db; [method set_volume] changes it.
static var music_volume : float
static var do_debug : bool = true

@onready var fader : MusicFader = $Fader
@onready var _stinger : AudioStingerPlayer = $Stinger

var default := DEBUG
var list_of_pausers : Array[ String ]

var ignore_cell_groups_flag : bool
var allow_auto_swap : bool

func _ready() -> void:
	MetSys.room_changed.connect(update_ignore)
	GlobalSignals.player_spawned.connect(_on_player_spawned)
	music_volume = fader.volume_db
	_stinger.volume_db = music_volume

func _process(_delta: float) -> void:
	if (Input.is_action_just_pressed("Alt Toggle")):
		_stinger.play_stinger( PICKUP )

#region Changing the music
## Cuts straight to [param track] at full volume and stops everything else now. A song
## that can still be heard keeps its place; any other starts from the top. [constant NONE]
## stops the music; null (a song that wasn't found) changes nothing.
func switch_to(track: AudioStream) -> void:
	if track == null: return
	fader.switch_to( _silence_as_null( track ) )

## Fades to [param track] the way [param fade] says, or the way [member default_fade]
## does if no fade is given. [constant NONE] fades the music out; null (a song that
## wasn't found) changes nothing.
func fade_to(track: AudioStream, fade: MusicFade = null) -> void:
	if track == null: return
	fader.fade_to( _silence_as_null( track ), fade if fade else default_fade )

## Fades the music out to silence, the way [param fade] or [member default_fade] says.
func fade_out(fade: MusicFade = null) -> void:
	fader.fade_to( null, fade if fade else default_fade )

## Stops the music now, without a fade. Godot still smooths the cut over about 10 ms, so
## it doesn't click. The player's per-frame check starts the room's song again on the
## next frame, unless [method override_automatic_assignment] is holding it off, as in
## boss fights.
func stop() -> void:
	fader.switch_to( null )

func _silence_as_null(track: AudioStream) -> AudioStream:
	return null if track == NONE else track

## A load or respawn opens on a black screen, so the music cuts straight to the song
## where the player appears instead of fading to it. A boss that took the music over
## while its room loaded gets its song at full volume the same way.
func _on_player_spawned() -> void:
	if ignore_cell_groups_flag:
		fader.switch_to( fader.track )
		return
	var groups := _groups_where_player_is()
	if groups.is_empty(): return
	switch_to( get_track_for_groups( groups ) )
#endregion

#region Which song
## The song filed under [param ost_name] in the [param type] table of [constant osts]
## ("LOCATION", "BOSS" and so on). A [param type] of "NONE" gives [constant NONE].
func get_track(type: String, ost_name: String) -> AudioStream:
	if type == "NONE": return NONE
	var track : AudioStream = osts.get( type, {} ).get( ost_name )
	if track == null: printerr("Music Manager (get_track) has no song called \"%s\" in \"%s\"." % [ ost_name, type ])
	return track

## The song for the current room, read off its first map cell. Only right for rooms whose
## cells all have the same music.
func get_room_track() -> AudioStream:
	var groups := MSGroups.get_current_room_groups()
	if groups.is_empty(): return null
	return get_track_for_groups( groups )

## The song for a map cell in the MetSys cell groups [param groups].
func get_track_for_groups(groups: PackedInt32Array) -> AudioStream:
	var best_guess: AudioStream
	for group in groups:
		var group_name = MetSys.get_group_name( group )
		var type = MSGroups.parse_special( group_name )
		if type.is_empty(): continue
		if type.size() < 2 or type[ 0 ] == "NONE": return NONE
		return _parse_special_room(type[ 0 ], type[ 1 ])

	best_guess = location_ost.get(MSGroups.get_region_from_groups( groups ))
	if best_guess == null: printerr("Music Manager (get_track_for_groups) cannot find an ost for this zone, there is probably no entry in the regions dictionary.")

	return best_guess

func get_current_room_instance_groups() -> PackedInt32Array:
	if MetSys.current_room == null: return []

	var current_cells := MetSys.current_room.cells
	if current_cells.is_empty(): return []

	var groups := MetSys.get_cell_groups( current_cells[ 0 ] )
	return PackedInt32Array( [] ) if groups.is_empty() else groups

## The cell groups where the player is standing, worked out from their position the way
## MetSys does. MetSys's own idea of the player's cell only catches up at the end of the
## next physics frame, so straight after a respawn it's still the cell they died in.
func _groups_where_player_is() -> PackedInt32Array:
	var room := MetSys.get_current_room_instance()
	var player : Node2D = PlayerManager.player
	if room == null or player == null: return PackedInt32Array()
	var cell := Vector2i( ( player.position / MetSys.settings.in_game_cell_size ).floor() ) + room.min_cell
	return MetSys.get_cell_groups( Vector3i( cell.x, cell.y, MetSys.current_layer ) )

func _parse_music_effect(condition: String) -> AudioStream:
	match condition:
		"DockPower": return DOCKING_BAY if SaveManager.is_station_powered() else DOCKING_BAY_UNPOWERED
		_: return NONE

func _parse_special_room(type: String, special_name: String) -> AudioStream:
	match type:
		"NONE": return NONE
		"MUSEFFECT": return _parse_music_effect( special_name)
		_: return osts[ type ].get( special_name )

## DO NOT USE OUTSIDE OF DEBUG; takes a string and attempts to play it, overwriting the
## current song in use. Super slow and ineffiecient
func _DEBUG_set_background_track_ost_name(ost_name: String) -> void:
	for table in osts.values():
		var track : AudioStream = table.get( ost_name )
		if not track == null:
			switch_to( track )
			return

	printerr("No track in game with name: ", ost_name)
	switch_to( DEBUG )
#endregion

#region Automatic assignment
## Fades to the song for the map cell in the cell groups [param groups], with
## [member default_fade]. The player calls this every physics frame, so the music
## follows them around the map; asking for the song already on does nothing.
func set_background_track(groups: PackedInt32Array) -> void:
	if ignore_cell_groups_flag: return
	fade_to( get_track_for_groups( groups ) )

func override_automatic_assignment(restore_when_leaving_room: bool) -> void:
	ignore_cell_groups_flag = true
	allow_auto_swap = restore_when_leaving_room

func restore_automatic_assignment() -> void:
	ignore_cell_groups_flag = false

func update_ignore(_new_room: String) -> void:
	if not ignore_cell_groups_flag or not allow_auto_swap: return
	ignore_cell_groups_flag = false
#endregion

#region Pausing
## Pauses the background music, songs and fades alike, until every requester has
## resumed it. Each requester counts once, and resumes with the same name.
func try_pause_music(requester: String) -> bool:
	if list_of_pausers.has( requester ): return false

	list_of_pausers.append( requester )
	fader.pause()
	return true

func try_resume_music(requester: String) -> bool:
	if not list_of_pausers.has( requester ): return false
	list_of_pausers.erase( requester )

	if list_of_pausers.is_empty(): fader.resume()
	return true

func is_music_paused() -> bool:
	return not list_of_pausers.is_empty()
#endregion

#region Volume

func set_volume(db: float) -> void:
	music_volume = db
	_stinger.volume_db = db
	fader.volume_db = db

#endregion

func _debug_print(...args: Array) -> void:
	if not do_debug: return
	print(args)
