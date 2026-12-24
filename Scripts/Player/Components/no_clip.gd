class_name Cheats extends Node2D

@export var move_speed := 1000.0

static var cheats : bool = false

var _cheats_enabled : bool:
	set(new_value):
		_cheats_enabled = new_value
		cheats = new_value

var _parent : Player 
var _collision_mask_and_layer : PackedInt32Array

var _no_clip_on : bool:
	set( new_value ):
		if new_value == _no_clip_on:
			return
		if new_value == true: _turn_on_noclip()
		else: _turn_off_noclip()
		_no_clip_on = new_value

static var display_debug_graphics : bool = false

func _ready() -> void:
	_parent = get_parent()
	_collision_mask_and_layer = PackedInt32Array([ _parent.collision_mask, _parent.collision_layer ])
	_cheats_enabled = false
	_no_clip_on = false

func _turn_on_noclip() -> void:
	_parent.collision_layer = 0
	_parent.collision_mask = 0
	_parent.gravity_override = 0
	_parent.move_input = 0
	_parent.velocity = Vector2.ZERO
	_parent.health.ignore_effects = true
	for component in _parent._components:
		component.component_enabled = false
	
func _turn_off_noclip() -> void:
	_parent.collision_layer = _collision_mask_and_layer[ 1 ]
	_parent.collision_mask = _collision_mask_and_layer[ 0 ]
	_parent.gravity_override = -1.0
	_parent.health.ignore_effects = false
	for component in _parent._components:
		component.component_enabled = true

func _process(delta: float) -> void:
	if Input.is_action_just_pressed("Cheats"): 
		_cheats_enabled = not _cheats_enabled
		print("Cheats: ", _cheats_enabled)
	if not _cheats_enabled: return
	
	if Input.is_action_just_pressed("Debug Graphics"): _toggle_debug_graphics()
	if Input.is_action_just_pressed("Climb"): _no_clip_on = not _no_clip_on
	do_no_clip( delta )
	do_suicide()

func do_suicide() -> void:
	if not Input.is_action_pressed("Alt Toggle"): return
	if Input.is_action_just_pressed("Attack"): 
		print("Offing self")
		PlayerManager.player.get_health_component().kill_self()
		return

func do_no_clip(delta: float) -> void:
	if not _no_clip_on: return
	
	var move_input_x := Input.get_axis("Left", "Right")
	var move_input_y := Input.get_axis("Up", "Down")
	var double := 5 if Input.is_action_pressed("Jump") else 1
	_parent.global_position += Vector2(move_input_x, move_input_y) * move_speed * delta * double

func _toggle_debug_graphics() -> void:
	print("Displaying debug graphics" if not display_debug_graphics else "Hiding debug graphics")
	display_debug_graphics = !display_debug_graphics
