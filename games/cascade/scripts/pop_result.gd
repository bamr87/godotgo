class_name PopResult
extends RefCounted
## Everything one accepted pop did, link by link.
##
## A pop is a chain. The first link is the group that was taken; every special
## caught in it detonates as a link of its own, and anything a blast catches
## detonates after that. [Board] resolves the whole chain at once and hands back
## one of these, which is then read three ways: the session scores it, the view
## animates it link by link, and the hover preview shows it before it happens,
## because [method Board.preview] produces the same object from a copy of the
## board.
##
## Cells are recorded where they were [i]before[/i] the board settled, which is
## where the view still has them drawn. [member moves] says where the survivors
## went afterwards.

## The first link of a chain: a group of like tiles.
const LINK_GROUP := &"group"
## A bomb's blast: the three-by-three around it.
const LINK_BOMB := &"bomb"
## A line clearer's blast: its whole row and column.
const LINK_LINE := &"line"
## A prism's blast: every tile of one colour.
const LINK_PRISM := &"prism"

## The cell that was popped.
var cell := Vector2i(-1, -1)
## The chain, in the order it went off.
var links: Array[Link] = []
## Tiles in the group that started it, or 0 when a lone special was set off.
var group_size := 0
## Points the whole chain paid, multipliers included.
var score := 0
## Coloured tiles and specials removed, across every link.
var tiles := 0
## Stones broken, across every link.
var stones := 0
## Iced tiles freed, across every link. They are still on the board.
var cracked := 0
## Tiles removed per colour index.
var by_colour := PackedInt32Array()
## The special the group left behind as a cell value, or [constant Board.EMPTY].
var created := -1
## Where that special was put, before the board settled.
var created_cell := Vector2i(-1, -1)
## Every cell that changed place when the board settled, as from -> to.
var moves: Dictionary[Vector2i, Vector2i] = {}


## One step of a chain: what set it off, what it took and what it paid.
class Link:
	extends RefCounted
	## One of the LINK_ constants.
	var kind := &"group"
	## The cell the link started from: the popped cell or the special's cell.
	var origin := Vector2i(-1, -1)
	## The group's colour, or the colour a prism took. -1 when it has none.
	var colour := -1
	## Tiles and specials this link removed, in the order they went.
	var cells: Array[Vector2i] = []
	## What was in each of [member cells], as board cell values.
	var values := PackedInt32Array()
	## Stones this link broke.
	var stones: Array[Vector2i] = []
	## Iced tiles this link freed.
	var cracked: Array[Vector2i] = []
	## Position in the chain, counted from 1. It is also what the link's points
	## were multiplied by.
	var multiplier := 1
	## What the link paid, multiplier included.
	var points := 0


func _init() -> void:
	by_colour.resize(Board.MAX_COLOURS)
	by_colour.fill(0)


## How many links went off. 1 is a plain pop.
func chain() -> int:
	return links.size()


## True when the group was big enough to leave a special behind.
func made_special() -> bool:
	return created != Board.EMPTY


## How many fewer things are on the board than before: tiles and stones gone,
## less the special that appeared. This is what a clear-the-board objective
## counts, so that a board reads as empty exactly when the count runs out.
func net_removed() -> int:
	return tiles + stones - (1 if made_special() else 0)


## Every cell a link took something from, stones included, without repeats.
func cleared_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for link: Link in links:
		cells.append_array(link.cells)
		cells.append_array(link.stones)
	return cells


## The cells taken by every link after the first: what the chain reaction adds
## to the group. The view tints these differently in the hover preview.
func blast_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for i in links.size():
		if i == 0 and links[i].kind == LINK_GROUP:
			continue
		cells.append_array(links[i].cells)
		cells.append_array(links[i].stones)
	return cells
