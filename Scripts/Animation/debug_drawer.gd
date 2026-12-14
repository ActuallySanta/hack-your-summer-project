extends Marker2D

func _process(_delta: float) -> void:
		if Cheats.display_debug_graphics: queue_redraw()

func _draw() -> void:
	draw_circle(global_position, 500.0, Color.WHITE, true)
