class_name JumpPad
extends Area3D
## A pad that throws the player a set height into the air.
##
## The height is the designer's number; the launch speed is derived from the
## player's own gravity, so retuning how the player falls does not change how
## high a pad throws. A launch also hands back the mid-air jump and the dash,
## which is what makes a pad the start of a route and not just a lift.
##
## Physics: layer 4 (triggers), mask 2 (player).

## Emitted each time the pad throws the player.
signal launched(pad: JumpPad)

## Metres above the pad the player's feet will rise.
var launch_height := 5.0
## The shared pad material. Set by the builder before the pad enters the tree.
var material: Material


func _ready() -> void:
	Parts.watch_player(self, Parts.LAYER_TRIGGERS)
	add_child(Parts.cylinder_shape(0.8, 0.5, Vector3(0.0, 0.25, 0.0)))
	add_child(Parts.cylinder(0.85, 0.12, SectorLook.emissive(Color(0.1, 0.12, 0.14), 0.0)))
	var top := Parts.plate(Vector2(1.6, 1.6), material, Vector3(0.0, 0.075, 0.0))
	add_child(top)
	add_child(Parts.glow_light(SectorLook.COLOR_PAD, 1.2, 4.0, Vector3(0.0, 0.6, 0.0)))
	body_entered.connect(_on_body_entered)


## The upward speed this pad gives a body that falls at [param gravity] m/s^2.
func launch_speed(gravity: float) -> float:
	return sqrt(2.0 * gravity * maxf(launch_height, 0.0))


## Throws [param player] now, whether or not they are touching the pad.
func throw(player: Player) -> void:
	player.launch(launch_speed(player.gravity()))
	launched.emit(self)


func _on_body_entered(body: Node3D) -> void:
	if body is Player:
		throw(body as Player)
