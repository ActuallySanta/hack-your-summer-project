@tool
extends RefCounted

## Tile helpers shared by Smart Draw's placer and its palette: what a tile covers on a layer, and
## drawing one into a Control the way a TileMapLayer would.

const FLIP_H := TileSetAtlasSource.TRANSFORM_FLIP_H
const FLIP_V := TileSetAtlasSource.TRANSFORM_FLIP_V
const TRANSPOSE := TileSetAtlasSource.TRANSFORM_TRANSPOSE


static func get_atlas(tile_set: TileSet, source_id: int) -> TileSetAtlasSource:
	if tile_set == null or not tile_set.has_source(source_id):
		return null
	return tile_set.get_source(source_id) as TileSetAtlasSource


## A cell's alternative id can carry flip and transpose bits on top of the alternative it names.
## Null when the tile doesn't exist, which a cell left behind by an atlas edit can point at.
static func get_tile_data(atlas: TileSetAtlasSource, coords: Vector2i, alternative: int) -> TileData:
	if atlas == null or not atlas.has_tile(coords):
		return null
	var base := alternative & ~(FLIP_H | FLIP_V | TRANSPOSE)
	if not atlas.has_alternative_tile(coords, base):
		return null
	return atlas.get_tile_data(coords, base)


## Where TileMapLayer draws a tile, relative to the centre of its cell (TileMapLayer::draw_tile).
static func get_draw_rect(atlas: TileSetAtlasSource, coords: Vector2i, alternative: int) -> Rect2:
	var data := get_tile_data(atlas, coords, alternative)
	var size := Vector2(atlas.get_tile_texture_region(coords).size)
	if data.transpose != bool(alternative & TRANSPOSE):
		size = Vector2(size.y, size.x)
	return Rect2(-size / 2 - Vector2(data.texture_origin), size)


## The cells a tile's texture covers, relative to the cell it's set on: every cell whose centre the
## texture reaches. A plain tile covers its own cell. A big atlas tile (size_in_atlas above 1) covers
## more, wherever its texture origin shifts it, even though the layer only stores its first cell.
static func get_footprint(tile_set: TileSet, source_id: int, coords: Vector2i, alternative: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var atlas := get_atlas(tile_set, source_id)
	if get_tile_data(atlas, coords, alternative) == null or tile_set.tile_shape != TileSet.TILE_SHAPE_SQUARE:
		cells.append(Vector2i.ZERO)
		return cells
	# Cell k's centre sits k tiles from the tile's own centre.
	var rect := get_draw_rect(atlas, coords, alternative)
	var tile_size := Vector2(tile_set.tile_size)
	var first := Vector2i((rect.position / tile_size).ceil())
	var last := Vector2i((rect.end / tile_size).ceil()) - Vector2i.ONE
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			cells.append(Vector2i(x, y))
	if cells.is_empty():
		cells.append(Vector2i.ZERO)
	return cells


## Draws a tile as a TileMapLayer would if `cell` were the rect of the cell it's set on, so a big tile
## spills past it the same way. Animated tiles show their first frame.
static func draw_tile(
	canvas: CanvasItem, tile_set: TileSet, source_id: int, coords: Vector2i, alternative: int,
	cell: Rect2, modulate := Color.WHITE
) -> void:
	var atlas := get_atlas(tile_set, source_id)
	var data := get_tile_data(atlas, coords, alternative)
	if data == null or atlas.texture == null:
		return
	var scale := cell.size / Vector2(tile_set.tile_size)
	var region := Rect2(atlas.get_tile_texture_region(coords, 0))
	# Like TileMapLayer, the size stays unswapped when transposed: only the position uses the swap.
	var dest := Rect2(cell.get_center() + get_draw_rect(atlas, coords, alternative).position * scale, region.size * scale)
	if data.flip_h != bool(alternative & FLIP_H):
		dest.size.x = -dest.size.x
	if data.flip_v != bool(alternative & FLIP_V):
		dest.size.y = -dest.size.y
	var transpose := data.transpose != bool(alternative & TRANSPOSE)
	canvas.draw_texture_rect_region(atlas.texture, dest, region, modulate * data.modulate, transpose)


## Draws a set of parts ([offset, source_id, atlas_coords, alternative], as in SmartEntry) scaled
## to fit `box`, in whole steps when it can grow so pixel art stays crisp. Big tiles' spill counts
## toward the size, so nothing draws outside the box.
static func draw_parts(canvas: CanvasItem, tile_set: TileSet, parts: Array, box: Rect2) -> void:
	if tile_set == null or parts.is_empty():
		return
	var first := Vector2i(1 << 30, 1 << 30)
	var last := -first
	for part: Array in parts:
		for offset in get_footprint(tile_set, part[1], part[2], part[3]):
			first = first.min(part[0] + offset)
			last = last.max(part[0] + offset)
	var tile_size := Vector2(tile_set.tile_size)
	var bounds := Vector2(last - first + Vector2i.ONE) * tile_size
	var scale := minf(box.size.x / bounds.x, box.size.y / bounds.y)
	if scale >= 1.0:
		scale = floorf(scale)
	var origin := box.position + (box.size - bounds * scale) / 2 - Vector2(first) * tile_size * scale
	for part: Array in parts:
		var cell_rect := Rect2(origin + Vector2(part[0]) * tile_size * scale, tile_size * scale)
		draw_tile(canvas, tile_set, part[1], part[2], part[3], cell_rect)


## False for a part whose tile is gone from its atlas, as patterns made before an atlas edit can be.
static func tile_exists(tile_set: TileSet, source_id: int, coords: Vector2i, alternative: int) -> bool:
	if tile_set == null or not tile_set.has_source(source_id):
		return false
	var atlas := get_atlas(tile_set, source_id)
	# A scenes collection has no atlas to check against.
	return atlas == null or get_tile_data(atlas, coords, alternative) != null


## Parts under one of the pattern's own big tiles that name no tile, usually left over from before
## the atlas merged their tiles into that big tile, draw nothing. They're dropped; any other part
## with no tile is kept, so the pattern still shows up as broken.
static func drop_hidden_parts(tile_set: TileSet, parts: Array) -> Array:
	var under_big := {}
	for part: Array in parts:
		if tile_exists(tile_set, part[1], part[2], part[3]):
			for offset in get_footprint(tile_set, part[1], part[2], part[3]):
				if offset != Vector2i.ZERO:
					under_big[part[0] + offset] = true
	var kept := []
	for part: Array in parts:
		if tile_exists(tile_set, part[1], part[2], part[3]) or not under_big.has(part[0]):
			kept.append(part)
	return kept


static func parts_exist(tile_set: TileSet, parts: Array) -> bool:
	for part: Array in parts:
		if not tile_exists(tile_set, part[1], part[2], part[3]):
			return false
	return true


## One key per distinct tile, for dictionaries and comparisons.
static func tile_key(source_id: int, coords: Vector2i, alternative: int) -> Vector4i:
	return Vector4i(source_id, coords.x, coords.y, alternative)
