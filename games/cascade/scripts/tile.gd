class_name Tile
extends Sprite2D
## One tile on the board: a sprite that knows what it is showing and how to
## arrive, be picked out and bow out.
##
## Tiles are handed out by an [ObjectPool], so the same node is a red disc on one
## board and a stone on the next. Everything that makes an instance specific is
## therefore set in [method apply] and undone in [method pool_released]; nothing
## may be assumed to survive a trip through the pool.
##
## The fade and the highlight are kept apart on purpose: the highlight owns the
## colour channels of [member CanvasItem.modulate] and the pop owns the alpha, so
## a tile can be lit and leaving at the same time without either one erasing the
## other.

## How a tile is picked out.
enum Mark {
	## Not picked out.
	NONE,
	## Part of the group the cursor is on: brighter than its neighbours.
	GROUP,
	## Caught by the chain that group would set off: tinted warm.
	BLAST,
	## Part of the hint: pulses.
	HINT,
}

## What a tile in the hovered group is multiplied by. Above one, so the group
## under the pointer is brighter than its neighbours rather than the neighbours
## being dimmer; the board should not change mood as the mouse moves.
const GROUP_TINT := Color(1.38, 1.38, 1.38, 1.0)
## What a tile the chain would take is multiplied by.
const BLAST_TINT := Color(1.5, 1.05, 0.8, 1.0)
## The brightest a hinted tile gets at the top of its pulse.
const HINT_TINT := Color(1.6, 1.6, 1.6, 1.0)

## The cell value this tile is showing, or [constant Board.EMPTY] while it is in
## the pool.
var value := Board.EMPTY
## How the tile is currently picked out.
var mark := Mark.NONE
## The scale that makes the texture fill its cell. The animations work in
## multiples of this, so cell size and animation never fight over [member scale].
var base_scale := Vector2.ONE


## Dresses a pooled tile as [param cell_value], sized so its texture covers
## [param pixels] across.
func apply(cell_value: int, pixels: float) -> void:
	value = cell_value
	texture = TileArt.texture_for(cell_value)
	base_scale = Vector2.ONE
	if texture != null and texture.get_width() > 0:
		base_scale = Vector2.ONE * (pixels / float(texture.get_width()))
	scale = base_scale


## Plays the pop, with [param progress] running 0 (untouched) to 1 (gone). The
## tile swells a little, then shrinks towards its own centre and fades; the pool
## takes it back once the view has run this out.
func set_pop_progress(progress: float) -> void:
	var t := clampf(progress, 0.0, 1.0)
	var swell := 1.0 + 0.25 * sin(t * PI)
	scale = base_scale * swell * (1.0 - t * t)
	modulate.a = 1.0 - t * t


## Plays the arrival of a tile that was not there a moment ago: a special a big
## group left behind. [param progress] runs 0 (nothing) to 1 (in place), and it
## overshoots on the way so the tile lands with a pop.
func set_spawn_progress(progress: float) -> void:
	var t := clampf(progress, 0.0, 1.0)
	var overshoot := 1.0 + 0.45 * sin(t * PI) * (1.0 - t * 0.5)
	scale = base_scale * t * overshoot if t < 1.0 else base_scale


## Picks the tile out, or stops picking it out.
func set_mark(new_mark: Mark) -> void:
	mark = new_mark
	var tint := Color.WHITE
	match new_mark:
		Mark.GROUP:
			tint = GROUP_TINT
		Mark.BLAST:
			tint = BLAST_TINT
		Mark.HINT:
			tint = HINT_TINT
	modulate = Color(tint.r, tint.g, tint.b, modulate.a)


## Moves a hinted tile through its pulse. [param phase] is in radians. Tiles
## that are not hinted ignore it.
func pulse(phase: float) -> void:
	if mark != Mark.HINT:
		return
	var lift := 0.5 + 0.5 * sin(phase)
	var tint := Color.WHITE.lerp(HINT_TINT, lift)
	modulate = Color(tint.r, tint.g, tint.b, modulate.a)
	scale = base_scale * (1.0 + 0.06 * lift)


## Called by [ObjectPool] as the tile is handed out.
func pool_acquired() -> void:
	visible = true
	modulate = Color.WHITE
	mark = Mark.NONE
	base_scale = Vector2.ONE
	scale = Vector2.ONE


## Called by [ObjectPool] as the tile is taken back. A released tile keeps no
## trace of the board it came from: it is about to be dressed as something else.
func pool_released() -> void:
	visible = false
	value = Board.EMPTY
	mark = Mark.NONE
	texture = null
	modulate = Color.WHITE
	scale = Vector2.ONE
