class_name BoostStrip
extends Area3D
## A strip of floor that drives the player along its arrow.
##
## While the player stands in it their speed over the ground is held at
## [member boost_speed] in [member direction]; leaving it, the speed carries
## (see [method Player.apply_boost]), which is the point: a strip exists to be
## jumped off the end of.
##
## Physics: layer 4 (triggers), mask 2 (player).

## Emitted when the player first enters the strip.
signal boosted(strip: BoostStrip)

## Speed a strip sets, in m/s. [MoveEnvelope] reads this for the validator.
const DEFAULT_SPEED := 16.0

## World direction of the push. Flattened and normalised on use.
var direction := Vector3.FORWARD
## Speed over the ground the strip holds the player at, in m/s.
var boost_speed := DEFAULT_SPEED
## The shared strip material. Set by the builder before the strip enters the tree.
var material: Material

var _riders: Array[Player] = []


func _ready() -> void:
	Parts.watch_player(self, Parts.LAYER_TRIGGERS)
	var size := SectorDef.CELL * 0.92
	add_child(Parts.box_shape(Vector3(size, 0.6, size), Vector3(0.0, 0.3, 0.0)))
	var top := Parts.plate(Vector2(size, size), material, Vector3(0.0, 0.03, 0.0))
	add_child(top)
	# The strip's chevrons run towards the mesh's -Z, so face that along the push.
	var flat := Vector3(direction.x, 0.0, direction.z).normalized()
	if flat != Vector3.ZERO:
		top.rotation.y = atan2(-flat.x, -flat.z)
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _physics_process(_delta: float) -> void:
	for rider in _riders:
		if is_instance_valid(rider):
			rider.apply_boost(direction, boost_speed)


## Pushes [param player] now, whether or not they are touching the strip.
func push(player: Player) -> void:
	player.apply_boost(direction, boost_speed)
	boosted.emit(self)


func _on_body_entered(body: Node3D) -> void:
	if body is Player:
		_riders.append(body as Player)
		push(body as Player)


func _on_body_exited(body: Node3D) -> void:
	if body is Player:
		_riders.erase(body as Player)
