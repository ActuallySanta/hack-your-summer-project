class_name Drill extends CharacterBody2D

const GRAVITY := Vector2(0.0, 30)
const DRAG : float = 0.1

var player_ref : Player
# Does the player stick onto this drill as it moves
var sticky_player : bool
# Is the player on the drill
var player_on_drill : bool

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	player_ref = PlayerManager.player

func _physics_process(delta: float) -> void:
	velocity += GRAVITY * GRAVITY * delta
	velocity -= velocity * DRAG * delta
	move_and_slide()

## When the drill hits breakable tile layer, check if it's a drill hit. If so
## Break it INSTANTLY
func breakable_hit() -> void:
	pass
