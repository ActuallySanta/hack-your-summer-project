class_name DrawHelpers extends Node

static func draw_arrow(canvas: CanvasItem, from: Vector2, to: Vector2, 
				color: Color, widths: Array[ float ] = [ 0.0, 3.0, 2.0], 
				head_distance: float = 0.1):
	# Fix input
	while widths.size() < 3:
		widths.append(2.0)
	
	head_distance = clamp(head_distance, 0.0, 1.0)
	
	# Math 
	var from_to_to := to - from
	var seperator := to - from_to_to * head_distance # Where the head meets the shaft
	var up = Vector2(-from_to_to.y, from_to_to.x).normalized()
	var down = Vector2(from_to_to.y, -from_to_to.x).normalized()
	
	var points : PackedVector2Array = [
		to + up * widths[ 0 ],
		seperator + up * widths[ 1 ],
		seperator + up * widths[ 2 ],
		from + up * widths[ 2 ],
		from + down * widths[ 2 ],
		seperator + down * widths[ 2 ],
		seperator + down * widths[ 1 ],
		to + down * widths[ 0 ]
	]
	# A sharp point would be the same corner twice, which a polygon can't have
	if is_zero_approx( widths[ 0 ] ): points.remove_at( points.size() - 1 )
	
	canvas.draw_colored_polygon( points, color )

static func draw_range(canvas: CanvasItem, start: Vector2, distance: float, color: Color, axis: Vector2 = Vector2.LEFT, width: float = -1.0, antialiased: bool = false) -> void:
	axis = axis.normalized()
	
	var a = start + axis * distance
	var b = start - axis * distance
	var rel : Vector2 = Vector2(-axis.y, axis.x) * 5
	
	canvas.draw_line(a, b, color, width, antialiased)
	canvas.draw_line(a + rel, a - rel, color, width, antialiased)
	canvas.draw_line(b + rel, b - rel, color, width, antialiased)
