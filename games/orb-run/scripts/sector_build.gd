class_name SectorBuild
extends RefCounted
## What [SectorBuilder] made, as typed lists the sector scene can wire up
## without searching the tree by name.

## The sector these nodes were built from.
var def: SectorDef
## Where the player starts, lifted clear of the floor.
var spawn_position := Vector3.ZERO
## Y rotation the player starts with, in radians.
var spawn_yaw := 0.0
## One static body per merged rectangle of ground.
var slabs: Array[StaticBody3D] = []
var orbs: Array[Orb] = []
var gate: ExitPortal
var checkpoints: Array[Checkpoint] = []
var pads: Array[JumpPad] = []
var strips: Array[BoostStrip] = []
var movers: Array[Mover] = []
var spinners: Array[SpinnerLaser] = []
var panels: Array[ShockPanel] = []
var turrets: Array[Turret] = []
