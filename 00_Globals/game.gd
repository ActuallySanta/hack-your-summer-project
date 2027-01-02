class_name GameManager
extends "res://addons/MetroidvaniaSystem/Template/Scripts/MetSysGame.gd"

## The save file the game reads and writes. There is no save picker yet, so there is
## the one file; when there is one, this becomes whichever file the player chose.
const current_save_name := "demo"

## The MetSys module that moves the player between rooms. Ours rather than the addon's
## stock RoomTransitions.gd, because a transition here waits on the screen fade.
const TRANSITIONS_MODULE := "res://Scripts/Level Elements/faded_room_transitions.gd"

@onready var _player : Player = $Player
@onready var _camera : Camera2D = $Camera2D
@onready var _hud : GameHUD = $HUD

@export var cameraDeadzone := Vector2(0, 0)
@export var death_respawn_delay := 2.0
@export var artificial_load_time := 0.0
@export var allow_save_anywhere := false
## Skips the menu and starts the game from [member custom_save_data].
@export var use_custom_save := false
## A starting point written by hand, for testing part of the game without playing up
## to it. Only used when [member use_custom_save] is on; with it on and this left
## empty, the game starts from the beginning as usual.
@export var custom_save_data : CustomSaveData

## Player speeds above this (pixels/second) are teleports (room change, respawn),
## not travel, so they never claim a camera region.
const CAMERA_TELEPORT_SPEED := 4000.0

## True only while a load is putting up the room it starts the player in, and never for a
## room they walk into. A save station reads it as it comes up: one the player is about to
## appear on top of stays off, or it would save again the moment they arrived.
static var loadedRoom := false

## The [constant TRANSITIONS_MODULE] instance, kept so a load can call off a room
## transition it interrupts.
var _room_transitions

var isInGame : bool = false
var paused : bool = false
# Camera axis region state (see _apply_camera_axis_regions).
var _axis_region: CameraAxisRegion = null
# Axes _axis_region drives, as CameraAxisRegion.AXIS_* flags.
var _axis_locked := CameraAxisRegion.AXIS_Y
var _axis_start := Vector2.ZERO
var _axis_progress := 0.0
var _axis_rate := 1.0
# Hand-back of locked axes to normal following, tracked per axis. _release_axes
# holds the axes still easing back, _release_ignore those among them that are
# still exempt from the hard bounds.
var _release_axes := 0
var _release_ignore := 0
var _release_start := Vector2.ZERO
var _release_progress := Vector2.ZERO
var _release_rate := Vector2.ONE
# Hard bounds easing (see _eased_camera_bounds). _bounds_eased is what the camera
# is actually held inside this frame, on its way to _bounds_target.
var _bounds_ready := false
var _bounds_roomless := false
var _bounds_eased := Rect2()
var _bounds_start := Rect2()
var _bounds_target := Rect2()
var _bounds_progress := 1.0
var _bounds_rate := 1.5
# Slowest shift rate among the boundaries that changed during the last bounds pass,
# or 0 when none did.
var _bounds_change_rate := 0.0
# The camera centre this script has worked out, before any [CameraEffects] shake or
# pan is added. Everything internal reads and writes this rather than the camera, so
# an effect in flight cannot be mistaken for where the shot actually is.
var _camera_pos := Vector2.ZERO
var _prev_player_pos := Vector2.ZERO
var _prev_player_valid := false
# False while a room is being swapped in and the player has not been placed in it
# yet. See _physics_tick().
var _player_positioned := false

# I know this is just replicating the global script feature, but 
# this way allows us to still easily use the custom save system
static var instance : GameManager

func _ready() -> void:
	if !instance:
		instance = self
	else:
		printerr("Multiple GameManager instances detected")
	# Regions loaded inside a room find us through this to claim the camera on
	# arrival, before the first frame in the room is drawn.
	add_to_group(CameraAxisRegion.CONTROLLER_GROUP)
	_camera_pos = _camera.position
	# We place the camera every frame and clamp it; CameraEffects must not write its
	# own offset on top, or a shake would show the outside of a room.
	CameraEffects.use_external_applier(true)
	_hud.start_new_game.connect(_new_game)
	_hud.load_game.connect(_load_game)
	_hud.quit_game.connect(get_tree().quit)
	_hud.resume_game.connect(resume_game)
	GlobalSignals.OnBossDie.connect(end_game)
	_init_metsys_and_objects()
	isInGame = false
	#if using a custom save, skip the main menu and head straight to the game
	if use_custom_save:
		_load_game()
	else:
		_hud.show_menu(GameHUD.MenuType.MainMenu)

#initialize metsys and its modules
func _init_metsys_and_objects() -> void:
	MetSys.reset_state()
	set_player(_player)
	_room_transitions = add_module(TRANSITIONS_MODULE)
	GlobalSignals.room_transition_complete.connect(_on_room_swapped)
	_player.pickup_collected.connect(_on_pickup_collected)
	_player.death_start.connect(_on_player_death)
	#prevent player from acting while game is loading
	_player.process_mode = Node.PROCESS_MODE_DISABLED
	_player.reset_all_inputs()

## Reports the player's position to MetSys, which explores the cell they are standing
## in. Skipped until the player has actually been placed in the current room.
##
## MetSys picks up a room the instant its scene enters the tree, but load_room() only
## returns some frames later and the player is positioned after that. Every physics
## frame in between would otherwise report the position the player still holds from
## the previous room (or from the editor, on the first load) as a position in the new
## room's coordinates, exploring a cell they never entered.
func _physics_tick() -> void:
	if not _player_positioned:
		return
	super()

## Puts the game into a save and starts playing it.
##
## This is the whole of what [GameManager] knows about saving: which save to ask for,
## and when. What one holds, and how it reaches the disk, is [SaveManager]'s business.
func _load_game(ignore_custom_save := false) -> void:
	_begin_transition()

	if use_custom_save and not ignore_custom_save and custom_save_data:
		SaveManager.load_custom_save(custom_save_data)
		await _enter_world(true)
	elif SaveManager.load_data_from_file(current_save_name):
		await _enter_world(false)
	else:
		# "Load game" with nothing saved yet. Start one rather than refuse -- there is
		# no save picker to grey the option out on.
		SaveManager.start_new_game()
		await _enter_world(true)

func _new_game() -> void:
	_begin_transition()
	SaveManager.start_new_game()
	await _enter_world(true)

func _begin_transition() -> void:
	get_tree().paused = false
	paused = false
	_hud.hide_menus()
	_room_transitions.abandon()
	_hud.show_load_screen()

## Brings up the room the loaded save names and puts the player into it.
##
## [param write_starting_save] is for a run beginning somewhere no save station put
## it -- a new game, or a custom save. Writing that start down is what makes dying
## revert to it, rather than to whatever the last playthrough left on disk.
func _enter_world(write_starting_save: bool) -> void:
	_player_positioned = false
	loadedRoom = true
	_reset_world_state()
	await load_room(SaveManager.get_spawn_room())
	loadedRoom = false
	# On the real clock. The load screen stops the world while it is up, and a timer
	# counting scaled time would never run out.
	await get_tree().create_timer(artificial_load_time, true, false, true).timeout

	_player.global_position = SaveManager.get_spawn_position()
	_player_positioned = true
	_player.respawn()
	# Nothing the camera holds goes away with the room reload, so without this a respawn
	# plays out whatever it was doing where the player died: the region they died in
	# hands its axes back, a boundary that no longer applies eases away, and the camera
	# slides across to the spawn as the load screen clears.
	_place_camera_on_spawn()
	# Everything that restores itself from the save does so on this signal, including
	# [SaveManager] putting the map back the way the save describes.
	GlobalSignals.player_spawned.emit()
	LevelManager.set_checkpoint(SaveManager.get_spawn_room(), _player.position, false)

	if write_starting_save:
		SaveManager.save_data_to_file(current_save_name, false)

	_player.process_mode = Node.PROCESS_MODE_INHERIT
	isInGame = true
	_hud.hide_load_screen()

## Drops whatever the run that just ended left the world holding, [b]before[/b] the
## first room of the new one goes up.
func _reset_world_state() -> void:
	MusicManager.restore_automatic_assignment()

func pause_game() -> void:
	get_tree().paused = true
	_hud.show_menu(GameHUD.MenuType.Pause)
	paused = true

func resume_game() -> void:
	get_tree().paused = false
	_hud.hide_menus()
	paused = false

## The room swap has just happened, behind a black screen.
##
## The old room's regions have been freed and the player has teleported across the
## boundary, so all camera state is dropped rather than eased across the seam. This
## waits for the swap rather than for the crossing that begins it: between the two the
## screen is fading but the old room is still the one being played, and re-resolving
## the camera against it would jolt the shot just as the fade starts.
func _on_room_swapped() -> void:
	reset_camera_axis_state()

func _on_pickup_collected(pickup: Pickup) -> void:
	match pickup.type:
		Pickup.PickupType.Jetpack:
			PlayerManager.player.enable_jetpack()
		Pickup.PickupType.Fuse:
			pass
		Pickup.PickupType.StunGun:
			PlayerManager.player.enable_gun()
			PlayerManager.player.set_gun(&"stun")
		Pickup.PickupType.PlasmaGun:
			# Enabled as well as swapped, so an upgrade taken before the thing it
			# upgrades still leaves the player holding something.
			PlayerManager.player.enable_gun()
			PlayerManager.player.set_gun(&"plasma")
		Pickup.PickupType.Wrench:
			PlayerManager.player.enable_wrench()
			PlayerManager.player.set_wrench(&"basic")
		Pickup.PickupType.AllenWrench:
			PlayerManager.player.enable_wrench()
			PlayerManager.player.set_wrench(&"allen")
		_:
			printerr("No action defined for pickup " + Pickup.PickupType.find_key(pickup.type))

func _process(_delta: float) -> void:
	if(!isInGame):
		return
	var bounds := _eased_camera_bounds(_delta)
	var camPos := _follow_centre(_player.position)
	camPos = _apply_camera_axis_regions(camPos, bounds, _delta)
	_place_camera(camPos, bounds, _bounds_exempt_axes())
	
	# Development tool. Saving is otherwise a save station and nothing else, because a
	# death is meant to cost the player everything since the last one.
	if allow_save_anywhere and OS.is_debug_build() and Input.is_action_just_pressed(&"debug_save"):
		SaveManager.save_data_to_file(current_save_name, false)
	# The item screen closes on the pause key, so the same press must not open the menu as well
	if ItemAcquiredManager.is_pausing_game(): return
	# The list menu has taken the pause key over, and stops the world its own way: it eases
	# Engine.time_scale down along its slide instead of stopping the tree dead. pause_game() and
	# the GameHUD pause menu are still here and still work, they are just not bound to anything.
	if Input.is_action_just_pressed("pause"):
		ListDisplay.toggle_menu()
	elif Input.is_action_just_pressed("OpenMap"):
		ListDisplay.toggle_map()

#region Camera bounds and axis regions
## Camera2D's own limits are pushed this far out on an axis we don't want it to
## clamp, since our clamping is the authority and the two must not fight.
const CAMERA_LIMIT_OPEN := 10000000

## An edge of the hard bounds travelling slower than this (pixels/second) is
## followed as it moves rather than eased after, because there is no cut to hide.
## Above it, the change is treated as a boundary switching on, off, or jumping.
const CAMERA_BOUNDS_TRACK_SPEED := 1200.0

## Rate used to ease a bounds change that no [CameraHardBoundary] accounted for.
const CAMERA_BOUNDS_SHIFT_RATE := 1.5

## Where the hard bounds are heading: the current room's bounds, cut back by every
## [CameraHardBoundary] that applies right now.
##
## Everything that places the camera goes through this, so a boundary is as hard as
## a room edge. Without a room loaded, nothing is bounded. Pass [param track_changes]
## on the once-a-frame call to note which boundaries changed, which is what decides
## the rate the camera eases across at.
func _camera_bounds(track_changes := false) -> Rect2:
	var room := MetSys.get_current_room_instance()
	_bounds_roomless = room == null
	if _bounds_roomless:
		return Rect2(Vector2.ONE * -CAMERA_LIMIT_OPEN, Vector2.ONE * (CAMERA_LIMIT_OPEN * 2))
	var rect := Rect2(Vector2.ZERO, room.get_size())
	var focus := _player.global_position
	if track_changes:
		_bounds_change_rate = 0.0
	for node in get_tree().get_nodes_in_group(CameraHardBoundary.GROUP):
		var boundary := node as CameraHardBoundary
		var active := boundary.is_active()
		if track_changes and boundary.poll_state_change(active):
			# Several can change on the same frame, and the gentlest reading of that
			# is the slowest of them.
			_bounds_change_rate = boundary.shift_rate if _bounds_change_rate <= 0.0 \
				else minf(_bounds_change_rate, boundary.shift_rate)
		if active:
			rect = boundary.apply_to(rect, focus)
	return rect

## The bounds the camera is actually held inside this frame.
##
## A boundary switching on or off, or being moved in one step, would otherwise cut
## the shot to a new position the moment it happened. Instead the bounds themselves
## slide to their new shape on the same smoothstep the regions centre on, so the
## camera is carried across by the edge that holds it and the two systems read as
## one. Nothing waits on the player here: unlike a region, which needs them walking
## its way before it claims, a boundary starts easing the moment it changes.
func _eased_camera_bounds(delta: float) -> Rect2:
	var target := _camera_bounds(true)
	# Nothing to ease from on the first frame in a room, or while there is no room.
	if not _bounds_ready or _bounds_roomless:
		_settle_camera_bounds(target)
		_bounds_ready = not _bounds_roomless
		return _bounds_eased

	if target != _bounds_target:
		var speed := _rect_edge_change(_bounds_target, target) / maxf(delta, 0.0001)
		if speed > CAMERA_BOUNDS_TRACK_SPEED:
			# Restart from where the bounds have actually reached, so a second change
			# mid-slide picks up from the current shape instead of jumping back.
			_bounds_start = _bounds_eased
			_bounds_progress = 0.0
			_bounds_rate = _bounds_change_rate if _bounds_change_rate > 0.0 else CAMERA_BOUNDS_SHIFT_RATE
		_bounds_target = target

	if _bounds_progress < 1.0:
		_bounds_progress = minf(_bounds_progress + _bounds_rate * delta, 1.0)
		_bounds_eased = _lerp_rect(_bounds_start, _bounds_target, smoothstep(0.0, 1.0, _bounds_progress))
	else:
		_bounds_eased = _bounds_target
	return _bounds_eased

## Puts the hard bounds at [param rect] with nothing in flight, for the moments the
## camera is placed rather than moved: arriving in a room, or respawning.
func _settle_camera_bounds(rect: Rect2) -> void:
	_bounds_ready = true
	_bounds_eased = rect
	_bounds_start = rect
	_bounds_target = rect
	_bounds_progress = 1.0

## The furthest any one edge moved between two bounds rects.
func _rect_edge_change(from: Rect2, to: Rect2) -> float:
	var moved := (to.position - from.position).abs()
	var end_moved := (to.end - from.end).abs()
	return maxf(maxf(moved.x, moved.y), maxf(end_moved.x, end_moved.y))

## Blends two bounds rects edge by edge, so an edge that isn't moving stays put.
func _lerp_rect(from: Rect2, to: Rect2, weight: float) -> Rect2:
	var start := from.position.lerp(to.position, weight)
	var end := from.end.lerp(to.end, weight)
	return Rect2(start, end - start)

## Applies whichever [CameraAxisRegion] currently holds the camera, then re-applies
## the hard bounds so they stay the final authority on every axis that is not
## exempt from them.
##
## A region is a candidate while the player stands inside its polygon, and takes
## control when the player is also moving in one of its claim directions. Control
## then persists until the player leaves the polygon or another region claims. On
## every change of hands the blend restarts from the camera's current position, so
## a hand-over behaves exactly like a fresh entry (see [CameraAxisRegion]).
func _apply_camera_axis_regions(cam_center: Vector2, bounds: Rect2, delta: float) -> Vector2:
	var movement := _player_movement(PlayerManager.player, delta)

	# A region freed under us (room unloaded) just stops holding the camera.
	if _axis_region != null and not is_instance_valid(_axis_region):
		_axis_region = null

	# One pass: does the active region still hold the player, and does anything
	# inside the player's polygons want to claim the camera this frame?
	var claimant: CameraAxisRegion = null
	var active_holds := false
	for node in get_tree().get_nodes_in_group(CameraAxisRegion.GROUP):
		var region := node as CameraAxisRegion
		if not region.contains_player():
			continue
		if region == _axis_region:
			active_holds = true
		if region.accepts_movement(movement) and (claimant == null or region.claim_priority > claimant.claim_priority):
			claimant = region

	if claimant != null and claimant != _axis_region:
		_begin_axis_region(claimant)
	elif _axis_region != null and not active_holds:
		_end_axis_region()

	var result := cam_center
	if _axis_region != null:
		_axis_progress = minf(_axis_progress + _axis_rate * delta, 1.0)
		var target := _axis_region.get_center_point()
		var weight := smoothstep(0.0, 1.0, _axis_progress)
		for axis in 2:
			if _axis_locked & (1 << axis):
				result[axis] = lerpf(_axis_start[axis], target[axis], weight)
	for axis in 2:
		var bit := 1 << axis
		if not (_release_axes & bit):
			continue
		# Ease from where the axis was parked back onto normal following, which is
		# what cam_center already holds for that axis.
		_release_progress[axis] = minf(_release_progress[axis] + _release_rate[axis] * delta, 1.0)
		result[axis] = lerpf(_release_start[axis], cam_center[axis],
			smoothstep(0.0, 1.0, _release_progress[axis]))
		if _release_progress[axis] >= 1.0:
			_release_axes &= ~bit
			_release_ignore &= ~bit

	var exempt := _bounds_exempt_axes()
	_apply_camera_limits(bounds, exempt)
	return _clamp_view_to_rect(result, _half_view(), bounds, exempt)

## Takes camera control for [param region] with its axes already sitting on their
## centre, and moves the camera there immediately.
##
## Called by a region that finds the player inside it as its room resolves, which
## happens before the first frame in that room is drawn. There is no previous shot
## to ease out of in that situation, so easing would just look like the camera
## drifting into place after the room appears.
func snap_to_camera_axis_region(region: CameraAxisRegion) -> void:
	if not is_instance_valid(_camera):
		return
	_begin_axis_region(region)
	# Nothing to travel: the shot starts at its destination.
	_axis_progress = 1.0
	_release_axes = 0
	_release_ignore = 0

	var pos := _camera_pos
	var target := region.get_center_point()
	for axis in 2:
		if _axis_locked & (1 << axis):
			pos[axis] = target[axis]
	# The hard bounds have to win here too, and the room may not have been measured
	# yet this frame, so take them fresh. Arriving somewhere is a placement rather
	# than a move, so they settle where they are instead of sliding in from whatever
	# shape the last room left behind.
	var bounds := _camera_bounds()
	if not _bounds_roomless:
		_settle_camera_bounds(bounds)
	var exempt := _bounds_exempt_axes()
	_apply_camera_limits(bounds, exempt)
	_place_camera(_clamp_view_to_rect(pos, _half_view(), bounds, exempt), bounds, exempt)

## Hands the camera to [param region], measuring its slide from where the camera
## actually is right now.
func _begin_axis_region(region: CameraAxisRegion) -> void:
	var previous := _axis_region
	var previous_axes := _axis_locked if previous != null else 0
	_axis_region = region
	_axis_locked = region.get_locked_axes()
	_axis_start = _camera_pos
	_axis_progress = 0.0
	_axis_rate = region.centering_rate

	# Axes the outgoing region drove and this one does not (rounding the corner of
	# an L-shaped shaft, or leaving a point region for a line one) ease back into
	# normal following.
	var freed := previous_axes & ~_axis_locked
	if freed != 0:
		_release_freed_axes(freed, previous)
	# We are driving these again, so an in-flight hand-back of them is moot.
	_release_axes &= ~_axis_locked
	_release_ignore &= ~_axis_locked

## Drops camera control and eases the locked axes back into normal following.
func _end_axis_region() -> void:
	var region := _axis_region
	_axis_region = null
	_release_freed_axes(_axis_locked, region)

func _release_freed_axes(axes: int, region: CameraAxisRegion) -> void:
	var rate := region.get_release_rate()
	var ignores := region.ignore_hard_boundaries
	for axis in 2:
		var bit := 1 << axis
		if not (axes & bit):
			continue
		_release_axes |= bit
		_release_start[axis] = _camera_pos[axis]
		_release_progress[axis] = 0.0
		_release_rate[axis] = rate
		# Keep the exemption for the whole hand-back, so an axis parked outside the
		# bounds eases back inside instead of snapping to them on release.
		if ignores:
			_release_ignore |= bit
		else:
			_release_ignore &= ~bit

## The axes currently allowed out of the hard bounds, as CameraAxisRegion.AXIS_*
## flags. Only regions with [member CameraAxisRegion.ignore_hard_boundaries] grant
## this, and only for the axes they drive.
func _bounds_exempt_axes() -> int:
	var exempt := 0
	if _axis_region != null and _axis_region.ignore_hard_boundaries:
		exempt |= _axis_locked
	return exempt | (_release_ignore & _release_axes)

## The centre the camera wants for a player at [param player_position], before the
## bounds, the boundaries or an axis region have had their say.
func _follow_centre(player_position: Vector2) -> Vector2:
	var centre := _camera_pos
	var diff := centre - player_position
	if absf(diff.x) > cameraDeadzone.x:
		centre.x = player_position.x + cameraDeadzone.x * signf(diff.x)
	if absf(diff.y) > cameraDeadzone.y:
		centre.y = player_position.y + cameraDeadzone.y * signf(diff.y)
	return centre

## How far the shot would actually travel if the player were at [param world_position]
## instead of where they are, per axis.
##
## Anything that leads the camera somewhere the player has not gone yet asks this
## rather than working from the distance the player is about to cover. A vault moves
## the player a tile across and a tile up; the camera follows only the part of that
## the room allows. Pressed against a wall it has nowhere to go sideways; in a room one
## screen wide it never moves sideways at all; a [CameraAxisRegion] holding an axis
## owns that axis outright and gives back nothing. Every one of those comes back as a
## zero on that axis, so "no movement", "horizontal only" and "vertical only" all fall
## out of the same question instead of having to be listed and kept in step.
##
## Leading by the raw distance and letting [method _place_camera] clamp it away is not
## the same thing. That looks identical only when the whole of the lead is allowed:
## when part of it is, the shot eases against a distance it cannot cover, so it travels
## at full speed and stops dead against the limit rather than settling into where it is
## really going.
func camera_lead_for(world_position: Vector2) -> Vector2:
	if not isInGame or _player == null or _camera == null:
		return Vector2.ZERO

	var bounds := _bounds_eased if _bounds_ready else _camera_bounds()
	var exempt := _bounds_exempt_axes()
	var half := _half_view()
	var here := _clamp_view_to_rect(_follow_centre(_player.position), half, bounds, exempt)
	var there := _clamp_view_to_rect(_follow_centre(world_position), half, bounds, exempt)
	var lead := there - here

	# An axis a region is driving is not ours to lead. The region decides where that
	# axis sits and eases it there itself, so a pan laid over the top is a fight the
	# region wins a moment later.
	if _axis_region != null:
		for axis in 2:
			if _axis_locked & (1 << axis):
				lead[axis] = 0.0
	return lead

## Puts the camera at [param center], with whatever [CameraEffects] is adding folded
## in and clamped by the same rules.
##
## This is the only place the camera's transform is written. Shake and pan used to go
## straight onto [member Camera2D.offset], which Godot adds after the limits have been
## applied -- so an effect near a room edge showed the outside of the room, and it was
## the one thing in the game that could break the bounds. Adding the effect to the
## centre and clamping the sum instead means a shake is simply worn down by whatever
## edge it is pushing against.
##
## A room no bigger than the screen pushes back from both sides, and that would wear a
## shake down to nothing. There the picture is shaken instead of the camera.
##
## [member Camera2D.offset] is held at zero for the same reason: it is a second way to
## move the shot that nothing here can see.
func _place_camera(center: Vector2, bounds: Rect2, exempt_axes: int) -> void:
	_camera_pos = center
	_camera.offset = Vector2.ZERO
	var half_view := _half_view()
	_camera.position = _clamp_view_to_rect(
		center + CameraEffects.get_effect_offset(), half_view, bounds, exempt_axes)

	var slide := CameraEffects.get_shake_offset()
	for axis in 2:
		var can_move := bounds.size[axis] > half_view[axis] * 2.0
		if can_move or exempt_axes & (1 << axis):
			slide[axis] = 0.0
	CameraEffects.slide_picture(slide)

## Mirrors [param bounds] onto the camera's own limits, which Godot applies to the
## view on top of anything we do. Axes we place ourselves keep their limits open,
## so the camera is never clamped twice by two different rules: the exempt ones,
## and any span too narrow to fit the view, which [method _clamp_view_to_rect]
## centres instead.
func _apply_camera_limits(bounds: Rect2, exempt_axes: int) -> void:
	var half_view := _half_view()
	for axis in 2:
		var lo := -CAMERA_LIMIT_OPEN
		var hi := CAMERA_LIMIT_OPEN
		if not (exempt_axes & (1 << axis)) and bounds.size[axis] >= half_view[axis] * 2.0:
			lo = int(floorf(bounds.position[axis]))
			hi = int(ceilf(bounds.end[axis]))
		if axis == 0:
			_camera.limit_left = lo
			_camera.limit_right = hi
		else:
			_camera.limit_top = lo
			_camera.limit_bottom = hi

## The player's travel this frame in global pixels/second. Teleports (room change,
## respawn) are reported as no movement so they cannot claim a region.
func _player_movement(player: Node2D, delta: float) -> Vector2:
	var pos := player.global_position
	var movement := Vector2.ZERO
	if _prev_player_valid and delta > 0.0:
		movement = (pos - _prev_player_pos) / delta
		if movement.length() > CAMERA_TELEPORT_SPEED:
			movement = Vector2.ZERO
	_prev_player_pos = pos
	_prev_player_valid = true
	return movement

## Forgets all camera region state, so the next frame starts from scratch. Used on
## room changes, where the old regions are freed and the player teleports.
func reset_camera_axis_state() -> void:
	_axis_region = null
	_release_axes = 0
	_release_ignore = 0
	_prev_player_valid = false
	# The next room's bounds are a different shape entirely, so they are taken as
	# read rather than eased across the seam.
	_bounds_ready = false
	# MetSys can report the room change after the new room's regions have already
	# resolved, so re-resolve rather than leaving the camera unclaimed until the
	# player next moves. Deferred, because on a transition the room this belongs
	# to is still being loaded.
	_resolve_camera_arrival.call_deferred()

## Gives the camera to whichever loaded region the player is already standing in,
## centred and without easing. A no-op when they are not in one.
func _resolve_camera_arrival() -> void:
	var best: CameraAxisRegion = null
	for node in get_tree().get_nodes_in_group(CameraAxisRegion.GROUP):
		var region := node as CameraAxisRegion
		if region.contains_player() and (best == null or region.claim_priority > best.claim_priority):
			best = region
	if best != null:
		snap_to_camera_axis_region(best)

## Cuts the camera straight onto the player with nothing in flight. Runs before
## [signal GlobalSignals.player_spawned], which is when a region the player spawned
## inside takes the camera over from here.
func _place_camera_on_spawn() -> void:
	reset_camera_axis_state()
	var bounds := _camera_bounds()
	if not _bounds_roomless:
		_settle_camera_bounds(bounds)
	_apply_camera_limits(bounds, 0)
	_place_camera(_clamp_view_to_rect(_player.position, _half_view(), bounds), bounds, 0)

## Half the camera's view, in world pixels.
func _half_view() -> Vector2:
	return _camera.get_viewport_rect().size * 0.5 / _camera.zoom

## Clamps a camera centre so its view rectangle stays within [param rect]. Axes in
## [param exempt_axes] are left alone. If the rect is smaller than the view on an
## axis, the view is centred there.
func _clamp_view_to_rect(center: Vector2, half_view: Vector2, rect: Rect2, exempt_axes := 0) -> Vector2:
	var result := center
	var lo := rect.position + half_view
	var hi := rect.end - half_view
	for axis in 2:
		if exempt_axes & (1 << axis):
			continue
		if lo[axis] <= hi[axis]:
			result[axis] = clampf(center[axis], lo[axis], hi[axis])
		else:
			result[axis] = (rect.position[axis] + rect.end[axis]) * 0.5
	return result
#endregion

func _on_player_death(_anim_duration: float) -> void:
	await get_tree().create_timer(death_respawn_delay).timeout
	_hud.show_menu(GameHUD.MenuType.GameOver)
	

func end_game():
	PlayerManager.player.process_mode = Node.PROCESS_MODE_DISABLED
	_hud.show_menu(GameHUD.MenuType.GameComplete)
