extends "res://Scripts/Animation/debug_drawer.gd"

func _draw() -> void:
	if not Cheats.display_debug_graphics: return
	var base : Vector2 = to_local( CDBigGun.base_position )
	draw_circle(base, 12.0, Color.YELLOW)
	DrawHelpers.draw_range(self, base, CDBigGun.base_range, Color.CYAN)
	draw_circle(Vector2.ZERO, 10.0, Color.WHITE)
