## When the player jumps again in the air specifically.
## Neither a floor nor wall jump should trigger this.
## It can be thought of as this games double jump
class_name PlayerDrillJump extends PlayerComponent

# Order of operations:
# 1. Player in air?
# 2. Player has spawns left?
# 3. Player jumps?
# 4. Spawn directly below 
# 5. If player holds down "hold" drill
# 6. Follow along exactly with hold drill

const DRILL := preload("res://Scenes/Players/player_drill.tscn")

var can_summon : bool = false
var _spawns_left : int = 1
var inital_spawns : int = 1

## The instance the player is holding onto (if any)
var holding_instance : Drill

func _bind() -> void:
	player.jumped.connect( _on_external_jump )

func _on_external_jump() -> void:
	can_summon = true
	_spawns_left = inital_spawns

func post_move_update(_delta: float) -> void:
	if player.is_grounded() and player.velocity.y >= 0.0: can_summon = false

## Go through the conditionals, if they all are met: spawn the drill
func _try_summon() -> void:
	if not can_summon: return
	if inital_spawns == 0: return
	
	_spawn_drill()

## Confirmed spawning
func _spawn_drill() -> void:
	can_summon = false
	_spawns_left -= 1
	var drill_instance := DRILL.instantiate()
	get_tree().add_child.call_deferred( drill_instance )
