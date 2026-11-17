class_name Hazard
extends LeapTrigger
## Spikes, on a floor or hanging from a ceiling. Unlike a coin this re-arms,
## because the hero respawns and can walk back into the same spike.
##
## The box that hurts is smaller than the picture: a tooth that grazes the
## hero's heel should not cost a heart. Physics: layer 5 (hazards), mask 2
## (player).

const TEXTURE := preload("res://assets/textures/spikes.png")
## The box that hurts, inside a 32-pixel cell.
const HIT_SIZE := Vector2(22.0, 14.0)

## True for spikes that hang from a ceiling and point down.
var pointing_down := false


func _init(points_down: bool = false) -> void:
	pointing_down = points_down
	one_shot = false
	_watch_player(LAYER_HAZARDS)
	var toward_base := -1.0 if pointing_down else 1.0
	_add_box(HIT_SIZE, Vector2(0.0, toward_base * (16.0 - HIT_SIZE.y * 0.5)))
	_add_sprite(TEXTURE).flip_v = pointing_down
