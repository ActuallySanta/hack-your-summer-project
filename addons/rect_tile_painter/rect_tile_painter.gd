@tool
extends EditorPlugin

## Rect Tile Painter -- editor-only drag painting of a region's terrain pieces on a TileMapLayer.
##
## Select any TileMapLayer, flip "Rect Paint" on in the 2D viewport toolbar, then drag. Rect drags out
## a room, Path lays a hall through every tile it crosses, and the right button erases. Every cell's
## piece is worked out from what it's joined to (see rect_grid.gd), and the drag draws live, so what
## you see while dragging is what you get.
##
##   Hard -- rooms and halls come out exactly as drawn: tiles only join where a drag crosses between
##     them, so a room drawn beside another keeps its wall.
##   Soft -- every stroke merges into the region's tiles it touches, so overlapping and touching
##     drags come out as one shape with as few walls as possible.
##   Blind -- every stroke is a shape of its own, drawn over whatever is there: nothing outside the
##     drag changes, and nothing joins it, not even what it overlaps.
##
## Toggle it off and the TileMapLayer edits exactly like it always did -- the plugin stops consuming
## viewport input entirely.

const RectPaintToolbar := preload("res://addons/rect_tile_painter/rect_paint_toolbar.gd")
const RectGrid := preload("res://addons/rect_tile_painter/rect_grid.gd")

## Region choice belongs to the TILESET, not the layer -- every TileMapLayer sharing a tileset shares
## the setting. Keyed by tileset resource path.
const SETTINGS_PATH := "res://addons/rect_tile_painter/tileset_regions.cfg"

## Shared latch so this and Smart Draw can't both swallow the same drag. Whichever tool is switched
## on last owns the viewport.
const ACTIVE_TOOL_META := "tile_paint_active_tool"
const TOOL_ID := "rect_paint"

const PAINT_COLOR := Color(0.38, 0.78, 1.0)
const ERASE_COLOR := Color(1.0, 0.42, 0.38)

var _layer: TileMapLayer = null
## The TileSet the toolbar's region and presets were loaded for.
var _region_tile_set: TileSet = null
var _toolbar: RectPaintToolbar = null
var _settings := ConfigFile.new()

var _hover_cell := Vector2i.ZERO
var _has_hover := false

# The drag in progress, if _stroke_button isn't MOUSE_BUTTON_NONE.
var _stroke_button: MouseButton = MOUSE_BUTTON_NONE
var _stroke_is_rect := true
var _stroke_cells: Array[Vector2i] = [] # The path so far, or the rectangle's two corners
var _last_position := Vector2.ZERO # In cells
var _grid_before: RectGrid
var _tiles_before: Dictionary[Vector2i, Array] = {}
var _data_before := PackedByteArray()
var _changed := {} # Cells the drag has changed so far
var _missing := {}
var _substituted := {}
var _stand_ins := {}


func _enter_tree() -> void:
	_settings.load(SETTINGS_PATH)

	_toolbar = RectPaintToolbar.new()
	_toolbar.enabled_changed.connect(_on_enabled_changed)
	_toolbar.region_changed.connect(_on_region_changed)
	_toolbar.mode_changed.connect(_on_mode_changed)
	_toolbar.preset_save_requested.connect(_on_preset_save_requested)
	_toolbar.preset_delete_requested.connect(_on_preset_delete_requested)
	add_control_to_container(CONTAINER_CANVAS_EDITOR_MENU, _toolbar)
	_toolbar.hide()


func _exit_tree() -> void:
	_cancel_stroke()
	_set_layer(null)
	if _toolbar != null:
		remove_control_from_container(CONTAINER_CANVAS_EDITOR_MENU, _toolbar)
		_toolbar.queue_free()
		_toolbar = null


func _get_plugin_name() -> String:
	return "Rect Tile Painter"


func _handles(object: Object) -> bool:
	return object is TileMapLayer


func _edit(object: Object) -> void:
	_cancel_stroke()
	_set_layer(object as TileMapLayer)
	_load_region_for_layer()
	_load_presets_for_layer()
	_refresh_status()


func _make_visible(visible: bool) -> void:
	if _toolbar != null:
		_toolbar.visible = visible
	if not visible:
		_cancel_stroke()
		_has_hover = false
		_set_layer(null)


func _set_layer(layer: TileMapLayer) -> void:
	if is_instance_valid(_layer) and _layer.changed.is_connected(_on_layer_changed):
		_layer.changed.disconnect(_on_layer_changed)
	_layer = layer
	if _layer != null:
		_layer.changed.connect(_on_layer_changed)


## Swapping the layer's TileSet in the Inspector doesn't select the layer again. Without this the
## toolbar went on showing the old TileSet's region, and the first edit to it saved that region,
## size and all, under the new TileSet.
func _on_layer_changed() -> void:
	if _layer == null or _layer.tile_set == _region_tile_set:
		return
	_cancel_stroke()
	_load_region_for_layer()
	_load_presets_for_layer()
	_refresh_status()
	update_overlays()


#region Input

func _forward_canvas_gui_input(event: InputEvent) -> bool:
	if not _owns_viewport() or _layer.tile_set == null:
		_cancel_stroke()
		return false

	var mouse := event as InputEventMouse
	if mouse:
		_set_hover(Vector2i(_to_cells(mouse.position).floor()))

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
		_extend_stroke(_to_cells(motion.position))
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
			_begin_stroke(button.button_index, button.shift_pressed, _to_cells(button.position))
		elif button.button_index == _stroke_button:
			_end_stroke()
		return true

	var key := event as InputEventKey
	if key and key.pressed and key.keycode == KEY_ESCAPE and _stroke_button != MOUSE_BUTTON_NONE:
		_cancel_stroke()
		return true

	return false


func _layer_to_viewport() -> Transform2D:
	return _layer.get_viewport_transform() * _layer.get_global_transform()


## A position in the 2D viewport, in the layer's cells, so (2.5, 0.5) is the middle of cell (2, 0).
func _to_cells(viewport_position: Vector2) -> Vector2:
	var local := _layer_to_viewport().affine_inverse() * viewport_position
	return local / Vector2(_layer.tile_set.tile_size)


func _set_hover(cell: Vector2i) -> void:
	if _has_hover and cell == _hover_cell:
		return
	_hover_cell = cell
	_has_hover = true
	update_overlays()

#endregion


#region Strokes

func _begin_stroke(button: MouseButton, use_other_mode: bool, position: Vector2) -> void:
	_stroke_button = button
	_stroke_is_rect = _toolbar.rect_mode != use_other_mode
	var cell := Vector2i(position.floor())
	_stroke_cells = [cell]
	if _stroke_is_rect:
		_stroke_cells.append(cell)
	_last_position = position

	_grid_before = RectGrid.new()
	_grid_before.read_layer(_layer, _toolbar.source_id, _toolbar.region_origin, _toolbar.region_size)
	_tiles_before.clear()
	for used_cell in _layer.get_used_cells():
		_tiles_before[used_cell] = [
			_layer.get_cell_source_id(used_cell),
			_layer.get_cell_atlas_coords(used_cell),
			_layer.get_cell_alternative_tile(used_cell),
		]
	_data_before = _layer.tile_map_data
	_changed.clear()
	_update_stroke()


func _extend_stroke(position: Vector2) -> void:
	var old_cells := _stroke_cells.duplicate()
	if _stroke_is_rect:
		_stroke_cells[1] = Vector2i(position.floor())
	else:
		RectGrid.extend_path(_stroke_cells, _last_position, position)
	_last_position = position
	if _stroke_cells != old_cells:
		_update_stroke()


## Draws the layer as it will look if the drag ends here. Each update starts over from the layer as
## it was before the drag, so shrinking a rectangle or backing up a path puts the old tiles back.
func _update_stroke() -> void:
	var stroke := _get_stroke_cells()
	var erasing := _stroke_button == MOUSE_BUTTON_RIGHT
	var soft := _toolbar.join_mode == RectPaintToolbar.Join.SOFT
	_missing.clear()
	_substituted.clear()
	_stand_ins.clear()

	var grid := _grid_before.copy()
	if _toolbar.join_mode == RectPaintToolbar.Join.BLIND:
		grid.isolate()
	if erasing:
		# Soft edits the region's shape, so it leaves other tiles alone. Hard and Blind clear what's there.
		grid.erase(stroke, soft)
	elif _stroke_is_rect:
		grid.add_rect(RectGrid.get_rect(_stroke_cells[0], _stroke_cells[1]), soft)
	else:
		grid.add_path(_stroke_cells, soft)

	# Cells changed last time get redrawn in case they're back to normal.
	var to_draw := _changed
	for cell in stroke:
		for y in range(-RectGrid.REDRAW_MARGIN, RectGrid.REDRAW_MARGIN + 1):
			for x in range(-RectGrid.REDRAW_MARGIN, RectGrid.REDRAW_MARGIN + 1):
				to_draw[cell + Vector2i(x, y)] = true

	var forced := _toolbar.forced_tile_name
	if forced.is_empty() or erasing:
		_changed = grid.draw(
			_layer, _toolbar.source_id, _toolbar.region_origin, _toolbar.region_size,
			_tiles_before, to_draw, _missing, _substituted, _stand_ins
		)
	else:
		_changed = _draw_forced(forced, stroke, to_draw)
	update_overlays()


## The debug dropdown's flood: every cell of the stroke gets the one named tile, and everything the
## last update touched goes back to how it was.
func _draw_forced(piece: String, stroke: Array[Vector2i], to_draw: Dictionary) -> Dictionary:
	var coords: Vector2i = _toolbar.region_origin + RectTileLayout.NAME_TO_TILE[piece]
	var in_stroke := {}
	for cell in stroke:
		in_stroke[cell] = true
	var changed := {}
	for cell: Vector2i in to_draw:
		var old_tile: Array = _tiles_before.get(cell, [])
		var tile := [_toolbar.source_id, coords, 0] if in_stroke.has(cell) else old_tile
		if tile.is_empty():
			_layer.erase_cell(cell)
		else:
			_layer.set_cell(cell, tile[0], tile[1], tile[2])
		if tile != old_tile:
			changed[cell] = true
	if not _tile_exists(_toolbar.source_id, coords):
		_missing[piece] = true
	return changed


func _get_stroke_cells() -> Array[Vector2i]:
	if not _stroke_is_rect:
		return _stroke_cells
	return RectGrid.rect_cells(RectGrid.get_rect(_stroke_cells[0], _stroke_cells[1]))


func _end_stroke() -> void:
	if _stroke_button == MOUSE_BUTTON_NONE:
		return
	var erasing := _stroke_button == MOUSE_BUTTON_RIGHT
	_stroke_button = MOUSE_BUTTON_NONE
	if not _changed.is_empty() and is_instance_valid(_layer):
		var undo_redo := get_undo_redo()
		var action := "%s %s" % [
			"Erase" if erasing else String(RectPaintToolbar.Join.keys()[_toolbar.join_mode]).capitalize(),
			"Rect Tiles" if _stroke_is_rect else "Path Tiles",
		]
		undo_redo.create_action(action, UndoRedo.MERGE_DISABLE, _layer)
		undo_redo.add_do_property(_layer, &"tile_map_data", _layer.tile_map_data)
		undo_redo.add_undo_property(_layer, &"tile_map_data", _data_before)
		# The drag already drew the tiles, so the action only needs recording.
		undo_redo.commit_action(false)
	_changed.clear()
	_report_problems()
	update_overlays()


func _cancel_stroke() -> void:
	if _stroke_button == MOUSE_BUTTON_NONE:
		return
	_stroke_button = MOUSE_BUTTON_NONE
	if is_instance_valid(_layer):
		_layer.tile_map_data = _data_before
	_changed.clear()
	update_overlays()


func _tile_exists(source_id: int, coords: Vector2i) -> bool:
	var tile_set := _layer.tile_set
	if tile_set == null or not tile_set.has_source(source_id):
		return false
	var atlas := tile_set.get_source(source_id) as TileSetAtlasSource
	if atlas == null:
		# Scene/mesh source -- nothing to validate against, let it through.
		return true
	return atlas.has_tile(coords)


## A substituted piece got the next piece along its fallback chain, a missing one got nothing at all.
## A silent fallback is indistinguishable from the tool picking the wrong piece, so both are reported.
## Stand-ins for pieces outside the region's size are expected on a small sheet, so they only get a
## quiet note. It's still worth one: a region saved with the wrong size looks exactly like that.
func _report_problems() -> void:
	if _missing.is_empty() and _substituted.is_empty():
		if _stand_ins.is_empty():
			_refresh_status()
			return
		var swaps: Array[String] = []
		for piece: String in _stand_ins:
			swaps.append("%s -> %s" % [piece, _stand_ins[piece]])
		_refresh_status(
			"%s region: %d piece%s drawn as stand-ins" % [
				RectTileLayout.SIZE_LABELS[_toolbar.region_size], swaps.size(), "" if swaps.size() == 1 else "s",
			],
			"Pieces outside the region's size, and what drew instead:\n" + "\n".join(swaps)
		)
		return

	var source_id := _toolbar.source_id
	var origin := _toolbar.region_origin

	if not _substituted.is_empty():
		var swaps: Array[String] = []
		for piece: String in _substituted:
			swaps.append("%s (wanted %s) -> drew %s" % [
				piece, origin + RectTileLayout.NAME_TO_TILE[piece], _substituted[piece],
			])
		push_warning(
			"Rect Tile Painter: source %d has no tile for %s. Used the fallback piece instead."
			% [source_id, ", ".join(swaps)]
		)

	if not _missing.is_empty():
		var details: Array[String] = []
		for piece: String in _missing:
			details.append("%s -> %s" % [piece, origin + RectTileLayout.NAME_TO_TILE[piece]])
		push_warning(
			"Rect Tile Painter: source %d has no tile at %s. Skipped those cells."
			% [source_id, ", ".join(details)]
		)

	var parts: Array[String] = []
	if not _missing.is_empty():
		parts.append("%d missing" % _missing.size())
	if not _substituted.is_empty():
		parts.append("%d substituted" % _substituted.size())
	_toolbar.set_status("%s -- see Output" % ", ".join(parts), true)

#endregion


#region Overlay

func _forward_canvas_draw_over_viewport(overlay: Control) -> void:
	if not overlay.mouse_exited.is_connected(_on_viewport_mouse_exited):
		overlay.mouse_exited.connect(_on_viewport_mouse_exited)
	if not _owns_viewport() or _layer.tile_set == null:
		return

	var dragging := _stroke_button != MOUSE_BUTTON_NONE
	var rect: Rect2i
	if dragging and _stroke_is_rect:
		rect = RectGrid.get_rect(_stroke_cells[0], _stroke_cells[1])
	elif _has_hover:
		rect = Rect2i(_hover_cell, Vector2i.ONE)
	else:
		return

	var points := _rect_to_viewport_polygon(rect)
	var color := ERASE_COLOR if _stroke_button == MOUSE_BUTTON_RIGHT else PAINT_COLOR
	overlay.draw_colored_polygon(points, Color(color, 0.12 if dragging else 0.07))
	var outline := points.duplicate()
	outline.append(points[0])
	overlay.draw_polyline(outline, color, 2.0 if dragging else 1.0)

	if not (dragging and _stroke_is_rect):
		return
	var font := overlay.get_theme_default_font()
	var label := "%d x %d" % [rect.size.x, rect.size.y]
	if _toolbar.join_mode == RectPaintToolbar.Join.SOFT:
		# Soft edits one shape, so the buttons add and subtract rather than paint and erase.
		label += "  -" if _stroke_button == MOUSE_BUTTON_RIGHT else "  +"
	var anchor: Vector2 = points[0] + Vector2(2, -6)
	overlay.draw_string(font, anchor + Vector2.ONE, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0, 0, 0, 0.8))
	overlay.draw_string(font, anchor, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)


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


#region Per-tileset settings

func _settings_key() -> String:
	if _layer == null or _layer.tile_set == null:
		return ""
	var path := _layer.tile_set.resource_path
	return path if not path.is_empty() else "<builtin>"


func _load_region_for_layer() -> void:
	if _toolbar == null:
		return
	_region_tile_set = _layer.tile_set if _layer != null else null
	var key := _settings_key()
	if key.is_empty():
		_toolbar.set_region(0, Vector2i.ZERO, RectTileLayout.DEFAULT_SIZE)
		return
	var source_id := int(_settings.get_value(key, "source_id", 0))
	var origin_x := int(_settings.get_value(key, "origin_x", 0))
	var origin_y := int(_settings.get_value(key, "origin_y", 0))
	var size := int(_settings.get_value(key, "size", RectTileLayout.DEFAULT_SIZE))
	_toolbar.set_region(source_id, Vector2i(origin_x, origin_y), size)


func _load_presets_for_layer() -> void:
	if _toolbar == null:
		return
	var raw := _raw_presets()
	var presets: Dictionary[String, Vector4i] = {}
	for preset_name in raw:
		var stored: Variant = raw[preset_name]
		# Presets saved before regions had a size are the 8x6 summation mode always read.
		if stored is Vector3i:
			presets[str(preset_name)] = Vector4i(stored.x, stored.y, stored.z, RectTileLayout.DEFAULT_SIZE)
		elif stored is Vector4i:
			presets[str(preset_name)] = stored
	_toolbar.set_presets(presets)


## Presets live beside the region in the same per-tileset section, as
## name -> Vector4i(source_id, origin_x, origin_y, size).
func _raw_presets() -> Dictionary:
	var key := _settings_key()
	if key.is_empty():
		return {}
	return _settings.get_value(key, "presets", {})


func _on_preset_save_requested(preset_name: String) -> void:
	var key := _settings_key()
	if key.is_empty():
		_toolbar.set_status("This TileSet has no resource path to save against", true)
		return
	var presets := _raw_presets()
	presets[preset_name] = Vector4i(
		_toolbar.source_id, _toolbar.region_origin.x, _toolbar.region_origin.y, _toolbar.region_size
	)
	_settings.set_value(key, "presets", presets)
	_settings.save(SETTINGS_PATH)
	_load_presets_for_layer()


func _on_preset_delete_requested(preset_name: String) -> void:
	var key := _settings_key()
	if key.is_empty():
		return
	var presets := _raw_presets()
	if not presets.erase(preset_name):
		return
	_settings.set_value(key, "presets", presets)
	_settings.save(SETTINGS_PATH)
	_load_presets_for_layer()


func _on_region_changed(source_id: int, region_origin: Vector2i, region_size: int) -> void:
	_cancel_stroke()
	var key := _settings_key()
	if not key.is_empty():
		_settings.set_value(key, "source_id", source_id)
		_settings.set_value(key, "origin_x", region_origin.x)
		_settings.set_value(key, "origin_y", region_origin.y)
		_settings.set_value(key, "size", region_size)
		_settings.save(SETTINGS_PATH)
	_refresh_status()
	update_overlays()


func _on_mode_changed() -> void:
	_cancel_stroke()
	_refresh_status()
	update_overlays()


func _on_enabled_changed(enabled: bool) -> void:
	if enabled:
		Engine.set_meta(ACTIVE_TOOL_META, TOOL_ID)
	else:
		_cancel_stroke()
		_has_hover = false
		if Engine.has_meta(ACTIVE_TOOL_META) and str(Engine.get_meta(ACTIVE_TOOL_META)) == TOOL_ID:
			Engine.set_meta(ACTIVE_TOOL_META, "")
	_refresh_status()
	update_overlays()


## False when another tile tool has claimed the viewport, so the two never fight over one drag.
func _owns_viewport() -> bool:
	if _layer == null or _toolbar == null or not _toolbar.paint_enabled:
		return false
	if Engine.has_meta(ACTIVE_TOOL_META) and str(Engine.get_meta(ACTIVE_TOOL_META)) != TOOL_ID:
		_toolbar.force_disable()
		_cancel_stroke()
		return false
	return true


func _refresh_status(note: String = "", details: String = "") -> void:
	if _toolbar == null:
		return

	var atlas: TileSetAtlasSource = null
	if _layer != null and _layer.tile_set != null and _layer.tile_set.has_source(_toolbar.source_id):
		atlas = _layer.tile_set.get_source(_toolbar.source_id) as TileSetAtlasSource
	_toolbar.set_preview_source(atlas)

	if not _toolbar.paint_enabled:
		_toolbar.set_status("")
		return
	if _layer == null or _layer.tile_set == null:
		_toolbar.set_status("No TileSet on this layer", true)
		return

	var source_id := _toolbar.source_id
	if not _layer.tile_set.has_source(source_id):
		_toolbar.set_status("Source %d not in this TileSet" % source_id, true)
		return

	var origin := _toolbar.region_origin
	var fill_coords: Vector2i = origin + RectTileLayout.NAME_TO_TILE["Fill"]
	if not _tile_exists(source_id, fill_coords):
		_toolbar.set_status("No tile at Fill %s" % fill_coords, true)
		return

	if not note.is_empty():
		_toolbar.set_status(note, false, details)
		return
	var extent := RectTileLayout.extent(_toolbar.region_size)
	_toolbar.set_status("%s ... %s" % [origin, origin + extent - Vector2i.ONE])

#endregion
