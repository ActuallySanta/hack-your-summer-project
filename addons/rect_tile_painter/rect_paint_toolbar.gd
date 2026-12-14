@tool
extends HBoxContainer

## Toolbar strip shown in the 2D viewport whenever a TileMapLayer is selected.
## Owns nothing but UI state; the plugin reads these properties.

signal enabled_changed(enabled: bool)
signal region_changed(source_id: int, region_origin: Vector2i, region_size: int)
signal mode_changed
signal preset_save_requested(preset_name: String)
signal preset_delete_requested(preset_name: String)

const RectRegionInfo := preload("res://addons/rect_tile_painter/rect_region_info.gd")
const SETTINGS_SECTION := "rect_tile_painter"

## How a stroke treats what's already on the layer.
enum Join {
	## Merges into the region's tiles it touches.
	SOFT,
	## Joins only where the drag crosses between tiles.
	HARD,
	## Joins nothing, and changes nothing outside the drag.
	BLIND,
}

## Item 0 of the preset dropdown is a placeholder, never a real preset.
const PRESET_PLACEHOLDER := "Presets"

var paint_enabled: bool:
	get: return _toggle != null and _toggle.button_pressed

## The Join the next stroke uses.
var join_mode: int:
	get:
		for mode in _join_buttons.size():
			if _join_buttons[mode].button_pressed:
				return mode
		return Join.SOFT

## Whether a plain drag draws a rectangle (true) or a path. Shift at the start of a drag swaps it.
var rect_mode: bool:
	get: return _rect_button == null or _rect_button.button_pressed

var source_id: int:
	get: return int(_source_spin.value) if _source_spin != null else 0

var region_origin: Vector2i:
	get:
		if _origin_x == null:
			return Vector2i.ZERO
		return Vector2i(int(_origin_x.value), int(_origin_y.value))

## How much of the 11x6 layout the region's art has drawn (a RectTileLayout.Size).
var region_size: int:
	get: return _size_option.selected if _size_option != null else RectTileLayout.DEFAULT_SIZE

## "" means "pick from the shape". Anything else forces every cell of the stroke to that named
## tile, for eyeballing that the dictionary points where you think it does.
var forced_tile_name: String:
	get:
		if _tile_option == null or _tile_option.selected <= 0:
			return ""
		return _tile_option.get_item_text(_tile_option.selected)

var _toggle: CheckButton
var _extras: HBoxContainer
var _join_buttons: Array[Button] = [] # Indexed by Join
var _path_button: Button
var _rect_button: Button
var _source_spin: SpinBox
var _origin_x: SpinBox
var _origin_y: SpinBox
var _size_option: OptionButton
var _info: RectRegionInfo
var _preset_option: OptionButton
var _preset_delete: Button
var _name_dialog: ConfirmationDialog
var _name_edit: LineEdit
var _tile_option: OptionButton
var _status: Label
var _suppress_signals := false

## name -> Vector4i(source_id, origin_x, origin_y, region_size), owned by the plugin.
var _presets: Dictionary[String, Vector4i] = {}


func _init() -> void:
	add_theme_constant_override("separation", 6)

	_toggle = CheckButton.new()
	_toggle.text = "Rect Paint"
	_toggle.tooltip_text = (
		"LMB drag draws, RMB drag erases. Shift at the start of a drag swaps Rect and Path,\n"
		+ "and Esc cancels a drag.\n"
		+ "While this is on, normal tile painting in the viewport is suspended."
	)
	_toggle.toggled.connect(_on_toggled)
	add_child(_toggle)

	# Everything past the toggle is hidden while the tool is off, so two of these strips don't
	# stretch the 2D viewport. The controls still exist, so their values survive.
	_extras = HBoxContainer.new()
	_extras.add_theme_constant_override("separation", 6)
	add_child(_extras)

	var joins := ButtonGroup.new()
	_join_buttons = [
		_make_mode_button("Soft", joins,
			"Every stroke merges into the region's tiles it touches, with as few walls as possible.\n"
			+ "Overlapping or touching drags come out as one shape."),
		_make_mode_button("Hard", joins,
			"Rooms and halls come out exactly as drawn. Tiles only join where a drag crosses\n"
			+ "between them, so drawing next to a room never connects to it."),
		_make_mode_button("Blind", joins,
			"Every stroke is a shape of its own, drawn over whatever is there. Nothing outside\n"
			+ "the drag changes, and nothing joins it, not even what it overlaps."),
	]
	_join_buttons[_stored_join()].button_pressed = true
	for mode in _join_buttons.size():
		_join_buttons[mode].toggled.connect(_on_join_toggled.bind(mode))

	_extras.add_child(_make_separator())

	var shapes := ButtonGroup.new()
	_rect_button = _make_mode_button("Rect", shapes,
		"Drag out a rectangle. A one-wide rectangle is a hall.")
	_path_button = _make_mode_button("Path", shapes,
		"Lay a one-wide path through every tile you drag over. Dragging back shortens it.\n"
		+ "In Hard mode it reads as a hall, joining rooms only where it crosses into them.\n"
		+ "In Blind mode it's a hall of its own, drawn over whatever it crosses.")
	(_rect_button if _get_setting("rect", true) else _path_button).button_pressed = true
	_rect_button.toggled.connect(func(on: bool) -> void:
		_set_setting("rect", on)
		mode_changed.emit())

	_extras.add_child(_make_separator())

	_extras.add_child(_make_label("Src", "TileSet source id the region lives in."))
	_source_spin = _make_spin(0, 4096, "Atlas source id.")
	_extras.add_child(_source_spin)

	_extras.add_child(_make_label("Region", "Atlas coord of the TOP-LEFT tile of the block."))
	_origin_x = _make_spin(0, 4096, "Region origin: X (in tiles).")
	_extras.add_child(_origin_x)
	_origin_y = _make_spin(0, 4096, "Region origin: Y (in tiles).")
	_extras.add_child(_origin_y)

	_size_option = OptionButton.new()
	_size_option.tooltip_text = (
		"How much of the layout this region's art has drawn:\n"
		+ "4x4 -- the original block: corners, edges, fill, columns and bars.\n"
		+ "8x6 -- the terrain block: adds inner corners, tees, steps and the small pieces.\n"
		+ "11x6 -- the full layout: adds the thick steps.\n"
		+ "Pieces outside the size are never read or painted (they fall back to the\n"
		+ "closest piece inside it), since most sheets keep other art there."
	)
	for label in RectTileLayout.SIZE_LABELS:
		_size_option.add_item(label)
	_size_option.select(RectTileLayout.DEFAULT_SIZE)
	_size_option.item_selected.connect(func(_index: int) -> void: _emit_region_changed())
	_extras.add_child(_size_option)

	_info = RectRegionInfo.new()
	_extras.add_child(_info)

	_extras.add_child(_make_separator())

	# Presets: the point is jumping between two tilesheets fast, so this is a dropdown plus
	# save/delete rather than anything modal.
	_preset_option = OptionButton.new()
	_preset_option.tooltip_text = (
		"Saved source, region and size for this TileSet.\n"
		+ "Picking one applies it immediately."
	)
	_preset_option.custom_minimum_size.x = 104
	_preset_option.item_selected.connect(_on_preset_selected)
	_extras.add_child(_preset_option)

	var preset_save := Button.new()
	preset_save.text = "+"
	preset_save.tooltip_text = "Save the current Src, Region and size under a name."
	preset_save.pressed.connect(_on_preset_save_pressed)
	_extras.add_child(preset_save)

	_preset_delete = Button.new()
	_preset_delete.text = "-"
	_preset_delete.tooltip_text = "Delete the selected preset."
	_preset_delete.pressed.connect(_on_preset_delete_pressed)
	_extras.add_child(_preset_delete)

	_name_dialog = ConfirmationDialog.new()
	_name_dialog.title = "Save region preset"
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Preset name"
	_name_edit.custom_minimum_size.x = 220
	_name_dialog.add_child(_name_edit)
	_name_dialog.register_text_enter(_name_edit)
	_name_dialog.confirmed.connect(_on_preset_name_confirmed)
	add_child(_name_dialog)

	_extras.add_child(_make_separator())

	_extras.add_child(_make_label("Tile", "Debug: force every painted cell to one named tile."))
	_tile_option = OptionButton.new()
	_tile_option.tooltip_text = (
		"Auto picks each cell's piece from the shape you draw.\n"
		+ "Picking a name floods the whole stroke with that one tile, so you can\n"
		+ "confirm the dictionary entry points where you think it does."
	)
	_tile_option.add_item("Auto")
	for tile_name in RectTileLayout.tile_names():
		_tile_option.add_item(tile_name)
	_tile_option.select(0)
	_extras.add_child(_tile_option)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 11)
	_status.modulate = Color(1, 1, 1, 0.7)
	_status.mouse_filter = Control.MOUSE_FILTER_PASS # So its tooltip shows
	_extras.add_child(_status)

	_rebuild_preset_items()
	_update_collapsed_state()


## Push values in without re-emitting change signals.
func set_region(new_source_id: int, new_origin: Vector2i, new_size: int) -> void:
	_suppress_signals = true
	_source_spin.value = new_source_id
	_origin_x.value = new_origin.x
	_origin_y.value = new_origin.y
	_size_option.select(clampi(new_size, 0, RectTileLayout.SIZE_LABELS.size() - 1))
	_suppress_signals = false


func set_presets(new_presets: Dictionary[String, Vector4i]) -> void:
	_presets = new_presets
	_rebuild_preset_items()


## The atlas the (i) popover renders. Null is fine -- it draws empty slots.
func set_preview_source(source: TileSetAtlasSource) -> void:
	if _info != null:
		_info.describe(source, source_id, region_origin, region_size)


## Used when another tile tool claims the viewport, so two tools can't fight over the same drag.
func force_disable() -> void:
	if _toggle.button_pressed:
		_toggle.set_pressed_no_signal(false)
		_update_collapsed_state()


func set_status(text: String, is_warning: bool = false, details: String = "") -> void:
	_status.text = text
	_status.tooltip_text = details
	_status.modulate = Color(1, 0.55, 0.45) if is_warning else Color(1, 1, 1, 0.7)


func _on_toggled(pressed: bool) -> void:
	_update_collapsed_state()
	enabled_changed.emit(pressed)


func _on_join_toggled(on: bool, mode: int) -> void:
	if on:
		_set_setting("join", mode)
		mode_changed.emit()


## Before Blind existed the choice was a Soft/Hard switch, saved as "hard".
func _stored_join() -> int:
	var stored: int = _get_setting("join", -1)
	if stored < 0 or stored >= Join.size():
		return Join.HARD if _get_setting("hard", false) else Join.SOFT
	return stored


func _on_region_spin_changed(_value: float) -> void:
	_emit_region_changed()


func _emit_region_changed() -> void:
	if _suppress_signals:
		return
	region_changed.emit(source_id, region_origin, region_size)


func _on_preset_selected(index: int) -> void:
	if index <= 0:
		return
	var preset_name := _preset_option.get_item_text(index)
	if not _presets.has(preset_name):
		return
	var stored: Vector4i = _presets[preset_name]
	set_region(stored.x, Vector2i(stored.y, stored.z), stored.w)
	_emit_region_changed()


func _on_preset_save_pressed() -> void:
	_name_edit.text = ""
	if _preset_option.selected > 0:
		_name_edit.text = _preset_option.get_item_text(_preset_option.selected)
	_name_dialog.popup_centered()
	_name_edit.grab_focus()


func _on_preset_name_confirmed() -> void:
	var preset_name := _name_edit.text.strip_edges()
	if preset_name.is_empty() or preset_name == PRESET_PLACEHOLDER:
		return
	preset_save_requested.emit(preset_name)


func _on_preset_delete_pressed() -> void:
	if _preset_option.selected <= 0:
		return
	preset_delete_requested.emit(_preset_option.get_item_text(_preset_option.selected))


func _rebuild_preset_items() -> void:
	if _preset_option == null:
		return
	_preset_option.clear()
	_preset_option.add_item(PRESET_PLACEHOLDER)
	for preset_name in _presets:
		_preset_option.add_item(preset_name)
	_preset_option.select(0)
	_preset_option.disabled = _presets.is_empty()
	_preset_delete.disabled = _presets.is_empty()


func _update_collapsed_state() -> void:
	# Guarded: a script hot-reload can fire signals on an instance whose fields haven't been
	# rebuilt yet, since _init doesn't re-run.
	if _extras != null:
		_extras.visible = paint_enabled


func _make_mode_button(text: String, group: ButtonGroup, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.toggle_mode = true
	button.button_group = group
	button.theme_type_variation = &"FlatButton"
	_extras.add_child(button)
	return button


func _make_label(text: String, tooltip: String) -> Label:
	var label := Label.new()
	label.text = text
	label.tooltip_text = tooltip
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label


func _make_spin(min_value: float, max_value: float, tooltip: String) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = min_value
	spin.max_value = max_value
	spin.step = 1
	spin.tooltip_text = tooltip
	spin.custom_minimum_size.x = 56
	spin.value_changed.connect(_on_region_spin_changed)
	return spin


func _make_separator() -> VSeparator:
	return VSeparator.new()


func _get_setting(key: String, default: Variant) -> Variant:
	if not Engine.is_editor_hint():
		return default
	return EditorInterface.get_editor_settings().get_project_metadata(SETTINGS_SECTION, key, default)


func _set_setting(key: String, value: Variant) -> void:
	if Engine.is_editor_hint():
		EditorInterface.get_editor_settings().set_project_metadata(SETTINGS_SECTION, key, value)
