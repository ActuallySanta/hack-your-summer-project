class_name Drill extends CharacterBody2D

const GRAVITY := Vector2(0.0, 30)
const DRAG : float = 0.1

@onready var animator := $AnimationPlayer
@onready var collideros := $Collidors
@onready var collision := $CollisionPolygon2D

var player_ref : Player
# Does the player stick onto this drill as it moves
var sticky_player : bool
# Is the player on the drill
var player_on_drill : bool
# Can this drill break breakable tiles
var can_break_the_breakables : bool = true
# Skips physics
var skip_physics : bool = false

var previous_pos : Vector2

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	player_ref = PlayerManager.player

func _physics_process(delta: float) -> void:
	if skip_physics: return
	
	previous_pos = position
	velocity += GRAVITY * GRAVITY * delta
	velocity -= velocity * DRAG * delta
	var last_step := position
	move_and_slide()
	
	if previous_pos == position:
		animator.play("Death")

	for sprite : Sprite2D in [ $Sprite, $SpawnSprite, $SpriteDeath ]:
		sprite.offset = ( last_step - position ) / sprite.scale

## When the drill hits breakable tile layer, check if it's a drill hit. If so
## Break it INSTANTLY
func breakable_hit() -> void:
	pass

func disintigrate() -> void:
	collideros.queue_free()
	collision.queue_free()
	player_on_drill = false
	sticky_player = false
	can_break_the_breakables = false
	skip_physics = true

func destroy() -> void:
	queue_free()
