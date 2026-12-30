@tool
class_name MapViewer extends Node2D

## What is at a spot on the map: nothing, a cell that only gets filled in (it's hidden, or
## from a region that isn't loaded), or a room to draw
enum Cell { EMPTY, FILLED, ROOM }
## What is between two cells that touch
enum Border { NONE, WALL, DOOR }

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

const TILE_STATION_BACKGROUND_SOLID := Vector2i(2, 3)
const TILE_STATION_BACKGROUND_HIGH1 := Vector2i(1, 3)
const TILE_STATION_BACKGROUND_HIGH2 := Vector2i(0, 3)

const TILE_ROOM := Vector2i(3, 3)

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

## The tile for every mix of borders a cell can have, as [top][left] in the order of [enum Border]
const BORDER_TILES := [
	[ TILE_BORDER_CORNER_INNER, TILE_BORDER_VERTICAL, TILE_BORDER_DOOR_VERTICAL ],
	[ TILE_BORDER_HORIZONTAL, TILE_BORDER_CORNER, TILE_BORDER_CORNER_DOOR_LEFT ],
	[ TILE_BORDER_DOOR_HORIZONTAL, TILE_BORDER_CORNER_DOOR_UP, TILE_BORDER_CORNER_DOOR_BOTH ],
]

#endregion

## The regions to draw as rooms; the rest of the station only gets filled in.
## These are the names of Metsys's cell groups, so the spelling has to match (even Maintainence)
@export_enum("Docking Bay", "Crew Quarters", "BRS", "Maintainence", "Operations", "Internals") var regions_to_load : Array[ String ] :
	set(value):
		regions_to_load = value
		if is_node_ready(): draw_map()

@onready var map_background : TileMapLayer = $Backestground
@onready var station_bg_solid : TileMapLayer = $BackgroundStation
@onready var station_bg_high : TileMapLayer = $BackgroundStationHighlight
@onready var station_borders : TileMapLayer = $StationBorders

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

var cursor_min : Vector2i
var cursor_max : Vector2i

var station_cells : Dictionary[ Vector3i, Cell ]
var rooms_area : Rect2i

func _ready() -> void:
	draw_map()

## The map is drawn every time it loads, so its tiles are left out when the editor saves the scene
func _notification(what: int) -> void:
	if not is_node_ready(): return
	match what:
		NOTIFICATION_EDITOR_PRE_SAVE: clear_map()
		NOTIFICATION_EDITOR_POST_SAVE: draw_map()

## Cleared tiles stay in a layer as blanks until it updates, and would still get saved
func clear_map() -> void:
	station_cells.clear()
	rooms_area = Rect2i()
	for layer : TileMapLayer in [ map_background, station_bg_solid, station_bg_high, station_borders ]:
		layer.clear()
		layer.update_internals()

## Draws the map from scratch, with the regions that are selected right now
func draw_map() -> void:
	clear_map()
	get_metsys_data()
	if not rooms_area.has_area():
		printerr("Map Viewer (draw_map) has no rooms to show; none of the regions to load have any on the station.")
		return
	
	var bounds := build_shape( rooms_area.size.x, rooms_area.size.y )
	cursor_min = Vector2i( bounds.x, bounds.y )
	cursor_max = Vector2i( bounds.z, bounds.w )
	draw_station_background()
	draw_station_borders()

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
	
	return Vector4i( 2, 2, x, y )

## Draws a single line of the stations animated background.
## Multiple calls are expected and needed for vertical-ness
func draw_station_background_tile(x: int, y: int ) -> void:
	_draw_tile( station_bg_solid, TILE_STATION_BACKGROUND_SOLID, cursor_min + Vector2i(x, y) )
	_draw_tile( station_bg_high, _get_station_background_highlight(x, y), cursor_min + Vector2i(x, y))

## Gets the cells of the station from Metsys, and which of them are rooms.
## [br][br]
## Metsys's map also has the color key, the old layout and a demo level on it. The station is
## every cell that touches the room the game starts in, or touches one that does. That leaves
## the others out, for as long as they aren't moved right up against it.
func get_metsys_data() -> void:
	var map := MetSys.map_data
	var to_check := map.get_cells_assigned_to_path( ResourceUID.uid_to_path( SaveData.START_ROOM_UID ) )
	if to_check.is_empty():
		printerr("Map Viewer (get_metsys_data) can't find the station; the room the game starts in isn't on Metsys's map.")
	
	while not to_check.is_empty():
		var cell : Vector3i = to_check.pop_back()
		if cell in station_cells or not cell in map.cells: continue
		var is_limbo := Array( MetSys.get_cell_groups( cell ) ).any( func(group): return MetSys.get_group_name( group ).begins_with( "Limbo" ) )
		station_cells[ cell ] = Cell.EMPTY if is_limbo else Cell.FILLED
		for step in MapBorders.FWD: to_check.append( cell + step )
	
	for region in regions_to_load:
		if region.is_empty(): continue
		for cell in map.cell_groups.get( MetSys.get_group_by_name( region ), [] ):
			if not cell in station_cells: continue
			station_cells[ cell ] = Cell.ROOM
			var rect := Rect2i( cell.x, cell.y, 1, 1 )
			rooms_area = rooms_area.merge( rect ) if rooms_area.has_area() else rect

## The Metsys cell that a tile is for. X & Y count from the corner of the rooms, the same
## as [method draw_station_background_tile]
func _get_cell(x: int, y: int) -> Vector3i:
	return Vector3i( rooms_area.position.x + x, rooms_area.position.y + y, MetSys.current_layer )

## The map only fits the rooms and 1 tile of space around them, the rest of the station goes
## off of it
func _is_on_map(cell: Vector3i) -> bool:
	return rooms_area.grow( 1 ).has_point( Vector2i( cell.x, cell.y ) )

## Fills in every cell of the station that is on the map; rooms are left plain, without the
## animated background
func draw_station_background() -> void:
	for y in range( -1, rooms_area.size.y + 1 ): for x in range( -1, rooms_area.size.x + 1 ):
		match station_cells.get( _get_cell( x, y ), Cell.EMPTY ):
			Cell.FILLED: draw_station_background_tile( x, y )
			Cell.ROOM: _draw_tile( station_bg_solid, TILE_ROOM, cursor_min + Vector2i( x, y ) )

## Draws the outline of the station, and the walls and doors of its rooms.
## [br][br]
## A tile only has the top and left borders of its cell, the right and bottom ones are on the
## tiles after it.
func draw_station_borders() -> void:
	for y in range( -1, rooms_area.size.y + 1 ): for x in range( -1, rooms_area.size.x + 1 ):
		var cell := _get_cell( x, y )
		var top := _get_border( cell, MetSys.U )
		var left := _get_border( cell, MetSys.L )
		var from_left := _get_border( cell + MapBorders.FWD[ MetSys.L ], MetSys.U )
		var from_above := _get_border( cell + MapBorders.FWD[ MetSys.U ], MetSys.L )
		if top or left or from_left or from_above:
			_draw_tile( station_borders, BORDER_TILES[ top ][ left ], cursor_min + Vector2i( x, y ) )

## Metsys's own value for one side of a cell
func _get_metsys_border(cell: Vector3i, side: int) -> int:
	var data := MetSys.map_data.get_cell_at( cell )
	return data.get_border( side ) if data else MapBorders.NO_BORDER

## What is between a cell and the one next to it. [param side] is one of Metsys's R, D, L, U.
## [br][br]
## The outline of the rooms is always a wall, other than the hatches; open or closed, those
## look like doors. There is no outline along the edge of the map, so that the station looks
## like it goes on past it.
func _get_border(cell: Vector3i, side: int) -> Border:
	var other := cell + MapBorders.FWD[ side ]
	if not _is_on_map( cell ) or not _is_on_map( other ): return Border.NONE
	
	var type : Cell = station_cells.get( cell, Cell.EMPTY )
	var other_type : Cell = station_cells.get( other, Cell.EMPTY )
	if type != Cell.ROOM and other_type != Cell.ROOM:
		return Border.NONE if type == other_type else Border.WALL
	
	var border := maxi( _get_metsys_border( cell, side ), _get_metsys_border( other, (side + 2) % 4 ) )
	if border == MapBorders.LOCKED or border == MapBorders.UNLOCKED: return Border.DOOR
	if type != other_type: return Border.WALL
	
	match border:
		MapBorders.NO_BORDER: return Border.NONE
		MapBorders.WALL: return Border.WALL
		MapBorders.SECRET: return Border.WALL
		_: return Border.DOOR
