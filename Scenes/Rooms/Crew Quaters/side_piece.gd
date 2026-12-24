extends AnimatedSprite2D


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	_attempt_deploy_sidepiece_log()

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass

func _attempt_deploy_sidepiece_log() -> void:
	LogBookManager.collect_event_log("Missing Hat", "Missing Hat")
