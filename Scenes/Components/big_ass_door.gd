class_name BigAssDoor extends Door

const BIG_DOOR_MANAGER := "BigassDoorManager"

signal at_animation_start()
signal at_animation_finished()

@export var button_names : Array[ String ]
@export var door_name : String = "SecureDoor"

@onready var sprite : AnimatedSprite2D = $AnimatedSprite2D

var is_opened : bool = false

func are_buttons_pressed() -> bool:
	for button_name in button_names:
		if not SaveManager.is_item_id_collected( button_name ): return false
	return true

func should_be_opened_check() -> bool:
	if SaveManager.is_item_id_collected( BIG_DOOR_MANAGER ): return true
	SaveManager.register_item( self, func(): return, SaveManager.MapIcon.None )
	if SaveManager.is_item_collected( self ): return true
	return are_buttons_pressed()

func immediate_open() -> void:
	is_opened = true
	sprite.play( "opened" )

func animate_open() -> void:
	is_opened = true
	at_animation_start.emit()
	SaveManager.save_item( self, SaveManager.MapIcon.None )
	sprite.play( "opening" )
	await sprite.animation_finished
	at_animation_finished.emit()

func _get_object_id() -> String:
	return door_name
