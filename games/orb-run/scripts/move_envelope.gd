class_name MoveEnvelope
extends RefCounted
## What the player can physically do, as numbers: how high a jump rises, how
## long it hangs, how far it carries.
##
## It is built from the [Player]'s own tunables rather than a second copy of
## them, so retuning the controller retunes what [SectorValidator] will accept:
## make the jump lower and a sector that depended on the old one stops
## validating, instead of quietly becoming impossible.
##
## Everything here is ballistics with no node, so it is exact and instant.

## Downward acceleration in m/s^2.
var gravity := 20.0
## Ground speed without sprinting, m/s.
var run_speed := 7.0
## Ground speed while sprinting, m/s.
var sprint_speed := 10.0
## Upward speed of a jump from the ground, m/s.
var jump_velocity := 8.0
## Upward speed of the second, mid-air jump, m/s.
var double_jump_velocity := 7.5
## Metres one dash covers.
var dash_distance := 2.8
## Speed a boost strip sets, m/s.
var boost_speed := 16.0


## Reads the envelope off a player. The node does not need to be in the tree.
static func from_player(player: Player) -> MoveEnvelope:
	var envelope := MoveEnvelope.new()
	envelope.gravity = player.gravity()
	envelope.run_speed = player.speed
	envelope.sprint_speed = player.speed * player.sprint_multiplier
	envelope.jump_velocity = player.jump_velocity
	envelope.double_jump_velocity = player.double_jump_velocity
	envelope.dash_distance = player.dash_speed * player.dash_time
	envelope.boost_speed = BoostStrip.DEFAULT_SPEED
	return envelope


## Height gained by leaving the ground at [param velocity].
func apex(velocity: float) -> float:
	return velocity * velocity / (2.0 * gravity)


## Height of a single jump.
func jump_apex() -> float:
	return apex(jump_velocity)


## Height of a jump followed by a second one at the top of the first.
func double_jump_apex() -> float:
	return jump_apex() + apex(double_jump_velocity)


## Upward speed that rises exactly [param height] metres: what a jump pad needs.
func launch_velocity(height: float) -> float:
	return sqrt(2.0 * gravity * maxf(height, 0.0))


## Seconds from leaving the ground at [param velocity] until coming back down
## through a point [param rise] metres above the start (negative for a drop).
## Returns -1.0 when the launch never gets that high.
func air_time(rise: float, velocity: float) -> float:
	var under := velocity * velocity - 2.0 * gravity * rise
	if under < 0.0:
		return -1.0
	return (velocity + sqrt(under)) / gravity


## The same for a launch at [param velocity] with a double jump taken at the
## top. Returns -1.0 when even both together do not reach [param rise].
func double_air_time(rise: float, velocity: float) -> float:
	var second := air_time(rise - apex(velocity), double_jump_velocity)
	if second < 0.0:
		return -1.0
	return velocity / gravity + second


## Horizontal metres covered at [param speed] by a jump that has to end
## [param rise] metres above where it began, or -1.0 when it cannot rise that
## far. [param double] spends the second jump, [param dash] adds one dash.
func reach(rise: float, speed: float, double: bool = false, dash: bool = false) -> float:
	var seconds := double_air_time(rise, jump_velocity) if double else air_time(rise, jump_velocity)
	if seconds < 0.0:
		return -1.0
	return seconds * speed + (dash_distance if dash else 0.0)
