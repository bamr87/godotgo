class_name ShellIo
extends RefCounted
## What one command in a pipeline reads and writes: its standard input, the
## output and error streams it fills, and its exit code.
##
## Commands take one of these instead of returning text, so a command with a
## dozen ways to fail is a chain of [method fail] calls rather than a dozen
## return statements.

## Text piped in from the previous command.
var stdin := ""
## True when a previous command is piping into this one, even if it wrote nothing.
var has_stdin := false
## Chunks of standard output; [method stdout] joins them with newlines.
var out: PackedStringArray = []
## Lines of standard error.
var err: PackedStringArray = []
## The dungeon's own voice: narration and tips a real shell would not print.
var notes: PackedStringArray = []
## Exit code: 0 for success, anything else for failure.
var code := 0
## The terminal should wipe its scrollback.
var clear := false
## Non-empty when the shell stops to ask a question (the sudo password).
var prompt := ""
## Extra facts about what the command did, merged into its event record.
var event: Dictionary = {}
## Events from commands this one ran in turn (a script's lines).
var sub_events: Array[Dictionary] = []


## Writes [param text] to standard output.
func say(text: String) -> void:
	out.append(text)


## Writes [param message] to standard error and marks the command as failed.
func fail(message: String, exit_code := 1) -> void:
	err.append(message)
	code = exit_code


## Adds a line of narration.
func note(message: String) -> void:
	notes.append(message)


## Everything written to standard output, joined into one string.
func stdout() -> String:
	return "\n".join(out)


## The lines piped in. Empty input has no lines.
func stdin_lines() -> PackedStringArray:
	return PackedStringArray() if stdin.is_empty() else stdin.split("\n")
