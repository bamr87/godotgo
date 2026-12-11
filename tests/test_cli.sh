#!/usr/bin/env bash
# The command-line contract of tools/*.sh, checked without Godot or Docker:
#   - every tool answers -h/--help with its usage on stdout and exit 0, before
#     it downloads anything, writes anything or starts Godot or Docker;
#   - an unknown option, or an option missing its value, is a usage error:
#     exit 2 with the reason on stderr, never a hang and never real work;
#   - export.sh writes the build where it was told to, checks that same path,
#     and shows a failed import instead of hiding it.
#
# Usage: tests/test_cli.sh
#
# The tools run from a scratch copy of tools/ beside two empty projects, with
# stand-ins for the engine, docker, curl and claude that record every call, so
# nothing real is launched, fetched or written. Every run sits under a 5 s
# watchdog (perl's alarm, because macOS has no `timeout`), so a parser that
# loops forever fails here in seconds. tools/verify.sh runs this in its pins
# stage. It must pass under macOS's bash 3.2 as well as bash 5.
set -o pipefail

command -v perl >/dev/null 2>&1 || { echo "tests/test_cli.sh needs perl for its watchdog" >&2; exit 1; }

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/godotgo-cli.XXXXXX")" || exit 1
trap 'rm -rf "$scratch"' EXIT

ws="$scratch/ws"       # the workspace the tools run in
stubs="$scratch/bin"   # first on PATH, and GODOT_BIN
export STUB_CALLS="$scratch/calls"   # one line per stand-in call

mkdir -p "$ws" "$stubs"
cp -R "$root/tools" "$ws/tools"
mkdir -p "$ws/framework" "$ws/games/leap/tests/unit" "$ws/templates/blank"
: >"$ws/framework/project.godot"
: >"$ws/games/leap/project.godot"
: >"$ws/games/leap/export_presets.cfg"

# Commands nothing here should reach: record the call and fail.
for name in docker curl claude uvx; do
	cat >"$stubs/$name" <<STUB
#!/bin/sh
echo "$name \$*" >>"\$STUB_CALLS"
exit 1
STUB
done

# The engine: records the call and plays just enough of Godot for the paths
# tested here. --import fails when STUB_IMPORT_FAIL=1; --export-release writes
# an executable at the path it is given, as a real export does (and fails when
# its directory does not exist); a headless boot prints the session line
# smoke.sh waits for; the test runner reports one passing test.
cat >"$stubs/godot" <<'STUB'
#!/bin/sh
echo "godot $*" >>"$STUB_CALLS"
while [ $# -gt 0 ]; do
	case "$1" in
		--import)
			if [ "${STUB_IMPORT_FAIL:-0}" = "1" ]; then
				echo "stub engine: Parse Error: Could not find type \"Missing\""
				exit 1
			fi
			exit 0 ;;
		--export-release) printf '#!/bin/sh\n' >"$3" && chmod +x "$3"; exit $? ;;
		--quit-after) echo "[godotgo] session start (stub engine)"; exit 0 ;;
		--script) case "$2" in *test_runner.gd) echo "PASSED: 1"; exit 0 ;; esac ;;
	esac
	shift
done
exit 1
STUB
chmod +x "$stubs"/*

checks=0
failures=0
last=""

# run <tool> [args ...]: tools/<tool>.sh in the scratch workspace, under the
# watchdog, with the shell running this file. Sets $rc; output lands in
# $scratch/out and $scratch/err, stand-in calls in $STUB_CALLS. Set run_dir to
# call the tool from another directory.
run_dir=""
run() {
	local tool="$1"
	shift
	last="tools/$tool.sh $*"
	: >"$STUB_CALLS"
	(
		cd "${run_dir:-$ws}" || exit 1
		PATH="$stubs:$PATH" GODOT_BIN="$stubs/godot" \
			perl -e 'alarm 5; exec @ARGV; exit 127' "$BASH" "$ws/tools/$tool.sh" "$@"
	) >"$scratch/out" 2>"$scratch/err"
	rc=$?
}

fail() {
	failures=$((failures + 1))
	{
		echo "FAIL $last: $*"
		sed -n '1,8s/^/    stderr| /p' "$scratch/err"
	} >&2
}

expect_rc() {
	checks=$((checks + 1))
	[ "$rc" -eq "$1" ] && return 0
	if [ "$rc" -eq 142 ]; then
		fail "killed by the 5 s watchdog (it hung); expected exit $1"
	else
		fail "exit $rc; expected $1"
	fi
}

# expect_in out|err <text>, expect_not_in out|err <text>: fixed-string search.
expect_in() {
	checks=$((checks + 1))
	grep -qF -- "$2" "$scratch/$1" || fail "std$1 does not contain: $2"
}
expect_not_in() {
	checks=$((checks + 1))
	! grep -qF -- "$2" "$scratch/$1" || fail "std$1 contains: $2"
}
expect_empty() {
	checks=$((checks + 1))
	[ ! -s "$scratch/$1" ] || fail "std$1 is not empty: $(head -1 "$scratch/$1")"
}
expect_nothing_ran() {
	checks=$((checks + 1))
	[ ! -s "$STUB_CALLS" ] || fail "it reached: $(tr '\n' ';' <"$STUB_CALLS")"
}
expect_call() {
	checks=$((checks + 1))
	grep -qF -- "$1" "$STUB_CALLS" || fail "no call containing: $1 (calls: $(tr '\n' ';' <"$STUB_CALLS"))"
}
expect_file() {
	checks=$((checks + 1))
	[ -x "$1" ] || fail "no executable at $1"
}
expect_no_file() {
	checks=$((checks + 1))
	[ ! -e "$1" ] || fail "$1 exists"
}

# --- -h/--help: usage on stdout, exit 0, nothing started --------------------
for tool in check claude docker export godot_ai install_godot install_godot_ai install_studio mm new_game run smoke studio test verify; do
	header="$(sed -n '2s/^# \{0,1\}//p' "$ws/tools/$tool.sh")"
	for flag in -h --help; do
		run "$tool" "$flag"
		expect_rc 0
		expect_in out "Usage:"
		checks=$((checks + 1))
		[ "$(sed -n 1p "$scratch/out")" = "$header" ] || fail "stdout does not start with the header: $(sed -n 1p "$scratch/out")"
		expect_not_in out "set -o pipefail"
		expect_empty err
		expect_nothing_ran
	done
done
expect_no_file "$ws/.godot-bin"

# Anywhere among the arguments, for the tools that own all of them.
run verify leap --help
expect_rc 0
expect_not_in out "### pins"
run new_game dodge --title Dodge -h
expect_rc 0
expect_nothing_ran
expect_no_file "$ws/games/dodge"
# docker.sh reads only its first argument: after a command, --help is that
# command's, so it reaches the container (the docker stand-in here).
run docker verify --help
expect_call "godot tools/verify.sh --help"
# run.sh likewise: everything after the project goes to Godot as is.
run run leap --help
expect_not_in out "Usage:"
expect_call "godot --path games/leap --help"

# --- unknown options: exit 2 with the reason and usage, before any work ------
for tool in verify check test smoke run export install_godot install_godot_ai install_studio studio; do
	run "$tool" --bogus
	expect_rc 2
	expect_in err "unknown option '--bogus'"
	expect_in err "--help"
	expect_in err "Usage:"
	expect_empty out
	expect_nothing_ran
done
run new_game dodge --bogus
expect_rc 2
expect_in err "unknown option '--bogus'"
expect_nothing_ran
run verify leap --bogus
expect_rc 2
expect_not_in out "### pins"
# test.sh used to take an unknown option for its filter and run every suite.
run test leap -v
expect_rc 2
expect_nothing_ran
expect_no_file "$ws/.godot-bin"

# --- studio.sh: subcommand help and unknown arguments never do real work -----
export XDG_DATA_HOME="$scratch/xdg"
cat >"$ws/tools/studio-tools.tsv" <<'TSV'
pixelorama	1	appimage	Pixel editor	MIT	0	http://x	x
TSV
for sub in list desktop doctor addon; do
	run studio "$sub" --help
	expect_rc 0
	expect_in out "Usage:"
	expect_nothing_ran
	run studio "$sub" --bogus
	expect_rc 2
	expect_in err "unknown option '--bogus'"
done
run studio desktop extra
expect_rc 2
run studio doctor extra
expect_rc 2
run studio list extra
expect_rc 2
run studio list
expect_rc 0
expect_in out "pixelorama"
# A missing tool is a failure, not a quiet pass.
run studio doctor
expect_rc 1
expect_in out "missing"
expect_in err "1 not installed"
run studio pixelorama
expect_rc 1
expect_in err "pixelorama is not installed"
expect_not_in err "command not found"
run studio addon yati
expect_rc 2
run studio godot --bogus
expect_rc 2
expect_no_file "$XDG_DATA_HOME"
# addon: a failure is reported, and what the game had stays as it was.
printf 'yati\t2\taddon\tTiled importer\tMIT\t0\thttp://x\taddons\n' >>"$ws/tools/studio-tools.tsv"
mkdir -p "$ws/vendor/yati" "$ws/vendor/godot_ai" "$ws/games/leap/addons/YATI"
: >"$ws/vendor/yati/plugin.cfg"
: >"$ws/vendor/godot_ai/plugin.cfg"
echo old >"$ws/games/leap/addons/YATI/old.txt"
expect_old_addon() {
	checks=$((checks + 1))
	[ -f "$ws/games/leap/addons/YATI/old.txt" ] || fail "the game's own importer is gone"
}
# An installed addon that is not an importer must not touch the game's addons.
run studio addon godot_ai leap
expect_rc 1
expect_in err "no Godot addon called 'godot_ai'"
expect_old_addon
printf '#!/bin/sh\nexit 1\n' >"$stubs/cp"
chmod +x "$stubs/cp"
run studio addon yati leap
rm -f "$stubs/cp"
expect_rc 1
expect_in err "could not copy yati"
expect_not_in out "enabled in project.godot"
expect_old_addon
printf '#!/bin/sh\nexit 1\n' >"$stubs/python3"
chmod +x "$stubs/python3"
run studio addon yati leap
rm -f "$stubs/python3"
expect_rc 1
expect_in err "could not be enabled"
expect_not_in out "enabled in project.godot"
run studio addon yati leap
expect_rc 0
expect_in out "enabled in project.godot"
expect_no_file "$ws/games/leap/addons/YATI/old.txt"
expect_no_file "$ws/games/leap/addons/.YATI.new"
checks=$((checks + 1))
grep -qF "version: 2" "$ws/games/leap/addons/YATI/VENDORED.txt" || fail "no version in VENDORED.txt"
checks=$((checks + 1))
grep -qF "res://addons/YATI/plugin.cfg" "$ws/games/leap/project.godot" || fail "YATI is not in project.godot"
rm -rf "$ws/vendor" "$ws/games/leap/addons"
: >"$ws/games/leap/project.godot"
# An unwired project opens in the pinned editor with telemetry off; a wired one
# goes through godot_ai.sh, never a bare editor.
# Inside a Flatpak sandbox studio.sh hands the launch to the host, out of reach
# of the stand-ins, so these three run only on a plain shell.
if [ ! -f /.flatpak-info ]; then
	run studio godot leap
	expect_rc 1
	expect_call "godot --editor --path"
	mkdir -p "$ws/games/leap/addons/godot_ai"
	run studio godot leap
	expect_rc 1
	expect_in err "godot-ai is not installed"
	expect_nothing_ran
	rmdir "$ws/games/leap/addons/godot_ai"
	# A tool starts where the caller is, so a relative path means their file.
	mkdir -p "$ws/.studio-bin/bin"
	printf '#!/bin/sh\necho "pixelorama in ${PWD##*/}: $*" >>"$STUB_CALLS"\n' >"$ws/.studio-bin/bin/pixelorama"
	chmod +x "$ws/.studio-bin/bin/pixelorama"
	run_dir="$ws/games/leap"
	run studio pixelorama hero.pxo
	run_dir=""
	expect_rc 0
	expect_call "pixelorama in leap: hero.pxo"
	rm -rf "$ws/.studio-bin"
fi
unset XDG_DATA_HOME

# --- an option missing its value: exit 2 at once, not an endless loop ---------
for flag in --title --desc --template; do
	run new_game dodge "$flag"
	expect_rc 2
	expect_in err "$flag needs a value"
	expect_nothing_ran
done
expect_no_file "$ws/games/dodge"
run smoke leap --expect
expect_rc 2
expect_in err "--expect needs a value"
expect_nothing_ran
# These must fail before claude.sh looks for the claude CLI.
for flag in --attempts --budget --model --focus; do
	run claude fix leap "$flag"
	expect_rc 2
	expect_in err "$flag needs a value"
	expect_nothing_ran
done

# --- valid invocations behave as before ---------------------------------------
run claude
expect_rc 2
expect_in err "Usage:"
run claude fix leap --dry-run
expect_rc 0
expect_in out "--- would run: claude"
expect_in out "--- prompt:"
checks=$((checks + 1))
! grep -q '^claude ' "$STUB_CALLS" || fail "--dry-run ran claude"
run smoke leap --expect 'session start'
expect_rc 0
expect_in out "smoke: OK"
run smoke leap --expect 'a line the game never prints'
expect_rc 1
run test leap player
expect_rc 0
expect_call "--filter=player"

# --- export.sh output paths and import failures --------------------------------
case "$(uname -m)" in
	arm64|aarch64) arch=arm64 ;;
	*) arch=x86_64 ;;
esac
# An absolute output, outside the workspace: it used to go to Godot as
# <root>/<absolute path> while the check looked at the path itself.
run export leap '' "$scratch/builds/leap"
expect_rc 0
expect_file "$scratch/builds/leap"
expect_in out "exported $scratch/builds/leap"
run export leap '' build/x
expect_rc 0
expect_file "$ws/build/x"
run export leap
expect_rc 0
expect_file "$ws/build/leap.$arch"
export STUB_IMPORT_FAIL=1
run export leap '' build/y
unset STUB_IMPORT_FAIL
expect_rc 1
expect_in err "Could not find type"
expect_no_file "$ws/build/y"
checks=$((checks + 1))
! grep -qF -- "--export-release" "$STUB_CALLS" || fail "exported after the import failed"

if [ "$failures" -eq 0 ]; then
	echo "tools CLI: all $checks checks passed"
	exit 0
fi
echo "tools CLI: $failures of $checks checks failed" >&2
exit 1
