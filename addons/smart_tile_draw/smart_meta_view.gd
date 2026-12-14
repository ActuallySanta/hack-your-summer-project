@tool
extends Control

## The TileSet's patterns as a grid of thumbnails: Smart Draw's meta tiles. A click picks one;
## whether that adds to the pool or replaces it is the panel's call.

signal pattern_clicked(index: int, ctrl: bool)

const SmartTiles := preload("res://addons/smart_tile_draw/smart_tiles.gd")
const SmartEntry := preload("res://addons/smart_tile_draw/smart_entry.gd")

const GAP := 6
const LABEL_HEIGHT := 14

## Thumbnail size in pixels, before the label underneath.
var slot := 72:
	set(value):
		slot = clampi(value, 40, 200)
		update_minimum_size()
		queue_redraw()

## The pattern Delete removes: the last one clicked.
var focused := -1

var _tile_set: TileSet
var _selected := {} # Pattern index -> true, for patterns that are in the pool
var _hover := -1


func _init() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_NONE


func show_patterns(tile_set: TileSet) -> void:
	_tile_set = tile_set
	if _tile_set == null or focused >= _tile_set.get_patterns_count():
		focused = -1
	_hover = -1
	update_minimum_size()
	queue_redraw()


func set_selected(indices: Array) -> void:
	_selected.clear()
	for index: int in indices:
		_selected[index] = true
	queue_redraw()


func _count() -> int:
	return _tile_set.get_patterns_count() if _tile_set != null else 0


func _columns() -> int:
	return maxi(1, int((size.x + GAP) / (slot + GAP)))


func _get_minimum_size() -> Vector2:
	var rows := ceili(float(_count()) / _columns())
	return Vector2(slot, maxi(rows, 1) * (slot + LABEL_HEIGHT + GAP))


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_RESIZED:
			update_minimum_size()
		NOTIFICATION_MOUSE_EXIT:
			_hover = -1
			queue_redraw()


func _slot_rect(index: int) -> Rect2:
	var columns := _columns()
	var cell := Vector2(index % columns, index / columns)
	return Rect2(cell * Vector2(slot + GAP, slot + LABEL_HEIGHT + GAP), Vector2(slot, slot))


func _index_at(point: Vector2) -> int:
	for index in _count():
		if _slot_rect(index).grow_side(SIDE_BOTTOM, LABEL_HEIGHT).has_point(point):
			return index
	return -1


func _draw() -> void:
	var font := get_theme_default_font()
	if _count() == 0:
		draw_string(font, Vector2(4, 18), "No patterns in this TileSet yet.", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.5))
		return
	var accent := _accent()
	for index in _count():
		var rect := _slot_rect(index)
		draw_rect(rect, Color(0.08, 0.08, 0.1))
		var pattern := _tile_set.get_pattern(index)
		var parts := SmartEntry.parts_for_pattern(pattern, _tile_set)
		SmartTiles.draw_parts(self, _tile_set, parts, rect.grow(-4))
		var outline := Color(1, 1, 1, 0.15)
		if not SmartTiles.parts_exist(_tile_set, parts):
			draw_rect(rect, Color(1, 0.3, 0.25, 0.18))
			for line in 2:
				draw_string(font, rect.position + Vector2(4, 14 + 13 * line), ["missing", "tiles"][line],
					HORIZONTAL_ALIGNMENT_LEFT, slot - 8, 11, Color(1, 0.55, 0.45))
			outline = Color(1, 0.4, 0.35, 0.6)
		if _selected.has(index):
			draw_rect(rect, Color(accent, 0.2))
			outline = accent
		elif index == _hover:
			outline = Color.WHITE
		draw_rect(rect, outline, false, 2.0 if _selected.has(index) or index == focused else 1.0)
		var pattern_size := pattern.get_size()
		var label := "#%d  %dx%d" % [index, pattern_size.x, pattern_size.y]
		var color := Color.WHITE if index == focused else Color(1, 1, 1, 0.6)
		draw_string(font, rect.position + Vector2(0, slot + LABEL_HEIGHT - 3), label, HORIZONTAL_ALIGNMENT_LEFT, slot, 11, color)


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion:
		var index := _index_at(motion.position)
		if index != _hover:
			_hover = index
			queue_redraw()
		return
	var button := event as InputEventMouseButton
	if button == null:
		return
	if button.ctrl_pressed and button.pressed and (button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		slot += 16 if button.button_index == MOUSE_BUTTON_WHEEL_UP else -16
		accept_event()
		return
	if button.button_index != MOUSE_BUTTON_LEFT or not button.pressed:
		return
	accept_event()
	var index := _index_at(button.position)
	if index == -1:
		return
	focused = index
	queue_redraw()
	pattern_clicked.emit(index, button.ctrl_pressed or button.meta_pressed)


func _get_tooltip(at_position: Vector2) -> String:
	var index := _index_at(at_position)
	if index == -1:
		return ""
	var pattern := _tile_set.get_pattern(index)
	var cells := pattern.get_used_cells()
	var kept := {}
	for part: Array in SmartEntry.parts_for_pattern(pattern, _tile_set):
		kept[part[0]] = true
	var lines: Array[String] = ["Meta tile #%d: %d part%s" % [index, kept.size(), "" if kept.size() == 1 else "s"]]
	for cell in cells:
		var source_id := pattern.get_cell_source_id(cell)
		var coords := pattern.get_cell_atlas_coords(cell)
		var note := ""
		if not kept.has(cell):
			note = "  (under a big tile, left out)"
		elif not SmartTiles.tile_exists(_tile_set, source_id, coords, pattern.get_cell_alternative_tile(cell)):
			note = "  (no such tile)"
		lines.append("  %s <- source %d, tile %s%s" % [cell, source_id, coords, note])
	return "\n".join(lines)


func _accent() -> Color:
	if Engine.is_editor_hint():
		return EditorInterface.get_editor_theme().get_color(&"accent_color", &"Editor")
	return Color(0.44, 0.73, 0.98)
