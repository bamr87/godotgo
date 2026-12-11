#!/usr/bin/env bash
# Install the retro pixel-art studio toolkit pinned in tools/studio-tools.tsv:
# pixel editors, tile/level editors, chiptune and sound-effect tools, three
# retro engines and two Godot map importers.
#
# Usage: tools/install_studio.sh [--force] [--list] [--uninstall] [name ...]
#
# Every download is checked against the SHA-256 in the manifest before anything
# is unpacked, and a row without one is refused. Apps land in .studio-bin/<name>
# with a launcher in .studio-bin/bin; Godot addons land in vendor/<name> and are
# copied into a game with `tools/studio.sh addon <name> <project>`. Both
# directories are gitignored, so nothing here changes a checkout, a test run or
# CI. Nothing is written outside the workspace (`tools/studio.sh desktop` is the
# separate, opt-in step that adds menu entries).
#
# AppImages are extracted rather than mounted: an extracted one needs no FUSE,
# runs inside a Flatpak sandbox such as VS Code's, and starts faster.
#
# These are Linux x86_64 builds. On SteamOS the root filesystem stays untouched.
set -o pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
godotgo_help "$@"
cd "$GODOTGO_ROOT" || exit 1

manifest="$GODOTGO_ROOT/tools/studio-tools.tsv"
bin_root="$GODOTGO_ROOT/.studio-bin"
cache="$bin_root/.cache"
force=0
mode=install
want=""

for arg in "$@"; do
	case "$arg" in
		--force) force=1 ;;
		--list) mode=list ;;
		--uninstall) mode=uninstall ;;
		-*) godotgo_reject_option "$arg" ;;
		*) want="$want $arg" ;;
	esac
done

die() { echo "install_studio: $*" >&2; exit 1; }

# The manifest without comments and blank lines.
rows() { grep -v '^[[:space:]]*#' "$manifest" | grep -v '^[[:space:]]*$'; }

selected() {
	[ -z "$want" ] && return 0
	case " $want " in *" $1 "*) return 0 ;; esac
	return 1
}

if [ -n "$want" ]; then
	for n in $want; do
		rows | cut -f1 | grep -qx "$n" || die "no tool '$n' in tools/studio-tools.tsv"
	done
fi

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
	else shasum -a 256 "$1" | awk '{print $1}'; fi
}

# Runs a command on the host when this shell is inside a Flatpak sandbox (VS
# Code's, on SteamOS), so a venv is built against the host's Python and an
# AppImage unpacks with the host's view of the filesystem. Paths under $HOME
# are the same on both sides.
on_host() {
	if [ -f /.flatpak-info ] && command -v flatpak-spawn >/dev/null 2>&1; then
		flatpak-spawn --host "$@"
	else
		"$@"
	fi
}

dest_of() {
	case "$1" in
		addon) echo "$GODOTGO_ROOT/vendor/$2" ;;
		*) echo "$bin_root/$2" ;;
	esac
}

installed_version() {
	[ -f "$1/.godotgo-version" ] && cat "$1/.godotgo-version"
}

if [ "$mode" = list ]; then
	printf '%-14s %-9s %-13s %-11s %s\n' TOOL VERSION KIND STATE ROLE
	rows | while IFS="$(printf '\t')" read -r name ver kind role lic sha url entry; do
		selected "$name" || continue
		have="$(installed_version "$(dest_of "$kind" "$name")")"
		if [ -z "$have" ]; then state="missing"
		elif [ "$have" = "$ver" ]; then state="installed"
		else state="stale($have)"; fi
		printf '%-14s %-9s %-13s %-11s %s (%s)\n' "$name" "$ver" "$kind" "$state" "$role" "$lic"
	done
	exit 0
fi

if [ "$mode" = uninstall ]; then
	rows | while IFS="$(printf '\t')" read -r name ver kind role lic sha url entry; do
		selected "$name" || continue
		d="$(dest_of "$kind" "$name")"
		[ -e "$d" ] || continue
		rm -rf "$d" "$bin_root/bin/$name"
		echo "    removed $name"
	done
	if [ -z "$want" ]; then
		rm -rf "$bin_root"
		rmdir "$GODOTGO_ROOT/vendor" 2>/dev/null
	fi
	exit 0
fi

case "$(uname -s)-$(uname -m)" in
	Linux-x86_64) ;;
	*) die "the studio toolkit is pinned to Linux x86_64 builds; this is $(uname -s)-$(uname -m)" ;;
esac

mkdir -p "$cache" "$bin_root/bin"

# Writes the launcher tools/studio.sh runs. It records the executable and how to
# start it, so studio.sh never needs to know a tool's archive layout.
write_launcher() { # name exe [env...]
	local name="$1" exe="$2"
	shift 2
	{
		echo '#!/usr/bin/env bash'
		echo "# Launcher for $name, written by tools/install_studio.sh. Do not edit."
		for kv in "$@"; do echo "export $kv"; done
		echo "exec \"$exe\" \"\$@\""
	} >"$bin_root/bin/$name"
	chmod +x "$bin_root/bin/$name"
}

# Extracts an AppImage into <dir>/squashfs-root. The AppImage runtime does the
# unpacking, so this runs the downloaded file, which is the program being
# installed in any case, and only after its checksum matched.
extract_appimage() { # appimage dir
	chmod +x "$1"
	(cd "$2" && on_host "$1" --appimage-extract >/dev/null) \
		|| die "could not extract $(basename "$1")"
	[ -x "$2/squashfs-root/AppRun" ] || die "$(basename "$1") has no AppRun after extraction"
}

failed=0
while IFS="$(printf '\t')" read -r name ver kind role lic sha url entry; do
	selected "$name" || continue
	dest="$(dest_of "$kind" "$name")"
	have="$(installed_version "$dest")"
	if [ "$have" = "$ver" ] && [ "$force" -eq 0 ]; then
		echo "    $name $ver already installed"
		continue
	fi
	case "$sha" in
		[0-9a-f]*) [ "${#sha}" -eq 64 ] || die "$name: sha256 in the manifest is not 64 hex characters" ;;
		*) die "$name: no sha256 in the manifest; refusing an unverified download" ;;
	esac

	file="$cache/$name-$ver-$(basename "$url")"
	if [ ! -f "$file" ] || [ "$(sha256_of "$file")" != "$sha" ]; then
		echo "==> downloading $name $ver"
		curl -fL --progress-bar -o "$file.part" "$url" || { echo "    download failed: $url" >&2; failed=1; continue; }
		mv "$file.part" "$file"
	fi
	got="$(sha256_of "$file")"
	if [ "$got" != "$sha" ]; then
		echo "    checksum mismatch for $name" >&2
		echo "      manifest $sha" >&2
		echo "      received $got" >&2
		rm -f "$file"
		failed=1
		continue
	fi
	echo "    $name: sha256 verified"

	stage="$bin_root/.stage-$name"
	rm -rf "$stage"
	mkdir -p "$stage"
	case "$kind" in
		appimage)
			cp "$file" "$stage/app.AppImage"
			extract_appimage "$stage/app.AppImage" "$stage"
			rm -f "$stage/app.AppImage"
			exe_rel="squashfs-root/$entry"
			;;
		zip-appimage)
			unzip -q "$file" -d "$stage/zip" || die "$name: unzip failed"
			img="$(find "$stage/zip" -name '*.AppImage' | head -1)"
			[ -n "$img" ] || die "$name: no AppImage inside the zip"
			mv "$img" "$stage/app.AppImage"
			rm -rf "$stage/zip"
			extract_appimage "$stage/app.AppImage" "$stage"
			rm -f "$stage/app.AppImage"
			exe_rel="squashfs-root/$entry"
			;;
		tar)
			tar -xzf "$file" -C "$stage" || die "$name: tar failed"
			exe_rel="$(cd "$stage" && find . -name "$entry" -type f | head -1 | sed 's|^\./||')"
			;;
		zip)
			unzip -q "$file" -d "$stage" || die "$name: unzip failed"
			exe_rel="$(cd "$stage" && find . -name "$entry" -type f | head -1 | sed 's|^\./||')"
			;;
		wheel)
			# Built below, in place: a venv records its own absolute path.
			exe_rel="venv/bin/$entry"
			;;
		addon)
			unzip -q "$file" -d "$stage/zip" || die "$name: unzip failed"
			[ -f "$stage/zip/$entry/plugin.cfg" ] || die "$name: no $entry/plugin.cfg in the archive"
			mv "$stage/zip/$entry" "$stage/addon"
			rm -rf "$stage/zip"
			exe_rel=""
			;;
		*) die "$name: unknown kind '$kind'" ;;
	esac

	case "$kind" in
		tar | zip) [ -n "$exe_rel" ] || die "$name: no '$entry' found in the archive" ;;
	esac

	# Everything else was staged and is swapped in whole, so an interrupted
	# install never leaves a half-unpacked tool behind its launcher.
	rm -rf "$dest"
	mkdir -p "$(dirname "$dest")"
	case "$kind" in
		addon) mv "$stage/addon" "$dest"; rm -rf "$stage" ;;
		wheel)
			rm -rf "$stage"
			# The host's Python, so the launcher, which also runs on the host,
			# finds the interpreter that created the venv. pip installs only the
			# verified wheel: --no-index --no-deps fetches nothing else.
			mkdir -p "$dest"
			cp "$file" "$dest/$(basename "$url")"
			on_host python3 -m venv "$dest/venv" \
				&& on_host "$dest/venv/bin/python" -m pip install --quiet --no-index --no-deps "$dest/$(basename "$url")" \
				|| die "$name: could not install the wheel into a venv"
			rm -f "$dest/$(basename "$url")"
			;;
		*) mv "$stage" "$dest" ;;
	esac

	if [ -n "$exe_rel" ]; then
		[ -x "$dest/$exe_rel" ] || chmod +x "$dest/$exe_rel" 2>/dev/null
		[ -x "$dest/$exe_rel" ] || die "$name: $exe_rel is not executable after install"
		# An extracted AppImage still reads APPDIR to find its own files.
		case "$exe_rel" in
			squashfs-root/*) write_launcher "$name" "$dest/$exe_rel" "APPDIR=\"$dest/squashfs-root\"" ;;
			*) write_launcher "$name" "$dest/$exe_rel" ;;
		esac
	fi
	echo "$ver" >"$dest/.godotgo-version"
	echo "==> $name $ver in ${dest#"$GODOTGO_ROOT"/}"
done <<EOF
$(rows)
EOF

[ "$failed" -eq 0 ] || die "some tools did not install; re-run to retry only those"
echo ""
echo "next: tools/studio.sh doctor         # every tool starts"
echo "      tools/studio.sh desktop        # optional: menu entries (and Steam via Add a Non-Steam Game)"
echo "      tools/new_game.sh <slug> --template pixel --title \"My RPG\""
