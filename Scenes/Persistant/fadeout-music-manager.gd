extends AudioStreamPlayer2D

# I exist to fade volume out
func _process(delta: float) -> void:
	if volume_db == -80: return
	print("Fadeout vol: ", volume_db, " db")
	var sum = volume_db - delta * MusicManager.FADE_SPEED_SECONDS
	if sum < -80:
		volume_db = -80
		return
	volume_db = sum
