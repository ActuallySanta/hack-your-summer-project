# How to use:
# Every time you want to "check" a game's event add an @export and
# 
class_name EventSelector extends Node2D

enum BoolEventSelector {
	NA,
	TRUE,
	FALSE,
}

@export var is_station_powered : BoolEventSelector

## Compares is a given eventSelector and event match
func _compare_mode(eventSelector: Variant, event_state: Variant) -> bool:
	if typeof( eventSelector ) != typeof( event_state ): return false
	
	
	
	return true

func _ready() -> void:
	_compare_mode(is_station_powered, SaveManager.is_station_powered())

	
