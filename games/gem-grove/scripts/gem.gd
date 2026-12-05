class_name Gem
extends Node2D
## A collectible gem: collected when the player comes within [constant REACH].

## Distance in pixels at which the player picks the gem up.
const REACH := 12.0


## True when [param point] is close enough to collect this gem.
func reached_by(point: Vector2) -> bool:
	return position.distance_to(point) <= REACH
