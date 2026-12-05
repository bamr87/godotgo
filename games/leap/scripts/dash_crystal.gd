class_name DashCrystal
extends LeapTrigger
## A floating crystal that gives a spent dash back in mid-air, then fades and
## regrows a few seconds later.
##
## It is the re-arming trigger with a cooldown. A hero whose dash is still
## ready passes through and leaves it alone, so a crystal is never wasted, and
## one who dashes while already inside it is refilled on the spot, which is why
## this polls for overlap rather than waiting for an entry. Physics: layer 4
## (triggers), mask 2 (player).

const TEXTURE := preload("res://assets/textures/crystal.png")

## Seconds a used crystal takes to come back.
@export_range(0.1, 20.0, 0.1) var respawn_time := 2.5

var _sprite: Sprite2D
var _cooldown := 0.0
var _age := 0.0


func _init() -> void:
	one_shot = false
	_watch_player(LAYER_TRIGGERS)
	# As big as it is drawn: a dash that visibly clips the crystal should count.
	_add_box(Vector2(40.0, 40.0))
	_sprite = _add_sprite(TEXTURE)


func _physics_process(delta: float) -> void:
	_age += delta
	_sprite.position.y = sin(_age * 2.4) * 3.0
	if _cooldown > 0.0:
		_cooldown = maxf(_cooldown - delta, 0.0)
		if _cooldown <= 0.0:
			_sprite.modulate.a = 1.0
		return
	for body in get_overlapping_bodies():
		if body is Hero and offer(body as Hero):
			return


## True while the crystal can be used.
func is_available() -> bool:
	return _cooldown <= 0.0


## Refills [param hero]'s dash if the crystal is ready and the dash is spent.
## Returns true when it was used.
func offer(hero: Hero) -> bool:
	if not is_available() or hero.dash_available:
		return false
	hero.refill_dash()
	_cooldown = respawn_time
	_sprite.modulate.a = 0.18
	fire()
	return true


## Skips the wait, as if [member respawn_time] had passed.
func regrow() -> void:
	_cooldown = 0.0
	_sprite.modulate.a = 1.0


func _on_body_entered(body: Node2D) -> void:
	if body is Hero:
		offer(body as Hero)
