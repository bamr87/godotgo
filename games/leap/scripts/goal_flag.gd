class_name GoalFlag
extends LeapTrigger
## The level exit. Always reachable in the sense that matters: coins are a
## bonus, never a gate, which is what makes Leap's round shape different from
## Orb Run's. Physics: layer 4 (triggers), mask 2 (player).

const TEXTURE := preload("res://assets/textures/goal.png")

var _sprite: Sprite2D
var _age := 0.0


func _init() -> void:
	_watch_player(LAYER_TRIGGERS)
	_add_box(Vector2(26.0, 44.0), Vector2(0.0, -6.0))
	_sprite = _add_sprite(TEXTURE)
	_sprite.position = Vector2(0.0, -8.0)


func _process(delta: float) -> void:
	_age += delta
	_sprite.skew = sin(_age * 3.0) * 0.06


func _on_fired() -> void:
	Fx.punch(_sprite, 1.5, 0.3)
