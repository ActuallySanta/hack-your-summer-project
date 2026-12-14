extends "res://Scripts/Animation/debug_drawer.gd"

var start : Vector2
var delta : float
var base_offset : float

func _ready() -> void:
	print(global_position)
	start = global_position
	delta = Difficulty.pick_from_difficulty( [ 200.0, 300.0, 500.0, 0.0 ] )
	base_offset = Difficulty.pick_from_difficulty( [ 0.0, 200.0, 500.0, 1000000.0 ] )

func _draw() -> void: 
	if not Cheats.display_debug_graphics: return
	var base : Vector2 = to_local( CDBigGun.base_position )
	draw_circle(base, 12.0, Color.YELLOW)
	DrawHelpers.draw_range(self, base, base_offset, Color.CYAN)
	draw_circle(Vector2.ZERO, 10.0, Color.WHITE)
