class_name ExplositionFlash extends TextureRect

@export var explosion_time : float = 0.1
@export var explosion_brightness : float = 10.0

var explosion_brightness_rate : float
var size_factor : float
var starting_size : Vector2
var _timer = 0

func _ready() -> void:
	starting_size = scale / 2
	explosion_brightness_rate = explosion_brightness / explosion_time
	size_factor = TAU / (4 * explosion_time)
	modulate.a = 0

func _process(delta: float) -> void:
	if _timer >= explosion_time: queue_free(); return
		
	_timer += delta
	var color = explosion_brightness_rate * _timer
	modulate = Color(color,color,color)
	modulate.a = _timer * _timer / explosion_time
	# This evaluates to sqrt(cos(TAU/4 * _timer/explosion_time)) / 2 + 0.5
	# See the "Flash Math" @ Desmos acct.
	scale = starting_size * sqrt( cos( size_factor * _timer ) ) + Vector2( 0.5, 0.5 )
