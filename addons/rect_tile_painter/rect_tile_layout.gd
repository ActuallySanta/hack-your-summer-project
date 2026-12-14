@tool
class_name RectTileLayout
extends RefCounted

## Single source of truth for "which named piece lives where in the tileset, and what it looks like".
##
## Every coordinate is relative to the region origin set in the toolbar, so one table serves every
## tileset that arranges its block the same way. Nothing else in the plugin hardcodes a position: to
## move a piece, edit NAME_TO_TILE and you are done. The editor UI is deliberately read-only about this
## table -- which piece sits where is a fact about the art, not a per-project setting.
##
## The 11x6 block, exactly as laid out in DebugRectText/Debug TerrainGen.png:
##
##          x=0         x=1          x=2          x=3         x=4         x=5          x=6         x=7          x=8           x=9           x=10
##   y=0  Col Top     Corner TL    Edge Top     Corner TR   Inner BR    Inner BL     Step L-T    Step R-T
##   y=1  Col Mid     Edge Left    Fill         Edge Right  Inner TR    Inner TL     Step L-B    Step R-B
##   y=2  Col Bot     Corner BL    Edge Bottom  Corner BR   Small TL    Small TR     Step T-L    Step T-R
##   y=3  Single      Bar Left     Bar Mid      Bar Right   Small BL    Small BR     Step B-L    Step B-R     Thk Step R-B  Thk Step L-B
##   y=4  Big Tee T   Big Tee B    Small Tee R  Small Tee L Dbl TL-BR   StepCnr TL   StepCnr TR  Small Cross  Thk Step L-T  Thk Step R-T
##   y=5  Big Tee L   Big Tee R    Small Tee T  Small Tee B Dbl TR-BL   StepCnr BL   StepCnr BR  Thk Step T-R Thk Step B-L  Thk Step B-R  Thk Step T-L
##
## Reading the debug sheet: red = big-block walls (4px), yellow = small-block walls (2px, anything one
## tile wide or tall), green = the lone 1x1, blue = the inside of the shape. Pieces drawn as a corner
## nub straddling a 2x2 of tiles are four orientations of one piece, one per tile.
##
## A region declares how much of this block its art has drawn (see Size): the original 4x4, the 8x6
## terrain block, or the full 11x6 with the thick steps. Pieces outside the declared size are never
## read or painted, because in most tilesheets those cells hold some other art.

#region Region sizes

enum Size { BASIC, TERRAIN, EXTENDED }

const SIZE_EXTENTS: Array[Vector2i] = [Vector2i(4, 4), Vector2i(8, 6), Vector2i(11, 6)]
const SIZE_LABELS: Array[String] = ["4x4", "8x6", "11x6"]

## What a region saved before sizes existed is treated as: the block summation mode always read.
const DEFAULT_SIZE := Size.TERRAIN


static func extent(size: int) -> Vector2i:
	return SIZE_EXTENTS[clampi(size, 0, SIZE_EXTENTS.size() - 1)]

#endregion


#region The table

## Converts a human readable name into region coords. THIS IS THE TABLE TO EDIT.
const NAME_TO_TILE: Dictionary[String, Vector2i] = {
	# -- The original 4x4 block ----------------------------------------------
	"Vertical Column Top": Vector2i(0, 0),
	"Vertical Column Middle": Vector2i(0, 1),
	"Vertical Column Bottom": Vector2i(0, 2),
	"Corner Top Left": Vector2i(1, 0),
	"Edge Top": Vector2i(2, 0),
	"Corner Top Right": Vector2i(3, 0),
	"Edge Left": Vector2i(1, 1),
	"Fill": Vector2i(2, 1),
	"Edge Right": Vector2i(3, 1),
	"Corner Bottom Left": Vector2i(1, 2),
	"Edge Bottom": Vector2i(2, 2),
	"Corner Bottom Right": Vector2i(3, 2),
	"Single": Vector2i(0, 3),
	"Horizontal Bar Left": Vector2i(1, 3),
	"Horizontal Bar Middle": Vector2i(2, 3),
	"Horizontal Bar Right": Vector2i(3, 3),

	# -- Big-block inner corners ----------------------------------------------
	# Walled in on no side but missing one diagonal. Named for the corner the nub sits in.
	"Inner Corner Bottom Right": Vector2i(4, 0),
	"Inner Corner Bottom Left": Vector2i(5, 0),
	"Inner Corner Top Right": Vector2i(4, 1),
	"Inner Corner Top Left": Vector2i(5, 1),
	# Both diagonals of one axis missing: the inside of a filled hashtag.
	"Double Inner Corner Top Left Bottom Right": Vector2i(4, 4),
	"Double Inner Corner Top Right Bottom Left": Vector2i(4, 5),

	# -- Small-block corners --------------------------------------------------
	# A one-wide run turning 90 degrees. "Top Left" means the walls are on the top and left.
	"Small Corner Top Left": Vector2i(4, 2),
	"Small Corner Top Right": Vector2i(5, 2),
	"Small Corner Bottom Left": Vector2i(4, 3),
	"Small Corner Bottom Right": Vector2i(5, 3),

	# -- Big tees: a big block's edge cell with a one-wide arm leaving it, named for where the arm points.
	"Big Tee Top": Vector2i(0, 4),
	"Big Tee Bottom": Vector2i(1, 4),
	"Big Tee Left": Vector2i(0, 5),
	"Big Tee Right": Vector2i(1, 5),

	# -- Small tees: three one-wide runs meeting, named for the odd arm out. --
	"Small Tee Right": Vector2i(2, 4),
	"Small Tee Left": Vector2i(3, 4),
	"Small Tee Top": Vector2i(2, 5),
	"Small Tee Bottom": Vector2i(3, 5),

	# -- Step corners: a block corner with an arm leaving both of its open sides, named for which
	# corner of the block it is. Three nubs; the inside corner stays open.
	"Step Corner Top Left": Vector2i(5, 4),
	"Step Corner Top Right": Vector2i(6, 4),
	"Step Corner Bottom Left": Vector2i(5, 5),
	"Step Corner Bottom Right": Vector2i(6, 5),

	"Small Cross": Vector2i(7, 4),

	# -- Steps: a block's edge cell whose neighbour along the edge is a one-wide arm leaving flush
	# with the edge, so the wall jogs from 4px down to 2px. Named "Step <wall side> <arm side>".
	"Step Left Top": Vector2i(6, 0),
	"Step Right Top": Vector2i(7, 0),
	"Step Left Bottom": Vector2i(6, 1),
	"Step Right Bottom": Vector2i(7, 1),
	"Step Top Left": Vector2i(6, 2),
	"Step Top Right": Vector2i(7, 2),
	"Step Bottom Left": Vector2i(6, 3),
	"Step Bottom Right": Vector2i(7, 3),

	# -- Thick steps: the same shapes, where the neighbour along the edge belongs to another big block
	# instead of a one-wide arm, so the wall that ends there is a 4px one. This is the inside of a
	# staircase: two blocks overlapping by one row or column.
	"Thick Step Right Bottom": Vector2i(8, 3),
	"Thick Step Left Bottom": Vector2i(9, 3),
	"Thick Step Left Top": Vector2i(8, 4),
	"Thick Step Right Top": Vector2i(9, 4),
	"Thick Step Top Right": Vector2i(7, 5),
	"Thick Step Bottom Left": Vector2i(8, 5),
	"Thick Step Bottom Right": Vector2i(9, 5),
	"Thick Step Top Left": Vector2i(10, 5),
}

## What each piece looks like, as a 3x3 picture read in rows top to bottom: the middle is the cell,
## the edges are its sides and the corners are its corners. "." is inside the shape, "#" is wall. A
## corner is only ever inside when both sides next to it are. This is what lets the painter pick a
## piece from the borders around a cell, and read the borders back off a piece already placed.
const SHAPES: Dictionary[String, String] = {
	"Vertical Column Top": "### #.# #.#",
	"Vertical Column Middle": "#.# #.# #.#",
	"Vertical Column Bottom": "#.# #.# ###",
	"Corner Top Left": "### #.. #..",
	"Edge Top": "### ... ...",
	"Corner Top Right": "### ..# ..#",
	"Edge Left": "#.. #.. #..",
	"Fill": "... ... ...",
	"Edge Right": "..# ..# ..#",
	"Corner Bottom Left": "#.. #.. ###",
	"Edge Bottom": "... ... ###",
	"Corner Bottom Right": "..# ..# ###",
	"Single": "### #.# ###",
	"Horizontal Bar Left": "### #.. ###",
	"Horizontal Bar Middle": "### ... ###",
	"Horizontal Bar Right": "### ..# ###",
	"Inner Corner Bottom Right": "... ... ..#",
	"Inner Corner Bottom Left": "... ... #..",
	"Inner Corner Top Right": "..# ... ...",
	"Inner Corner Top Left": "#.. ... ...",
	"Double Inner Corner Top Left Bottom Right": "#.. ... ..#",
	"Double Inner Corner Top Right Bottom Left": "..# ... #..",
	"Small Corner Top Left": "### #.. #.#",
	"Small Corner Top Right": "### ..# #.#",
	"Small Corner Bottom Left": "#.# #.. ###",
	"Small Corner Bottom Right": "#.# ..# ###",
	"Big Tee Top": "#.# ... ...",
	"Big Tee Bottom": "... ... #.#",
	"Big Tee Left": "#.. ... #..",
	"Big Tee Right": "..# ... ..#",
	"Small Tee Right": "#.# #.. #.#",
	"Small Tee Left": "#.# ..# #.#",
	"Small Tee Top": "#.# ... ###",
	"Small Tee Bottom": "### ... #.#",
	"Step Corner Top Left": "#.# ... #..",
	"Step Corner Top Right": "#.# ... ..#",
	"Step Corner Bottom Left": "#.. ... #.#",
	"Step Corner Bottom Right": "..# ... #.#",
	"Small Cross": "#.# ... #.#",
	"Step Left Top": "#.# #.. #..",
	"Step Right Top": "#.# ..# ..#",
	"Step Left Bottom": "#.. #.. #.#",
	"Step Right Bottom": "..# ..# #.#",
	"Step Top Left": "### ... #..",
	"Step Top Right": "### ... ..#",
	"Step Bottom Left": "#.. ... ###",
	"Step Bottom Right": "..# ... ###",
	"Thick Step Right Bottom": "..# ..# #.#",
	"Thick Step Left Bottom": "#.. #.. #.#",
	"Thick Step Left Top": "#.# #.. #..",
	"Thick Step Right Top": "#.# ..# ..#",
	"Thick Step Top Right": "### ... ..#",
	"Thick Step Bottom Left": "#.. ... ###",
	"Thick Step Bottom Right": "..# ... ###",
	"Thick Step Top Left": "### ... #..",
}

## The pieces that only exist in the 11x6 block. Every other piece outside the 4x4 is in the 8x6.
const EXTENDED_PIECES: Array[String] = [
	"Thick Step Right Bottom", "Thick Step Left Bottom", "Thick Step Left Top", "Thick Step Right Top",
	"Thick Step Top Right", "Thick Step Bottom Left", "Thick Step Bottom Right", "Thick Step Top Left",
]

## A step's arm: the side whose neighbour decides between the step and its thick twin. When that
## neighbour is part of a big block itself (it has an open corner), the wall ending at the step's
## closed corner is a 4px one and the thick piece is used.
const STEP_ARMS: Dictionary[String, Vector2i] = {
	"Step Left Top": Vector2i.UP,
	"Step Right Top": Vector2i.UP,
	"Step Left Bottom": Vector2i.DOWN,
	"Step Right Bottom": Vector2i.DOWN,
	"Step Top Left": Vector2i.LEFT,
	"Step Bottom Left": Vector2i.LEFT,
	"Step Top Right": Vector2i.RIGHT,
	"Step Bottom Right": Vector2i.RIGHT,
}

## Where a piece borrows its art from when the region's size leaves it out, or its tile isn't in
## the atlas yet. Chains are followed, and every chain ends in the 4x4 block.
const FALLBACK: Dictionary[String, String] = {
	# Same shape with the thinner wall: a 2px seam instead of a 4px one.
	"Thick Step Left Top": "Step Left Top",
	"Thick Step Left Bottom": "Step Left Bottom",
	"Thick Step Right Top": "Step Right Top",
	"Thick Step Right Bottom": "Step Right Bottom",
	"Thick Step Top Left": "Step Top Left",
	"Thick Step Top Right": "Step Top Right",
	"Thick Step Bottom Left": "Step Bottom Left",
	"Thick Step Bottom Right": "Step Bottom Right",
	# A visible seam where the wall thickness changes, never a wrong shape.
	"Step Left Top": "Edge Left",
	"Step Left Bottom": "Edge Left",
	"Step Right Top": "Edge Right",
	"Step Right Bottom": "Edge Right",
	"Step Top Left": "Edge Top",
	"Step Top Right": "Edge Top",
	"Step Bottom Left": "Edge Bottom",
	"Step Bottom Right": "Edge Bottom",
	# Both of a corner's sides are open here, so the plain corner would wall the arms off.
	"Step Corner Top Left": "Fill",
	"Step Corner Top Right": "Fill",
	"Step Corner Bottom Left": "Fill",
	"Step Corner Bottom Right": "Fill",
	# Half the notch beats none of it.
	"Double Inner Corner Top Left Bottom Right": "Inner Corner Top Left",
	"Double Inner Corner Top Right Bottom Left": "Inner Corner Top Right",
	# The rest keep every open side open, which is what keeps a 4x4-only region joined up.
	"Inner Corner Top Left": "Fill",
	"Inner Corner Top Right": "Fill",
	"Inner Corner Bottom Left": "Fill",
	"Inner Corner Bottom Right": "Fill",
	"Big Tee Top": "Fill",
	"Big Tee Bottom": "Fill",
	"Big Tee Left": "Fill",
	"Big Tee Right": "Fill",
	"Small Corner Top Left": "Corner Top Left",
	"Small Corner Top Right": "Corner Top Right",
	"Small Corner Bottom Left": "Corner Bottom Left",
	"Small Corner Bottom Right": "Corner Bottom Right",
	"Small Tee Right": "Edge Left",
	"Small Tee Left": "Edge Right",
	"Small Tee Top": "Edge Bottom",
	"Small Tee Bottom": "Edge Top",
	"Small Cross": "Fill",
}

#endregion


#region Lookup

static var _piece_for_shape: Dictionary[String, String] = {}
static var _shape_for_piece: Dictionary[String, String] = {}


static func _static_init() -> void:
	for piece in SHAPES:
		var shape := SHAPES[piece].replace(" ", "")
		_shape_for_piece[piece] = shape
		# Thick steps share their shape with a step; the step is what a shape maps to.
		if not EXTENDED_PIECES.has(piece):
			_piece_for_shape[shape] = piece


## The 9-character picture of a piece (see SHAPES), without the spaces.
static func shape_of(piece: String) -> String:
	return _shape_for_piece.get(piece, "")


## The piece drawn for a 3x3 picture, before choosing between a step and its thick twin.
static func piece_for_shape(shape: String) -> String:
	return _piece_for_shape.get(shape, "")


static func thick_variant(piece: String) -> String:
	return "Thick " + piece if STEP_ARMS.has(piece) else ""


## The smallest region size whose art includes the piece.
static func size_of(piece: String) -> int:
	if EXTENDED_PIECES.has(piece):
		return Size.EXTENDED
	var offset: Vector2i = NAME_TO_TILE[piece]
	if offset.x < 4 and offset.y < 4:
		return Size.BASIC
	return Size.TERRAIN


static func in_size(piece: String, size: int) -> bool:
	return NAME_TO_TILE.has(piece) and size_of(piece) <= size


## Every piece to try for a cell, best first: the piece itself, then whatever FALLBACK routes it
## to, leaving out pieces the region's size doesn't cover. The painter walks this until it finds a
## coordinate the atlas actually has a tile at.
static func name_chain(piece: String, size: int) -> Array[String]:
	var chain: Array[String] = []
	var current := piece
	# Bounded so a typo'd FALLBACK loop can't hang the editor.
	for _step in 8:
		if in_size(current, size):
			chain.append(current)
		if not FALLBACK.has(current):
			break
		current = FALLBACK[current]
	return chain


## Region offset -> piece, for every piece inside a region of the given size.
static func pieces_by_offset(size: int) -> Dictionary[Vector2i, String]:
	var result: Dictionary[Vector2i, String] = {}
	for piece in NAME_TO_TILE:
		if in_size(piece, size):
			result[NAME_TO_TILE[piece]] = piece
	return result


## Names inside a region of the given size, in table order, for the debug dropdown.
static func tile_names(size: int = Size.EXTENDED) -> Array[String]:
	var names: Array[String] = []
	for piece in NAME_TO_TILE:
		if in_size(piece, size):
			names.append(piece)
	return names

#endregion
