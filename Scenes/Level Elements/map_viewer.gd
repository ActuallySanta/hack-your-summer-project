extends Node2D

#region Tiles

const TILE_BACKGROUND_BORDER_TL := Vector2i(0, 0)
const TILE_BACKGROUND_BORDER_T  := Vector2i(1, 0)
const TILE_BACKGROUND_BORDER_TR := Vector2i(2, 0)
const TILE_BACKGROUND_BORDER_R  := Vector2i(2, 1)
const TILE_BACKGROUND_BORDER_BR := Vector2i(2, 2)
const TILE_BACKGROUND_BORDER_B  := Vector2i(1, 2)
const TILE_BACKGROUND_BORDER_BL := Vector2i(0, 2)
const TILE_BACKGROUND_BORDER_L  := Vector2i(0, 1)
const TILE_BACKGROUND_TILE      := Vector2i(1, 1)

const TILE_STATION_BACKGROUND_SOLID := Vector2i(0, 3)
const TILE_STATION_BACKGROUND_HIGH1 := Vector2i(1, 3)
const TILE_STATION_BACKGROUND_HIGH2 := Vector2i(2, 3)

const TILE_ABILITY := Vector2i(0, 4)

const TILE_BORDER_CORNER := Vector2i(3, 0)
const TILE_BORDER_HORIZONTAL := Vector2i(4, 0)
const TILE_BORDER_VERTICAL := Vector2i(3, 1)
const TILE_BORDER_DOOR_HORIZONTAL := Vector2i(6, 0)
const TILE_BORDER_DOOR_VERTICAL := Vector2i(5, 0)
const TILE_BORDER_CORNER_INNER := Vector2i(3, 2)
const TILE_BORDER_CORNER_DOOR_BOTH := Vector2i(4, 1)
const TILE_BORDER_CORNER_DOOR_LEFT := Vector2i(5, 1)
const TILE_BORDER_CORNER_DOOR_UP := Vector2i(6, 1)

#endregion

@onready var map_background : TileMapLayer = $Backestground
@onready var station_bg_solid : TileMapLayer = $BackgroundStation
@onready var station_bg_high : TileMapLayer = $BackgroundStationHighlight

#region Drawing tools

static func _get_station_background_highlight(x: int, y: int) -> Vector2i:
	return TILE_STATION_BACKGROUND_HIGH1 if (x + (y % 2)) % 2 == 0 else TILE_STATION_BACKGROUND_HIGH2

static func _draw_tile(layer: TileMapLayer, tile: Vector2i, coords: Vector2i) -> void:
	layer.set_cell( coords, 0, tile )

static func _draw_cell(layer: TileMapLayer, tile: Vector2i, x: int, y: int) -> void:
	layer.set_cell( Vector2i(x,y), 0, tile )

static func _draw_rect(layer: TileMapLayer, tile: Vector2i, start: Vector2i, delta: Vector2i) -> void:
	for y in delta.y: for x in delta.x:
			_draw_tile( layer, tile, start + Vector2i( x, y ) )

static func _draw_line_horizontal(layer: TileMapLayer, tile: Vector2i, x: int, y: int, length: int) -> void:
	_draw_rect( layer, tile, Vector2i(x, y), Vector2i(length, 1) )

static func _draw_line_vertical(layer: TileMapLayer, tile: Vector2i, x: int, y: int, length: int) -> void:
	_draw_rect( layer, tile, Vector2i(x, y), Vector2i(1, length) )

#endregion

func _ready() -> void:
	var bounds := build_shape(1,1)

## Draws the background and returns the bounds of the tiles 
## that can be drawn as Vec4i[left, top, right, down ].
## [br][br]
## Note for X & Y: Both are widths of the area map; not the drawn map;
## there will be at minimum a buffer of 2 tiles dead-space between each side.
## [br][br]
## Assumes: X & Y are non-negative and of reasonable size.
func build_shape(x: int, y: int) -> Vector4i:
	x += 3; y += 3
	_draw_cell( map_background, TILE_BACKGROUND_BORDER_TL, 0, 0 )
	_draw_cell( map_background, TILE_BACKGROUND_BORDER_TR, x, 0 )
	_draw_cell( map_background, TILE_BACKGROUND_BORDER_BR, x, y )
	_draw_cell( map_background, TILE_BACKGROUND_BORDER_BL, 0, y )
	x -= 1; y -= 1
	_draw_line_horizontal( map_background, TILE_BACKGROUND_BORDER_T, 1, 0, x )
	_draw_line_horizontal( map_background, TILE_BACKGROUND_BORDER_B, 1, y + 1, x )
	_draw_line_vertical( map_background, TILE_BACKGROUND_BORDER_L, 0, 1, y )
	_draw_line_vertical( map_background, TILE_BACKGROUND_BORDER_R, x + 1, 1, y )
	
	_draw_rect( map_background, TILE_BACKGROUND_TILE, Vector2i(1, 1), Vector2i(x, y) )
	
	return Vector4i( 1, 1, x, y )
