extends Node2D

@export var viewer : MapViewer
@export var center_point : Marker2D
@export var aura_vertical_offset : float
@export var polygon_vertical_offset : float = 8.0
@export var polygon_base_width : float = 8.0 

@onready var aura : Polygon2D = $Aura
@onready var visuals : MapStationVisualManager = $Visuals
@onready var interactable : PlayerInteractable = $PlayerInteractable

func _ready() -> void:
	interactable.on_player_confirm_interaction.connect( visuals.performance )
	interactable.on_player_confirm_interaction.connect( _throw_the_player_into_the_infinite_void_really_really_fast )
	visuals.animation_finished.connect( _return_player_and_exit )
	visuals.performance_complete.connect( visuals.retract )
	
	await get_tree().process_frame
	center_point.global_position.x = visuals.global_position.x
	center_point.global_position.y = (
		visuals.global_position.y - 
		(viewer.cursor_max.y + 2) * 6.0 -
		(8) * 12.0 # Arbirtrary amount of tiles above the thing
	)
	_align_map_viewer()
	_build_polygon()

func _align_map_viewer() -> void:
	var map_center := (viewer.cursor_min + viewer.cursor_max) * 6.0
	viewer.position += center_point.position - map_center
	aura.position = center_point.position + Vector2( 0, 
		(polygon_vertical_offset + (viewer.cursor_max.y + 2) * 2.0) * 3 
	)

func _throw_the_player_into_the_infinite_void_really_really_fast() -> void:
	# Make the player invisible
	PlayerManager.player.visible = false

func _return_player_and_exit() -> void:
	# Make the player visible
	PlayerManager.player.visible = true

func _build_polygon() -> void:
	var points := aura.polygon
	points[ 0 ] = Vector2( -polygon_base_width, polygon_vertical_offset )
	points[ 3 ] = Vector2( polygon_base_width, polygon_vertical_offset )
	
	var x_mag := viewer.cursor_max.x * 2.0
	points[ 1 ] = Vector2( -x_mag, -polygon_vertical_offset )
	points[ 2 ] = Vector2( x_mag, -polygon_vertical_offset )
	
	aura.polygon = points
