@tool
extends RefCounted

## One thing Smart Draw can place, and how likely it is to be picked.
##
## A single tile is an entry with one part. A meta tile is a TileSet pattern copied in: its parts
## needn't sit side by side in the atlas, and each part keeps its own animation, so a 2x1 can animate
## just its left half. Entries hold copies rather than pattern indices, so deleting or reordering the
## TileSet's patterns never changes a pool.

const SmartTiles := preload("res://addons/smart_tile_draw/smart_tiles.gd")

## Every cell the entry sets: [offset: Vector2i, source_id: int, atlas_coords: Vector2i,
## alternative: int], in reading order, shifted so the top-left of their bounds is (0, 0).
var parts: Array = []
var weight := 1.0


func _init(new_parts: Array = [], new_weight := 1.0) -> void:
	weight = new_weight
	if new_parts.is_empty():
		return
	var top_left: Vector2i = new_parts[0][0]
	for part: Array in new_parts:
		top_left = top_left.min(part[0])
	for part: Array in new_parts:
		parts.append([part[0] - top_left, int(part[1]), part[2], int(part[3])])
	# A fixed order, so the same tiles always compare equal.
	parts.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0].y < b[0].y or (a[0].y == b[0].y and a[0].x < b[0].x))


static func parts_for_tile(source_id: int, coords: Vector2i, alternative := 0) -> Array:
	return [[Vector2i.ZERO, source_id, coords, alternative]]


## Cells under one of the pattern's big tiles that hold no tile of their own are left out. Godot
## copies them along with the big tile, but they draw nothing.
static func parts_for_pattern(pattern: TileMapPattern, tile_set: TileSet) -> Array:
	var result := []
	for cell in pattern.get_used_cells():
		result.append([
			cell, pattern.get_cell_source_id(cell), pattern.get_cell_atlas_coords(cell),
			pattern.get_cell_alternative_tile(cell),
		])
	return SmartTiles.drop_hidden_parts(tile_set, result)


## Parts back from to_dict()'s plain-int form. Anything malformed is dropped.
static func parts_from_array(stored: Variant) -> Array:
	var result := []
	if not stored is Array:
		return result
	for item: Variant in stored:
		if item is Array and item.size() == 6:
			result.append([
				Vector2i(int(item[0]), int(item[1])), int(item[2]),
				Vector2i(int(item[3]), int(item[4])), int(item[5]),
			])
	return result


## Plain ints, so pools and presets read back from a ConfigFile in any version.
func to_dict() -> Dictionary:
	var stored := []
	for part: Array in parts:
		stored.append([part[0].x, part[0].y, part[1], part[2].x, part[2].y, part[3]])
	return {"parts": stored, "weight": weight}


func to_pattern() -> TileMapPattern:
	var pattern := TileMapPattern.new()
	for part: Array in parts:
		pattern.set_cell(part[0], part[1], part[2], part[3])
	return pattern


func is_meta() -> bool:
	return parts.size() > 1


func same_parts(other: RefCounted) -> bool:
	return parts == other.parts


## The bounds of the cells it sets, in cells. A big atlas tile's spill isn't counted.
func get_size() -> Vector2i:
	var size := Vector2i.ONE
	for part: Array in parts:
		size = size.max(part[0] + Vector2i.ONE)
	return size


func get_label() -> String:
	if parts.is_empty():
		return "(empty)"
	if is_meta():
		var size := get_size()
		return "Meta %dx%d" % [size.x, size.y]
	var coords: Vector2i = parts[0][2]
	var label := "%d, %d" % [coords.x, coords.y]
	if parts[0][3] != 0:
		label += " alt %d" % parts[0][3]
	return label
