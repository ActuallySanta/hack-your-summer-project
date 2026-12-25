class_name AudioStingerPlayer extends AudioStreamPlayer

signal audio_finished_playing

@onready var timer := $Timer

func play_stinger(track: AudioStream) -> void:
	if playing:
		printerr("WARNING: more than one stinger is trying to be played at once")
		return
	
	MusicManager.try_mute_volume("stinger")
	
	stream = track
	play()
	
	await finished
	
	MusicManager.try_unmute_volume("stinger")
	audio_finished_playing.emit()

## @deprecated
## Checks this player's end instead of a dedicated time window
func _wait_for_song_end() -> void:
	await finished
	audio_finished_playing.emit()

## @deprecated
## If signal finished doesn't work at all, use this instead
func _wait_for_song_time(track: AudioStream) -> void:
	timer.start( track.get_length() )
	await timer.timeout
	audio_finished_playing.emit()
