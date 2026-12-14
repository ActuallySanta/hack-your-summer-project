@tool
extends HSplitContainer

## The Smart Draw tab: the TileSet's atlases and meta tiles on the left, the pool on the right.
## Owns the pool and keeps it per TileSet; the plugin reads it at the start of every drag.

signal pool_changed
signal capture_requested
signal pattern_delete_requested(index: int)
signal make_meta_requested(pattern: TileMapPattern)

const SmartEntry := preload("res://addons/smart_tile_draw/smart_entry.gd")
const SmartTiles := preload("res://addons/smart_tile_draw/smart_tiles.gd")
const SmartAtlasView := preload("res://addons/smart_tile_draw/smart_atlas_view.gd")
const SmartMetaView := preload("res://addons/smart_tile_draw/smart_meta_view.gd")
const SmartEntryThumb := preload("res://addons/smart_tile_draw/smart_entry_thumb.gd")

## Named pools, shared through the project: one section per TileSet, presets = {name: [entries]}.
const PRESETS_PATH := "res://addons/smart_tile_draw/smart_pools.cfg"
## Per-user state not worth a commit: the pool in use and how the palette was left.
const SETTINGS_SECTION := "smart_tile_draw"
## Item 0 of the preset dropdown is a placeholder, never a real preset.
const PRESET_PLACEHOLDER := "Saved pools"

var _tile_set: TileSet
var _key := "" # The TileSet's path, or empty when it has none to save against
var _entries: Array = [] # SmartEntry
var _presets := ConfigFile.new()
var _refresh_queued := false

var _tiles_button: Button
var _meta_button: Button
var _add_toggle: CheckButton
var _source_option: OptionButton
var _capture_button: Button
var _delete_button: Button
var _atlas_scroll: ScrollContainer
var _atlas_view: SmartAtlasView
var _meta_scroll: ScrollContainer
var _meta_view: SmartMetaView
var _hint: Label
var _preset_option: OptionButton
var _preset_delete: Button
var _name_dialog: ConfirmationDialog
var _name_edit: LineEdit
var _rows: VBoxContainer
var _make_meta_button: Button


func _init() -> void:
	name = "SmartDraw"
	# Without a floor the bottom panel opens just tall enough for the buttons, hiding the palette.
	var scale := EditorInterface.get_editor_scale() if Engine.is_editor_hint() else 1.0
	custom_minimum_size.y = 260 * scale
	_presets.load(PRESETS_PATH)
	_build_palette_side()
	_build_pool_side()
	_show_meta_view(_get_setting("meta_view", false))


func _build_palette_side() -> void:
	var left := VBoxContainer.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 3.0
	add_child(left)

	var bar := HBoxContainer.new()
	left.add_child(bar)
	var views := ButtonGroup.new()
	_tiles_button = _make_toggle("Tiles", views, "The TileSet's atlases, one at a time.")
	_tiles_button.pressed.connect(_show_meta_view.bind(false))
	bar.add_child(_tiles_button)
	_meta_button = _make_toggle("Meta Tiles", views,
		"The TileSet's patterns, the same list as the TileMap tab's Patterns.\n"
		+ "A meta tile's parts can come from anywhere in the atlas and animate on their own.")
	_meta_button.pressed.connect(_show_meta_view.bind(true))
	bar.add_child(_meta_button)
	bar.add_child(VSeparator.new())

	_add_toggle = CheckButton.new()
	_add_toggle.text = "Add to pool"
	_add_toggle.tooltip_text = (
		"On: clicking a tile or meta tile adds it to the pool, and clicking it again takes it\n"
		+ "back out. A box adds every tile in it, and Capture adds the meta tile it makes.\n"
		+ "Off: a click, a box or a Capture replaces the pool.\n"
		+ "Holding Ctrl does the other one for that click."
	)
	_add_toggle.button_pressed = _get_setting("add_to_pool", false)
	_add_toggle.toggled.connect(_on_add_toggled)
	bar.add_child(_add_toggle)
	bar.add_child(VSeparator.new())

	_source_option = OptionButton.new()
	_source_option.tooltip_text = "Which atlas the palette shows."
	_source_option.item_selected.connect(_on_source_selected)
	bar.add_child(_source_option)

	_capture_button = Button.new()
	_capture_button.text = "Capture"
	_capture_button.tooltip_text = (
		"Drag over tiles painted in the viewport to make them a meta tile.\n"
		+ "Paint the parts where they belong first, with any tool, and they needn't be\n"
		+ "next to each other in the atlas. Esc cancels."
	)
	_capture_button.pressed.connect(func() -> void: capture_requested.emit())
	bar.add_child(_capture_button)

	_delete_button = Button.new()
	_delete_button.text = "Delete"
	_delete_button.tooltip_text = "Delete the last meta tile you clicked from the TileSet. Undo brings it back."
	_delete_button.pressed.connect(_on_delete_pressed)
	bar.add_child(_delete_button)

	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var zoom_out := Button.new()
	zoom_out.text = "-"
	zoom_out.flat = true
	zoom_out.tooltip_text = "Zoom out (Ctrl+wheel)."
	zoom_out.pressed.connect(_on_zoom.bind(-1))
	bar.add_child(zoom_out)
	var zoom_in := Button.new()
	zoom_in.text = "+"
	zoom_in.flat = true
	zoom_in.tooltip_text = "Zoom in (Ctrl+wheel)."
	zoom_in.pressed.connect(_on_zoom.bind(1))
	bar.add_child(zoom_in)

	_atlas_scroll = ScrollContainer.new()
	_atlas_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(_atlas_scroll)
	_atlas_view = SmartAtlasView.new()
	_atlas_view.zoom = _get_setting("zoom", 2)
	_atlas_view.tile_clicked.connect(_on_tile_clicked)
	_atlas_view.tiles_boxed.connect(_on_tiles_boxed)
	_atlas_scroll.add_child(_atlas_view)

	_meta_scroll = ScrollContainer.new()
	_meta_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_meta_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(_meta_scroll)
	_meta_view = SmartMetaView.new()
	_meta_view.size_flags_horizontal = SIZE_EXPAND_FILL
	_meta_view.slot = _get_setting("slot", 72)
	_meta_view.pattern_clicked.connect(_on_pattern_clicked)
	_meta_scroll.add_child(_meta_view)

	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 11)
	_hint.modulate = Color(1, 1, 1, 0.6)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_hint)


func _build_pool_side() -> void:
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 280
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(right)

	var bar := HBoxContainer.new()
	right.add_child(bar)
	var title := Label.new()
	title.text = "Pool"
	title.tooltip_text = (
		"What Smart Draw places. Each cell gets one entry, picked by weight; a meta tile slides\n"
		+ "to any position that still covers the cell before another entry is tried."
	)
	title.mouse_filter = MOUSE_FILTER_PASS
	bar.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_preset_option = OptionButton.new()
	_preset_option.tooltip_text = "Pools saved for this TileSet. Picking one loads it."
	_preset_option.custom_minimum_size.x = 120
	_preset_option.item_selected.connect(_on_preset_selected)
	bar.add_child(_preset_option)
	var preset_save := Button.new()
	preset_save.text = "+"
	preset_save.tooltip_text = "Save this pool under a name."
	preset_save.pressed.connect(_on_preset_save_pressed)
	bar.add_child(preset_save)
	_preset_delete = Button.new()
	_preset_delete.text = "-"
	_preset_delete.tooltip_text = "Delete the selected saved pool."
	_preset_delete.pressed.connect(_on_preset_delete_pressed)
	bar.add_child(_preset_delete)

	_name_dialog = ConfirmationDialog.new()
	_name_dialog.title = "Save pool"
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Pool name"
	_name_edit.custom_minimum_size.x = 220
	_name_dialog.add_child(_name_edit)
	_name_dialog.register_text_enter(_name_edit)
	_name_dialog.confirmed.connect(_on_preset_name_confirmed)
	add_child(_name_dialog)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(_rows)

	var actions := HBoxContainer.new()
	right.add_child(actions)
	_make_meta_button = Button.new()
	_make_meta_button.text = "Make Meta Tile"
	_make_meta_button.tooltip_text = (
		"Joins the pool's tiles into one meta tile, laid out as they sit in the atlas, and\n"
		+ "adds it to the TileSet's patterns. For parts that aren't side by side in the atlas,\n"
		+ "paint them where they belong and use Capture instead."
	)
	_make_meta_button.pressed.connect(_on_make_meta_pressed)
	actions.add_child(_make_meta_button)
	var clear := Button.new()
	clear.text = "Clear"
	clear.tooltip_text = "Empty the pool."
	clear.pressed.connect(func() -> void: _set_pool([]))
	actions.add_child(clear)


#region Public

func set_tile_set(tile_set: TileSet) -> void:
	if _tile_set != null and _tile_set.changed.is_connected(_queue_refresh):
		_tile_set.changed.disconnect(_queue_refresh)
	_tile_set = tile_set
	_key = ""
	if _tile_set != null:
		_tile_set.changed.connect(_queue_refresh)
		_key = _tile_set.resource_path
	_entries = _load_pool()
	_rebuild_sources()
	_rebuild_presets()
	_refresh()
	pool_changed.emit()


func get_tile_set() -> TileSet:
	return _tile_set


## The pool as it stands. The plugin only reads it.
func get_entries() -> Array:
	return _entries


## Every meta tile erasing should treat as a whole: the TileSet's patterns, and any in the pool.
func get_metas() -> Array:
	var metas := []
	if _tile_set != null:
		for index in _tile_set.get_patterns_count():
			var entry := SmartEntry.new(SmartEntry.parts_for_pattern(_tile_set.get_pattern(index), _tile_set))
			if entry.is_meta():
				metas.append(entry)
	for entry: SmartEntry in _entries:
		if entry.is_meta():
			metas.append(entry)
	return metas


## The tiles the pool's entries are made of, as SmartTiles keys.
func get_pool_keys() -> Dictionary:
	var keys := {}
	for entry: SmartEntry in _entries:
		for part: Array in entry.parts:
			keys[SmartTiles.tile_key(part[1], part[2], part[3])] = true
	return keys


func describe_pool() -> String:
	var tiles := 0
	var metas := 0
	for entry: SmartEntry in _entries:
		if entry.weight <= 0.0:
			continue
		if entry.is_meta():
			metas += 1
		else:
			tiles += 1
	var parts: Array[String] = []
	if tiles > 0:
		parts.append("%d tile%s" % [tiles, "" if tiles == 1 else "s"])
	if metas > 0:
		parts.append("%d meta tile%s" % [metas, "" if metas == 1 else "s"])
	return ", ".join(parts)


## Makes `pattern` the whole pool, as when Make Meta Tile has just joined the pool's tiles into it.
func use_pattern(pattern: TileMapPattern) -> void:
	_set_pool([SmartEntry.new(SmartEntry.parts_for_pattern(pattern, _tile_set))])


## A meta tile Capture just made: it joins the pool with Add to pool on, or becomes the pool.
func take_pattern(pattern: TileMapPattern) -> void:
	_pick([SmartEntry.new(SmartEntry.parts_for_pattern(pattern, _tile_set))], false, false)

#endregion


#region Pool

func _set_pool(entries: Array) -> void:
	_entries = entries
	_save_pool()
	_refresh()
	pool_changed.emit()


## Adds what isn't in the pool yet. With `toggle`, one that's already there comes out instead.
func _add_entries(entries: Array, toggle: bool) -> void:
	var changed := false
	for entry: SmartEntry in entries:
		var existing := _find_entry(entry)
		if existing == -1:
			_entries.append(entry)
			changed = true
		elif toggle:
			_entries.remove_at(existing)
			changed = true
	if changed:
		_set_pool(_entries)


func _find_entry(entry: SmartEntry) -> int:
	for index in _entries.size():
		if _entries[index].same_parts(entry):
			return index
	return -1


## A single tile starts at the weight its TileData's probability gives it, the same number Godot's
## own random painting uses.
func _tile_entry(source_id: int, coords: Vector2i) -> SmartEntry:
	var entry := SmartEntry.new(SmartEntry.parts_for_tile(source_id, coords))
	var data := SmartTiles.get_tile_data(SmartTiles.get_atlas(_tile_set, source_id), coords, 0)
	if data != null:
		entry.weight = data.probability
	return entry


## With Add to pool on a pick joins the pool, and with toggle a pick already in it comes back out.
## With it off the pick replaces the pool. Ctrl swaps the two.
func _pick(entries: Array, ctrl: bool, toggle: bool) -> void:
	if _add_toggle.button_pressed != ctrl:
		_add_entries(entries, toggle)
	else:
		_set_pool(entries)


func _on_tile_clicked(coords: Vector2i, ctrl: bool) -> void:
	_pick([_tile_entry(_current_source_id(), coords)], ctrl, true)


func _on_tiles_boxed(tiles: Array[Vector2i], ctrl: bool) -> void:
	var entries := []
	for coords in tiles:
		entries.append(_tile_entry(_current_source_id(), coords))
	_pick(entries, ctrl, false)


func _on_pattern_clicked(index: int, ctrl: bool) -> void:
	_delete_button.disabled = false
	var entry := SmartEntry.new(SmartEntry.parts_for_pattern(_tile_set.get_pattern(index), _tile_set))
	if not SmartTiles.parts_exist(_tile_set, entry.parts):
		_set_hint("Meta tile #%d uses tiles that aren't in the atlas anymore, so it can't be drawn. Delete removes it." % index, true)
		return
	_set_hint(_view_hint())
	_pick([entry], ctrl, true)


func _on_add_toggled(on: bool) -> void:
	_set_setting("add_to_pool", on)
	_set_hint(_view_hint())


func _on_weight_changed(value: float, entry: SmartEntry) -> void:
	entry.weight = value
	_save_pool()
	pool_changed.emit()


func _on_remove_pressed(entry: SmartEntry) -> void:
	var index := _entries.find(entry)
	if index != -1:
		_entries.remove_at(index)
		_set_pool(_entries)


func _on_make_meta_pressed() -> void:
	var pattern := TileMapPattern.new()
	var top_left := Vector2i(1 << 30, 1 << 30)
	for entry: SmartEntry in _entries:
		top_left = top_left.min(entry.parts[0][2])
	for entry: SmartEntry in _entries:
		var part: Array = entry.parts[0]
		pattern.set_cell(part[2] - top_left, part[1], part[2], part[3])
	make_meta_requested.emit(pattern)


func _on_delete_pressed() -> void:
	if _tile_set != null and _meta_view.focused >= 0 and _meta_view.focused < _tile_set.get_patterns_count():
		pattern_delete_requested.emit(_meta_view.focused)
		_meta_view.focused = -1

#endregion


#region Views

func _show_meta_view(meta: bool) -> void:
	(_meta_button if meta else _tiles_button).set_pressed_no_signal(true)
	_atlas_scroll.visible = not meta
	_meta_scroll.visible = meta
	_source_option.visible = not meta
	_capture_button.visible = meta
	_delete_button.visible = meta
	_set_hint(_view_hint())
	_set_setting("meta_view", meta)


func _view_hint() -> String:
	var adding := _add_toggle.button_pressed
	if _meta_scroll.visible:
		return "Meta tiles are this TileSet's patterns.  " + (
			"Click one to add it to the pool, again to take it out.  Ctrl+click replaces the pool." if adding
			else "Click one to draw with just it.  Ctrl+click adds it to the pool, or turn on Add to pool."
		) + "  Capture makes a new one from tiles painted in the viewport."
	return (
		"Click a tile to add it to the pool, again to take it out.  A box adds every tile in it.  Ctrl+click replaces the pool." if adding
		else "Click a tile to draw with just it, or drag a box over several.  Ctrl+click adds to the pool, or turn on Add to pool."
	) + "  Ctrl+wheel zooms."


func _set_hint(text: String, is_warning := false) -> void:
	_hint.text = text
	_hint.modulate = Color(1, 0.55, 0.45) if is_warning else Color(1, 1, 1, 0.6)


func _on_zoom(step: int) -> void:
	if _meta_scroll.visible:
		_meta_view.slot += 16 * step
		_set_setting("slot", _meta_view.slot)
	else:
		_atlas_view.zoom += step
		_set_setting("zoom", _atlas_view.zoom)


func _rebuild_sources() -> void:
	_source_option.clear()
	if _tile_set == null:
		_atlas_view.show_atlas(null)
		return
	for index in _tile_set.get_source_count():
		var source_id := _tile_set.get_source_id(index)
		var atlas := _tile_set.get_source(source_id) as TileSetAtlasSource
		if atlas == null:
			continue
		var texture_name := atlas.texture.resource_path.get_file() if atlas.texture != null else "(no texture)"
		_source_option.add_item("%d: %s" % [source_id, texture_name], source_id)
	var wanted: int = _get_setting(_source_setting(), -1) if not _key.is_empty() else -1
	var item := _source_option.get_item_index(wanted)
	if item == -1 and _source_option.item_count > 0:
		item = 0
	if item != -1:
		_source_option.select(item)
	_atlas_view.show_atlas(SmartTiles.get_atlas(_tile_set, _current_source_id()))


func _current_source_id() -> int:
	if _source_option.selected == -1:
		return -1
	return _source_option.get_item_id(_source_option.selected)


func _on_source_selected(_item: int) -> void:
	if not _key.is_empty():
		_set_setting(_source_setting(), _current_source_id())
	_atlas_view.show_atlas(SmartTiles.get_atlas(_tile_set, _current_source_id()))
	_refresh_selection()


## TileSet edits come in bursts (dragging in its editor), so they're handled once per frame.
func _queue_refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_refresh_from_tile_set.call_deferred()


func _refresh_from_tile_set() -> void:
	_refresh_queued = false
	var source_id := _current_source_id()
	_rebuild_sources()
	var item := _source_option.get_item_index(source_id)
	if item != -1:
		_source_option.select(item)
		_atlas_view.show_atlas(SmartTiles.get_atlas(_tile_set, source_id))
	_refresh()


func _refresh() -> void:
	_meta_view.show_patterns(_tile_set)
	_refresh_selection()
	_rebuild_rows()
	var singles := 0
	var sources := {}
	for entry: SmartEntry in _entries:
		if not entry.is_meta():
			singles += 1
			sources[entry.parts[0][1]] = true
	_make_meta_button.disabled = singles < 2 or singles != _entries.size() or sources.size() != 1
	_delete_button.disabled = _meta_view.focused == -1


## Marks the pool's tiles in the palette and its meta tiles among the patterns.
func _refresh_selection() -> void:
	var source_id := _current_source_id()
	var tiles := []
	for entry: SmartEntry in _entries:
		if not entry.is_meta() and entry.parts[0][1] == source_id:
			tiles.append(entry.parts[0][2])
	_atlas_view.set_selected(tiles)
	var indices := []
	for index in (_tile_set.get_patterns_count() if _tile_set != null else 0):
		if _find_entry(SmartEntry.new(SmartEntry.parts_for_pattern(_tile_set.get_pattern(index), _tile_set))) != -1:
			indices.append(index)
	_meta_view.set_selected(indices)


func _rebuild_rows() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	if _entries.is_empty():
		var empty := Label.new()
		empty.text = "Empty. Click tiles or meta tiles on the left to fill it."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.modulate = Color(1, 1, 1, 0.5)
		_rows.add_child(empty)
		return
	var many_sources := _source_option.item_count > 1
	for entry: SmartEntry in _entries:
		var row := HBoxContainer.new()
		_rows.add_child(row)
		var thumb := SmartEntryThumb.new()
		thumb.tile_set = _tile_set
		thumb.parts = entry.parts
		row.add_child(thumb)

		var label := Label.new()
		label.text = entry.get_label()
		if many_sources and not entry.is_meta():
			label.text = "%d: %s" % [entry.parts[0][1], label.text]
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.clip_text = true
		label.mouse_filter = MOUSE_FILTER_PASS
		label.tooltip_text = _describe_parts(entry)
		if not SmartTiles.parts_exist(_tile_set, entry.parts):
			# Saved before an atlas edit took its tiles away. The placer skips it.
			label.text += "  (missing tiles)"
			label.modulate = Color(1, 0.55, 0.45)
		row.add_child(label)

		var weight := SpinBox.new()
		weight.min_value = 0.0
		weight.max_value = 1000.0
		weight.step = 0.05
		weight.value = entry.weight
		weight.custom_minimum_size.x = 84
		weight.tooltip_text = (
			"Weight: how often this is picked against the others. 2 comes up twice as often as 1,\n"
			+ "and 0 never does (it still counts as part of the pool for erasing with Fill)."
		)
		weight.value_changed.connect(_on_weight_changed.bind(entry))
		row.add_child(weight)

		var remove := Button.new()
		remove.flat = true
		remove.tooltip_text = "Take this out of the pool."
		if Engine.is_editor_hint():
			remove.icon = EditorInterface.get_editor_theme().get_icon(&"Remove", &"EditorIcons")
		else:
			remove.text = "x"
		remove.pressed.connect(_on_remove_pressed.bind(entry))
		row.add_child(remove)


func _describe_parts(entry: SmartEntry) -> String:
	var lines: Array[String] = []
	for part: Array in entry.parts:
		lines.append("%s <- source %d, tile %s%s" % [
			part[0], part[1], part[2], "" if part[3] == 0 else ", alternative %d" % part[3]])
	return "\n".join(lines)


func _make_toggle(text: String, group: ButtonGroup, tooltip: String) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.toggle_mode = true
	button.button_group = group
	button.theme_type_variation = &"FlatButton"
	return button

#endregion


#region Saving

func _load_pool() -> Array:
	if _key.is_empty():
		return []
	return _entries_from(_get_setting(_pool_setting(), []))


func _save_pool() -> void:
	if not _key.is_empty():
		_set_setting(_pool_setting(), _entries_to(_entries))


## Project metadata keys can't hold every character a path can, so the path is hashed.
func _pool_setting() -> String:
	return "pool_" + _key.md5_text()


func _source_setting() -> String:
	return "source_" + _key.md5_text()


static func _entries_to(entries: Array) -> Array:
	var stored := []
	for entry: SmartEntry in entries:
		stored.append(entry.to_dict())
	return stored


static func _entries_from(stored: Variant) -> Array:
	var entries := []
	if not stored is Array:
		return entries
	for item: Variant in stored:
		if not item is Dictionary:
			continue
		var parts := SmartEntry.parts_from_array(item.get("parts", []))
		if not parts.is_empty():
			entries.append(SmartEntry.new(parts, float(item.get("weight", 1.0))))
	return entries


func _rebuild_presets() -> void:
	_preset_option.clear()
	_preset_option.add_item(PRESET_PLACEHOLDER)
	var presets := _get_presets()
	for preset_name: String in presets:
		_preset_option.add_item(preset_name)
	_preset_option.select(0)
	_preset_option.disabled = presets.is_empty()
	_preset_delete.disabled = presets.is_empty()


func _get_presets() -> Dictionary:
	if _key.is_empty():
		return {}
	return _presets.get_value(_key, "presets", {})


func _on_preset_selected(index: int) -> void:
	if index <= 0:
		return
	var presets := _get_presets()
	var preset_name := _preset_option.get_item_text(index)
	if presets.has(preset_name):
		_set_pool(_entries_from(presets[preset_name]))


func _on_preset_save_pressed() -> void:
	if _key.is_empty():
		return
	_name_edit.text = _preset_option.get_item_text(_preset_option.selected) if _preset_option.selected > 0 else ""
	_name_dialog.popup_centered()
	_name_edit.grab_focus()


func _on_preset_name_confirmed() -> void:
	var preset_name := _name_edit.text.strip_edges()
	if preset_name.is_empty() or preset_name == PRESET_PLACEHOLDER or _key.is_empty():
		return
	var presets := _get_presets()
	presets[preset_name] = _entries_to(_entries)
	_presets.set_value(_key, "presets", presets)
	_presets.save(PRESETS_PATH)
	_rebuild_presets()
	for item in _preset_option.item_count:
		if _preset_option.get_item_text(item) == preset_name:
			_preset_option.select(item)


func _on_preset_delete_pressed() -> void:
	if _preset_option.selected <= 0:
		return
	var presets := _get_presets()
	presets.erase(_preset_option.get_item_text(_preset_option.selected))
	if presets.is_empty():
		_presets.erase_section_key(_key, "presets")
	else:
		_presets.set_value(_key, "presets", presets)
	_presets.save(PRESETS_PATH)
	_rebuild_presets()


func _get_setting(key: String, default: Variant) -> Variant:
	if not Engine.is_editor_hint():
		return default
	return EditorInterface.get_editor_settings().get_project_metadata(SETTINGS_SECTION, key, default)


func _set_setting(key: String, value: Variant) -> void:
	if Engine.is_editor_hint():
		EditorInterface.get_editor_settings().set_project_metadata(SETTINGS_SECTION, key, value)

#endregion
