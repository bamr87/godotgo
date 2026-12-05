extends Session
## Leap's session, registered in project.godot as the autoload [code]Game[/code].
##
## A level is one round. Coins are the objective counter but never gate the
## flag: reaching it wins whatever the tally, which is the deliberate contrast
## with Orb Run's gated exit. Hearts are the failure budget, and there is no
## countdown: [member Session.elapsed] counts up and is turned into a medal
## when the flag is reached.
##
## Nothing here knows about a node. A level reports what happened (a coin was
## touched, the hero was hit) and this decides what it means, so every rule can
## be asserted without a scene.

## Emitted after every change to the heart count, and once by [method start].
signal hearts_changed(hearts: int, cap: int)
## Emitted when a big gem is collected, with every gem index found so far.
signal gems_changed(found: Array[int], total: int)
## Emitted when a key is picked up or spent.
signal keys_changed(keys: int)
## Emitted when a new checkpoint becomes the respawn point.
signal checkpoint_changed(index: int)
## Emitted by [method take_hit] with the hearts that remain.
signal hero_hit(hearts_left: int)

## Hearts a level starts with.
const START_HEARTS := 3
## Most hearts that can be held. A heart found at the cap pays score instead.
const HEART_CAP := 5
const POINTS_PER_COIN := 50
const POINTS_PER_GEM := 500
const POINTS_PER_STOMP := 100
## Score for a heart picked up while already at [constant HEART_CAP].
const POINTS_PER_SPARE_HEART := 200
## Bonus for finishing with every coin collected.
const ALL_COINS_BONUS := 250
## Bonus per heart still held at the flag.
const POINTS_PER_HEART_LEFT := 100
const MEDAL_NONE := ""
const MEDAL_BRONZE := "bronze"
const MEDAL_SILVER := "silver"
const MEDAL_GOLD := "gold"
## Medals from worst to best; [method medal_rank] is an index into this.
const MEDALS: Array[String] = [MEDAL_NONE, MEDAL_BRONZE, MEDAL_SILVER, MEDAL_GOLD]

## Identifier of the level being played, as listed in [LevelCatalog].
var level_id := ""
## Hearts remaining. Zero ends the round with [constant Session.REASON_DEATH].
var hearts := START_HEARTS
## Hits taken this round, whether or not they ended it.
var deaths := 0
## Keys held and not yet spent on a door.
var keys := 0
## Indices of the big gems collected this round, in the order they were found.
var gems_found: Array[int] = []
## Big gems the level holds.
var gem_total := 0
## Index of the checkpoint the hero respawns at, or -1 for the level's start.
var checkpoint := -1
## Seconds at or under which the level earns gold.
var gold_time := 0.0
## Seconds at or under which the level earns silver.
var silver_time := 0.0


## Begins a round. [param goal_value] is the number of coins in the level. The
## per-round counters are cleared here as well as in [method reset], so a
## restart that skips the reset still starts clean.
func start(goal_value: int = 0, limit: float = 0.0) -> void:
	_clear_round()
	super(goal_value, limit)
	hearts_changed.emit(hearts, HEART_CAP)
	gems_changed.emit(gems_found, gem_total)
	keys_changed.emit(keys)


## Clears Leap's counters and the level description alongside the framework's.
func reset() -> void:
	_clear_round()
	level_id = ""
	gem_total = 0
	gold_time = 0.0
	silver_time = 0.0
	super()


## Describes the level about to be played and starts its round. There is never
## a countdown: the clock only counts up.
func begin_level(id: String, coins: int, gems: int, gold: float, silver: float) -> void:
	level_id = id
	gem_total = gems
	gold_time = gold
	silver_time = silver
	start(coins, 0.0)


## Banks one coin. Returns false when no round is running.
func collect_coin() -> bool:
	if not advance():
		return false
	add_score(POINTS_PER_COIN)
	return true


## Banks big gem number [param index]. Returns false when no round is running
## or that gem was already taken.
func collect_gem(index: int) -> bool:
	if not is_playing() or gems_found.has(index):
		return false
	gems_found.append(index)
	add_score(POINTS_PER_GEM)
	gems_changed.emit(gems_found, gem_total)
	return true


## Picks up a key. Returns false when no round is running.
func collect_key() -> bool:
	if not is_playing():
		return false
	keys += 1
	keys_changed.emit(keys)
	return true


## Spends a key on a door. Returns false, and spends nothing, without one.
func use_key() -> bool:
	if not is_playing() or keys <= 0:
		return false
	keys -= 1
	keys_changed.emit(keys)
	return true


## Picks up a heart: one more to spend, or score when already at the cap.
func collect_heart() -> bool:
	if not is_playing():
		return false
	if hearts >= HEART_CAP:
		add_score(POINTS_PER_SPARE_HEART)
		return true
	hearts += 1
	hearts_changed.emit(hearts, HEART_CAP)
	return true


## Makes checkpoint [param index] the respawn point. Returns true when that is
## a change, so touching the same flag twice announces itself once.
func reach_checkpoint(index: int) -> bool:
	if not is_playing() or index == checkpoint:
		return false
	checkpoint = index
	checkpoint_changed.emit(checkpoint)
	return true


## Banks a stomped enemy.
func stomp() -> bool:
	return add_score(POINTS_PER_STOMP)


## Spends a heart on a hit or a pit. Returns true while the hero has one left
## to respawn with, false once the round has been lost.
func take_hit() -> bool:
	if not is_playing():
		return false
	deaths += 1
	hearts = maxi(hearts - 1, 0)
	hearts_changed.emit(hearts, HEART_CAP)
	hero_hit.emit(hearts)
	if hearts == 0:
		lose(REASON_DEATH)
		return false
	return true


## Ends the round as a win, adding the completion bonuses first. Coins are not
## required: a flag reached with none collected still wins.
func reach_goal() -> bool:
	if not is_playing():
		return false
	if objective_complete():
		add_score(ALL_COINS_BONUS)
	add_score(hearts * POINTS_PER_HEART_LEFT)
	return win()


## The medal the clock is currently worth.
func medal() -> String:
	return medal_for(elapsed, gold_time, silver_time)


## The medal for finishing in [param seconds]: gold at or under [param gold],
## silver at or under [param silver], bronze for finishing at all.
static func medal_for(seconds: float, gold: float, silver: float) -> String:
	if seconds <= gold:
		return MEDAL_GOLD
	if seconds <= silver:
		return MEDAL_SILVER
	return MEDAL_BRONZE


## A medal's position in [constant MEDALS]: 0 for none, 3 for gold. An
## unrecognised name ranks as none.
static func medal_rank(medal_name: String) -> int:
	return maxi(MEDALS.find(medal_name), 0)


## The framework's round summary plus what Leap's records need.
func summary() -> Dictionary:
	var result := super()
	result["level"] = level_id
	result["medal"] = medal()
	result["gems"] = gems_found.duplicate()
	result["deaths"] = deaths
	result["hearts"] = hearts
	return result


## Leap's own counters, merged into the driver's [code]state[/code] line.
func debug_state() -> Dictionary:
	return {
		"level": level_id,
		"hearts": hearts,
		"deaths": deaths,
		"keys": keys,
		"gems": gems_found.size(),
		"checkpoint": checkpoint,
	}


func _clear_round() -> void:
	hearts = START_HEARTS
	deaths = 0
	keys = 0
	gems_found = []
	checkpoint = -1
