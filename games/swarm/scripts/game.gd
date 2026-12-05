extends Session
## Swarm's session, registered in project.godot as the autoload [code]Game[/code].
##
## The round is a wave ladder: [member Session.progress] counts waves survived
## and [member Session.goal] is how many are needed, so the framework's
## objective machinery does the winning. The hull is the failure budget.
## Everything else a run accumulates lives here too, because every one of them
## is a rule and rules must be testable with no node in the tree:
##
## [br]- [b]the combo[/b]: kills in quick succession multiply the score;
## [br]- [b]experience[/b]: shards fill a bar, and a full bar is a level;
## [br]- [b]the build[/b]: a level pauses the round ([method Session.pause]) and
## offers three upgrade cards drawn from a seeded [Rng]; choosing one resumes
## it. The cards a seed deals are the same every run.
##
## A level is earned inside a physics step (a shard reaches the ship) but its
## cards are dealt by [method deal_pending] on the next [method tick], never on
## the spot. Pausing in the middle of a step would leave the rest of that step
## talking to a paused session: a kill landing a moment later would be refused,
## its wave would never count down to zero, and the round could not end.
##
## The arena feeds this from physics (a kill, a shard, a hit) and reacts to its
## signals. Nothing here knows what an enemy looks like.

## Emitted by [method start_wave] once the wave's enemies are on their way in.
signal wave_started(wave: int, enemy_count: int)
## Emitted by [method register_kill] when the last enemy of a wave dies.
## Fired after the win check, so listeners can ask [method Session.is_playing]
## to tell "next wave please" from "that was the final wave".
signal wave_cleared(wave: int)
## Emitted after every hull change, including the full hull handed out by
## [method start], so a HUD can render itself from one connection.
signal hull_changed(hull: int, max_hull: int)
## Emitted by [method register_kill].
signal kills_changed(kills: int)
## Emitted whenever the combo counter or its multiplier moves.
signal combo_changed(combo: int, multiplier: int)
## Emitted after every experience change and by [method start].
signal xp_changed(xp: int, needed: int, level: int)
## Emitted once for every level gained.
signal levelled_up(level: int)
## Emitted when a level-up has paused the round. [param choices] are the
## upgrade ids on the cards, in the order [method choose_upgrade] indexes them.
signal upgrades_offered(choices: Array[StringName])
## Emitted by [method choose_upgrade] after the upgrade has been applied.
signal upgrade_chosen(id: StringName)

## Score for clearing a wave, multiplied by the wave number: later waves are
## worth more, so surviving beats farming the easy ones.
const POINTS_PER_WAVE := 100
## Hull points a fresh ship has, before any plating.
const BASE_HULL := 4
## Seconds a combo survives without a kill.
const COMBO_WINDOW := 2.5
## Kills per extra point of score multiplier.
const COMBO_STEP := 5
## Ceiling on the score multiplier.
const MAX_MULTIPLIER := 8
## Cards dealt per level.
const CHOICES_PER_LEVEL := 3
## Experience needed to leave level 1.
const XP_BASE := 5
## Extra experience each further level costs.
const XP_STEP := 3
## Score paid instead of a card when a build has nothing left to offer.
const CONSOLATION_POINTS := 250
## Seed for the upgrade cards unless the arena supplies another.
const DEFAULT_UPGRADE_SEED := 20261116

## Waves begun so far. 1 while the first wave is being fought.
var wave := 0
## Enemies destroyed this round, across every wave.
var kills := 0
## Remaining hull points; 0 ends the round with [constant Session.REASON_DEATH].
var hull := BASE_HULL
## The most hull the ship can hold: [constant BASE_HULL] plus plating.
var max_hull := BASE_HULL
## Enemies of the current wave still alive. The wave clears when it hits zero.
var enemies_left := 0
## Kills in the current unbroken run.
var combo := 0
## The longest combo this round.
var best_combo := 0
## Seconds before the current combo lapses.
var combo_time_left := 0.0
## Experience towards the next level.
var xp := 0
## The ship's level. Starts at 1.
var level := 1
## Levels gained whose upgrade card has not been chosen yet.
var pending_level_ups := 0
## The ship's build. Replaced, not cleared, by [method start] and [method reset].
var loadout := Loadout.new()
## The upgrade ids currently on offer, empty when no choice is pending.
var choices: Array[StringName] = []
## Seed for the upgrade cards. Set it before [method start].
var upgrade_seed := DEFAULT_UPGRADE_SEED
## While true the hull cannot be reduced. An assist switch, and what lets a
## test prove the ladder can be climbed without also having to dodge well.
## Cleared by [method reset].
var hull_locked := false

var _upgrade_rng := Rng.new(0)


## Experience needed to go from [param for_level] to the next.
static func xp_needed(for_level: int) -> int:
	return XP_BASE + XP_STEP * (maxi(for_level, 1) - 1)


## Begins a round. [param goal_value] is the number of waves to survive.
func start(goal_value: int = 0, limit: float = 0.0) -> void:
	_clear_run()
	super(goal_value, limit)
	hull_changed.emit(hull, max_hull)
	kills_changed.emit(kills)
	combo_changed.emit(combo, multiplier())
	xp_changed.emit(xp, xp_needed(level), level)


## Clears Swarm's counters alongside the framework's, so a session that is
## reset between rounds (or between tests) really is a blank one.
func reset() -> void:
	_clear_run()
	hull_locked = false
	super()


## Advances the clock, deals the cards for any level earned since the last
## tick, and lets an idle combo lapse.
func tick(delta: float) -> void:
	super(delta)
	deal_pending()
	if state != State.PLAYING or combo == 0:
		return
	combo_time_left = maxf(combo_time_left - delta, 0.0)
	if combo_time_left <= 0.0:
		_break_combo()


## Opens the next wave with [param enemy_count] enemies inbound. Returns false
## when no round is running or the wave would be empty, because an empty wave
## could never clear itself and would stall the ladder.
func start_wave(enemy_count: int) -> bool:
	if not is_playing() or enemy_count <= 0:
		return false
	wave += 1
	enemies_left = enemy_count
	wave_started.emit(wave, enemies_left)
	return true


## Banks one destroyed enemy worth [param points], multiplied by the combo it
## extends, and clears the wave when it was the last one standing. Returns the
## points actually paid, 0 unless a round is running.
func register_kill(points: int) -> int:
	if not is_playing():
		return 0
	kills += 1
	combo += 1
	best_combo = maxi(best_combo, combo)
	combo_time_left = COMBO_WINDOW
	combo_changed.emit(combo, multiplier())
	var paid := points * multiplier()
	add_score(paid)
	var last := false
	if enemies_left > 0:
		enemies_left -= 1
		last = enemies_left == 0
	# After the wave counter has moved, so a listener reads both as they now are.
	kills_changed.emit(kills)
	if last:
		_clear_wave()
	return paid


## The score multiplier the current combo has earned, from 1 to
## [constant MAX_MULTIPLIER].
func multiplier() -> int:
	return mini(1 + combo / COMBO_STEP, MAX_MULTIPLIER)


## Adds [param count] enemies to the wave being fought, for a caller that puts
## something on the field after the wave opened (a splitter's brood, a boss's
## summons). Without this the arena could hold more enemies than the wave
## believes it has, and the wave would clear while some were still alive.
func reinforce_wave(count: int) -> bool:
	if not is_playing() or count <= 0:
		return false
	enemies_left += count
	return true


## Writes off the enemies of the wave in progress without clearing the wave or
## scoring it, for a caller that removes them rather than killing them.
##
## The counter is only ever decremented by a death, so an enemy taken off the
## field another way would otherwise be subtracted from the field and not from
## the count. The wave would then never reach zero, the ladder would never
## advance, and the round could be neither won nor lost.
func forget_wave() -> bool:
	if enemies_left == 0:
		return false
	enemies_left = 0
	return true


## True while a wave is being fought, i.e. enemies are still expected.
func wave_in_progress() -> bool:
	return is_playing() and enemies_left > 0


## Spends [param amount] hull points and breaks the combo. Returns true while
## the ship survives, false once the hull is gone and the round has been lost.
func take_damage(amount: int = 1) -> bool:
	if not is_playing() or amount <= 0:
		return false
	if hull_locked:
		return true
	hull = maxi(hull - amount, 0)
	hull_changed.emit(hull, max_hull)
	_break_combo()
	if hull == 0:
		lose(REASON_DEATH)
		return false
	return true


## Restores up to [param amount] hull. Returns how much was actually restored.
func heal(amount: int) -> int:
	if is_over() or amount <= 0:
		return 0
	var before := hull
	hull = mini(hull + amount, max_hull)
	if hull != before:
		hull_changed.emit(hull, max_hull)
	return hull - before


## Banks [param amount] experience. Each level it fills is announced and queues
## an upgrade choice, which [method deal_pending] turns into cards on the next
## tick. Returns the levels gained, 0 unless a round is running.
func add_xp(amount: int) -> int:
	if not is_playing() or amount <= 0:
		return 0
	xp += amount
	var gained := 0
	while xp >= xp_needed(level):
		xp -= xp_needed(level)
		level += 1
		pending_level_ups += 1
		gained += 1
		levelled_up.emit(level)
	xp_changed.emit(xp, xp_needed(level), level)
	return gained


## Pauses the round and deals the cards for the oldest level that has not had
## its choice, if there is one and no choice is already on the table. Called
## by [method tick]; call it directly in a test instead of waiting a frame.
## Returns whether cards are now on offer.
func deal_pending() -> bool:
	if state == State.PLAYING and pending_level_ups > 0 and not is_choosing():
		_offer_next()
	return is_choosing()


## True while upgrade cards are on the table and the round is paused for them.
func is_choosing() -> bool:
	return not choices.is_empty()


## Takes the card at [param index] of [member choices], applies it, and either
## deals the next pending level's cards or resumes the round. Returns false,
## changing nothing, when no choice is pending or the index is out of range.
func choose_upgrade(index: int) -> bool:
	if not is_choosing() or index < 0 or index >= choices.size():
		return false
	var id := choices[index]
	if not loadout.add(id):
		return false
	if id == Upgrades.PLATING:
		max_hull = BASE_HULL + loadout.bonus_hull()
		hull = mini(hull + 1, max_hull)
		hull_changed.emit(hull, max_hull)
	elif id == Upgrades.REPAIR:
		heal(Loadout.REPAIR_AMOUNT)
	pending_level_ups = maxi(pending_level_ups - 1, 0)
	choices = _no_choices()
	upgrade_chosen.emit(id)
	_offer_next()
	return true


## The round summary, with Swarm's own counters added for the score table.
func summary() -> Dictionary:
	var out := super()
	out["wave"] = wave
	out["kills"] = kills
	out["level"] = level
	out["best_combo"] = best_combo
	out["won"] = state == State.WON
	return out


## Swarm's vocabulary for the screenshot driver's [code]state[/code] step.
func debug_state() -> Dictionary:
	return {
		"wave": wave,
		"hull": hull,
		"max_hull": max_hull,
		"enemies_left": enemies_left,
		"kills": kills,
		"combo": combo,
		"level": level,
		"xp": xp,
		"upgrades": loadout.total(),
		"choosing": is_choosing(),
	}


func _clear_run() -> void:
	wave = 0
	kills = 0
	hull = BASE_HULL
	max_hull = BASE_HULL
	enemies_left = 0
	combo = 0
	best_combo = 0
	combo_time_left = 0.0
	xp = 0
	level = 1
	pending_level_ups = 0
	loadout = Loadout.new()
	choices = _no_choices()
	_upgrade_rng.reseed(upgrade_seed)


func _no_choices() -> Array[StringName]:
	var none: Array[StringName] = []
	return none


func _break_combo() -> void:
	if combo == 0:
		return
	combo = 0
	combo_time_left = 0.0
	combo_changed.emit(combo, multiplier())


func _clear_wave() -> void:
	add_score(POINTS_PER_WAVE * wave)
	# advance() may announce the objective, and the win must land before
	# wave_cleared so listeners see a finished round rather than queueing
	# a wave that will never be fought.
	advance()
	if objective_complete():
		win()
	wave_cleared.emit(wave)


# Deals the cards for the oldest unchosen level. A build with nothing left to
# offer is paid in score instead, so a level is never simply lost.
func _offer_next() -> void:
	while pending_level_ups > 0:
		var excluded: Array[StringName] = []
		if hull >= max_hull:
			excluded.append(Upgrades.REPAIR)
		var drawn := loadout.draw(_upgrade_rng, CHOICES_PER_LEVEL, excluded)
		if not drawn.is_empty():
			choices = drawn
			pause()
			upgrades_offered.emit(choices)
			return
		pending_level_ups -= 1
		score += CONSOLATION_POINTS
		score_changed.emit(score)
	resume()
