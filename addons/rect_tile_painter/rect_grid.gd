@tool
extends RefCounted

## The model behind Rect Paint, ported from the InteractivePortfolio Map Painter. A drawing is a set of
## cells plus the borders between them, and each border is a wall, a door or open floor. A cell's piece
## follows from the borders around it (its 3x3 shape, see RectTileLayout.SHAPES), and the borders can
## be read back off the pieces already placed, so the TileMapLayer is the only place a drawing lives.
##
## Hard and soft drawing are the same model. Hard only joins cells where a stroke crosses between them,
## so rooms and halls come out exactly as drawn. Soft also joins every cell it adds to every cell of
## the region it touches, so overlapping and neighbouring strokes merge into one shape. Blind draws
## a hard stroke after isolate(), so it joins nothing and nothing outside it is redrawn.

const RectGrid := preload("res://addons/rect_tile_painter/rect_grid.gd")

enum { WALL, DOOR, OPEN }

const SIDES: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]

## How far an edit reaches. A border changes the shape of the cells on both sides of it and of the
## cells sharing its corners, and a step picks its thick twin from its arm's shape, one cell further.
const REDRAW_MARGIN := 2

## True for the region's own pieces. False marks any other tile, which is never redrawn or joined.
var cells: Dictionary[Vector2i, bool] = {}
## (x, y, 0) is the border east of cell (x, y), (x, y, 1) the one south of it. Missing borders are walls.
var borders: Dictionary[Vector3i, int] = {}


#region Borders

static func _border_key(a: Vector2i, b: Vector2i) -> Vector3i:
	var low := a.min(b)
	return Vector3i(low.x, low.y, 0 if a.y == b.y else 1)


func get_border(a: Vector2i, b: Vector2i) -> int:
	return borders.get(_border_key(a, b), WALL)


func set_border(a: Vector2i, b: Vector2i, state: int) -> void:
	if state == WALL:
		borders.erase(_border_key(a, b))
	else:
		borders[_border_key(a, b)] = state


func copy() -> RectGrid:
	var other := RectGrid.new()
	other.cells = cells.duplicate()
	other.borders = borders.duplicate()
	return other

#endregion


#region Reading

## Rebuilds the cells and borders from the pieces a region has already placed on the layer.
func read_layer(layer: TileMapLayer, source_id: int, origin: Vector2i, size: int) -> void:
	cells.clear()
	borders.clear()
	var pieces := RectTileLayout.pieces_by_offset(size)
	var shapes: Dictionary[Vector2i, String] = {}
	for cell in layer.get_used_cells():
		var piece := ""
		if layer.get_cell_source_id(cell) == source_id:
			piece = pieces.get(layer.get_cell_atlas_coords(cell) - origin, "")
		cells[cell] = piece != ""
		if piece != "":
			shapes[cell] = RectTileLayout.shape_of(piece)

	for cell in shapes:
		for side in SIDES:
			var other := cell + side
			# Each border between two pieces is read once, from the lower or right one's side.
			if side == Vector2i.UP or side == Vector2i.LEFT:
				continue
			# A border into an empty cell or a foreign tile is a wall, whatever the piece shows. That
			# heals a piece whose neighbour was erased by some other tool, the next time it's redrawn.
			if not shapes.has(other):
				continue
			if not _shape_has_floor(shapes[cell], side) or not _shape_has_floor(shapes[other], -side):
				continue
			# A door has wall at both ends, so floor at either end means the border is open.
			var across := Vector2i(side.y, side.x)
			var state := DOOR
			for end: Vector2i in [across, -across]:
				if _shape_has_floor(shapes[cell], side + end) or _shape_has_floor(shapes[other], end - side):
					state = OPEN
			set_border(cell, other, state)


static func _index(offset: Vector2i) -> int:
	return (offset.y + 1) * 3 + offset.x + 1


static func _shape_has_floor(shape: String, offset: Vector2i) -> bool:
	return shape[_index(offset)] == "."

#endregion


#region Strokes

## The rectangle of cells with a and b at opposite corners.
static func get_rect(a: Vector2i, b: Vector2i) -> Rect2i:
	return Rect2i(a.min(b), (a - b).abs() + Vector2i.ONE)


static func rect_cells(rect: Rect2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			result.append(Vector2i(x, y))
	return result


## Follows the mouse from one position to the next, adding each cell it enters to the path. Positions
## are in cells, so (2.5, 0.5) is the middle of cell (2, 0). Steps only go between side neighbours,
## and moving back into the previous cell takes the last step back off.
static func extend_path(path: Array[Vector2i], from: Vector2, to: Vector2) -> void:
	var cell := Vector2i(from.floor())
	var remaining := (Vector2i(to.floor()) - cell).abs()
	var delta := to - from
	var step := Vector2i(delta.sign())
	# How far along the line the next column and row boundaries are.
	var next := Vector2(INF, INF)
	var spacing := Vector2(INF, INF)
	if delta.x != 0.0:
		spacing.x = 1.0 / absf(delta.x)
		next.x = (cell.x + 1 - from.x if delta.x > 0.0 else from.x - cell.x) * spacing.x
	if delta.y != 0.0:
		spacing.y = 1.0 / absf(delta.y)
		next.y = (cell.y + 1 - from.y if delta.y > 0.0 else from.y - cell.y) * spacing.y

	while remaining != Vector2i.ZERO:
		if remaining.y == 0 or (remaining.x > 0 and next.x < next.y):
			cell.x += step.x
			next.x += spacing.x
			remaining.x -= 1
		else:
			cell.y += step.y
			next.y += spacing.y
			remaining.y -= 1
		if path.size() > 1 and path[-2] == cell:
			path.pop_back()
		else:
			path.append(cell)


## Places every cell along the path and joins each pair of cells it steps between: with a door when
## hard, so the path reads as a hall, or open when soft.
func add_path(path: Array[Vector2i], soft: bool) -> void:
	for i in path.size():
		cells[path[i]] = true
		if i == 0:
			continue
		if soft:
			set_border(path[i - 1], path[i], OPEN)
		elif get_border(path[i - 1], path[i]) == WALL:
			set_border(path[i - 1], path[i], DOOR)
	if soft:
		_join_all(path)


## Places every cell in the rectangle as one room. When hard nothing outside it gets joined.
func add_rect(rect: Rect2i, soft: bool) -> void:
	var added := rect_cells(rect)
	for cell in added:
		cells[cell] = true
		if cell.x > rect.position.x:
			set_border(cell + Vector2i.LEFT, cell, OPEN)
		if cell.y > rect.position.y:
			set_border(cell + Vector2i.UP, cell, OPEN)
	if soft:
		_join_all(added)


## Opens every border between the given cells and the region's cells around them.
func _join_all(added: Array[Vector2i]) -> void:
	for cell in added:
		for side in SIDES:
			if cells.get(cell + side, false):
				set_border(cell, cell + side, OPEN)


## For a blind stroke: every tile already on the layer is kept exactly as it is, the way a foreign
## tile is, and no border is left for the stroke to join. Whatever is added next is a shape of its own.
func isolate() -> void:
	for cell in cells:
		cells[cell] = false
	borders.clear()


## Removes the cells, walling off whatever they were joined to. With only_ours, foreign tiles in the
## way are left alone.
func erase(to_erase: Array[Vector2i], only_ours: bool) -> void:
	for cell in to_erase:
		if only_ours and not cells.get(cell, false):
			continue
		cells.erase(cell)
		for side in SIDES:
			set_border(cell, cell + side, WALL)

#endregion


#region Pieces

## The 3x3 picture a cell needs, in the same format as RectTileLayout.SHAPES (without spaces).
func get_shape(cell: Vector2i) -> String:
	var shape := ""
	for y in range(-1, 2):
		for x in range(-1, 2):
			shape += "." if _has_floor(cell, Vector2i(x, y)) else "#"
	return shape


func _has_floor(cell: Vector2i, offset: Vector2i) -> bool:
	if offset == Vector2i.ZERO:
		return true
	if offset.x == 0 or offset.y == 0:
		return cells.get(cell + offset, false) and get_border(cell, cell + offset) != WALL
	# A corner only has floor when all four borders meeting there are open. Otherwise a wall ends there.
	var side_x := cell + Vector2i(offset.x, 0)
	var side_y := cell + Vector2i(0, offset.y)
	var diagonal := cell + offset
	return (
		cells.get(side_x, false) and cells.get(side_y, false) and cells.get(diagonal, false)
		and get_border(cell, side_x) == OPEN and get_border(cell, side_y) == OPEN
		and get_border(side_x, diagonal) == OPEN and get_border(side_y, diagonal) == OPEN
	)


## A cell is part of a big block, and wears 4px walls, when any of its corners is inside the shape.
func is_thick(cell: Vector2i) -> bool:
	if not cells.get(cell, false):
		return false
	for corner: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		if _has_floor(cell, corner):
			return true
	return false


## The piece a cell of the region should show.
func get_piece(cell: Vector2i) -> String:
	var piece := RectTileLayout.piece_for_shape(get_shape(cell))
	var arm: Vector2i = RectTileLayout.STEP_ARMS.get(piece, Vector2i.ZERO)
	if arm != Vector2i.ZERO and is_thick(cell + arm):
		return RectTileLayout.thick_variant(piece)
	return piece

#endregion


#region Drawing

## Redraws the given cells of the layer to match this grid. old_tiles holds each cell's tile as
## [source_id, atlas_coords, alternative] from before the stroke, and the result lists the cells that
## no longer match it. A cell whose piece didn't change keeps its old tile, alternative and all.
## Pieces the atlas can't show go into missing (nothing drawn) or substituted (a fallback drawn).
## Pieces the region's size leaves out go into stand_ins, as piece -> the piece drawn instead.
func draw(
	layer: TileMapLayer,
	source_id: int,
	origin: Vector2i,
	size: int,
	old_tiles: Dictionary[Vector2i, Array],
	cells_to_draw: Dictionary,
	missing: Dictionary,
	substituted: Dictionary,
	stand_ins: Dictionary
) -> Dictionary:
	var atlas := layer.tile_set.get_source(source_id) as TileSetAtlasSource if layer.tile_set.has_source(source_id) else null
	var changed := {}
	for cell: Vector2i in cells_to_draw:
		var old_tile: Array = old_tiles.get(cell, [])
		var tile := old_tile
		if not cells.has(cell):
			tile = []
		elif cells[cell]:
			var piece := get_piece(cell)
			var coords := _resolve(piece, atlas, origin, size, missing, substituted, stand_ins)
			if coords == Vector2i(-1, -1):
				pass # Nothing to draw it with. Leave the cell as it was rather than paint it wrong.
			elif old_tile.is_empty() or old_tile[0] != source_id or old_tile[1] != coords:
				tile = [source_id, coords, 0]

		if tile.is_empty():
			layer.erase_cell(cell)
		else:
			layer.set_cell(cell, tile[0], tile[1], tile[2])
		if tile != old_tile:
			changed[cell] = true
	return changed


## The atlas coords to draw a piece with: the first piece along its fallback chain that the atlas
## actually has a tile for, or (-1, -1) when there is none.
static func _resolve(
	piece: String,
	atlas: TileSetAtlasSource,
	origin: Vector2i,
	size: int,
	missing: Dictionary,
	substituted: Dictionary,
	stand_ins: Dictionary
) -> Vector2i:
	# The chain leaves out pieces the region's size doesn't cover, so its first entry is the piece the
	# region is meant to draw here. Only skipping past that one is a gap in the art worth warning about.
	var chain := RectTileLayout.name_chain(piece, size)
	for index in chain.size():
		var coords: Vector2i = origin + RectTileLayout.NAME_TO_TILE[chain[index]]
		if atlas != null and not atlas.has_tile(coords):
			continue
		if index > 0:
			substituted[chain[0]] = chain[index]
		if chain[0] != piece:
			stand_ins[piece] = chain[index]
		return coords
	missing[chain[0] if not chain.is_empty() else piece] = true
	return Vector2i(-1, -1)

#endregion
