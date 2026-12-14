@tool
extends Control

## One atlas source drawn as a palette. A click picks a tile and a dragged box picks every tile it
## touches; whether that adds to the pool or replaces it is the panel's call. Any frame of an
## animated tile, or any cell of a big one, stands for the whole tile.

signal tile_clicked(coords: Vector2i, ctrl: bool)
signal tiles_boxed(tiles: Array[Vector2i], ctrl: bool)

const NONE := Vector2i(-1, -1)

var zoom := 2:
	set(value):
		zoom = clampi(value, 1, 8)
		update_minimum_size()
		queue_redraw()

var _atlas: TileSetAtlasSource
var _selected := {} # Atlas coords -> true, for tiles that are in the pool
var _hover := NONE # Grid cell under the mouse
var _press := NONE # Grid cell the drag started on
var _drag := NONE


func _init() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_NONE


func show_atlas(atlas: TileSetAtlasSource) -> void:
	_atlas = atlas
	_press = NONE
	_hover = NONE
	update_minimum_size()
	queue_redraw()


func set_selected(coords: Array) -> void:
	_selected.clear()
	for tile: Vector2i in coords:
		_selected[tile] = true
	queue_redraw()


func _get_minimum_size() -> Vector2:
	if _atlas == null or _atlas.texture == null:
		return Vector2(64, 64)
	return _atlas.texture.get_size() * zoom


func _draw() -> void:
	if _atlas == null or _atlas.texture == null:
		return
	var texture_rect := Rect2(Vector2.ZERO, _atlas.texture.get_size() * zoom)
	draw_rect(texture_rect, Color(0.1, 0.1, 0.12))
	draw_texture_rect(_atlas.texture, texture_rect, false)

	# Shade the grid cells no tile uses, like the TileSet editor does.
	var grid := _atlas.get_atlas_grid_size()
	for y in grid.y:
		for x in grid.x:
			if _atlas.get_tile_at_coords(Vector2i(x, y)) == NONE:
				draw_rect(_cell_rect(Vector2i(x, y)), Color(0, 0, 0, 0.55))

	var accent := _accent()
	for i in _atlas.get_tiles_count():
		var coords := _atlas.get_tile_id(i)
		var rect := _tile_rect(coords, 0)
		var frames := _atlas.get_tile_animation_frames_count(coords)
		for frame in range(1, frames):
			draw_rect(_tile_rect(coords, frame), Color(1, 1, 1, 0.08), false, 1.0)
		draw_rect(rect, Color(1, 1, 1, 0.18), false, 1.0)
		if frames > 1:
			# A corner flag on the first frame: this tile animates.
			var corner := rect.position + Vector2(rect.size.x, 0)
			draw_colored_polygon(PackedVector2Array([corner, corner + Vector2(-7, 0), corner + Vector2(0, 7)]), Color(1.0, 0.75, 0.3))
		if _selected.has(coords):
			draw_rect(rect, Color(accent, 0.25))
			draw_rect(rect.grow(-1), accent, false, 2.0)

	if _press != NONE and _drag != NONE and _press != _drag:
		var box := _cell_rect(_press).merge(_cell_rect(_drag))
		draw_rect(box, Color(accent, 0.15))
		draw_rect(box, accent, false, 1.0)
	elif _hover != NONE:
		var hovered := _atlas.get_tile_at_coords(_hover)
		if hovered != NONE:
			draw_rect(_tile_rect(hovered, 0), Color.WHITE, false, 1.0)


func _gui_input(event: InputEvent) -> void:
	if _atlas == null:
		return
	var motion := event as InputEventMouseMotion
	if motion:
		var cell := _cell_at(motion.position)
		if cell != _hover or _press != NONE:
			_hover = cell
			if _press != NONE and cell != NONE:
				_drag = cell
			queue_redraw()
		return

	var button := event as InputEventMouseButton
	if button == null:
		return
	if button.ctrl_pressed and button.pressed and (button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		zoom += 1 if button.button_index == MOUSE_BUTTON_WHEEL_UP else -1
		accept_event()
		return
	if button.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	if button.pressed:
		_press = _cell_at(button.position)
		_drag = _press
		queue_redraw()
		return
	if _press == NONE:
		return
	var ctrl := button.ctrl_pressed or button.meta_pressed
	if _drag == _press or _drag == NONE:
		var coords := _atlas.get_tile_at_coords(_press)
		if coords != NONE:
			tile_clicked.emit(coords, ctrl)
	else:
		tiles_boxed.emit(_tiles_in_box(_press, _drag), ctrl)
	_press = NONE
	_drag = NONE
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = NONE
		queue_redraw()


func _get_tooltip(at_position: Vector2) -> String:
	var cell := _cell_at(at_position)
	var coords := _atlas.get_tile_at_coords(cell) if _atlas != null and cell != NONE else NONE
	if coords == NONE:
		return ""
	var lines: Array[String] = ["Tile %d, %d" % [coords.x, coords.y]]
	var size := _atlas.get_tile_size_in_atlas(coords)
	if size != Vector2i.ONE:
		lines.append("Big tile, %d x %d cells" % [size.x, size.y])
	var frames := _atlas.get_tile_animation_frames_count(coords)
	if frames > 1:
		lines.append("Animated, %d frames" % frames)
	return "\n".join(lines)


func _tiles_in_box(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
		for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
			var coords := _atlas.get_tile_at_coords(Vector2i(x, y))
			if coords != NONE and not tiles.has(coords):
				tiles.append(coords)
	return tiles


## The atlas grid cell under a point, or NONE.
func _cell_at(point: Vector2) -> Vector2i:
	if _atlas == null:
		return NONE
	var step := Vector2(_atlas.texture_region_size + _atlas.separation)
	var cell := Vector2i(((point / zoom - Vector2(_atlas.margins)) / step).floor())
	var grid := _atlas.get_atlas_grid_size()
	if cell.x < 0 or cell.y < 0 or cell.x >= grid.x or cell.y >= grid.y:
		return NONE
	return cell


func _cell_rect(cell: Vector2i) -> Rect2:
	var step := Vector2(_atlas.texture_region_size + _atlas.separation)
	var position := Vector2(_atlas.margins) + Vector2(cell) * step
	return Rect2(position * zoom, Vector2(_atlas.texture_region_size) * zoom)


func _tile_rect(coords: Vector2i, frame: int) -> Rect2:
	var region := Rect2(_atlas.get_tile_texture_region(coords, frame))
	return Rect2(region.position * zoom, region.size * zoom)


func _accent() -> Color:
	if Engine.is_editor_hint():
		return EditorInterface.get_editor_theme().get_color(&"accent_color", &"Editor")
	return Color(0.44, 0.73, 0.98)
