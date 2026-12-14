@tool
extends RefCounted

## Smart Draw's placement rules, kept apart from the editor so they can be tested headless.
##
## Each target cell gets one entry from the pool, picked by weight. The entry may land with any of
## its cells on the target, not just its top-left, so a 2x2 asked for one row above a floor slides up
## to fit instead of giving up. Only when it fits nowhere around the target is another entry picked,
## so big entries come up as often as their weights say wherever there's room for them. Nothing is
## ever placed over or under a tile that's already there, a big tile's whole texture included.

const SmartTiles := preload("res://addons/smart_tile_draw/smart_tiles.gd")

const SIDES: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

## Every covered cell -> the cell whose tile covers it: itself, or the root of a big tile drawn
## over it.
var covered: Dictionary = {}
## When not empty, every cell an entry covers has to be in here. Rect and Fill keep inside the area
## they're given; Paint and Line let an entry spill past the stroke.
var area: Dictionary = {}
## What this placer has set: cell -> [source_id, atlas_coords, alternative].
var placed: Dictionary = {}

var _tile_set: TileSet
var _seed := 0
var _footprints: Dictionary = {} # Tile key -> Array[Vector2i]
var _existing: Dictionary = {} # Tile key -> whether the atlas has it
# One row per entry that can be picked: [weight, cover, anchors, parts]. Cover maps each cell the
# entry covers, relative to where it's placed, to the part whose texture covers it.
var _choices: Array = []


func _init(tile_set: TileSet, entries: Array = [], seed := 0) -> void:
	_tile_set = tile_set
	_seed = seed
	for entry: RefCounted in entries:
		if entry.weight <= 0.0 or entry.parts.is_empty():
			continue
		# A saved pool can outlive an atlas edit. Placing it would set cells that draw nothing.
		if _tile_set != null and not SmartTiles.parts_exist(_tile_set, entry.parts):
			continue
		var cover := _get_cover(entry.parts)
		# Reading order, so the entry's top-left goes on the target when it can: lines of a 2x2 come
		# out aligned, and it only slides left or up when something's in the way.
		var anchors: Array[Vector2i] = []
		anchors.assign(cover.keys())
		anchors.sort_custom(_reading_order)
		_choices.append([entry.weight, cover, anchors, entry.parts])


## A snapshot of a layer: cell -> [source_id, atlas_coords, alternative].
static func read_tiles(layer: TileMapLayer) -> Dictionary:
	var tiles := {}
	for cell in layer.get_used_cells():
		tiles[cell] = [
			layer.get_cell_source_id(cell), layer.get_cell_atlas_coords(cell),
			layer.get_cell_alternative_tile(cell),
		]
	return tiles


## Marks everything `tiles` draws as covered, big tiles' whole textures included.
func cover_tiles(tiles: Dictionary) -> void:
	for cell: Vector2i in tiles:
		var tile: Array = tiles[cell]
		if _exists(tile):
			for offset in get_footprint(tile[0], tile[1], tile[2]):
				covered[cell + offset] = cell
	# A cell's own tile wins over a big neighbour drawn across it, so erasing goes one tile at a
	# time. A cell naming a tile the atlas doesn't have draws nothing: under a big tile it's usually
	# left over from before the atlas merged it into that big tile, and goes with it. Anywhere else
	# it stays protected, since an atlas that failed to load would make every cell look like that.
	for cell: Vector2i in tiles:
		if _exists(tiles[cell]) or not covered.has(cell):
			covered[cell] = cell


func _exists(tile: Array) -> bool:
	var key := SmartTiles.tile_key(tile[0], tile[1], tile[2])
	if not _existing.has(key):
		_existing[key] = SmartTiles.tile_exists(_tile_set, tile[0], tile[1], tile[2])
	return _existing[key]


func get_footprint(source_id: int, coords: Vector2i, alternative: int) -> Array[Vector2i]:
	var key := SmartTiles.tile_key(source_id, coords, alternative)
	if not _footprints.has(key):
		_footprints[key] = SmartTiles.get_footprint(_tile_set, source_id, coords, alternative)
	return _footprints[key]


func can_place() -> bool:
	return not _choices.is_empty()


## Places one entry covering `target`, unless the target is taken or nothing fits around it. The
## pick depends only on the seed, the target and what's around it, so redrawing a line or rect
## preview from scratch gives back the same tiles.
func place(target: Vector2i) -> bool:
	if not _is_free(target):
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed, target])
	var candidates: Array[int] = []
	for index in _choices.size():
		candidates.append(index)
	while not candidates.is_empty():
		var pick := _pick(candidates, rng)
		var choice: Array = _choices[candidates[pick]]
		for anchor: Vector2i in choice[2]:
			if _fits(choice[1], target - anchor):
				_put(choice, target - anchor)
				return true
		candidates.remove_at(pick)
	return false


func _is_free(cell: Vector2i) -> bool:
	return not covered.has(cell) and (area.is_empty() or area.has(cell))


func _fits(cover: Dictionary, origin: Vector2i) -> bool:
	for offset: Vector2i in cover:
		if not _is_free(origin + offset):
			return false
	return true


func _put(choice: Array, origin: Vector2i) -> void:
	var cover: Dictionary = choice[1]
	for offset: Vector2i in cover:
		covered[origin + offset] = origin + cover[offset]
	for part: Array in choice[3]:
		placed[origin + part[0]] = [part[1], part[2], part[3]]


## Picks by weight from the candidates left, returning a position in `candidates`.
func _pick(candidates: Array[int], rng: RandomNumberGenerator) -> int:
	var total := 0.0
	for index in candidates:
		total += _choices[index][0]
	var roll := rng.randf() * total
	for i in candidates.size():
		roll -= _choices[candidates[i]][0]
		if roll < 0.0:
			return i
	return candidates.size() - 1


func _get_cover(parts: Array) -> Dictionary:
	var cover := {}
	for part: Array in parts:
		for offset in get_footprint(part[1], part[2], part[3]):
			cover[part[0] + offset] = part[0]
	for part: Array in parts:
		cover[part[0]] = part[0]
	return cover


static func _reading_order(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y or (a.y == b.y and a.x < b.x)


#region Fill

## The free cells joined side by side to `start` inside `bounds`, in reading order. Empty when
## `start` is taken; more than `limit` cells means the area was too big and the search stopped.
func flood_free(start: Vector2i, bounds: Rect2i, limit: int) -> Array[Vector2i]:
	return flood(start, bounds, limit, _is_free)


## The covered cells joined side by side to `start` whose tile is one of `keys` (tile keys), a big
## tile counting across its whole texture. `tiles` is what was passed to cover_tiles().
func flood_tiles(start: Vector2i, bounds: Rect2i, limit: int, keys: Dictionary, tiles: Dictionary) -> Array[Vector2i]:
	return flood(start, bounds, limit, func(cell: Vector2i) -> bool:
		if not covered.has(cell):
			return false
		var tile: Array = tiles.get(covered[cell], [])
		return not tile.is_empty() and keys.has(SmartTiles.tile_key(tile[0], tile[1], tile[2])))


static func flood(start: Vector2i, bounds: Rect2i, limit: int, is_open: Callable) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	if not bounds.has_point(start) or not is_open.call(start):
		return found
	var seen := {start: true}
	found.append(start)
	var head := 0
	while head < found.size():
		if found.size() > limit:
			return found
		var cell := found[head]
		head += 1
		for side in SIDES:
			var next := cell + side
			if not seen.has(next) and bounds.has_point(next) and is_open.call(next):
				seen[next] = true
				found.append(next)
	found.sort_custom(_reading_order)
	return found

#endregion


#region Erase

## The cells to clear so that erasing `targets` takes out whole tiles: a big tile through any cell
## of its texture, and a meta tile as a whole wherever the tiles around a target match one exactly.
## `tiles` is what was passed to cover_tiles(). Bigger meta tiles are matched first.
func get_erase_cells(targets: Array, tiles: Dictionary, metas: Array) -> Dictionary:
	var sorted_metas := metas.duplicate()
	sorted_metas.sort_custom(func(a: RefCounted, b: RefCounted) -> bool:
		return a.parts.size() > b.parts.size())
	var by_tile := {} # Tile key -> [[parts, index of a part with that tile], ...]
	for meta: RefCounted in sorted_metas:
		for index in meta.parts.size():
			var part: Array = meta.parts[index]
			var key := SmartTiles.tile_key(part[1], part[2], part[3])
			if not by_tile.has(key):
				by_tile[key] = []
			by_tile[key].append([meta.parts, index])

	var result := {}
	for target: Vector2i in targets:
		if not covered.has(target):
			continue
		var root: Vector2i = covered[target]
		if result.has(root) or not tiles.has(root):
			continue
		result[root] = true
		var tile: Array = tiles[root]
		for candidate: Array in by_tile.get(SmartTiles.tile_key(tile[0], tile[1], tile[2]), []):
			var cells := _match_meta(candidate[0], candidate[1], root, tiles)
			if not cells.is_empty():
				for cell in cells:
					result[cell] = true
				break

	# The dead cells a big tile kept go with it.
	for cell: Vector2i in result.keys():
		var tile: Array = tiles[cell]
		for offset in get_footprint(tile[0], tile[1], tile[2]):
			var under: Vector2i = cell + offset
			if under != cell and tiles.has(under) and covered.get(under) == cell:
				result[under] = true
	return result


## The cells of meta tile `parts` laid with its part `index` on `root`, or none if any part is missing.
static func _match_meta(parts: Array, index: int, root: Vector2i, tiles: Dictionary) -> Array[Vector2i]:
	var origin: Vector2i = root - parts[index][0]
	var cells: Array[Vector2i] = []
	for part: Array in parts:
		var cell: Vector2i = origin + part[0]
		var tile: Array = tiles.get(cell, [])
		if tile.is_empty() or tile[0] != part[1] or tile[1] != part[2] or tile[2] != part[3]:
			cells.clear()
			return cells
		cells.append(cell)
	return cells

#endregion
