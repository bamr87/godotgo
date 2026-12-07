#!/usr/bin/env bash
# Run and wire the retro studio toolkit that tools/install_studio.sh installs.
#
# Usage:
#   tools/studio.sh list                       what is pinned and what is installed
#   tools/studio.sh <tool> [args...]           launch a tool (pixelorama, ldtk, furnace, ...)
#                                              in the directory you call it from
#   tools/studio.sh godot <project>            the pinned Godot editor on a project
#   tools/studio.sh doctor                     start each installed tool once, headless;
#                                              exit 1 if one fails or is missing
#   tools/studio.sh addon <name> <project>     copy a Godot importer (yati, ldtk-importer)
#                                              into a game and enable it
#   tools/studio.sh desktop [--remove]         menu entries in ~/.local/share/applications
#
# Inside a Flatpak sandbox (Claude Code and VS Code on SteamOS) a tool is
# started on the host, where it gets the real display, GPU, audio and gamepads.
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# Help is the first argument's, or a subcommand's own: everything after a tool
# name belongs to that tool.
godotgo_help "${1:-}"
caller_dir="$PWD"
cd "$GODOTGO_ROOT" || exit 1

bin_root="$GODOTGO_ROOT/.studio-bin"
manifest="$GODOTGO_ROOT/tools/studio-tools.tsv"

die() { echo "studio: $*" >&2; exit 1; }
usage() { godotgo_usage "$GODOTGO_TOOL"; }

on_host() {
	if [ -f /.flatpak-info ] && command -v flatpak-spawn >/dev/null 2>&1; then
		flatpak-spawn --host --directory="$PWD" "$@"
	else
		"$@"
	fi
}

rows() { grep -v '^[[:space:]]*#' "$manifest" | grep -v '^[[:space:]]*$'; }
field() { rows | awk -F'\t' -v n="$1" -v f="$2" '$1 == n { print $f }'; }
apps() { rows | awk -F'\t' '$3 != "addon" { print $1 }'; }

launcher() {
	local l="$bin_root/bin/$1"
	[ -x "$l" ] || die "$1 is not installed: tools/install_studio.sh $1"
	echo "$l"
}

# One headless probe per tool: the cheapest invocation that proves the binary
# and its bundled libraries load, without opening a window. Tools with no such
# switch (the Electron and Godot-built editors) are reported as unprobed.
probe_args() {
	case "$1" in
		libresprite | tiled | love) echo "--version" ;;
		furnace) echo "--version" ;;
		tic80) echo "--cli --version" ;;
		rfxgen) echo "--help" ;;
		*) echo "" ;;
	esac
}

# The line of a probe's output worth showing: the first one naming a version,
# else the first non-blank one, with terminal colour codes stripped. Tools
# such as Tiled and Furnace log harmless start-up noise before their version.
probe_summary() {
	local clean
	clean="$(printf '%s' "$1" | sed 's/\x1b\[[0-9;]*m//g' | grep -v '^[[:space:]]*$')"
	{ printf '%s\n' "$clean" | grep -m1 -E '[0-9]+\.[0-9]+' || printf '%s\n' "$clean" | head -1; } | cut -c1-60
}

cmd_doctor() {
	godotgo_help "$@"
	godotgo_no_options "$@"
	[ $# -eq 0 ] || godotgo_usage_error "doctor takes no arguments"
	local bad=0 missing=0 name args out rc
	for name in $(apps); do
		if [ ! -x "$bin_root/bin/$name" ]; then
			printf '  %-12s missing    tools/install_studio.sh %s\n' "$name" "$name"
			missing=$((missing + 1))
			continue
		fi
		args="$(probe_args "$name")"
		if [ "$name" = pyxel ]; then
			# Pyxel's command has no version switch; importing the module from
			# its own venv proves the wheel and its native library load.
			out="$(on_host timeout 20 "$bin_root/pyxel/venv/bin/python" -c \
				'import pyxel; print("Pyxel", pyxel.VERSION)' </dev/null 2>&1)"
			rc=$?
		elif [ -z "$args" ]; then
			printf '  %-12s installed  (no headless probe; open it with tools/studio.sh %s)\n' "$name" "$name"
			continue
		else
			# shellcheck disable=SC2086 # args is a fixed word list from probe_args
			out="$(on_host timeout 20 "$bin_root/bin/$name" $args </dev/null 2>&1)"
			rc=$?
		fi
		# rfxgen exits non-zero after printing its help: accept that only when the
		# help text is there, never for a crash, a timeout or a missing library.
		if [ "$rc" -eq 0 ] || { [ "$name" = rfxgen ] && [ "$rc" -lt 124 ] && printf '%s' "$out" | grep -qi 'usage'; }; then
			printf '  %-12s ok         %s\n' "$name" "$(probe_summary "$out")"
		else
			printf '  %-12s FAILED     exit %s: %s\n' "$name" "$rc" "$(printf '%s' "$out" | tail -1 | cut -c1-80)"
			bad=$((bad + 1))
		fi
	done
	for name in $(rows | awk -F'\t' '$3 == "addon" { print $1 }'); do
		if [ -f "$GODOTGO_ROOT/vendor/$name/plugin.cfg" ]; then
			printf '  %-12s ok         Godot addon in vendor/%s\n' "$name" "$name"
		else
			printf '  %-12s missing    tools/install_studio.sh %s\n' "$name" "$name"
			missing=$((missing + 1))
		fi
	done
	[ "$bad" -eq 0 ] || echo "studio: $bad failed to start" >&2
	[ "$missing" -eq 0 ] || echo "studio: $missing not installed (tools/install_studio.sh installs the whole kit)" >&2
	[ $((bad + missing)) -eq 0 ] || exit 1
}

# The directory name under addons/ that each importer's own code expects.
addon_dir() {
	case "$1" in
		yati) echo "YATI" ;;
		ldtk-importer) echo "ldtk-importer" ;;
		*) die "no Godot addon called '$1' (try: yati, ldtk-importer)" ;;
	esac
}

# Copies, rather than symlinks, because a game that imports .tmx or .ldtk files
# cannot be checked, tested or exported without its importer: it becomes part of
# the game's committed source, so CI and every clone have it. The copy carries a
# provenance note naming the release and licence it came from.
cmd_addon() {
	godotgo_help "$@"
	godotgo_no_options "$@"
	[ $# -eq 2 ] || godotgo_usage_error "addon needs <yati|ldtk-importer> <project>"
	local name="$1" proj dir src dest stage
	proj="$(godotgo_resolve "$2")" || exit 2
	[ "$proj" != framework ] || die "importers belong to games, not to the framework"
	# Without the exit, an unknown name leaves dir empty and the swap below would
	# replace the game's whole addons/ directory.
	dir="$(addon_dir "$name")" || exit 1
	src="$GODOTGO_ROOT/vendor/$name"
	[ -f "$src/plugin.cfg" ] || die "$name is not installed: tools/install_studio.sh $name"
	# Staged beside the old copy and swapped in whole, so a failed copy leaves the
	# game's current importer as it was.
	dest="$proj/addons/$dir"
	stage="$proj/addons/.$dir.new"
	rm -rf "$stage"
	mkdir -p "$proj/addons" && cp -R "$src" "$stage" && rm -f "$stage/.godotgo-version" \
		|| { rm -rf "$stage"; die "could not copy $name into $proj/addons"; }
	{
		echo "Vendored by tools/studio.sh addon from the release pinned in tools/studio-tools.tsv."
		echo "Do not edit: re-run tools/studio.sh addon $name ${proj#games/} to update it."
		echo ""
		echo "name:    $name"
		echo "version: $(field "$name" 2)"
		echo "license: $(field "$name" 5)"
		echo "source:  $(field "$name" 7)"
		echo "sha256:  $(field "$name" 6)"
	} >"$stage/VENDORED.txt" || { rm -rf "$stage"; die "could not write VENDORED.txt for $name"; }
	rm -rf "$dest" && mv "$stage" "$dest" || die "could not replace $dest; the new copy is in $stage"
	godotgo_set_editor_plugin "$proj/project.godot" "res://addons/$dir/plugin.cfg" on \
		|| die "$name is in $dest but could not be enabled in $proj/project.godot (is python3 installed?)"
	echo "==> $name in $dest, enabled in project.godot"
	echo "    verify with: tools/verify.sh ${proj#games/}"
}

# Inside a Flatpak, XDG_DATA_HOME is the app's private directory, which the host
# menu and Steam never read: write to the host's own data directory instead.
if [ -f /.flatpak-info ]; then
	desktop_dir="${HOST_XDG_DATA_HOME:-$HOME/.local/share}/applications"
else
	desktop_dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
fi

cmd_desktop() {
	godotgo_help "$@"
	local name role f exec_line
	for f in "$@"; do
		case "$f" in
			--remove) ;;
			-*) godotgo_reject_option "$f" ;;
			*) godotgo_usage_error "desktop takes only --remove, not '$f'" ;;
		esac
	done
	[ $# -le 1 ] || godotgo_usage_error "desktop takes at most one argument"
	if [ "${1:-}" = --remove ]; then
		rm -f "$desktop_dir"/godotgo-*.desktop
		echo "==> removed GodotGo menu entries"
		return
	fi
	mkdir -p "$desktop_dir"
	for name in $(apps) godot; do
		if [ "$name" = godot ]; then
			role="Godot $GODOTGO_GODOT_VERSION editor (workspace pin)"
			# The project manager can open a wired project, so Godot AI telemetry
			# stays off here too (AGENTS.md: Godot AI).
			exec_line="env GODOT_AI_DISABLE_TELEMETRY=1 \"$GODOTGO_ROOT/tools/godot.sh\" --project-manager"
			[ -x "$GODOTGO_ROOT/.godot-bin/godot" ] || continue
		else
			[ -x "$bin_root/bin/$name" ] || continue
			role="$(field "$name" 4)"
			exec_line="\"$bin_root/bin/$name\""
		fi
		f="$desktop_dir/godotgo-$name.desktop"
		cat >"$f" <<EOF
[Desktop Entry]
Type=Application
Name=GodotGo: $name
Comment=$role
Exec=$exec_line
Terminal=false
Categories=Development;Game;Graphics;
EOF
		echo "    $f"
	done
	echo "==> menu entries written. In Steam: Games > Add a Non-Steam Game to My Library, then pick the 'GodotGo:' entries."
}

[ $# -ge 1 ] || { usage >&2; exit 2; }
sub="$1"
shift
case "$sub" in
	-h | --help | help) usage ;;
	list)
		godotgo_help "$@"
		godotgo_no_options "$@"
		[ $# -eq 0 ] || godotgo_usage_error "list takes no arguments"
		exec tools/install_studio.sh --list
		;;
	doctor) cmd_doctor "$@" ;;
	addon) cmd_addon "$@" ;;
	desktop) cmd_desktop "$@" ;;
	godot)
		[ $# -ge 1 ] || die "usage: tools/studio.sh godot <project>"
		godotgo_no_options "$1"
		proj="$(godotgo_resolve "$1")" || exit 2
		shift
		# A project wired for Godot AI opens only through godot_ai.sh, which keeps
		# the editor plugin's telemetry off; a bare editor would send usage data.
		if [ -e "$GODOTGO_ROOT/$proj/addons/godot_ai" ] || grep -q 'addons/godot_ai/plugin.cfg' "$GODOTGO_ROOT/$proj/project.godot" 2>/dev/null; then
			[ $# -eq 0 ] || die "$proj is wired for Godot AI; extra editor arguments are not supported (tools/godot_ai.sh edit $proj)"
			on_host "$GODOTGO_ROOT/tools/godot_ai.sh" edit "$proj"
		else
			on_host env GODOT_AI_DISABLE_TELEMETRY=1 "$GODOTGO_ROOT/tools/godot.sh" --editor --path "$GODOTGO_ROOT/$proj" "$@"
		fi
		;;
	*)
		case "$sub" in -*) godotgo_reject_option "$sub" ;; esac
		rows | cut -f1 | grep -qx "$sub" || godotgo_usage_error "unknown tool '$sub' (see --help)"
		l="$(launcher "$sub")" || exit 1
		# Back to where the caller was, so a relative file argument means their file.
		cd "$caller_dir" || die "cannot return to $caller_dir"
		on_host "$l" "$@"
		;;
esac
