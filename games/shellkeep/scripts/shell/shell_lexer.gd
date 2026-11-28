class_name ShellLexer
extends RefCounted
## Turns a typed line into words and operators the way bash does: quotes group,
## a backslash escapes, [code]$NAME[/code] expands, a leading [code]~[/code]
## becomes home, and [code]| ; && > >>[/code] split the line into commands.
##
## A word is a Dictionary with [code]text[/code], [code]op[/code] (it is an
## operator) and [code]glob[/code] (it holds an unquoted wildcard).

## Operators, longest first so [code]>>[/code] is not read as two [code]>[/code].
const OPERATORS: PackedStringArray = ["&&", "||", ">>", "|", ";", ">", "<"]
## Real bash operators this shell does not have, with what to say about each.
## Saying so plainly beats a syntax error that teaches valid bash is wrong.
const UNSUPPORTED := {
	"||": "bash: `||' is real bash, but the keep's shell does not have it; use ; or &&",
	"<": "bash: `<' is real bash, but the keep's shell does not have it; name the file instead",
}

const _NAME_START := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_"
const _NAME_REST := "0123456789"

var _line := ""
var _env: Dictionary = {}
var _home := ""
var _pos := 0
var _tokens: Array[Dictionary] = []
var _word := ""
var _in_word := false
var _glob := false
var _error := ""


## Splits [param line] into words. Returns [code]{"tokens": [...], "error": ""}[/code];
## [code]error[/code] is bash's complaint when a quote is left open.
static func tokenize(line: String, env: Dictionary = {}, home := "") -> Dictionary:
	return ShellLexer.new(line, env, home).scan()


## Groups words into commands. Returns [code]{"commands": [...], "error": ""}[/code].
## Each command is [code]{"connector": "", ";" or "&&", "stages": [...]}[/code] and
## each stage is [code]{"words": [...], "redirect": "", ">" or ">>", "target": ""}[/code].
static func parse(tokens: Array[Dictionary]) -> Dictionary:
	var commands: Array[Dictionary] = []
	var stages: Array[Dictionary] = []
	var stage := _new_stage()
	var connector := ""
	var error := ""
	var index := 0
	while index < tokens.size() and error.is_empty():
		var token := tokens[index]
		var text: String = token["text"]
		if not token["op"]:
			stage["words"].append(token)
		elif UNSUPPORTED.has(text):
			error = UNSUPPORTED[text]
		elif text == ">" or text == ">>":
			index += 1
			if index >= tokens.size() or tokens[index]["op"]:
				error = "bash: syntax error near unexpected token `newline'"
			else:
				stage["redirect"] = text
				stage["target"] = tokens[index]["text"]
		elif stage["words"].is_empty():
			error = "bash: syntax error near unexpected token `%s'" % text
		else:
			stages.append(stage)
			stage = _new_stage()
			if text != "|":
				commands.append({"connector": connector, "stages": stages})
				stages = []
				connector = text
		index += 1
	if error.is_empty() and not (stage["words"].is_empty() and stage["redirect"] == ""):
		stages.append(stage)
	elif error.is_empty() and not stages.is_empty():
		error = "bash: syntax error: unexpected end of line"
	if not stages.is_empty():
		commands.append({"connector": connector, "stages": stages})
	return {"commands": commands, "error": error}


## Splits a line into the commands that [code];[/code] and [code]&&[/code]
## separate, without expanding or unquoting anything, so each can be expanded
## just before it runs. Returns [code]{"connector", "source"}[/code] entries;
## the first connector is empty.
static func split_commands(line: String) -> Array[Dictionary]:
	var parts: Array[Dictionary] = []
	var source := ""
	var connector := ""
	var quote := ""
	var index := 0
	while index < line.length():
		var ch := line[index]
		var at_word_start := source.is_empty() or source.ends_with(" ") or source.ends_with("\t")
		if not quote.is_empty():
			if ch == quote:
				quote = ""
			elif ch == "\\" and quote == '"' and index + 1 < line.length():
				source += ch
				index += 1
				ch = line[index]
			source += ch
		elif ch == "\\":
			source += line.substr(index, 2)
			index += 1
		elif ch == "'" or ch == '"':
			quote = ch
			source += ch
		elif ch == "#" and at_word_start:
			break
		elif ch == ";" or line.substr(index, 2) == "&&":
			parts.append({"connector": connector, "source": source})
			source = ""
			connector = ";" if ch == ";" else "&&"
			index += 0 if ch == ";" else 1
		else:
			source += ch
		index += 1
	parts.append({"connector": connector, "source": source})
	return parts


static func _new_stage() -> Dictionary:
	var words: Array[Dictionary] = []
	return {"words": words, "redirect": "", "target": ""}


func _init(line := "", env: Dictionary = {}, home := "") -> void:
	_line = line
	_env = env
	_home = home


## Scans the line given to the constructor; see [method tokenize].
func scan() -> Dictionary:
	var quote := ""
	while _pos < _line.length():
		var ch := _line[_pos]
		if quote == "'":
			if ch == "'":
				quote = ""
			else:
				_word += ch
		elif quote == '"':
			quote = _scan_double_quoted(ch)
		elif ch == "'" or ch == '"':
			quote = ch
			_in_word = true
		elif ch == "#" and not _in_word:
			break
		else:
			_scan_bare(ch)
		_pos += 1
	_flush()
	var error := _error
	if not quote.is_empty():
		error = "bash: unexpected EOF while looking for matching `%s'" % quote
	return {"tokens": _tokens, "error": error}


## Handles one character inside double quotes and returns the quote state.
func _scan_double_quoted(ch: String) -> String:
	if ch == '"':
		return ""
	if ch == "\\" and _peek() in ['"', "\\", "$"]:
		_pos += 1
		_word += _line[_pos]
	elif ch == "$":
		_expand()
	else:
		_word += ch
	return '"'


## Handles one character outside any quote.
func _scan_bare(ch: String) -> void:
	var operator := _operator_here()
	if ch == " " or ch == "\t":
		_flush()
	elif not operator.is_empty():
		if operator.begins_with(">") and _in_word and not _glob and _word.is_valid_int():
			# `2>file`: a digit hard against > names a file descriptor.
			_error = (
				(
					"bash: redirecting file descriptor %s is real bash, but the keep's shell"
					+ " only has > and >>"
				)
				% _word
			)
		_flush()
		_tokens.append({"text": operator, "op": true, "glob": false})
		_pos += operator.length() - 1
	elif ch == "\\":
		if _pos + 1 < _line.length():
			_pos += 1
			_word += _line[_pos]
		_in_word = true
	elif ch == "$":
		_expand()
	elif ch == "~" and not _in_word and _peek() in ["", " ", "\t", "/"]:
		_word += _home
		_in_word = true
	else:
		_glob = _glob or ch == "*" or ch == "?"
		_word += ch
		_in_word = true


## Replaces the [code]$NAME[/code], [code]${NAME}[/code] or [code]$?[/code]
## starting at the cursor with its value. A lone [code]$[/code] stays itself.
func _expand() -> void:
	var name := ""
	var next := _peek()
	if next == "?":
		name = "?"
		_pos += 1
	elif next == "{":
		var close := _line.find("}", _pos)
		if close != -1:
			name = _line.substr(_pos + 2, close - _pos - 2)
			_pos = close
	else:
		var end := _pos + 1
		while end < _line.length() and _is_name_char(_line[end], end == _pos + 1):
			end += 1
		name = _line.substr(_pos + 1, end - _pos - 1)
		_pos = end - 1
	if name.is_empty():
		_word += "$"
		_in_word = true
	else:
		var value := String(_env.get(name, ""))
		_word += value
		_in_word = _in_word or not value.is_empty()


func _is_name_char(ch: String, first: bool) -> bool:
	return ch in _NAME_START or (not first and ch in _NAME_REST)


func _peek() -> String:
	return _line[_pos + 1] if _pos + 1 < _line.length() else ""


func _operator_here() -> String:
	for operator in OPERATORS:
		if _line.substr(_pos, operator.length()) == operator:
			return operator
	return ""


func _flush() -> void:
	if _in_word:
		_tokens.append({"text": _word, "op": false, "glob": _glob})
	_word = ""
	_in_word = false
	_glob = false
