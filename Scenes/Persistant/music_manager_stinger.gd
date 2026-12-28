class_name AudioStingerPlayer extends AudioStreamPlayer

signal audio_finished_playing

@onready var timer := $Timer

func play_stinger(track: AudioStream) -> void:
	if playing:
		printerr("WARNING: more than one stinger is trying to be played at once")
		return
	
	MusicManager.try_pause_music( "stinger" )
	
	stream = track
	play()
	
	await finished
	
	MusicManager.try_resume_music( "stinger" )
	audio_finished_playing.emit()

## Fades out the current stinger and then 
func cancel_stinger(time: float = 0.1) -> void:
	if not playing: return
	var tween : Tween = create_tween()
	tween.tween_property( self, "volume_db", -80, time ).set_ease( Tween.EASE_IN )
	tween.tween_callback( func(): 
		volume_db = MusicManager.music_volume
		stop()
		finished.emit() 
	)
