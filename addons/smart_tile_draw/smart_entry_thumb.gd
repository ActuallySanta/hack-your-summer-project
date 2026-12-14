@tool
extends Control

## A pool row's picture of its tile or meta tile.

const SmartTiles := preload("res://addons/smart_tile_draw/smart_tiles.gd")

var tile_set: TileSet
var parts: Array = []


func _init() -> void:
	custom_minimum_size = Vector2(36, 36)
	mouse_filter = MOUSE_FILTER_PASS


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.08, 0.1))
	SmartTiles.draw_parts(self, tile_set, parts, Rect2(Vector2.ZERO, size).grow(-2))
