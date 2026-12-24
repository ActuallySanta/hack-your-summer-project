extends AudioStreamPlayer2D

# I exist to fade volume out
func _process(delta: float) -> void:
	if volume_db == 0: return
	var sum = volume_db + delta * MusicManager.FADE_SPEED_SECONDS
	if sum < 0:
		volume_db = 0
		return
	volume_db = sum
