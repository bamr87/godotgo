class_name Checkpoint
extends LeapTrigger
## A flag that becomes the respawn point when touched. One-shot: it raises once
## and stays raised. Physics: layer 4 (triggers), mask 2 (player).

const TEXTURE := preload("res://assets/textures/checkpoint.png")

## Position of this checkpoint among the level's, in reading order.
var index := 0

var _sprite: Sprite2D


func _init(checkpoint_index: int = 0) -> void:
	index = checkpoint_index
	_watch_player(LAYER_TRIGGERS)
	_add_box(Vector2(24.0, 44.0), Vector2(0.0, -6.0))
	_sprite = _add_sprite(TEXTURE, 2)
	# The flag is a cell and a half tall and stands on the floor of its cell.
	_sprite.position = Vector2(0.0, -8.0)


## True once the flag has been raised.
func is_raised() -> bool:
	return _fired


func _on_fired() -> void:
	_sprite.frame = 1
	Fx.punch(_sprite, 1.3, 0.25)
