class_name Slime
extends CharacterBody2D
## A slime that wanders in a straight line and bounces off whatever it hits.

## Wandering speed in world pixels per second.
@export_range(0.0, 200.0, 1.0) var speed := 28.0

var direction := Vector2.RIGHT


func _physics_process(delta: float) -> void:
	if not Game.is_playing():
		return
	var hit := move_and_collide(direction * speed * delta)
	if hit:
		direction = direction.bounce(hit.get_normal()).normalized()
