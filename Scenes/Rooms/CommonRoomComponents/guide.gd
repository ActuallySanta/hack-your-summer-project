class_name BigAssDoorButtonGuideTool extends Node2D

@export var default : TileMapLayer
@export var death : TileMapLayer

func _ready() -> void:
	default.visible = false
	death.visible = false

func enable() -> void:
	default.visible = true
	death.visible = false

func toggle() -> void:
	default.visible = !default.visible
	death.visible = !death.visible
	
