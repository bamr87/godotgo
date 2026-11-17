class_name Screens
extends CanvasLayer
## The three full-screen panels: the title card, the pause panel and the
## end-of-run summary with the best-runs table.
##
## It decides nothing. The arena tells it which panel to show and with what,
## and asks [method end_ready] before letting a button press start a new run,
## so the summary cannot be skipped by the shot that ended the round.

## Seconds the end panel is up before a confirm press may dismiss it.
const END_HOLD := 0.9

var _title: Control
var _title_best: Label
var _pause: Control
var _end: Control
var _end_headline: Label
var _end_stats: Label
var _end_rank: Label
var _end_table: VBoxContainer
var _end_shown_at := 0


func _ready() -> void:
	_title = _build_title()
	_pause = _build_pause()
	_end = _build_end()
	for panel: Control in [_title, _pause, _end]:
		panel.visible = false


## The headline for a finished run.
static func headline(won: bool) -> String:
	return "ARENA HELD" if won else "HULL BREACHED"


## The one-line run summary shown under the headline.
static func stats_line(summary: Dictionary) -> String:
	return (
		"Score %s    Wave %d    Level %d    Kills %d    Best chain %d    Time %s"
		% [
			HUD.format_score(int(summary.get("score", 0))),
			int(summary.get("wave", 0)),
			int(summary.get("level", 1)),
			int(summary.get("kills", 0)),
			int(summary.get("best_combo", 0)),
			HUD.format_time(float(summary.get("elapsed", 0.0))),
		]
	)


## One row of the best-runs table, from a [ScoreStore] entry.
static func table_row(place: int, entry: Dictionary) -> String:
	return (
		"%d.  %s   wave %d   lv %d   %s%s"
		% [
			place,
			HUD.format_score(int(entry.get("score", 0))).lpad(9),
			int(entry.get("wave", 0)),
			int(entry.get("level", 1)),
			HUD.format_time(float(entry.get("seconds", 0))),
			"   WON" if bool(entry.get("won", false)) else "",
		]
	)


## What the end panel says about where the run placed.
static func rank_line(rank: int) -> String:
	if rank == 1:
		return "NEW BEST RUN"
	if rank > 1:
		return "No. %d on the board" % rank
	return "Not on the board this time"


## Shows the title card with the best score so far.
func show_title(best_score: int) -> void:
	_title_best.text = "BEST  %s" % HUD.format_score(best_score) if best_score > 0 else ""
	_title.visible = true


func hide_title() -> void:
	_title.visible = false


func title_visible() -> bool:
	return _title.visible


func show_pause() -> void:
	_pause.visible = true


func hide_pause() -> void:
	_pause.visible = false


func pause_visible() -> bool:
	return _pause.visible


## Shows the end-of-run panel. [param rank] is the run's 1-based place on the
## board, or 0 when it did not place.
func show_end(won: bool, summary: Dictionary, top: Array[Dictionary], rank: int) -> void:
	_end_headline.text = headline(won)
	_end_headline.add_theme_color_override(&"font_color", UiKit.MINT if won else UiKit.ROSE)
	_end_stats.text = stats_line(summary)
	_end_rank.text = rank_line(rank)
	for child in _end_table.get_children():
		_end_table.remove_child(child)
		child.queue_free()
	for i in top.size():
		var row := UiKit.label(
			table_row(i + 1, top[i]), 15, UiKit.GOLD if i + 1 == rank else UiKit.TEXT
		)
		row.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_end_table.add_child(row)
	_end_shown_at = Time.get_ticks_msec()
	_pause.visible = false
	_end.visible = true


func end_visible() -> bool:
	return _end.visible


## True once the end panel has been up for [constant END_HOLD].
func end_ready() -> bool:
	return _end.visible and Time.get_ticks_msec() - _end_shown_at >= int(END_HOLD * 1000.0)


func end_headline() -> String:
	return _end_headline.text


func end_stats() -> String:
	return _end_stats.text


func end_rank() -> String:
	return _end_rank.text


## How many rows the best-runs table is showing.
func end_rows() -> int:
	return _end_table.get_child_count()


func _build_title() -> Control:
	var column := _panel(Color(0.01, 0.02, 0.06, 0.55), false)
	var name_label := UiKit.label("SWARM", 84, UiKit.EDGE)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(name_label)
	_centered(column, "Ten waves. Two bosses. One hull.", 18, UiKit.TEXT)
	_spacer(column, 14.0)
	_centered(column, "WASD / left stick      fly", 14, UiKit.DIM)
	_centered(column, "Mouse / right stick      aim and fire", 14, UiKit.DIM)
	_centered(column, "Shift / right click / LB      dash through danger", 14, UiKit.DIM)
	_centered(column, "Esc / Start      pause        R / Back      restart", 14, UiKit.DIM)
	_spacer(column, 14.0)
	_title_best = _centered(column, "", 16, UiKit.GOLD)
	_centered(column, "PRESS FIRE TO LAUNCH", 22, UiKit.MINT)
	return column.get_meta(&"root")


func _build_pause() -> Control:
	var column := _panel(Color(0.01, 0.02, 0.06, 0.7), true)
	_centered(column, "PAUSED", 40, UiKit.TEXT)
	_centered(column, "Esc / Start to resume        R / Back to restart", 14, UiKit.DIM)
	return column.get_meta(&"root")


func _build_end() -> Control:
	var column := _panel(Color(0.01, 0.02, 0.06, 0.72), true)
	_end_headline = _centered(column, "", 44, UiKit.TEXT)
	_end_stats = _centered(column, "", 15, UiKit.TEXT)
	_end_rank = _centered(column, "", 18, UiKit.GOLD)
	_spacer(column, 6.0)
	_centered(column, "BEST RUNS", 14, UiKit.DIM)
	_end_table = VBoxContainer.new()
	_end_table.add_theme_constant_override(&"separation", 2)
	column.add_child(_end_table)
	_spacer(column, 6.0)
	_centered(column, "FIRE or R to fly again", 16, UiKit.MINT)
	return column.get_meta(&"root")


# A dimmed full-screen root with a centred column, optionally framed. Returns
# the column; the root it belongs to is stored on it as metadata.
func _panel(dim: Color, framed: bool) -> VBoxContainer:
	var root := ColorRect.new()
	root.color = dim
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(centre)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 6)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.set_meta(&"root", root)
	if framed:
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override(&"panel", UiKit.panel())
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		centre.add_child(frame)
		frame.add_child(column)
	else:
		centre.add_child(column)
	return column


func _centered(column: VBoxContainer, text: String, size: int, color: Color) -> Label:
	var out := UiKit.label(text, size, color)
	out.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(out)
	return out


func _spacer(column: VBoxContainer, height: float) -> void:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, height)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(gap)
