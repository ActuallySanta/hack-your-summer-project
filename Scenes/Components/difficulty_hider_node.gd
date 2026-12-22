## Nodes under this object only appear if the current difficulty is in the difficulty array
##
class_name DifficultySelector extends Node2D

@export var is_not : bool = false
@export_enum("Easy","Standard", "Hard", "Bullshit") var difficulty : Array[ int ]

var _chosen_options : Array[ Difficulty.DifficultyID ]
var _curr_diff : Difficulty.DifficultyID

func _ready() -> void:
	_chosen_options = difficulty as Array[ Difficulty.DifficultyID ]
	_curr_diff = Difficulty.current_difficulty
	if is_not: _is_not()
	else: _is()

## Allow iff the current difficulty is one of the selections, otherwise remove
func _is() -> void:
	for option in _chosen_options:
		if _curr_diff == option:
			visible = true
			modulate.a = 1.0
			return
	queue_free()

## Disallow iff the current difficulty is one of the selections, otherwise remove
func _is_not() -> void:
	visible = true
	modulate.a = 1.0
	for option in _chosen_options:
		if _curr_diff == option: 
			queue_free()
			return
