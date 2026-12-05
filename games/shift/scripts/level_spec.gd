class_name LevelSpec
extends RefCounted
## One level as it is written in its file: a board plus the three facts the
## campaign needs about it.
##
## A plain holder. [LevelBuilder] fills one in from text; nothing here knows
## how to parse or play.

## The level's name, shown in the HUD and on the level select.
var title := ""
## Fewest moves the level can be solved in. Stars are counted against it.
var par := 0
## One solution, as [constant Puzzle.DIRECTION_LETTERS]. The tests replay it,
## which is what proves the shipped level can be finished.
var solution := ""
## The board, sealed and ready to play.
var puzzle: Puzzle
