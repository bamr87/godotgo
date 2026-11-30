class_name TerminalPanel
extends CanvasLayer
## The prompt at the bottom of the screen: a scrollback, a prompt and a line to
## type on. Everything typed goes to [method Game.run_line], and what comes
## back is printed in three colours - output, errors, and the dungeon's own
## narration.
##
## It behaves like a terminal where that helps a learner build real habits:
## Up and Down recall history, Tab completes names, Ctrl+C abandons a password
## prompt and Ctrl+L clears the screen.

## Emitted when the input line gains or loses keyboard focus. The world holds
## still while it has it.
signal focus_changed(focused: bool)
## Emitted after a line has run, with what came back.
signal line_run(line: String, result: ShellResult)

const COLOR_PROMPT := Color(0.5, 0.92, 0.55)
const COLOR_OUT := Color(0.86, 0.88, 0.9)
const COLOR_ERR := Color(1.0, 0.5, 0.45)
const COLOR_NOTE := Color(0.96, 0.78, 0.32)
const COLOR_DIM := Color(0.62, 0.66, 0.74)

## Top edge of the panel, as a fraction of the screen, while typing.
const EXPANDED_TOP := 0.44
## Top edge of the panel while walking: just the last few lines.
const COMPACT_TOP := 0.78

var _history_index := -1
var _draft := ""
var _question := ""

@onready var _panel: Control = %Panel
@onready var _output: RichTextLabel = %Output
@onready var _prompt: Label = %Prompt
@onready var _input: LineEdit = %Input


func _ready() -> void:
	_input.text_submitted.connect(_on_text_submitted)
	_input.gui_input.connect(_on_input_key)
	_input.focus_entered.connect(_on_focus.bind(true))
	_input.focus_exited.connect(_on_focus.bind(false))
	Game.narrated.connect(narrate)
	Game.world_changed.connect(refresh_prompt)
	_set_expanded(false)
	refresh_prompt()


## Runs [param line] as if the player had typed it and pressed Enter: echoes
## it after the prompt, prints what the shell said, and returns the result.
## Walking through a door uses this too, so the command it stands for is seen.
func submit(line: String) -> ShellResult:
	var secret := Game.shell != null and Game.shell.awaiting_password()
	_write(_prompt.text, COLOR_PROMPT, false)
	_write("" if secret else line, COLOR_OUT, true)
	var result := Game.run_line(line)
	if result.clear:
		_output.clear()
	_write_block(result.out, COLOR_OUT)
	_write_block(result.err, COLOR_ERR)
	_write_block(result.notes, COLOR_NOTE)
	_question = result.prompt
	_history_index = -1
	_draft = ""
	refresh_prompt()
	line_run.emit(line, result)
	return result


## Prints a line of the dungeon's narration.
func narrate(text: String) -> void:
	_write_block(text, COLOR_NOTE)


## Prints dimmed text that is neither a command's output nor narration.
func print_banner(text: String) -> void:
	_write_block(text, COLOR_DIM)


## Gives the input line the keyboard.
func focus() -> void:
	_input.edit()


## Hands the keyboard back to the game. Walking away from a password question
## abandons it, as Ctrl+C would: otherwise the next thing typed, or the next
## door walked through, would be taken as the password.
func blur() -> void:
	if Game.shell != null and Game.shell.awaiting_password():
		interrupt()
	if _input.has_focus():
		_input.unedit()
		_input.release_focus()


func is_focused() -> bool:
	return _input.has_focus()


## Shows the shell's prompt, or its question when it is waiting for a password
## (which is then typed unseen).
func refresh_prompt() -> void:
	var asking := Game.shell != null and Game.shell.awaiting_password()
	if asking:
		_prompt.text = _question
	else:
		_prompt.text = "$ " if Game.shell == null else Game.shell.prompt()
	_input.secret = asking


## Steps through history: [param step] of -1 is Up, 1 is Down. Stepping past
## the newest entry restores what was being typed.
func recall(step: int) -> void:
	if Game.shell == null or Game.shell.awaiting_password() or Game.shell.history.is_empty():
		return
	var history := Game.shell.history
	if _history_index == -1:
		_draft = _input.text
	var index := (history.size() if _history_index == -1 else _history_index) + step
	if index >= history.size():
		_history_index = -1
		set_input_text(_draft)
	else:
		_history_index = maxi(index, 0)
		set_input_text(history[_history_index])


## Completes the word being typed, as Tab does in bash. When several names
## fit, fills in what they share and lists them.
func complete() -> void:
	if Game.shell == null or Game.shell.awaiting_password():
		return
	var completed := Game.shell.complete(_input.text)
	var options: PackedStringArray = completed["options"]
	if not options.is_empty():
		_write(_prompt.text, COLOR_PROMPT, false)
		_write(_input.text, COLOR_OUT, true)
		_write_block("  ".join(options), COLOR_DIM)
	set_input_text(completed["line"])


## Abandons the line, and any password question, as Ctrl+C does.
func interrupt() -> void:
	_write(_prompt.text, COLOR_PROMPT, false)
	_write(("" if _input.secret else _input.text) + "^C", COLOR_OUT, true)
	if Game.shell != null:
		Game.shell.cancel_prompt()
	_history_index = -1
	set_input_text("")
	refresh_prompt()


## Scrolls the scrollback by [param pages] screenfuls: negative is up.
func scroll_pages(pages: int) -> void:
	var bar := _output.get_v_scroll_bar()
	bar.value += pages * bar.page * 0.9


## Replaces the line being typed and puts the caret at its end.
func set_input_text(text: String) -> void:
	_input.text = text
	_input.caret_column = text.length()


## The line being typed.
func input_text() -> String:
	return _input.text


## The prompt as shown.
func prompt_text() -> String:
	return _prompt.text


## Everything in the scrollback, as plain text.
func output_text() -> String:
	return _output.get_parsed_text()


## True while the panel is at its full typing height.
func is_expanded() -> bool:
	return is_equal_approx(_panel.anchor_top, EXPANDED_TOP)


func _write(text: String, color: Color, end_line: bool) -> void:
	_output.push_color(color)
	_output.add_text(text)
	_output.pop()
	if end_line:
		_output.newline()


func _write_block(text: String, color: Color) -> void:
	if not text.is_empty():
		_write(text, color, true)


func _set_expanded(expanded: bool) -> void:
	_panel.anchor_top = EXPANDED_TOP if expanded else COMPACT_TOP
	_panel.offset_top = 0.0


func _on_text_submitted(line: String) -> void:
	_input.clear()
	submit(line)


func _on_focus(focused: bool) -> void:
	_set_expanded(focused)
	focus_changed.emit(focused)


func _on_input_key(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	var handled := true
	match key.keycode:
		KEY_UP:
			recall(-1)
		KEY_DOWN:
			recall(1)
		KEY_TAB:
			complete()
		KEY_ESCAPE:
			blur()
		KEY_C when key.ctrl_pressed:
			interrupt()
		KEY_L when key.ctrl_pressed:
			_output.clear()
		KEY_PAGEUP:
			scroll_pages(-1)
		KEY_PAGEDOWN:
			scroll_pages(1)
		_:
			handled = false
	if handled:
		_input.accept_event()
