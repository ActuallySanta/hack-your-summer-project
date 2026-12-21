extends DoorTrigger

const COLLIDER_HEIGHT : Array[ float ] = [ 120.0, 96.0, 72.0]

@export var button_name: String
@export_enum("Five", "Four", "Three") var mode : int

@export var five_size : BigAssDoorButtonGuideTool
@export var four_size : BigAssDoorButtonGuideTool
@export var three_size : BigAssDoorButtonGuideTool

@onready var collider := $Hurtbox/CollisionShape2D
@onready var hurtbox : Hurtbox = $Hurtbox

var active : BigAssDoorButtonGuideTool
var has_been_collected := false

func _ready() -> void:
	hurtbox.hit.connect( _die )
	collider.position.y = COLLIDER_HEIGHT[ mode ]
	
	match mode:
		0: active = five_size
		1: active = four_size
		2: active = three_size
	
	active.enable()
	
	SaveManager.register_item( self, func(): return, SaveManager.MapIcon.None )
	has_been_collected = SaveManager.is_item_collected( self )

func _die(_hurtBox: Hurtbox, _hit_info: HitInfo, _source: Hitbox) -> void:
	print("Switching to: ", mode)
	active.toggle()
	collider.position.y += 10000

func _get_object_id() -> String:
	return button_name 
