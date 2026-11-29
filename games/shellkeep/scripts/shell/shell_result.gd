class_name ShellResult
extends RefCounted
## What came back from one line typed at the prompt.

## Standard output of the line: what the last command of each pipeline printed.
var out := ""
## Standard error from every command on the line.
var err := ""
## Narration and tips from the dungeon itself.
var notes := ""
## Exit code of the last command that ran.
var code := 0
## The terminal should wipe its scrollback.
var clear := false
## Non-empty when the shell is waiting for an answer rather than a command.
var prompt := ""
## One record per command that ran: [code]cmd[/code], [code]argv[/code],
## [code]cwd[/code], [code]code[/code], [code]out[/code] and whatever the
## command added. The quest log reads these.
var events: Array[Dictionary] = []


## Appends [param text] to [member out] on its own line.
func add_out(text: String) -> void:
	if not text.is_empty():
		out = text if out.is_empty() else out + "\n" + text


## Appends lines to [member err].
func add_err(lines: PackedStringArray) -> void:
	for line in lines:
		err = line if err.is_empty() else err + "\n" + line


## Appends lines to [member notes].
func add_notes(lines: PackedStringArray) -> void:
	for line in lines:
		notes = line if notes.is_empty() else notes + "\n" + line


## True when the line ran a command called [param cmd] that succeeded. Asking
## for its manual page ([code]cmd --help[/code]) is not running it.
func ran(cmd: String) -> bool:
	for event in events:
		if event["cmd"] == cmd and event["code"] == 0 and not event.get("help", false):
			return true
	return false
