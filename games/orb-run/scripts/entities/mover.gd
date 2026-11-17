class_name Mover
extends AnimatableBody3D
## A platform that glides between two points and carries whoever stands on it.
##
## [member AnimatableBody3D.sync_to_physics] is what makes the player ride it
## rather than slide off, so the node is moved in [method _physics_process].
## Where it is at any moment is pure maths ([method position_at]), which lets a
## test assert the whole path without running a physics frame, and lets
## [SectorValidator] know how long a ride takes.
##
## Physics: layer 1 (world).

## Average speed along the run, in m/s.
const SPEED := 2.4
## A run is never quicker than this many seconds there and back, so a short hop
## is still slow enough to step onto.
const MIN_PERIOD := 4.0
## Size of the platform, in metres.
const SIZE := Vector3(1.9, 0.3, 1.9)

## Centre of the platform's top surface at one end of its run.
var from := Vector3.ZERO
## Centre of the platform's top surface at the other end.
var to := Vector3.ZERO
## Seconds into the cycle the platform starts at, to stagger several of them.
var phase := 0.0
## The shared machinery material. Set by the builder before the tree.
var material: Material

var _time := 0.0


func _ready() -> void:
	collision_layer = Parts.LAYER_WORLD
	collision_mask = 0
	_time = phase
	sync_to_physics = true
	add_child(Parts.box_shape(SIZE, Vector3(0.0, -SIZE.y * 0.5, 0.0)))
	add_child(Parts.box(SIZE, material, Vector3(0.0, -SIZE.y * 0.5, 0.0)))
	var trim := SectorLook.emissive(SectorLook.COLOR_BOOST, 2.2)
	add_child(Parts.box(Vector3(SIZE.x + 0.04, 0.06, SIZE.z + 0.04), trim, Vector3(0, -0.2, 0)))


func _physics_process(delta: float) -> void:
	_time += delta
	position = position_at(from, to, _time)


## A platform running between [param a] and [param b], already standing where
## its cycle starts.
##
## Use this rather than setting the fields on a node that is in the tree: once
## [member AnimatableBody3D.sync_to_physics] is on, the physics server owns the
## transform and a position written to the node only shows a frame later, so a
## platform placed after entering the tree spends its first frame at the origin
## and then crosses the sector in one step.
static func create(a: Vector3, b: Vector3, start_phase: float, look: Material) -> Mover:
	var mover := Mover.new()
	mover.from = a
	mover.to = b
	mover.phase = start_phase
	mover.material = look
	mover.position = position_at(a, b, start_phase)
	return mover


## Seconds for one full trip there and back between [param a] and [param b].
static func period_for(a: Vector3, b: Vector3) -> float:
	return maxf(MIN_PERIOD, 2.0 * a.distance_to(b) / SPEED)


## Where the platform's top centre is [param time] seconds into its cycle
## between [param a] and [param b]: eased at both ends, so it lingers where it
## is boarded.
static func position_at(a: Vector3, b: Vector3, time: float) -> Vector3:
	var along := 0.5 - 0.5 * cos(TAU * time / period_for(a, b))
	return a.lerp(b, along)


## Seconds the platform has been running, including its [member phase].
func time() -> float:
	return _time
