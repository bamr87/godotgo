class_name Campaign
extends RefCounted
## The shipped levels as a campaign: which file is which level, which wing it
## belongs to, how many stars a solve earns and what is unlocked.
##
## All static and all arithmetic over level numbers (1-based), so the level
## select, the HUD and the tests ask one place. Adding a level is adding a file
## and, when a wing fills up, a row in [constant WINGS].

## Where the level files live.
const LEVEL_DIR := "res://levels"
## Levels in every wing. The level select draws one row per wing.
const LEVELS_PER_WING := 4
## The wings in play order. Each one teaches the mechanic it is named for and
## the last mixes them.
const WINGS: Array[Dictionary] = [
	{"name": "Loading Dock", "teaches": "Push every crate onto a mark."},
	{"name": "Cold Store", "teaches": "On ice, nothing stops until something stops it."},
	{"name": "The Pits", "teaches": "A crate in a pit is a bridge, and one crate fewer."},
	{"name": "Switchyard", "teaches": "A gate is open while its plate is held down."},
	{"name": "Relay", "teaches": "Pads carry you across; arrows only let you one way."},
	{"name": "Sorting Hall", "teaches": "Marked crates belong on their own marks."},
]
## Unsolved levels a player may have behind them and still go on. Two means the
## first three levels are open from the start and nobody is stuck behind one
## puzzle they cannot see.
const SKIPS_ALLOWED := 2
## Stars for a solve: three at par, two within [method two_star_limit], one for
## finishing at all.
const MAX_STARS := 3

static var _titles: PackedStringArray = []


## How many levels ship with the game.
static func level_count() -> int:
	return WINGS.size() * LEVELS_PER_WING


## A level number forced into range, so a corrupt save or a stale export
## property can never ask for a level that is not there.
static func clamped(number: int) -> int:
	return clampi(number, 1, level_count())


## The save-file key and file stem for a level.
static func level_id(number: int) -> String:
	return "level_%02d" % clamped(number)


static func level_path(number: int) -> String:
	return "%s/%s.txt" % [LEVEL_DIR, level_id(number)]


## Reads a level fresh from its file. Every call returns a new board.
static func load_level(number: int) -> LevelSpec:
	return LevelBuilder.from_file(level_path(number))


## The level's title. Read from the files once and remembered.
static func title(number: int) -> String:
	if _titles.is_empty():
		for i in level_count():
			_titles.append(load_level(i + 1).title)
	return _titles[clamped(number) - 1]


## Which wing a level is in, counting from 0.
static func wing_of(number: int) -> int:
	@warning_ignore("integer_division")
	return (clamped(number) - 1) / LEVELS_PER_WING


static func wing_name(number: int) -> String:
	return str(WINGS[wing_of(number)]["name"])


## The one-line lesson of the level's wing.
static func wing_lesson(number: int) -> String:
	return str(WINGS[wing_of(number)]["teaches"])


## The most moves that still earn two stars: par plus a quarter, and never
## fewer than two moves of slack, so a short level is not all-or-nothing.
static func two_star_limit(par: int) -> int:
	return par + maxi(2, ceili(par * 0.25))


## Stars for solving a level in [param moves] against [param par]. 0 moves
## means "not solved" and earns nothing.
static func stars_for(moves: int, par: int) -> int:
	if moves <= 0:
		return 0
	if moves <= par:
		return MAX_STARS
	if moves <= two_star_limit(par):
		return 2
	return 1


## True when the player may open [param number]: no more than
## [constant SKIPS_ALLOWED] of the levels before it are still unsolved.
static func is_unlocked(number: int, store: ProgressStore) -> bool:
	var unsolved := 0
	for earlier in range(1, clamped(number)):
		if not store.is_completed(level_id(earlier)):
			unsolved += 1
	return unsolved <= SKIPS_ALLOWED


## The first level not yet solved, which is where a session picks up. With
## everything solved it is the last level.
static func next_unsolved(store: ProgressStore) -> int:
	for number in range(1, level_count() + 1):
		if not store.is_completed(level_id(number)):
			return number
	return level_count()


## Stars earned across the whole campaign.
static func total_stars(store: ProgressStore) -> int:
	var total := 0
	for number in range(1, level_count() + 1):
		total += store.stars(level_id(number))
	return total
