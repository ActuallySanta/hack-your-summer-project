## When the player jumps again in the air specifically.
## Neither a floor nor wall jump should trigger this.
## It can be thought of as this games double jump
class_name PlayerDrillJump extends PlayerComponent

const DRILL := preload("res://Scenes/Players/player_drill.tscn")

var can_summon : bool = false

func _bind() -> void:
	player.jumped.connect( _on_external_jump )

func _on_external_jump() -> void:
	can_summon = true

func post_move_update(_delta: float) -> void:
	if player.is_grounded() and player.velocity.y >= 0.0: can_summon = false

## Go through the conditionals, if they all are met: spawn the drill
func _try_summon() -> void:
	if not can_summon: return
	
	_spawn_drill()

func _spawn_drill() -> void:
	can_summon = false
	var drill_instance := DRILL.instantiate()
	get_tree().add_child.call_deferred( drill_instance )
