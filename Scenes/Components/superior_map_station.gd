extends Node2D

@export var viewer : MapViewer
@export var center_point : Marker2D
@export var aura_vertical_offset : float
@export var polygon_vertical_offset : float = 8.0
@export var polygon_base_width : float = 8.0 

@onready var aura : Polygon2D = $Aura

func _ready() -> void:
	await get_tree().process_frame
	_align_map_viewer()
	_build_polygon()

func _align_map_viewer() -> void:
	var map_center := (viewer.cursor_min + viewer.cursor_max) * 6.0
	viewer.position += center_point.position - map_center
	aura.position = center_point.position + Vector2( 0, 
		(polygon_vertical_offset + (viewer.cursor_max.y + 2) * 2.0) * 3 
	)

func _build_polygon() -> void:
	var points := aura.polygon
	points[ 0 ] = Vector2( -polygon_base_width, polygon_vertical_offset )
	points[ 3 ] = Vector2( polygon_base_width, polygon_vertical_offset )
	
	var x_mag := viewer.cursor_max.x * 2.0
	points[ 1 ] = Vector2( -x_mag, -polygon_vertical_offset )
	points[ 2 ] = Vector2( x_mag, -polygon_vertical_offset )
	
	aura.polygon = points
