class_name Spring
extends LeapTrigger
## A spring pad: touching it throws the hero up at a fixed speed, higher than
## any jump, and hands the dash back.
##
## It re-arms, so the same pad can be ridden again and again, and it launches
## the hero itself rather than asking the level to: the launch is the spring's
## whole behaviour and belongs with its tunable. Physics: layer 4 (triggers),
## mask 2 (player).

const TEXTURE := preload("res://assets/textures/spring.png")
## Seconds the pad stays drawn extended after a launch.
const EXTENDED_TIME := 0.18

## Upward speed given to the hero, in pixels per second.
@export_range(100.0, 2000.0, 10.0) var launch_speed := 680.0

var _sprite: Sprite2D
var _extended := 0.0


func _init() -> void:
	one_shot = false
	_watch_player(LAYER_TRIGGERS)
	_add_box(Vector2(24.0, 12.0), Vector2(0.0, 10.0))
	_sprite = _add_sprite(TEXTURE, 2)


func _process(delta: float) -> void:
	if _extended <= 0.0:
		return
	_extended -= delta
	if _extended <= 0.0:
		_sprite.frame = 0


## Throws [param hero] upward and fires the trigger.
func launch(hero: Hero) -> void:
	hero.bounce(launch_speed)
	fire()


func _on_fired() -> void:
	_sprite.frame = 1
	_extended = EXTENDED_TIME


func _on_body_entered(body: Node2D) -> void:
	if body is Hero:
		launch(body as Hero)
