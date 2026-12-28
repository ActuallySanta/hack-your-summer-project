class_name AudioStingerPlayer extends AudioStreamPlayer

signal audio_finished_playing

@onready var timer := $Timer

func play_stinger(track: AudioStream, vol_db: float = 0) -> void:
	if playing:
		printerr("WARNING: more than one stinger is trying to be played at once")
		return
	
	MusicManager.try_pause_music( "stinger" )
	volume_db += vol_db
	
	stream = track
	play()
	
	await finished
	
	MusicManager.try_resume_music( "stinger" )
	audio_finished_playing.emit()
	finish_stinger()

## Fades out the current stinger and then 
func cancel_stinger(time: float = 0.1) -> void:
	if not playing: return
	var tween : Tween = create_tween()
	tween.tween_property( self, "volume_db", -80, time ).set_ease( Tween.EASE_IN )
	tween.tween_callback( func(): stop(); finished.emit() )
	# The fade stands still while the game is paused, so the stinger can reach its end first. The fade
	# has to end with it, or it would carry on afterwards and leave the next stinger silent
	finished.connect( tween.kill, CONNECT_ONE_SHOT )

func finish_stinger() -> void:
	volume_db = MusicManager.music_volume
	MusicManager.volume_db = -80
	var tween : Tween = create_tween()
	tween.tween_property( MusicManager, "volume_db", MusicManager.music_volume, 0.5)
	tween.tween_callback( func():
		print("MUSIC MANAGER: ", MusicManager.volume_db))
