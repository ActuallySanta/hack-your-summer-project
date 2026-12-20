@tool
class_name Pickup extends Area2D

enum PickupType { Type, HealthRune, PlasmaGun, Jetpack, Fuse, StunGun, AllenWrench, Wrench }

@export var type : PickupType
@export var image : CompressedTexture2D:
	set(val):
		image = val
		_update_children()

## Leave blank for no custom id
@export var custom_id : StringName = ""

@export_enum("None", "Uncollected", "Collected", "Alarm", "Save", "Map", "Boss")
var map_icon: int = SaveManager.MapIcon.Uncollected

# Everything below is handed to the sprite and the collider, so set it here and not on them
@export_group("Image", "image_")
@export var image_scale := Vector2(3, 3):
	set(val):
		image_scale = val
		_update_children()
@export var image_offset := Vector2.ZERO:
	set(val):
		image_offset = val
		_update_children()
@export_range(-360, 360, 0.1, "radians_as_degrees") var image_rotation := 0.0:
	set(val):
		image_rotation = val
		_update_children()

@export_group("Collision")
## Leave empty to keep the shape already on the collider
@export var collision_shape : Shape2D:
	set(val):
		collision_shape = val
		_update_children()

@export_group("Float")
@export var occilations_per_second := 1.0
@export var vertical_shift := 1.0

@onready var sprite : Sprite2D = $Sprite2D
@onready var collider : CollisionShape2D = $CollisionShape2D

# Children are readied before we are, and the occilator only reads its settings in its _ready
func _enter_tree() -> void:
	_update_children()
	if Engine.is_editor_hint(): return

	var occilator := $Sprite2D as PositionOccilator
	if not occilator: return
	occilator.occilations_per_second = occilations_per_second
	occilator.vertical_shift = vertical_shift

func _ready() -> void:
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
	$Sprite2D.scale = image_scale
	$Sprite2D.position = image_offset
	$Sprite2D.rotation = image_rotation
	if collision_shape: $CollisionShape2D.shape = collision_shape

# Get all children who are not the collider or the sprite and move them to sprite
func _move_children() -> void:
	var children : Array[Node] = get_children().filter( func(node): return not (node == sprite || node == collider) )
	for child in children:
		var control := child as Control
		if not control:
			child.reparent( sprite )
			continue

		# A Control (like a glow) only keeps its position, so take the sprite's scale and rotation back off
		var place := control.global_position
		control.reparent( sprite )
		control.scale /= sprite.scale
		control.rotation -= sprite.rotation
		control.global_position = place

func _on_body_entered(body: Node2D) -> void:
	var player := body as Player
	if not player: return

	var valid_pickup := player.collect( self )
	if not valid_pickup: return

	_on_collect()
	SaveManager.save_item(self)
	queue_free()

func _ready_after_setup() -> void: pass
func _on_collect() -> void: pass
