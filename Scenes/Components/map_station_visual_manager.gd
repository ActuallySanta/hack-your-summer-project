class_name MapStationVisualManager extends Node2D

signal performance_complete()
signal animation_finished()

const ANIM_IDLE = 0
const ANIM_ACTIVE = 1
const ANIM_RESETTING = 2

const BASE_FPS := 10

const PODIUM_ANIMS := {
	&"start": [ "leftstart", "rightstart" ],
	&"yank": [ "leftyank", "rightyank" ],
	&"retract": [ "left_retract", "right_retract"]
}

@onready var podium_left := $LeftPodium
@onready var podium_right := $RightPodium
@onready var stand := $Stand
@onready var stand_idle := $StandIdle
@onready var base := $Base
@onready var base_lights := $BaseLights
@onready var monitor_left := $leftMonitor
@onready var monitor_right := $rightMonitor

var anim_state : int = 0

func _ready() -> void:
	_reset()

func performance() -> void:
	if anim_state: return
	print("Collecting map...")
	anim_state = ANIM_ACTIVE
	
	PlayerManager.facesForward = true
	
	_do_anim_active_start()

func _reset() -> void:
	anim_state = ANIM_IDLE
	_podium_anim( "start", true )
	stand.play( "stand_start" )
	_stand_anim( false )
	_base_anim( false )
	_monitor_anim( 5.0 )

func retract() -> void:
	if not anim_state == ANIM_ACTIVE: return
	print("Collecting map...")
	anim_state = ANIM_RESETTING
	
	_podium_anim( "retract", false )
	stand.play( "stand_retract" )
	_stand_anim( true )
	_base_anim( false )
	_monitor_anim( 5.0 )
	
	await stand.animation_finished
	
	PlayerManager.facesForward = false
	print("Done map loading...")
	animation_finished.emit()
	_reset()

func _do_anim_active_start() -> void:
	_podium_anim( "start", false )
	stand.play( "stand_start" )
	_stand_anim( true )
	_base_anim( true )
	_monitor_anim( 10.0 )
	#await stand.animation_finished
	await get_tree().create_timer(2.0).timeout
	_do_anim_launch()

func _do_anim_launch() -> void:
	CameraEffects.shake(20.0, 0.5, CameraEffects.Axis.VERTICAL, CameraEffects.Ease.EASE_OUT)
	_podium_anim( "yank", false )
	stand.play( "stand_launch" )
	_stand_anim( true )
	_base_anim( true )
	_monitor_anim( 10.0 )
	await stand.animation_finished
	performance_complete.emit()

func _stand_anim(active: bool) -> void:
	if active:
		stand.visible = true
		stand_idle.visible = false
	else:
		stand.visible = false
		stand_idle.visible = true

func _base_anim(active: bool) -> void:
	if active:
		base.play( "base_active" )
		base_lights.play( "base_active_lights" )
		base_lights.visible = true
	else:
		base.play( "base_idle" )
		base_lights.visible = false

func _podium_anim(anim_name: StringName, pause: bool) -> void:
	podium_left.play( PODIUM_ANIMS[ anim_name ][ 0 ] )
	podium_right.play( PODIUM_ANIMS[ anim_name ][ 1 ] )
	
	if not pause: return
	podium_left.pause()
	podium_right.pause()

func _monitor_anim(fps: float = 10.0) -> void:
	var factor := fps / BASE_FPS
	monitor_left.play( "upper_monitor_flash", factor )
	monitor_right.play( "upper_monitor_flash", factor )
