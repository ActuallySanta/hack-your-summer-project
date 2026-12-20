## When the player jumps again in the air specifically.
## Neither a floor nor wall jump should trigger this.
## It can be thought of as this games double jump
##
## One press does both halves: it summons a drill at the player's feet and jumps off it.
## With Down held there is no jump: the player stays standing on the drill and grabs it.
##
## The drill is left to fall. It stays solid, so landing back on one is like landing on any
## floor, and jumping from there is an ordinary floor jump. It does not give back the drill
## that was spent, though. Only standing on terrain does.
##
## Components run the wall and floor jumps before this one, so a press that is still
## waiting by the time it gets here is one neither of them took.
class_name PlayerDrillJump extends PlayerComponent

const DRILL := preload("res://Scenes/Players/player_drill.tscn")

## How far under the feet to look for the thing being stood on.
const GROUND_PROBE := 2.0

## How long a press waits while it could still turn out to be somebody else's. Most do
## not wait at all; see [method _try_summon] for the ones that do.
@export var press_buffer_time := 0.1
## Air needed under the player's feet before a drill fits there, in pixels. This is the
## drill's own height.
@export var clearance := 54.0

var _unlocked := false
var _press_buffer := 0.0
var _spawns_left : int = 1
## Drills to a time in the air. Standing on terrain is the only thing that gives them back.
var inital_spawns : int = 1

## The instance the player is holding onto (if any)
var holding_instance : Drill

## Whether the last move left the player standing on a drill.
var _on_drill := false
## What the player does with a platform's speed on leaving it, when that is not a drill.
var _platform_on_leave : CharacterBody2D.PlatformOnLeave

func _bind() -> void:
	_platform_on_leave = player.platform_on_leave
	player.jumped.connect( _on_external_jump )

func set_unlocked(unlocked: bool) -> void:
	_unlocked = unlocked

## Whether the player is holding onto a drill, rather than only standing on one.
func is_grabbing() -> bool:
	return is_instance_valid( holding_instance )

func on_jump_pressed() -> void:
	# Jump is also no-clip's speed button, and nothing runs the buffer down while it is
	# on, so a press kept from then would go off the moment it ended.
	if component_enabled: _press_buffer = press_buffer_time

func _on_external_jump() -> void:
	_press_buffer = 0.0
	# A body leaving a platform takes the platform's speed with it. Off a falling drill
	# that is most of the jump gone.
	if _on_drill: player.platform_on_leave = CharacterBody2D.PLATFORM_ON_LEAVE_DO_NOTHING

func physics_update(delta: float) -> void:
	if _press_buffer <= 0.0: return
	_press_buffer -= delta
	_try_summon()

func post_move_update(_delta: float) -> void:
	player.platform_on_leave = _platform_on_leave
	var ground := _ground_underfoot()
	_on_drill = ground is Drill
	# Terrain only. Not a drill, even one that has landed, and not a wall jump. Nor the corner
	# of a ledge brushed on the way up, which is reported as a floor for a frame.
	if ground and not _on_drill and player.velocity.y >= 0.0: _spawns_left = inital_spawns
	# Crawling along the drill lets go of it, and so does standing up or leaving it. Landing
	# among older drills does not: the player is on those as well, so the hold passes over.
	if player.planar_movement.is_walking() or not player.crouch_input: holding_instance = null
	elif holding_instance: holding_instance = ground as Drill

## Go through the conditionals, if they all are met: spawn the drill
func _try_summon() -> void:
	if not _unlocked or _spawns_left <= 0: return
	# On the ground or in coyote time, so it is the floor jump's.
	if player.is_grounded() or player.floor_jump.can_jump(): return
	# Against a wall, and the turn away from it may be a frame or two behind the press.
	if player.wall_jump.may_still_launch(): return
	# About to land: the floor jump remembers the press and takes it on touchdown. Only
	# just left the ground: the drill comes as soon as it fits.
	if player.test_move( player.global_transform, Vector2.DOWN * clearance ): return

	var drill := _spawn_drill()
	# What is left of a wall jump would shape this one, with gravity meant for another launch.
	player.wall_jump.cancel()
	if player.crouch_input: _grab( drill )
	else: player.floor_jump.jump()

## Confirmed spawning
func _spawn_drill() -> Drill:
	_spawns_left -= 1
	var drill_instance := DRILL.instantiate() as Drill
	#drill_instance.velocity.y = player.velocity.y

	# Into the room, so it is cleaned up with it. Placed before it goes in, because the
	# physics server reads a body being moved afterwards as it having travelled there.
	var home := ProjectileHome.current_room()
	if home == null: home = get_tree().root
	drill_instance.position = home.to_local( global_position ) if home is Node2D else global_position
	home.add_child( drill_instance )
	return drill_instance

## Stay on the drill instead of jumping off it. The player lands on it like on any floor, so
## the landing frame comes first and the grab follows as the pose.
func _grab(drill: Drill) -> void:
	holding_instance = drill
	player.velocity = Vector2.ZERO
	# The press is spent. The floor jump would still take it, now that there is a floor.
	_press_buffer = 0.0
	player.floor_jump.consume_jump_buffer()

## What the last move left the player standing on, or null when that is nothing.
func _ground_underfoot() -> Object:
	if not player.is_grounded(): return null
	# Landed on during the move. Looked for here first because something caught by its edge
	# can already be out from under the player, and still be what the engine has them on.
	for i in player.get_slide_collision_count():
		var touched := player.get_slide_collision( i )
		if touched.get_angle() <= player.floor_max_angle: return touched.get_collider()
	# Stood on or ridden, which is not a collision: the player never runs into it.
	var below := player.move_and_collide( Vector2.DOWN * GROUND_PROBE, true )
	return below.get_collider() if below else null

func clear_pending_input() -> void:
	_press_buffer = 0.0

func on_respawn() -> void:
	_press_buffer = 0.0
	_spawns_left = inital_spawns
	holding_instance = null
