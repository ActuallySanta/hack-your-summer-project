## TextDisplay is used to display custom fonts that use a tilemap
## 
## Can be used on any TileMapLayer, mess with the settings if you dare, by default equiped to handle the notification pop-up
class_name TextDisplay extends TileMapLayer
# It is okay for this class to be highly malluable at the expence of performance because optimally this should only do one pass through for a block of text

## The order chars appear in the texture
const LETTER_OFFSETS : String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ?!.,:;/\"()[]1234567890-+%*#@`' "
## 'Tab' input
const INDENT : String = "   "
## A list of cordinates that have special chars in the tilemaplayer
const SPECIAL_OFFSETS : Dictionary[ String, Vector2i ] = {
	"_dot": Vector2i(16,4),
	"_circ": Vector2i(16,5),
	"_box": Vector2i(16,6),
	
	"_list_show" : Vector2i(16,7),
	"_list_hide" : Vector2i(17,7),
	"_list_entry" : Vector2i(16,8),
	"_list_pass" : Vector2i(16,9),
	"_list_last" : Vector2i(16,10),
	"_line_start_high" : Vector2i(17,8),
	"_line_continue_high" : Vector2i(18,8),
	"_line_end_high" : Vector2i(19,8),
	"_line_start" : Vector2i(17,9),
	"_line_continue" : Vector2i(18,9),
	"_line_end" : Vector2i(19,9),
	
	"_bullet_point" : Vector2i(17,10),
	
	"_": INVALID_CHAR,
}

const SCROLL_OFFSETS : Dictionary[ String, Vector2i ] = {
	"vert": Vector2i(19,0),
	"horz": Vector2i(19,1),
	"vert_start": Vector2i(12,1),
	"horz_start": Vector2i(14,3),
	"vert_empty": Vector2i(16,9),
	"horz_empty": Vector2i(18,9),
	"left_cap":  Vector2i(12,2),
	"right_cap":  Vector2i(13,2),
	"up_cap":  Vector2i(15,0),
	"down_cap":  Vector2i(15,1),
}

## Used for evil chars, or other visual assets that are pushed to the cursor
const INVALID_CHAR := Vector2i(18,7)

const EMPTY_CHAR = Vector2i(19,7)

## The left end, middle and right end pieces of a horizontal rule
const LINE_PIECES : Array[ String ] = [ "_line_start", "_line_continue", "_line_end" ]
const LINE_PIECES_HIGH : Array[ String ] = [ "_line_start_high", "_line_continue_high", "_line_end_high" ]

## Debug String used for testing
const DEBUG_DEEP_OUT : String = "_dot $TAB$ Testing $HIGH_ON$ Highlight $HIGH_OFF$ $NEWLINE$ ABCDEFGHIJKLMNOPQRSTUVWXYZ?!.,:;/\"()[]1234567890-+%*#@`' "

## The maximum rows of text that can be displayed
@export var max_height := 8
## The maximum cols of text that can be displayed
@export var max_width := 13
## The maximum cols of text that can be displayed on the title line
@export var max_width_title := 12
## The horizontal maximum of a group of tiles before the characters start going around to the next line
@export var tile_texture_width := 8
## The offset where the characters start appearing in the tilemap
@export var tile_index_offset := Vector2i(0,4)
## The position to start rendering Tiles at on the tilemap
@export var tile_map_pos_offset := Vector2i(0, 1)
## Which Atlas should be used
@export var atlas_id := 0
## Should the text print it's debug text by default
@export var print_debug_text : bool = true

var cursor_pos : Vector2i
var cursor_highlighted : bool
## Whether the last character filled its line, which already moved the cursor down to the next one
var cursor_wrapped : bool
var components : Dictionary[ String, TextElement ] = {}

## Sets the cursor to a default state at the top left of the tilemap
func reset_cursor() -> void:
	cursor_pos = Vector2i.ZERO
	cursor_highlighted = false
	cursor_wrapped = false

func get_special(char_id: String) -> Vector2i:
	return SPECIAL_OFFSETS[ char_id ] if SPECIAL_OFFSETS.has( char_id ) else INVALID_CHAR

## Converts a char to a cordinate on the tileset
func get_tile_coords_from_char(char_id: String, is_highlight: bool) -> Vector2i:
	if char_id.begins_with("_"): return get_special( char_id )
	var index := LETTER_OFFSETS.findn( char_id )
	if index == -1: return INVALID_CHAR
	
	var x := index % tile_texture_width + tile_index_offset.x
	@warning_ignore("integer_division")
	var y := (index / tile_texture_width) + tile_index_offset.y
	if not is_highlight:
		x += tile_texture_width
	
	return Vector2i(x, y)

func _get_scroll_bar_cursor_tile(button_offset_thirds: int, direction: TextElement.Axis, top_or_left_capped: bool = false, bottom_or_right_capped: bool = false) -> Array[ Vector2i ]:
	button_offset_thirds = button_offset_thirds % 4
	var is_vertical : bool = direction == TextElement.Axis.Vertical
	
	# We don't need to worry about anything else since empty caps are placed before the cursor
	if button_offset_thirds == 0:
		return [ SCROLL_OFFSETS["vert"] if is_vertical else SCROLL_OFFSETS["horz"] ]
	var arr : Array[ Vector2i ] = []
	var start : Vector2i = SCROLL_OFFSETS["vert_start"] if is_vertical else SCROLL_OFFSETS["horz_start"]
	var offset_thirds : Vector2i = Vector2i(1,0) if is_vertical else Vector2i(2,0)
	var second_part_offset : Vector2i = Vector2i(0,-1) if is_vertical else Vector2i(1,0)
	# Create the elements
	arr.append(start + offset_thirds * (button_offset_thirds-1))
	arr.append(arr[0] + second_part_offset)
	
	# We don't need to change anything if there's no caps
	if not top_or_left_capped and not bottom_or_right_capped:
		return arr
	
	# Caps are lined up with a specific relativity in mind, just add it
	var capped_offset : Vector2i = Vector2i(4,0) if is_vertical else Vector2i(0,-1)
	if top_or_left_capped: arr[ 0 ] += capped_offset
	else: arr[ 1 ] += capped_offset
	
	return arr

func _get_scroll_bar_percent_complete(size: int, cursor_pos_quarters: int = 0) -> float:
	size = max(size, 2) # Size must be a minimum of 2 tall
	var max_size : float = (size - 2) * 4 + 2
	cursor_pos_quarters = clamp(cursor_pos_quarters, 0, max_size)
	return cursor_pos_quarters / max_size

func _get_scroll_bar_quarters_from_percent(size: int, percent: float) -> int:
	size = max(size, 2) # Size must be a minimum of 2 tall
	var max_size : float = (size - 2) * 4 + 2
	return int(max_size * percent)

func _set_cell(position_on_grid: Vector2i, atlas_chords: Vector2i) -> void:
	set_cell(position_on_grid, atlas_id, atlas_chords)

func _place_char_at_position(char_id: String, is_highlighted: bool, position_on_grid: Vector2i) -> void:		
	_set_cell(position_on_grid, get_tile_coords_from_char(char_id, is_highlighted))

func get_cursor_height() -> int:
	return cursor_pos.y + 1

#region Commands
func turn_on_highlight() -> void:
	cursor_highlighted = true

func turn_off_highlight() -> void:
	cursor_highlighted = false

func auto_text(length: int) -> void:
	var text : String = ""
	for i in length:
		text += LETTER_OFFSETS[ randi_range(0,25) ] if randi_range(0,3) != 0 else " "
	
	place_deep( text )

## Places a bullet list in the flow of the text: on a line of its own, nudged by [param cursor_offset], with
## whatever follows carrying on below it. Clicks find it in components under [param component_name].
func _place_template_bullet_point(component_name: String, label: String, cursor_offset: Vector2i, default: int, raw_items: PackedStringArray) -> void:
	# Spaces around the _ separators are there to make the command readable, not part of the items
	var items : Array[ String ] = []
	for item in raw_items: items.append( item.strip_edges() )
	if default < -1 or default >= items.size():
		printerr("WARNING (text_display _place_template_bullet_point): '", component_name, "' has no item ", default, " to default to, so nothing starts selected")
		default = -1

	# Start on a new line, unless the text already left off at the start of one
	if cursor_pos.x != 0: go_to_next_line()
	# The cursor counts from tile_map_pos_offset, but the list draws straight onto the grid
	var bullet_list := TextBulletSelections.new(label.strip_edges(), cursor_pos + tile_map_pos_offset + cursor_offset, items, default)
	components[ component_name ] = bullet_list
	draw_bullet_list( bullet_list )
	# Carry on under the list: past its offset, then its label and one row per item
	for i in cursor_offset.y + 1 + items.size(): go_to_next_line()

func _destylize() -> void:
	turn_off_highlight()

func set_hightlight(state: bool) -> void:
	cursor_highlighted = state
	
func _out_command_error(condition: bool, command: String, expected: String) -> bool:
	if !condition:
		return false
	printerr("WARNING (text_display _parse_command): '$", command, "$' is missing a parameter, ", expected)
	return true

## Runs one command, given as what sits between its pair of '$': "HIGH_ON" for "$HIGH_ON$"
func _parse_command(command: String) -> void:
	var split = command.split("_")
	var cmd_name = split[ 0 ]
	split.remove_at( 0 )
	var cmd_prmt = split
	match cmd_name:
		"":
			_destylize()
		"HIGH":
			if _out_command_error(cmd_prmt.is_empty(), command, " expected $HIGH_ON$ or $HIGH_OFF$"): return
			set_hightlight(cmd_prmt[ 0 ] == "ON")
		"NEWLINE":
			if cursor_wrapped: cursor_wrapped = false
			else: go_to_next_line()
		"TAB":
			place_string( INDENT )
		"HORIZONTALLINE":
			if _out_command_error(cmd_prmt.is_empty(), command, " expected a width: $HORIZONTALLINE_12$"): return
			place_line( cmd_prmt[ 0 ].to_int() )
		"AUTO":
			if _out_command_error(cmd_prmt.is_empty(), command, " expected a size: $AUTO_24$"): return
			auto_text( cmd_prmt[ 0 ].to_int() )
		"BULLET":
			if _out_command_error(cmd_prmt.size() < 6, command, " expected a name, label, x and y offset, default (-1 for none) and its items: $BULLET_NAME_Label_0_0_-1_First item_Second item$"): return
			_place_template_bullet_point(cmd_prmt[ 0 ], cmd_prmt[ 1 ], Vector2i(cmd_prmt[ 2 ].to_int(), cmd_prmt[ 3 ].to_int()), cmd_prmt[ 4 ].to_int(), cmd_prmt.slice(5))
		_:
			printerr("WARNING (text_display _parse_command): '$", command, "$' is not a command")
#endregion

func get_lines_placed() -> int:
	return cursor_pos.y + 1

func get_line_pieces() -> Array[ String ]:
	return LINE_PIECES_HIGH if cursor_highlighted else LINE_PIECES

func go_to_next_line() -> void:
	cursor_pos.x = 0
	cursor_pos.y += 1
	cursor_wrapped = false

func place_line(size: int) -> void:
	var order := get_line_pieces()
	if size <= 0: return
	if size == 1:
		place_char(order[ 1 ])
		return
	place_char(order[ 0 ])
	for i in size - 2: place_char(order[ 1 ])
	place_char(order[ 2 ])

func cursor_at_title() -> bool:
	return cursor_pos.y == 0

func is_string_too_wide(string: String) -> bool:
	return cursor_pos.x + string.length() > (max_width_title if cursor_at_title() else max_width)

# Drawing is when you put stuff directly to the screen like images, manual texts, or list items
#region Drawing output
func draw_char_at(char_id: String, position_on_grid: Vector2i) -> void:
	_set_cell(position_on_grid, get_tile_coords_from_char(char_id, cursor_highlighted))
	
## Draws a horizontal rule [param size] cells wide with its left end at [param start].
## The drawing twin of place_line(): straight to the grid, so the text box rules the placing cursor
## obeys - the narrower title row, wrapping at max_width, max_height and tile_map_pos_offset - do not
## apply. Anything positioning itself absolutely wants this one.
## Pass [param capped_start] as false when the rule picks up a line that already started further
## left on the row, so it opens on the middle piece instead of a second left end.
func draw_line_at(start: Vector2i, size: int, capped_start: bool = true) -> void:
	var order := get_line_pieces()
	if size <= 0: return
	if size == 1:									# Too short for a start and an end, so just one piece
		draw_char_at(order[ 1 ] if capped_start else order[ 2 ], start)
		return
	draw_char_at(order[ 0 ] if capped_start else order[ 1 ], start)
	for i in size - 2:
		draw_char_at(order[ 1 ], start + Vector2i(i + 1, 0))
	draw_char_at(order[ 2 ], start + Vector2i(size - 1, 0))

func draw_text_at(string: String, top_left: Vector2i, dimensions: Vector2i, start_offset: Vector2i = Vector2i.ZERO) -> bool:
	# Example usage:
	#  +---+
	#  |   |
	#  +---+
	# Above is a textbox with top_left = (1,0), dimensions = (5,3)
	# The text "This is an example" would then display the following without error:
	#  This 
	#  is an
	#  examp
	# ---------
	# Alternatively, a box with these params: ("A second one wraps", (0,0),(7,4),(1,1)) does this:
	# +-----+ ->        
	# |     | ->  A Seco
	# |     | -> nd one 
	# +-----+ -> wraps   
	var old_cursor = cursor_pos
	cursor_pos = top_left + start_offset
	for character in string:
		# If we need to wrap
		if cursor_pos.x - top_left.x > dimensions.x:
			cursor_pos.x = top_left.x
			cursor_pos.y += 1
			if cursor_pos.y - top_left.y >= dimensions.y:
				printerr("To many lines tall!")
				return false # We ran out of space while printing
		draw_char_at(character, cursor_pos)
		cursor_pos.x += 1
	cursor_pos = old_cursor
	return true

## The words of [param string], ready for draw_smart_text_at() to wrap into a box [param width] wide.
## A word too long for any line comes back in pieces, cut after a hyphen if one fits on the line and at the
## edge of the box if not. Each piece is as long as it can be, so two of them never end up on one line.
static func split_smart_text(string: String, width: int) -> PackedStringArray:
	var max_length := maxi(width - 1, 1)	# Wrapping always leaves the last column of the box empty
	var words : PackedStringArray = []
	for word in string.split(" "):
		while word.length() > max_length:
			var cut := word.rfind("-", max_length - 1) + 1
			if cut == 0: cut = max_length
			words.append( word.left( cut ) )
			word = word.substr( cut )
		words.append( word )
	return words

## How many lines draw_smart_text_at() will take to write [param string] into a box [param width] wide.
## Word wrapping means the raw length of the string no longer predicts this, so anything that needs to
## reserve vertical space has to ask here. Must be kept in step with draw_smart_text_at() below.
static func count_smart_text_lines(string: String, width: int) -> int:
	if width <= 0: return 0

	var lines := 1
	var line_x := 0
	for sub_string in split_smart_text(string, width):
		if line_x + sub_string.length() >= width:
			line_x = 0
			lines += 1
		line_x += sub_string.length() + 1
	return lines

## How many cells wide the first line of [param string] comes out when draw_smart_text_at() writes
## it into a box [param width] wide. Word wrapping decides where that line stops, so anything that
## wants to draw alongside the text has to ask here instead of measuring the string itself.
## Must be kept in step with draw_smart_text_at() below.
static func measure_smart_text_first_line(string: String, width: int) -> int:
	if width <= 0: return 0

	var line_x := 0
	for sub_string in split_smart_text(string, width):
		if line_x + sub_string.length() >= width: break	# This word wraps, so line one ended with the last one
		line_x += sub_string.length() + 1
	return maxi(line_x - 1, 0)							# Drop the trailing space the loop left room for

func draw_smart_text_at(string: String, top_left: Vector2i, dimensions: Vector2i) -> bool:
	var strings = split_smart_text(string, dimensions.x)
	var cursor : Vector2i = top_left
	var end_cursor : Vector2i
	for sub_string in strings:
		end_cursor = cursor + Vector2i(sub_string.length(),0)
		
		# Check if word is too long
		if end_cursor.x - top_left.x >= dimensions.x:
			cursor.x = top_left.x
			cursor.y += 1
			if cursor.y - top_left.y >= dimensions.y:
				printerr("To many lines tall! ", cursor.y - top_left.y, " is more than ", dimensions.y)
				return false # We ran out of space while printing
		
		# Draw word
		for character in sub_string:
			draw_char_at(character, cursor)
			cursor.x += 1
		
		# Add space
		cursor.x += 1
	return true

func draw_scroll_bar(data: TextBar, cursor_pos_quarters: int = 0) -> void:
	data.size = max(data.size, 2) # Size must be a minimum of 2 tall
	var max_size : int = (data.size - 2) * 4 + 3
	cursor_pos_quarters += 1
	cursor_pos_quarters = clamp(cursor_pos_quarters, 1, max_size) # Get rid of two options since caps only have 3 states, not four
	# Draw bar
	var dir : Vector2i = Vector2i(1,0) if data.axis == TextElement.Axis.Horizontal else Vector2i(0,-1)
	var pos = data.start_pos
	_set_cell(data.start_pos, SCROLL_OFFSETS["left_cap"] if data.axis == TextElement.Axis.Horizontal else SCROLL_OFFSETS["down_cap"] )
	for i in data.size - 2:
		pos += dir
		_set_cell(pos, SCROLL_OFFSETS["horz_empty"] if data.axis == TextElement.Axis.Horizontal else SCROLL_OFFSETS["vert_empty"])
	
	_set_cell(data.start_pos + dir * (data.size-1), SCROLL_OFFSETS["right_cap"] if data.axis == TextElement.Axis.Horizontal else SCROLL_OFFSETS["up_cap"] )
	var cursor_tiles := _get_scroll_bar_cursor_tile(cursor_pos_quarters, data.axis, cursor_pos_quarters < 4, cursor_pos_quarters > max_size - 4) # If there is bad end, lower this rightmost value
	@warning_ignore("integer_division")
	pos = data.start_pos + dir * (cursor_pos_quarters / 4)
	_set_cell(pos, cursor_tiles[0])
	if cursor_tiles.size() == 1:
		return
	_set_cell(pos + dir, cursor_tiles[1])

#TODO implement Wrap
func draw_bullet_list(bullet_list_data: TextBulletSelections, wrap: bool = false) -> void:
	if wrap == true: printerr("text_display.gd (draw_bullet_list): Wrap has not been implemented for bulleted lists!")
	var dir : Vector2i = Vector2i(0,1)
	# Draw label
	draw_smart_text_at(bullet_list_data.label, bullet_list_data.start_pos, Vector2i(INT32_MAX, 1))
	var local_cursor : Vector2i = bullet_list_data.start_pos + dir + Vector2i.RIGHT
	var start_highlight_state = cursor_highlighted
	for i in bullet_list_data.items.size():
		var item = bullet_list_data.items[ i ]
		# Highlight selected option
		if not bullet_list_data.current.is_empty() and bullet_list_data.current.back() == i: turn_on_highlight()
		else: turn_off_highlight()
		draw_char_at("_bullet_point", local_cursor + Vector2i.LEFT)
		draw_smart_text_at(item, local_cursor, Vector2i(INT32_MAX, 1))
		local_cursor += dir
	
	# Clean up after drawing
	cursor_highlighted = start_highlight_state
#endregion

#region Erase output
func erase_scroll_bar(data: TextBar) -> void:
	data.size = max(data.size, 2) # Size must be a minimum of 2 tall
	var dir : Vector2i = Vector2i(1,0) if data.axis == TextElement.Axis.Horizontal else Vector2i(0,-1)
	var pos = data.start_pos
	for i in data.size: 
		_set_cell(pos, Vector2i(-1,-1))
		pos += dir

#TODO
func erase_bullet_list(bullet_list_data: TextBulletSelections) -> void:
	pass

#endregion

# Placing is when you are treating the textDisplay like it is a text box, one char left to right, top to bottom
#region Placing output
func flush_to_end() -> void:
	while place_char(" ", true): pass

func place_char(char_id: String, hide_warning: bool = false) -> bool:
	if cursor_pos.y == max_height:
		if not hide_warning: printerr("WARNING (text_display@place_char): Max hight reached")
		return false
	
	_place_char_at_position(char_id, cursor_highlighted, cursor_pos + tile_map_pos_offset)
	cursor_pos.x += 1
	# Go to next line
	var line_is_full : bool = (cursor_at_title() and cursor_pos.x == max_width_title) or cursor_pos.x == max_width
	if line_is_full: go_to_next_line()
	cursor_wrapped = line_is_full
	return true

func place_string(string: String, replace_highlight: bool = false, highlight_word: bool = false) -> void:
	var old_highlight : bool = cursor_highlighted
	if replace_highlight:
		set_hightlight( highlight_word )

	if is_string_too_wide( string.get_slice("\n", 0) ):
		go_to_next_line()
	
	# Place strings
	for chr in string:
		if chr == "\n":
			_parse_command("NEWLINE")
			continue
		elif chr == "\t":
			_parse_command("TAB")
			continue
		place_char(chr)
	
	if replace_highlight:
		set_hightlight(old_highlight)

## Places [param string] as text, running the commands written into it. Each '$' switches between text and
## a command, so every command sits between a pair: "$HIGH_ON$ Warning $HIGH_OFF$". The empty command "$$"
## clears any styling, and parameters can hold spaces: "$BULLET_NAME_Pick one:_0_0_-1_First choice_Last choice$".
func place_deep(string: String) -> void:
	var pieces := string.split("$")
	# The pieces go text, command, text..., so an even count means the last command never closed
	if pieces.size() % 2 == 0:
		printerr("WARNING (text_display place_deep): a command is never closed with a '$', so everything from '$", pieces[ pieces.size() - 1 ].left(40), "' on was left out")
		pieces.remove_at( pieces.size() - 1 )
	for i in pieces.size():
		if i % 2 == 1: _parse_command( pieces[ i ] )
		else: _place_words( pieces[ i ], i > 0, i < pieces.size() - 1 )

# A space touching a command only separates it from the next word, so it does not become a gap of its own
func _place_words(text: String, after_command: bool, before_command: bool) -> void:
	var words := text.split(" ")
	if before_command and words[ words.size() - 1 ].is_empty(): words.remove_at( words.size() - 1 )
	if after_command and not words.is_empty() and words[ 0 ].is_empty(): words.remove_at( 0 )
	for sub_string in words:
		if sub_string.begins_with("_"):
			place_char(sub_string)
			continue
		place_string(sub_string)
		if cursor_pos.x == 0:
			continue
		place_char(" ")

func clear_screen() -> void:
	components.clear()
	for y in max_height:
		for x in max_width:
			erase_cell(Vector2i(x,y) + tile_map_pos_offset)

func place_deep_fresh(string: String) -> void:
	reset_cursor()
	clear_screen()
	place_deep( string )
#endregion

func __debug_test() -> void:
	place_deep( DEBUG_DEEP_OUT )

func _ready() -> void:
	reset_cursor()
	if print_debug_text:
		__debug_test()

#region Helpers for either components or overall script
func get_local_mouse_click(global_mouse_position: Vector2) -> Vector2i:
	return local_to_map(to_local(global_mouse_position))

func test_against_bullet_list(bullet_list_data: TextBulletSelections, interact_position: Vector2) -> String:
	var int_pos := get_local_mouse_click( interact_position )
	# draw_bullet_list() puts the label on start_pos, so the items start on the row below it
	var items_start := bullet_list_data.start_pos + Vector2i.DOWN
	if int_pos.x < items_start.x or int_pos.y < items_start.y: return "NONE"
	var relative_to_start := int_pos - items_start
	if relative_to_start.y >= bullet_list_data.get_element_dimensions().y: return "NONE"
	if relative_to_start.x >= bullet_list_data.get_element_dimensions().x: return "NONE"
	
	return bullet_list_data.make_selection(relative_to_start.y)

## Gives a click to the component placed under it, which takes the selection and redraws to show it.
## Returns that component's name, or "" when the click missed every component.
func click_components(interact_position: Vector2) -> String:
	for component_name in components:
		var bullet_list := components[ component_name ] as TextBulletSelections
		if bullet_list == null or test_against_bullet_list(bullet_list, interact_position) == "NONE": continue
		draw_bullet_list( bullet_list )
		return component_name
	return ""

func clear_components() -> void: 
	components = {}
#endregion
