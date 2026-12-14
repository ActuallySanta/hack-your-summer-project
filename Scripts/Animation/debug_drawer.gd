extends Marker2D
func _process(_delta: float) -> void: if Cheats.display_debug_graphics: queue_redraw()
func _draw() -> void: 
	if not Cheats.display_debug_graphics: return
	draw_circle(Vector2.ZERO, 10.0, Color.WHITE)
