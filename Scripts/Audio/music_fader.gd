class_name MusicFader extends Node

## Plays the background music and moves it from one song to the next: straight away
## with [method switch_to], or over time with [method fade_to] and a [MusicFade].
##
## Every song that can be heard has a player of its own, made here as needed. A song
## fading out keeps its player until it's silent, then stops. Asked for again before
## that, it comes back from where it is; asked for after, it starts from the top.
##
## Songs loop. One whose import settings don't loop is started again from the top the
## moment it ends, at the volume it was at, with a warning: the restart leaves a short
## gap, and ticking Loop in its import settings doesn't.
##
## [method pause] holds everything where it is, songs and fades alike, until
## [method resume]. A change asked for in between is made on [method resume].
##
## Fades run on the real clock, so they take as long as they say even while a room
## transition or a menu slows the game's time down.

const SILENT_DB := -80.0

## The bus the music plays through.
@export var bus : StringName = &"Background Music"

## How loud a song is at full volume.
@export_range(-80.0, 24.0, 0.001, "suffix:dB") var volume_db := 0.0:
	set(value):
		volume_db = value
		for deck in _decks:
			_set_level(deck, deck.level)

## The song the music is on or heading to: playing, fading in, or waiting out a
## [member MusicFade.new_song_delay]. null when the music is silent or fading out.
var track : AudioStream:
	get:
		if _has_pending:
			return _pending_track
		return _current.player.stream if _current else null

## One song's player, how loud it is right now (0 silent, 1 full), and the fade moving it.
class Deck:
	var player : AudioStreamPlayer
	var level := 0.0
	var tween : Tween

var _decks : Array[Deck] = []
## The deck with [member track] on it, or null.
var _current : Deck
var _paused := false
## A change asked for while paused, made on [method resume].
var _has_pending := false
var _pending_track : AudioStream
var _pending_fade : MusicFade
## Songs already warned about for not looping, so each gets the warning once.
var _warned_no_loop := {}

func _ready() -> void:
	# A player that pauses along with the tree also unpauses along with it, which would
	# start the music again under a stinger. Stingers pause through pause() instead.
	process_mode = Node.PROCESS_MODE_ALWAYS

## Cuts straight to [param new_track] at full volume and stops every other song now.
## If [param new_track] can still be heard, it keeps its place; otherwise it starts
## from the top. null stops the music.
func switch_to(new_track: AudioStream) -> void:
	if _paused:
		_defer(new_track, null)
		return
	var keep := _audible_deck(new_track)
	for deck in _decks:
		if deck != keep:
			_stop(deck)
	_current = keep
	if new_track == null:
		return
	if _current:
		_kill_tween(_current)
		_set_level(_current, 1.0)
		return
	_current = _free_deck()
	_current.player.stream = new_track
	_start(_current, true)

## Moves to [param new_track] the way [param fade] says: the song on now fades out and
## the new one fades in. If [param new_track] is still fading out, it comes back from
## where it is; otherwise it starts from the top. null fades to silence. Without a
## fade, this is [method switch_to].
func fade_to(new_track: AudioStream, fade: MusicFade) -> void:
	if fade == null:
		switch_to(new_track)
		return
	if _paused:
		_defer(new_track, fade)
		return
	if new_track == track:
		return
	if _current:
		_fade_out(_current, fade)
	_current = null
	if new_track == null:
		return
	var deck := _audible_deck(new_track)
	if deck:
		_current = deck
		_fade_in(deck, fade, 0.0)
		return
	deck = _free_deck()
	deck.player.stream = new_track
	_current = deck
	_fade_in(deck, fade, fade.new_song_delay)

## Holds the music where it is, songs and fades alike, until [method resume]. Godot
## smooths the stop and the restart over about 10 ms, so neither one clicks.
func pause() -> void:
	if _paused:
		return
	_paused = true
	for deck in _decks:
		deck.player.stream_paused = true
		if deck.tween and deck.tween.is_valid():
			deck.tween.pause()

## Carries on from [method pause], then makes the change asked for in between, if any.
func resume() -> void:
	if not _paused:
		return
	_paused = false
	for deck in _decks:
		deck.player.stream_paused = false
		if deck.tween and deck.tween.is_valid():
			deck.tween.play()
	if _has_pending:
		var song := _pending_track
		var fade := _pending_fade
		_has_pending = false
		_pending_track = null
		_pending_fade = null
		fade_to(song, fade)

func is_paused() -> bool:
	return _paused

#region Decks

## Raises [param deck] to full volume from where it is, after [param delay] seconds. A
## deck that isn't playing yet starts its song from the top when the delay is up.
func _fade_in(deck: Deck, fade: MusicFade, delay: float) -> void:
	_kill_tween(deck)
	var from := deck.level
	var seconds := fade.fade_in * (1.0 - from)
	var starting := not deck.player.playing
	if starting and delay <= 0.0:
		_start(deck, seconds <= 0.0)
		starting = false
	if not starting and seconds <= 0.0:
		_set_level(deck, 1.0)
		return
	var tween := _new_tween(deck)
	if starting:
		tween.tween_interval(delay)
		tween.tween_callback(_start.bind(deck, seconds <= 0.0))
	if seconds > 0.0:
		tween.tween_method(_fade_in_step.bind(deck, from, fade), 0.0, 1.0, seconds)

## Lowers [param deck] to silence from where it is, and stops it once it's there.
func _fade_out(deck: Deck, fade: MusicFade) -> void:
	_kill_tween(deck)
	var seconds := fade.fade_out * deck.level
	if not deck.player.playing or seconds <= 0.0:
		_stop(deck)
		return
	var tween := _new_tween(deck)
	tween.tween_method(_fade_out_step.bind(deck, deck.level, fade), 0.0, 1.0, seconds)
	tween.tween_callback(_stop.bind(deck))

func _fade_in_step(progress: float, deck: Deck, from: float, fade: MusicFade) -> void:
	_set_level(deck, from + (1.0 - from) * fade.volume_at(progress))

func _fade_out_step(progress: float, deck: Deck, from: float, fade: MusicFade) -> void:
	_set_level(deck, from * fade.volume_at(1.0 - progress))

## Plays [param deck]'s song from the top, at full volume or silent.
func _start(deck: Deck, at_full_volume: bool) -> void:
	_set_level(deck, 1.0 if at_full_volume else 0.0)
	deck.player.play()

## Stops [param deck] and frees it for the next song.
func _stop(deck: Deck) -> void:
	_kill_tween(deck)
	deck.player.stop()
	deck.player.stream = null
	_set_level(deck, 0.0)
	if deck == _current:
		_current = null

func _set_level(deck: Deck, level: float) -> void:
	deck.level = level
	deck.player.volume_db = SILENT_DB if level <= 0.0 else maxf(volume_db + linear_to_db(level), SILENT_DB)

func _new_tween(deck: Deck) -> Tween:
	deck.tween = create_tween().set_ignore_time_scale()
	return deck.tween

func _kill_tween(deck: Deck) -> void:
	if deck.tween:
		deck.tween.kill()
	deck.tween = null

## A deck with nothing on it, made if there isn't one.
func _free_deck() -> Deck:
	for deck in _decks:
		if deck.player.stream == null:
			return deck
	var deck := Deck.new()
	deck.player = AudioStreamPlayer.new()
	deck.player.name = "Deck%d" % (_decks.size() + 1)
	deck.player.bus = bus
	deck.player.volume_db = SILENT_DB
	deck.player.finished.connect(_on_finished.bind(deck))
	add_child(deck.player)
	_decks.append(deck)
	return deck

## The deck playing [param song] where it can still be heard, if there is one.
func _audible_deck(song: AudioStream) -> Deck:
	if song == null:
		return null
	for deck in _decks:
		if deck.player.stream == song and deck.player.playing:
			return deck
	return null

## A song reached its end, which only happens to one whose import settings don't loop.
func _on_finished(deck: Deck) -> void:
	if deck != _current:
		_stop(deck)
		return
	var song := deck.player.stream
	if not _warned_no_loop.has(song):
		_warned_no_loop[song] = true
		var song_name := song.resource_path if not song.resource_path.is_empty() else song.resource_name
		push_warning("MusicFader: \"%s\" isn't set to loop, so it restarts with a short gap. Select it in the FileSystem dock, tick Loop in the Import dock, and click Reimport." % song_name)
	deck.player.play()

## Keeps a change asked for while paused, for [method resume]. Only the last one counts.
func _defer(song: AudioStream, fade: MusicFade) -> void:
	_has_pending = false
	if song == track:
		_pending_track = null
		_pending_fade = null
		return
	_has_pending = true
	_pending_track = song
	_pending_fade = fade

#endregion
