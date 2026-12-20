@tool
class_name Pickup extends Area2D

enum PickupType { Type, HealthRune, PlasmaGun, Jetpack, Fuse, StunGun, AllenWrench, Wrench }

@export var type : PickupType
@export var image : CompressedTexture2D:
	set(val):
		image = val
		if is_instance_valid(sprite): sprite.texture = image
		queue_redraw()

## Leave blank for no custom id
@export var custom_id : StringName = ""

@export_enum("None", "Uncollected", "Collected", "Alarm", "Save", "Map", "Boss")
var map_icon: int = SaveManager.MapIcon.Uncollected

@onready var sprite : Sprite2D = $Sprite2D
@onready var collider : CollisionShape2D = $CollisionShape2D

func _ready() -> void:
	if Engine.is_editor_hint(): return
	if custom_id == "": set_meta(&"object_id", custom_id)
	SaveManager.register_item(self, queue_free, map_icon)
	if SaveManager.is_item_collected(self): return
	
	sprite.texture = image
	body_entered.connect( _on_body_entered )
	if get_child_count() > 2: _move_children()
	
	_ready_after_setup()

# Get all children who are not the collider or the sprite and move them to sprite
func _move_children() -> void:
	var children : Array[Node] = get_children().filter( func(node): return not (node == sprite || node == collider) )
	for child in children:
		child.reparent( sprite )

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
