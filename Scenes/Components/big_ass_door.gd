class_name BigAssDoor extends Door

const BIG_DOOR_MANAGER := "BigassDoorManager"
const COLLIDERS_DELTA : Array[ int ] = [ 5, 5, 8, 5, 8, 8, 6, 3 ]

signal at_animation_start()
signal at_animation_finished()

@export var button_names : Array[ String ]
@export var door_name : String = "SecureDoor"

@onready var sprite : AnimatedSprite2D = $AnimatedSprite2D
@onready var audio := $Audio
@onready var closed_collider := $"Closed Collider/CollisionShape2D"
@onready var top_collider := $"Closed Collider/Top"
@onready var bottom_collider := $"Closed Collider/Bottom"

var is_opened : bool = false
var is_opening : bool = false
var anim_iterator : int = 0

func are_buttons_pressed() -> bool:
	for button_name in button_names:
		if not SaveManager.is_item_id_collected( button_name ): return false
	return true

func should_be_opened_check() -> bool:
	if SaveManager.is_item_id_collected( BIG_DOOR_MANAGER ): return true
	SaveManager.register_item( self, func(): return, SaveManager.MapIcon.None )
	if SaveManager.is_item_collected( self ): return true
	return false

func immediate_open() -> void:
	is_opened = true
	sprite.play( "opened" )
	closed_collider.get_parent().global_position.y += 10000

func animate_open() -> void:
	is_opening = true
	is_opened = true
	at_animation_start.emit()
	SaveManager.save_item( self, SaveManager.MapIcon.None )
	sprite.play( "opening" )
	audio.play()
	
	anim_iterator = 0
	var timer := Timer.new()
	timer.wait_time = 0.1
	timer.timeout.connect( _animate_colliders )
	add_child( timer )
	timer.start()
	
	await sprite.animation_finished
	timer.stop()
	is_opening = false
	closed_collider.global_position.y += 10000
	at_animation_finished.emit()

func _get_object_id() -> String:
	return door_name

func _animate_colliders() -> void:
	top_collider.global_position.y -= COLLIDERS_DELTA[ anim_iterator ] * 3
	bottom_collider.global_position.y += COLLIDERS_DELTA[ anim_iterator ] * 3
	anim_iterator += 1
