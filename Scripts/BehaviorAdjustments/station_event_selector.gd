# How to use:
# Every time you want to "check" a game's event add an @export and
# 
class_name EventSelector extends Node2D

enum BoolEventSelector { NA, TRUE, FALSE }

@export var is_station_powered : BoolEventSelector
@export var crew_quarters_drilled : BoolEventSelector

## Compares is a given eventSelector and event match
## When eventSelector is not NA (It's being tested against):
## Only place in scene if the event state is equal to the selector,
## Otherwise remove
func _compare_bool(event_selector: BoolEventSelector, event_state: bool) -> void:
	if event_selector == BoolEventSelector.NA: return
	var selector_mode : bool = event_selector == BoolEventSelector.TRUE
	if selector_mode != event_state: queue_free()

func _ready() -> void:
	_compare_bool(is_station_powered, SaveManager.is_station_powered())
	#TODO:  make the below function call work with a Save event check: 
	# _compare_bool(crew_quarters_drilled, )
