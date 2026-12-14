@tool
extends HBoxContainer

## Smart Draw's strip in the 2D viewport toolbar, shown whenever a TileMapLayer is selected.
## Owns nothing but UI state; the plugin reads these properties.

signal enabled_changed(enabled: bool)
signal mode_changed

enum Mode { PAINT, LINE, RECT, FILL }

const SETTINGS_SECTION := "smart_tile_draw"
const MODE_LABELS: Array[String] = ["Paint", "Line", "Rect", "Fill"]
const MODE_TIPS: Array[String] = [
	"Paint (D): every cell you drag over gets something from the pool.\nShift+drag draws a line, Ctrl+Shift+drag a rectangle.",
	"Line (L): drag a straight line. A meta tile may stick out past it to fit whole.",
	"Rect (R): drag a rectangle and fill it. Nothing is placed outside it.",
	"Fill (B): click to fill the empty area joined to that cell, inside the area the scene's\nlayers use. Right click empties the joined area made of the pool's tiles.",
]

var draw_enabled: bool:
	get: return _toggle != null and _toggle.button_pressed

## A Mode.
var mode: int:
	get:
		for index in _mode_buttons.size():
			if _mode_buttons[index].button_pressed:
				return index
		return Mode.PAINT

## When on, the left button erases too. The right button always erases.
var eraser: bool:
	get: return _eraser != null and _eraser.button_pressed

var _toggle: CheckButton
var _extras: HBoxContainer
var _mode_buttons: Array[Button] = []
var _eraser: Button
var _status: Label


func _init() -> void:
	add_theme_constant_override("separation", 6)

	_toggle = CheckButton.new()
	_toggle.text = "Smart Draw"
	_toggle.tooltip_text = (
		"Draws from the pool in the Smart Draw tab, and never over or under a tile that's there.\n"
		+ "LMB draws, RMB erases, Esc cancels a drag. Paints while the Smart Draw tab is showing."
	)
	_toggle.toggled.connect(_on_toggled)
	add_child(_toggle)

	# Everything past the toggle is hidden while the tool is off, so the strips beside it don't
	# stretch the 2D viewport. The controls still exist, so their values survive.
	_extras = HBoxContainer.new()
	_extras.add_theme_constant_override("separation", 6)
	add_child(_extras)

	var modes := ButtonGroup.new()
	for index in MODE_LABELS.size():
		var button := Button.new()
		button.text = MODE_LABELS[index]
		button.tooltip_text = MODE_TIPS[index]
		button.toggle_mode = true
		button.button_group = modes
		button.theme_type_variation = &"FlatButton"
		button.pressed.connect(_on_mode_pressed.bind(index))
		_extras.add_child(button)
		_mode_buttons.append(button)
	_mode_buttons[clampi(_get_setting("mode", Mode.PAINT), 0, MODE_LABELS.size() - 1)].button_pressed = true

	_extras.add_child(VSeparator.new())

	_eraser = Button.new()
	_eraser.text = "Eraser"
	_eraser.tooltip_text = (
		"Eraser (E): the left button erases too.\n"
		+ "Erasing takes out whole tiles: a big tile from any cell it covers, and a meta tile all at\n"
		+ "once wherever its parts are all still there."
	)
	_eraser.toggle_mode = true
	_eraser.theme_type_variation = &"FlatButton"
	_eraser.button_pressed = _get_setting("eraser", false)
	_eraser.toggled.connect(func(on: bool) -> void:
		_set_setting("eraser", on)
		mode_changed.emit())
	_extras.add_child(_eraser)

	_extras.add_child(VSeparator.new())

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 11)
	_status.modulate = Color(1, 1, 1, 0.7)
	_extras.add_child(_status)

	_update_collapsed_state()


func set_mode(new_mode: int) -> void:
	_mode_buttons[new_mode].button_pressed = true
	_on_mode_pressed(new_mode)


func set_eraser(on: bool) -> void:
	_eraser.button_pressed = on


## Used when another tile tool claims the viewport, so two tools can't fight over the same drag.
func force_disable() -> void:
	if _toggle.button_pressed:
		_toggle.set_pressed_no_signal(false)
		_update_collapsed_state()


func set_status(text: String, is_warning: bool = false) -> void:
	_status.text = text
	_status.modulate = Color(1, 0.55, 0.45) if is_warning else Color(1, 1, 1, 0.7)


func _on_toggled(pressed: bool) -> void:
	_update_collapsed_state()
	enabled_changed.emit(pressed)


func _on_mode_pressed(index: int) -> void:
	_set_setting("mode", index)
	mode_changed.emit()


func _update_collapsed_state() -> void:
	# Guarded: a script hot-reload can fire signals on an instance whose fields haven't been
	# rebuilt yet, since _init doesn't re-run.
	if _extras != null:
		_extras.visible = draw_enabled


func _get_setting(key: String, default: Variant) -> Variant:
	if not Engine.is_editor_hint():
		return default
	return EditorInterface.get_editor_settings().get_project_metadata(SETTINGS_SECTION, key, default)


func _set_setting(key: String, value: Variant) -> void:
	if Engine.is_editor_hint():
		EditorInterface.get_editor_settings().set_project_metadata(SETTINGS_SECTION, key, value)
