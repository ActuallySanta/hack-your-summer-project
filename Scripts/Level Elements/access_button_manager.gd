@tool
extends DoorTrigger

const COLLIDER_HEIGHT : Array[ float ] = [ 120.0, 96.0, 72.0]

@export var button_name: String
@export_enum("Five", "Four", "Three") var mode : int:
	set(val):
		mode = val
		if not Engine.is_editor_hint() or not is_instance_valid( collider ): return
		five_size._ready(); four_size._ready(); three_size._ready()
		get_size().enable()
		collider.position.y = COLLIDER_HEIGHT[ mode ]

@export var five_size : BigAssDoorButtonGuideTool
@export var four_size : BigAssDoorButtonGuideTool
@export var three_size : BigAssDoorButtonGuideTool

@onready var collider := $Hurtbox/CollisionShape2D
@onready var hurtbox : Hurtbox = $Hurtbox

var active : BigAssDoorButtonGuideTool
var is_dead : bool 

func _ready() -> void:
	if Engine.is_editor_hint(): 
		mode = mode
		return
	
	hurtbox.hit.connect( _die )
	collider.position.y = COLLIDER_HEIGHT[ mode ]
	active = get_size()
	active.enable()
	
	SaveManager.register_item( self, func(): return, SaveManager.MapIcon.None )
	if SaveManager.is_item_collected( self ): _die( null, null, null )

func get_size() -> BigAssDoorButtonGuideTool:
	match mode:
		0: return five_size
		1: return four_size
		2: return three_size
		_: return null

func _die(_hurtBox: Hurtbox, _hit_info: HitInfo, _source: Hitbox) -> void:
	if is_dead: return
	is_dead = true
	SaveManager.save_item( self, SaveManager.MapIcon.None )
	active.die()
	open_doors()
	collider.position.y += 10000

func _get_object_id() -> String:
	return button_name
