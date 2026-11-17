class_name Pickup
extends LeapTrigger
## Something the hero collects by touching it: a coin, a big gem, a key or a
## heart. One class, because the four differ only in their picture and in what
## the session does with them.
##
## Pays out once, pops, then removes itself. Physics: layer 3 (pickups),
## mask 2 (player).

enum Kind { COIN, GEM, KEY, HEART }

const TEXTURES: Dictionary[Kind, Texture2D] = {
	Kind.COIN: preload("res://assets/textures/coin.png"),
	Kind.GEM: preload("res://assets/textures/gem.png"),
	Kind.KEY: preload("res://assets/textures/key.png"),
	Kind.HEART: preload("res://assets/textures/heart.png"),
}
## Colour of the burst each kind leaves, also used for its score popup.
const COLORS: Dictionary[Kind, Color] = {
	Kind.COIN: Color(1.0, 0.85, 0.3),
	Kind.GEM: Color(1.0, 0.5, 0.82),
	Kind.KEY: Color(1.0, 0.86, 0.4),
	Kind.HEART: Color(1.0, 0.4, 0.45),
}
## Frames in the coin's spin.
const COIN_FRAMES := 4

## Seconds the pop animation runs before the pickup frees itself.
@export_range(0.05, 1.0, 0.05) var pop_time := 0.25

## What this pickup is.
var kind := Kind.COIN
## Which of the level's big gems this is, in reading order. Unused otherwise.
var index := 0

var _sprite: Sprite2D
var _shape: CollisionShape2D
var _age := 0.0


func _init(pickup_kind: Kind = Kind.COIN, gem_index: int = 0) -> void:
	kind = pickup_kind
	index = gem_index
	_watch_player(LAYER_PICKUPS)
	_shape = _add_box(Vector2(20.0, 20.0) if kind == Kind.COIN else Vector2(24.0, 24.0))
	_sprite = _add_sprite(TEXTURES[kind], COIN_FRAMES if kind == Kind.COIN else 1)


func _process(delta: float) -> void:
	if _fired:
		return
	_age += delta
	if kind == Kind.COIN:
		_sprite.frame = int(_age * 8.0) % COIN_FRAMES
	else:
		_sprite.position.y = sin(_age * 3.0) * 3.0


## The colour this pickup bursts into.
func color() -> Color:
	return COLORS[kind]


func _on_fired() -> void:
	_shape.set_deferred(&"disabled", true)
	if not is_inside_tree():
		queue_free()
		return
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_sprite, ^"position:y", _sprite.position.y - 24.0, pop_time)
	tween.tween_property(_sprite, ^"modulate:a", 0.0, pop_time)
	tween.chain().tween_callback(queue_free)
