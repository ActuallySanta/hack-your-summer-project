@tool
extends EditorPlugin

## Smart Draw -- paints a TileMapLayer from a weighted pool of tiles and meta tiles, and never over
## or under a tile that's already there.
##
## Select a TileMapLayer, flip "Smart Draw" on in the 2D viewport toolbar, and pick what to draw in
## the Smart Draw tab. Paint, Line, Rect and Fill place from the pool; the right button (or the
## Eraser) takes tiles out, whole. The placement rules live in smart_placer.gd.
##
## It only draws while its tab is showing, the same rule the TileMap tab follows, so the two never
## paint at once: opening the TileMap tab hands the viewport back to Godot's own tools.

const SmartDrawToolbar := preload("res://addons/smart_tile_draw/smart_draw_toolbar.gd")
const SmartDockPanel := preload("res://addons/smart_tile_draw/smart_dock_panel.gd")
const SmartPlacer := preload("res://addons/smart_tile_draw/smart_placer.gd")
const SmartTiles := preload("res://addons/smart_tile_draw/smart_tiles.gd")

## Shared with Rect Paint, so the two can't both swallow the same drag. Whichever tool is switched
## on last owns the viewport.
const ACTIVE_TOOL_META := "tile_paint_active_tool"
const TOOL_ID := "smart_draw"

## Fill gives up rather than lock up the editor on an area bigger than this.
const FILL_LIMIT := 40000

const PAINT_COLOR := Color(0.45, 0.85, 0.55)
const ERASE_COLOR := Color(1.0, 0.42, 0.38)
const CAPTURE_COLOR := Color(1.0, 0.78, 0.3)

var _layer: TileMapLayer
var _toolbar: SmartDrawToolbar
var _panel: SmartDockPanel
var _dock: EditorDock
var _selected := false # A TileMapLayer is selected, so the toolbar is showing

var _hover_cell := Vector2i.ZERO
var _has_hover := false

# The drag in progress, if _stroke_button isn't MOUSE_BUTTON_NONE.
var _stroke_button: MouseButton = MOUSE_BUTTON_NONE
var _stroke_mode := 0 # A SmartDrawToolbar.Mode: Shift turns a Paint drag into Line or Rect
var _stroke_erasing := false
var _stroke_start := Vector2i.ZERO
var _stroke_end := Vector2i.ZERO
var _seed := 0
var _tiles_before := {} # The layer when the drag began: cell -> [source_id, atlas_coords, alternative]
var _reader: SmartPlacer # What _tiles_before covers, for placing and erasing against
var _placer: SmartPlacer # Paint only: carries on across the whole drag
var _metas := [] # Meta tiles erasing takes out whole, as they were when the drag began
var _data_before := PackedByteArray()
var _applied := {} # Cells the drag has set or cleared so far

## Armed by the tab's Capture button: the next left drag makes a meta tile instead of drawing.
var _capturing := false


func _enter_tree() -> void:
	_toolbar = SmartDrawToolbar.new()
	_toolbar.enabled_changed.connect(_on_enabled_changed)
	_toolbar.mode_changed.connect(_on_mode_changed)
	add_control_to_container(CONTAINER_CANVAS_EDITOR_MENU, _toolbar)
	_toolbar.hide()

	_panel = SmartDockPanel.new()
	_panel.pool_changed.connect(_refresh_status)
	_panel.capture_requested.connect(_on_capture_requested)
	_panel.pattern_delete_requested.connect(_on_pattern_delete_requested)
	_panel.make_meta_requested.connect(_on_make_meta_requested)

	_dock = EditorDock.new()
	_dock.title = "Smart Draw"
	_dock.default_slot = EditorDock.DOCK_SLOT_BOTTOM
	_dock.available_layouts = EditorDock.DOCK_LAYOUT_HORIZONTAL
	# Like the TileMap tab, it only shows up while a layer is selected.
	_dock.transient = true
	_dock.global = false
	_dock.add_child(_panel)
	_dock.visibility_changed.connect(_refresh_status)
	add_dock(_dock)
	_dock.close()


func _exit_tree() -> void:
	_cancel_stroke()
	if _toolbar != null:
		remove_control_from_container(CONTAINER_CANVAS_EDITOR_MENU, _toolbar)
		_toolbar.queue_free()
		_toolbar = null
	if _dock != null:
		remove_dock(_dock)
		_dock.queue_free()
		_dock = null


func _get_plugin_name() -> String:
	return "Smart Tile Draw"


func _handles(object: Object) -> bool:
	return object is TileMapLayer


func _edit(object: Object) -> void:
	_cancel_stroke()
	_set_capturing(false)
	_layer = object as TileMapLayer
	_panel.set_tile_set(_layer.tile_set if _layer != null else null)
	_refresh_status()


func _make_visible(visible: bool) -> void:
	_selected = visible
	if _toolbar != null:
		_toolbar.visible = visible
	if visible:
		if _toolbar.draw_enabled:
			_show_dock()
	else:
		_cancel_stroke()
		_set_capturing(false)
		_has_hover = false
		_dock.close()


func _show_dock() -> void:
	_dock.open()
	# Deferred so it runs after the TileMap tab opens, leaving this tab in front of it.
	_raise_dock.call_deferred()


func _raise_dock() -> void:
	if _selected and _toolbar.draw_enabled:
		_dock.make_visible()


## False when another tile tool has claimed the viewport, or the Smart Draw tab isn't showing.
func _is_active() -> bool:
	if not _selected or not is_instance_valid(_layer) or _layer.tile_set == null:
		return false
	if not _toolbar.draw_enabled or not _dock.is_visible_in_tree():
		return false
	if Engine.has_meta(ACTIVE_TOOL_META) and str(Engine.get_meta(ACTIVE_TOOL_META)) != TOOL_ID:
		_toolbar.force_disable()
		_set_capturing(false)
		return false
	return true


#region Input

func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not _is_active():
		_cancel_stroke()
		return false
	if _panel.get_tile_set() != _layer.tile_set:
		_panel.set_tile_set(_layer.tile_set)

	var mouse := event as InputEventMouse
	if mouse:
		_set_hover(_to_cell(mouse.position))

	var key := event as InputEventKey
	if key:
		return _handle_key(key)

	var motion := event as InputEventMouseMotion
	if motion:
		if _stroke_button == MOUSE_BUTTON_NONE:
			# Let other tools see it, so panning and the rest of the editor still feel normal.
			return false
		# The button came up somewhere we didn't hear about, like outside the editor window.
		var mask := MOUSE_BUTTON_MASK_LEFT if _stroke_button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT
		if not motion.button_mask & mask:
			_end_stroke()
			return false
		_extend_stroke(_to_cell(motion.position))
		return true

	var button := event as InputEventMouseButton
	if button and (button.button_index == MOUSE_BUTTON_LEFT or button.button_index == MOUSE_BUTTON_RIGHT):
		if button.pressed:
			if button.button_index == _stroke_button:
				# A second press without a release means the release got lost, so that drag is done.
				_end_stroke()
			elif _stroke_button != MOUSE_BUTTON_NONE:
				# The other button pressed mid-drag cancels it.
				_cancel_stroke()
				return true
			_begin_stroke(button)
		elif button.button_index == _stroke_button:
			_end_stroke()
		return true

	return false


## The TileMap tab's letters: D paint, L line, R rect, B fill, E eraser. Esc cancels a drag or Capture.
func _handle_key(key: InputEventKey) -> bool:
	if not key.pressed or key.echo:
		return false
	if key.keycode == KEY_ESCAPE:
		if _stroke_button != MOUSE_BUTTON_NONE:
			_cancel_stroke()
			return true
		if _capturing:
			_set_capturing(false)
			return true
		return false
	if _stroke_button != MOUSE_BUTTON_NONE or key.shift_pressed or key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return false
	match key.keycode:
		KEY_D:
			_toolbar.set_mode(SmartDrawToolbar.Mode.PAINT)
		KEY_L:
			_toolbar.set_mode(SmartDrawToolbar.Mode.LINE)
		KEY_R:
			_toolbar.set_mode(SmartDrawToolbar.Mode.RECT)
		KEY_B:
			_toolbar.set_mode(SmartDrawToolbar.Mode.FILL)
		KEY_E:
			_toolbar.set_eraser(not _toolbar.eraser)
		_:
			return false
	return true


func _layer_to_viewport() -> Transform2D:
	return _layer.get_viewport_transform() * _layer.get_global_transform()


func _to_cell(viewport_position: Vector2) -> Vector2i:
	return _layer.local_to_map(_layer_to_viewport().affine_inverse() * viewport_position)


func _set_hover(cell: Vector2i) -> void:
	if _has_hover and cell == _hover_cell:
		return
	_hover_cell = cell
	_has_hover = true
	update_overlays()

#endregion


#region Strokes

func _begin_stroke(button: InputEventMouseButton) -> void:
	var cell := _to_cell(button.position)
	_stroke_button = button.button_index
	_stroke_start = cell
	_stroke_end = cell
	_applied.clear()
	if _capturing:
		if button.button_index == MOUSE_BUTTON_RIGHT:
			_stroke_button = MOUSE_BUTTON_NONE
			_set_capturing(false)
		update_overlays()
		return

	_stroke_erasing = button.button_index == MOUSE_BUTTON_RIGHT or _toolbar.eraser
	_stroke_mode = _toolbar.mode
	if _stroke_mode == SmartDrawToolbar.Mode.PAINT and button.shift_pressed:
		var rect := button.ctrl_pressed or button.meta_pressed
		_stroke_mode = SmartDrawToolbar.Mode.RECT if rect else SmartDrawToolbar.Mode.LINE
	if not _stroke_erasing and not SmartPlacer.new(_layer.tile_set, _panel.get_entries()).can_place():
		_stroke_button = MOUSE_BUTTON_NONE
		_toolbar.set_status("The pool is empty: pick tiles in the Smart Draw tab", true)
		return

	_seed = randi()
	_data_before = _layer.tile_map_data
	_tiles_before = SmartPlacer.read_tiles(_layer)
	_reader = SmartPlacer.new(_layer.tile_set)
	_reader.cover_tiles(_tiles_before)
	_metas = _panel.get_metas()

	match _stroke_mode:
		SmartDrawToolbar.Mode.PAINT:
			_placer = _new_placer()
			_paint([cell])
		SmartDrawToolbar.Mode.FILL:
			_fill(cell)
		_:
			_update_shape()
	update_overlays()


func _extend_stroke(cell: Vector2i) -> void:
	if cell == _stroke_end:
		return
	var previous := _stroke_end
	_stroke_end = cell
	if not _capturing:
		match _stroke_mode:
			SmartDrawToolbar.Mode.PAINT:
				# Every cell between two mouse events, so a fast drag leaves no gaps.
				var cells := Geometry2D.bresenham_line(previous, cell)
				cells.remove_at(0)
				_paint(cells)
			SmartDrawToolbar.Mode.LINE, SmartDrawToolbar.Mode.RECT:
				_update_shape()
	update_overlays()


func _new_placer() -> SmartPlacer:
	var placer := SmartPlacer.new(_layer.tile_set, _panel.get_entries(), _seed)
	placer.covered = _reader.covered.duplicate()
	return placer


## Paint adds as it goes: what's placed stays placed for the rest of the drag.
func _paint(cells: Array[Vector2i]) -> void:
	if _stroke_erasing:
		_erase_cells(_reader.get_erase_cells(cells, _tiles_before, _metas).keys())
		return
	for cell in cells:
		_placer.place(cell)
	for cell: Vector2i in _placer.placed:
		if not _applied.has(cell):
			var tile: Array = _placer.placed[cell]
			_layer.set_cell(cell, tile[0], tile[1], tile[2])
			_applied[cell] = tile


## Line and Rect start over from the layer as it was before the drag whenever the end moves, so
## pulling one back gives back what it covered. The seed stays put, so the tiles don't reshuffle.
func _update_shape() -> void:
	var targets := _shape_cells()
	var result := {}
	if _stroke_erasing:
		result = _reader.get_erase_cells(targets, _tiles_before, _metas)
	else:
		var placer := _new_placer()
		if _stroke_mode == SmartDrawToolbar.Mode.RECT:
			for cell in targets:
				placer.area[cell] = true
		for cell in targets:
			placer.place(cell)
		result = placer.placed

	for cell: Vector2i in _applied:
		if not result.has(cell):
			_restore(cell)
	for cell: Vector2i in result:
		if _stroke_erasing:
			if not _applied.has(cell):
				_layer.erase_cell(cell)
		elif _applied.get(cell, []) != result[cell]:
			var tile: Array = result[cell]
			_layer.set_cell(cell, tile[0], tile[1], tile[2])
	_applied = result


func _fill(cell: Vector2i) -> void:
	var bounds := _fill_bounds(cell)
	if _stroke_erasing:
		# Empties the joined area made of the pool's tiles, or of the clicked tile if it's not in
		# the pool, so a random fill comes back out in one click.
		if not _reader.covered.has(cell):
			return
		var clicked: Array = _tiles_before[_reader.covered[cell]]
		var keys := _panel.get_pool_keys()
		var clicked_key := SmartTiles.tile_key(clicked[0], clicked[1], clicked[2])
		if not keys.has(clicked_key):
			keys = {clicked_key: true}
		var joined := _reader.flood_tiles(cell, bounds, FILL_LIMIT, keys, _tiles_before)
		if joined.size() > FILL_LIMIT:
			_toolbar.set_status("That area is too big to fill (over %d cells)" % FILL_LIMIT, true)
			return
		_erase_cells(_reader.get_erase_cells(joined, _tiles_before, _metas).keys())
		return

	var placer := _new_placer()
	var empty := placer.flood_free(cell, bounds, FILL_LIMIT)
	if empty.size() > FILL_LIMIT:
		_toolbar.set_status("That area is too big to fill (over %d cells)" % FILL_LIMIT, true)
		return
	for target in empty:
		placer.area[target] = true
	for target in empty:
		placer.place(target)
	for target: Vector2i in placer.placed:
		var tile: Array = placer.placed[target]
		_layer.set_cell(target, tile[0], tile[1], tile[2])
		_applied[target] = tile


## Fill keeps inside the area the edited scene's tile layers use, like the TileMap tab's bucket, so
## a click outside a room doesn't run off forever.
func _fill_bounds(cell: Vector2i) -> Rect2i:
	var bounds := Rect2i(cell, Vector2i.ONE)
	var layers: Array[Node] = [_layer]
	var root := EditorInterface.get_edited_scene_root()
	if root != null:
		layers.append_array(root.find_children("*", "TileMapLayer", true, false))
	for node in layers:
		var other := node as TileMapLayer
		var used := other.get_used_rect()
		if not used.has_area():
			continue
		var a := _layer.local_to_map(_layer.to_local(other.to_global(other.map_to_local(used.position))))
		var b := _layer.local_to_map(_layer.to_local(other.to_global(other.map_to_local(used.end - Vector2i.ONE))))
		bounds = bounds.merge(Rect2i(a.min(b), (a - b).abs() + Vector2i.ONE))
	return bounds


func _erase_cells(cells: Array) -> void:
	for cell: Vector2i in cells:
		if not _applied.has(cell):
			_layer.erase_cell(cell)
			_applied[cell] = true


func _restore(cell: Vector2i) -> void:
	var tile: Array = _tiles_before.get(cell, [])
	if tile.is_empty():
		_layer.erase_cell(cell)
	else:
		_layer.set_cell(cell, tile[0], tile[1], tile[2])


func _shape_rect() -> Rect2i:
	return Rect2i(_stroke_start.min(_stroke_end), (_stroke_start - _stroke_end).abs() + Vector2i.ONE)


func _shape_cells() -> Array[Vector2i]:
	if _stroke_mode == SmartDrawToolbar.Mode.LINE:
		return Geometry2D.bresenham_line(_stroke_start, _stroke_end)
	var rect := _shape_rect()
	var cells: Array[Vector2i] = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			cells.append(Vector2i(x, y))
	return cells


func _end_stroke() -> void:
	if _stroke_button == MOUSE_BUTTON_NONE:
		return
	_stroke_button = MOUSE_BUTTON_NONE
	if _capturing:
		_finish_capture()
		return
	if not _applied.is_empty() and is_instance_valid(_layer):
		var undo_redo := get_undo_redo()
		var action := "%s %s" % [
			"Smart Erase" if _stroke_erasing else "Smart Draw", SmartDrawToolbar.MODE_LABELS[_stroke_mode],
		]
		undo_redo.create_action(action, UndoRedo.MERGE_DISABLE, _layer)
		undo_redo.add_do_property(_layer, &"tile_map_data", _layer.tile_map_data)
		undo_redo.add_undo_property(_layer, &"tile_map_data", _data_before)
		# The drag already drew the tiles, so the action only needs recording.
		undo_redo.commit_action(false)
	_reset_stroke()


func _cancel_stroke() -> void:
	if _stroke_button == MOUSE_BUTTON_NONE:
		return
	_stroke_button = MOUSE_BUTTON_NONE
	if not _capturing and not _applied.is_empty() and is_instance_valid(_layer):
		_layer.tile_map_data = _data_before
	_reset_stroke()


func _reset_stroke() -> void:
	_applied.clear()
	_tiles_before.clear()
	_metas.clear()
	_placer = null
	_reader = null
	update_overlays()

#endregion


#region Meta tiles

func _on_capture_requested() -> void:
	if not _is_active():
		return
	_set_capturing(true)


func _set_capturing(on: bool) -> void:
	if _capturing == on:
		return
	_capturing = on
	_refresh_status()
	update_overlays()


func _finish_capture() -> void:
	var rect := _shape_rect()
	_reset_stroke()
	_set_capturing(false)
	var cells: Array[Vector2i] = []
	for cell in _layer.get_used_cells():
		# Cells naming no tile draw nothing, and would only make the meta tile look broken.
		if rect.has_point(cell) and SmartTiles.tile_exists(_layer.tile_set, _layer.get_cell_source_id(cell),
				_layer.get_cell_atlas_coords(cell), _layer.get_cell_alternative_tile(cell)):
			cells.append(cell)
	if cells.is_empty():
		_toolbar.set_status("Nothing painted there to capture", true)
		return
	var pattern := _layer.get_pattern(cells)
	_add_pattern(pattern, "Capture Meta Tile")
	_panel.take_pattern(pattern)


func _on_make_meta_requested(pattern: TileMapPattern) -> void:
	if is_instance_valid(_layer) and _layer.tile_set != null and not pattern.is_empty():
		_add_pattern(pattern, "Make Meta Tile")
		# The pool's tiles are what it was made from, so it takes their place.
		_panel.use_pattern(pattern)


## Meta tiles are the TileSet's own patterns, so they also show in the TileMap tab's Patterns.
func _add_pattern(pattern: TileMapPattern, action: String) -> void:
	var tile_set := _layer.tile_set
	var index := tile_set.get_patterns_count()
	var undo_redo := get_undo_redo()
	undo_redo.create_action(action, UndoRedo.MERGE_DISABLE, tile_set)
	undo_redo.add_do_method(tile_set, &"add_pattern", pattern, index)
	undo_redo.add_undo_method(tile_set, &"remove_pattern", index)
	undo_redo.commit_action()


func _on_pattern_delete_requested(index: int) -> void:
	if not is_instance_valid(_layer) or _layer.tile_set == null:
		return
	var tile_set := _layer.tile_set
	if index < 0 or index >= tile_set.get_patterns_count():
		return
	var pattern := tile_set.get_pattern(index)
	var undo_redo := get_undo_redo()
	undo_redo.create_action("Delete Meta Tile", UndoRedo.MERGE_DISABLE, tile_set)
	undo_redo.add_do_method(tile_set, &"remove_pattern", index)
	undo_redo.add_undo_method(tile_set, &"add_pattern", pattern, index)
	undo_redo.commit_action()

#endregion


#region Overlay

func _forward_canvas_draw_over_viewport(overlay: Control) -> void:
	if not overlay.mouse_exited.is_connected(_on_viewport_mouse_exited):
		overlay.mouse_exited.connect(_on_viewport_mouse_exited)
	if not _is_active():
		return

	var dragging := _stroke_button != MOUSE_BUTTON_NONE
	var color := PAINT_COLOR
	if _capturing:
		color = CAPTURE_COLOR
	elif _stroke_erasing if dragging else _toolbar.eraser:
		color = ERASE_COLOR

	if dragging and (_capturing or _stroke_mode == SmartDrawToolbar.Mode.RECT):
		var rect := _shape_rect()
		_draw_cells(overlay, rect, color, true)
		_draw_label(overlay, rect, "%d x %d" % [rect.size.x, rect.size.y], color)
	elif dragging and _stroke_mode == SmartDrawToolbar.Mode.LINE:
		for cell in Geometry2D.bresenham_line(_stroke_start, _stroke_end):
			_draw_cells(overlay, Rect2i(cell, Vector2i.ONE), color, false)
	elif _has_hover:
		_draw_cells(overlay, Rect2i(_hover_cell, Vector2i.ONE), color, false)


func _draw_cells(overlay: Control, rect: Rect2i, color: Color, strong: bool) -> void:
	var points := _rect_to_viewport_polygon(rect)
	overlay.draw_colored_polygon(points, Color(color, 0.12 if strong else 0.08))
	var outline := points.duplicate()
	outline.append(points[0])
	overlay.draw_polyline(outline, color, 2.0 if strong else 1.0)


func _draw_label(overlay: Control, rect: Rect2i, text: String, color: Color) -> void:
	var font := overlay.get_theme_default_font()
	var anchor: Vector2 = _rect_to_viewport_polygon(rect)[0] + Vector2(2, -6)
	overlay.draw_string(font, anchor + Vector2.ONE, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0, 0, 0, 0.8))
	overlay.draw_string(font, anchor, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)


func _rect_to_viewport_polygon(rect: Rect2i) -> PackedVector2Array:
	var transform := _layer_to_viewport()
	var tile_size := Vector2(_layer.tile_set.tile_size)
	var top_left := Vector2(rect.position) * tile_size
	var bottom_right := Vector2(rect.end) * tile_size
	return PackedVector2Array([
		transform * top_left,
		transform * Vector2(bottom_right.x, top_left.y),
		transform * bottom_right,
		transform * Vector2(top_left.x, bottom_right.y),
	])


func _on_viewport_mouse_exited() -> void:
	_has_hover = false
	update_overlays()

#endregion


#region Toolbar

func _on_enabled_changed(enabled: bool) -> void:
	if enabled:
		Engine.set_meta(ACTIVE_TOOL_META, TOOL_ID)
		if _selected:
			_show_dock()
	else:
		_cancel_stroke()
		_set_capturing(false)
		_has_hover = false
		if Engine.has_meta(ACTIVE_TOOL_META) and str(Engine.get_meta(ACTIVE_TOOL_META)) == TOOL_ID:
			Engine.set_meta(ACTIVE_TOOL_META, "")
		_dock.close()
	_refresh_status()
	update_overlays()


func _on_mode_changed() -> void:
	_cancel_stroke()
	_refresh_status()
	update_overlays()


func _refresh_status() -> void:
	if _toolbar == null:
		return
	if not _toolbar.draw_enabled:
		_toolbar.set_status("")
		return
	if not is_instance_valid(_layer) or _layer.tile_set == null:
		_toolbar.set_status("No TileSet on this layer", true)
		return
	if _dock == null or not _dock.is_visible_in_tree():
		_toolbar.set_status("Open the Smart Draw tab to draw", true)
		return
	if _capturing:
		_toolbar.set_status("Drag over painted tiles to capture them as a meta tile.  Esc cancels")
		return
	var pool := _panel.describe_pool()
	if pool.is_empty():
		_toolbar.set_status("The pool is empty: pick tiles in the Smart Draw tab", true)
		return
	_toolbar.set_status(pool)

#endregion
