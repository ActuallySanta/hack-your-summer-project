@tool
class_name Pickup extends Area2D

enum PickupType { Type, HealthRune, PlasmaGun, Jetpack, Fuse, StunGun, AllenWrench, Wrench }

@export var type : PickupType
## Drawn at 3x and centered on the pickup. Anything over 16x16 is shrunk, so it is never bigger than 48x48
@export var image : CompressedTexture2D:
	set(val):
		image = val
		_update_children()

## Leave blank for no custom id
@export var custom_id : StringName = ""

@export_enum("None", "Uncollected", "Collected", "Alarm", "Save", "Map", "Boss")
var map_icon: int = SaveManager.MapIcon.Uncollected

@export_group("Item Screen")
## The name the item screen shows when this is collected. Leave blank to not show the screen
@export var display_name : StringName = ""
## The log book entry this adds, which Attack opens from the item screen. It has to be one of the
## names in the Tool Map of log_book_manager.tscn. Leave blank for no entry
@export var log_entry : StringName = ""

@export_group("Collision")
## Leave empty to keep the shape already on the collider
@export var collision_shape : Shape2D:
	set(val):
		collision_shape = val
		_update_children()

# All pickups float the way this node is set up in pickup.tscn. Its size is set in _update_children
@onready var sprite : Sprite2D = $Sprite2D
@onready var collider : CollisionShape2D = $CollisionShape2D

func _ready() -> void:
	_update_children()
	if Engine.is_editor_hint(): return
	if custom_id != "": set_meta(&"object_id", custom_id)
	else: remove_meta(&"object_id") # A blank id saved in a scene would be shared by every pickup with one
	SaveManager.register_item(self, queue_free, map_icon)
	if SaveManager.is_item_collected(self): return

	body_entered.connect( _on_body_entered )
	if get_child_count() > 2: _move_children()

	_ready_after_setup()

func _update_children() -> void:
	if not is_inside_tree(): return
	$Sprite2D.texture = image
	if image: $Sprite2D.scale = Vector2.ONE * 48.0 / max(16, image.get_width(), image.get_height())
	if collision_shape: $CollisionShape2D.shape = collision_shape

# Get all children who are not the collider or the sprite and move them to sprite
func _move_children() -> void:
	var children : Array[Node] = get_children().filter( func(node): return not (node == sprite || node == collider) )
	for child in children:
		var control := child as Control
		if not control:
			child.reparent( sprite )
			continue

		# A Control (like a glow) only keeps its position, so take the sprite's scale back off
		var place := control.global_position
		control.reparent( sprite )
		control.scale /= sprite.scale
		control.global_position = place

func _on_body_entered(body: Node2D) -> void:
	var player := body as Player
	if not player: return

	var valid_pickup := player.collect( self )
	if not valid_pickup: return

	_on_collect()
	SaveManager.save_item(self)
	if log_entry != "": LogBookManager.collect_item_log( log_entry )
	if display_name != "": ItemAcquiredManager.display( display_name, log_entry )
	queue_free()

func _ready_after_setup() -> void: pass
func _on_collect() -> void: pass
