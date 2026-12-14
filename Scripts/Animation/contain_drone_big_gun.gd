class_name CDBigGun extends Node2D

const ANIM_FRAME_TIME_SECONDS := 0.1

static var base_position : Vector2 = Vector2.ZERO
static var base_range : float = 0.0

@export var stop_point : Marker2D

@onready var barrel := $BIGGUNBarrel
@onready var flare := $BIGGUNFlare
@onready var shooter := $Shoot
@onready var shooter_visual := $Shoot/BIGGUNSHOOT
@onready var hitbox := $Hitbox
#sfx
@onready var hummer := $Hummer
@onready var boomer := $Boomer

enum anim {
	IDLE,			# 0: nothing to do
	OPEN_FLARE,		# 1: muzzle flare on the way up
	OPEN_SHOOTER,	# 2: beam on
	FIRING,			# 3: holding the beam
	CLOSE_FLARE,	# 4: muzzle flare on the way down
	CLOSE_BARREL,	# 5: back to the resting barrel
}

var anim_speed_adjust : float:
	set(value):
		anim_speed_adjust = value
		barrel.anim_speed_adjust = value
		flare.anim_speed_adjust = value
		shooter_visual.anim_speed_adjust = value

var timer : float = 0
var anim_state : anim = anim.IDLE
var start_position : Vector2
var past_dir_magnitude : int
var reached_end : bool
var end_offset_from_center : float = 0
var end_offset_range : float = 0

func _ready() -> void:
	await get_tree().process_frame
	hitbox.ignore_hits = true
	hummer.volume_db = -80
	start_position = stop_point.position

func make_paused(value: bool) -> void:
	barrel.make_paused(value)
	flare.make_paused(value)
	shooter_visual.make_paused(value)

func iterate() -> void:
	match anim_state:
		anim.OPEN_FLARE:
			# Switch to wind up mode
			_set_just_flare()
			timer += ANIM_FRAME_TIME_SECONDS
			anim_state = anim.OPEN_SHOOTER
		anim.OPEN_SHOOTER:
			# Switch to firing mode
			_set_just_shooting()
			set_position_end()
			# After the move: before it, stop_point still sits where the last shot
			# left it, which can be on the other side of the gun
			past_dir_magnitude = _dir_to_end()
			timer = INF
			anim_state = anim.FIRING
		anim.FIRING:
			# Start turning off
			turn_off_gun()
		anim.CLOSE_FLARE:
			# Start wind down mode
			_set_just_flare()
			timer += ANIM_FRAME_TIME_SECONDS
			anim_state = anim.CLOSE_BARREL
		anim.CLOSE_BARREL:
			# Fully turn off
			_set_just_barrel()

func _process(delta: float) -> void:
	if anim_state == anim.IDLE: return
	timer -= delta
	if anim_state == anim.FIRING:
		_check_magnitude()
	while timer <= 0 and anim_state != anim.IDLE:
		iterate()

func turn_on_gun() -> void:
	timer = 0.0
	anim_state = anim.OPEN_FLARE

func turn_off_gun() -> void:
	if anim_state == anim.IDLE: return
	timer = 0.0
	anim_state = anim.CLOSE_FLARE

func _set_just_barrel() -> void:
	timer = 0.0
	anim_state = anim.IDLE
	hummer.volume_db = -80
	hitbox.ignore_hits = true
	barrel.visible = true
	flare.visible = false
	shooter.visible = false

func _set_just_flare() -> void:
	hummer.volume_db = -80
	hitbox.ignore_hits = true
	barrel.visible = false
	flare.visible = true
	shooter.visible = false

func _set_just_shooting() -> void:
	boomer.play()
	hummer.volume_db = 0.0
	hitbox.ignore_hits = false
	barrel.visible = false
	flare.visible = false
	shooter.visible = true

#region Turn off point

func set_position_end() -> void:
	stop_point.global_position = start_position
	stop_point.global_position.x += end_offset_from_center * _dir_to_end() * -1
	base_position = stop_point.global_position
	base_range = end_offset_range
	stop_point.global_position.x += randf_range( -end_offset_range, end_offset_range )

func _dir_to_end() -> int:
	return sign(global_position.x - stop_point.global_position.x)

func _check_magnitude() -> void:
	var delta : int = _dir_to_end()
	if delta != past_dir_magnitude: _reached_end_point()
	past_dir_magnitude = delta

func _reached_end_point() -> void:
	timer = 0.0
	print("Reached end")

#endregion
