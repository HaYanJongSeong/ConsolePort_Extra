#!/usr/bin/env bash
# Deploy ConsolePort_SmartExtraButton from this repository to the WoW AddOns folder.
# Usage: scripts/deploy.sh [--force]
#   --force  deploy even when the luajit test run fails
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="ConsolePort_SmartExtraButton"
ADDONS="${WOW_ADDONS:-/home/Miriam/ShareDrive/Games/World of Warcraft/_retail_/Interface/AddOns}"
DEST="$ADDONS/$NAME"
FILES=(Core.lua Candidates.lua Actions.lua Presentation.lua Crosshair.lua FishAssist.lua ConsolePort_SmartExtraButton.toc Bindings.xml)
ASSETS=(crosshairDefault.blp crosshairDefault-hit.blp)

FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

cd "$REPO"

echo "== syntax"
for f in Core.lua Candidates.lua Actions.lua Presentation.lua Crosshair.lua FishAssist.lua; do luajit -b "$f" /dev/null; done
echo "ok"

echo "== tests"
if luajit tests/smart-extra-button.lua && luajit tests/soft-tip.lua && luajit tests/fish-assist.lua && luajit tests/test-merged-load.lua && python3 tests/test-next-binding.py; then
	echo "tests ok"
elif [ "$FORCE" -eq 1 ]; then
	echo "tests failed, continuing because --force" >&2
else
	echo "tests failed, aborting (use --force to override)" >&2
	exit 1
fi

mkdir -p "$DEST/assets"

backup() {
	local path="$1" dir f ext base
	dir="$(dirname "$path")"
	f="$(basename "$path")"
	ext="${f##*.}"
	base="${f%.*}"
	[ -f "$path" ] || return 0
	rm -f "$dir/.${base}_백업3.bak.${ext}"
	[ -f "$dir/.${base}_백업2.bak.${ext}" ] && mv -f "$dir/.${base}_백업2.bak.${ext}" "$dir/.${base}_백업3.bak.${ext}" || true
	[ -f "$dir/.${base}_백업1.bak.${ext}" ] && mv -f "$dir/.${base}_백업1.bak.${ext}" "$dir/.${base}_백업2.bak.${ext}" || true
	cp -p "$path" "$dir/.${base}_백업1.bak.${ext}"
}

echo "== backup"
for f in "${FILES[@]}"; do backup "$DEST/$f"; done
for f in "${ASSETS[@]}"; do backup "$DEST/assets/$f"; done

echo "== copy"
for f in "${FILES[@]}"; do cp -p "$REPO/$f" "$DEST/$f"; done
for f in "${ASSETS[@]}"; do cp -p "$REPO/assets/$f" "$DEST/assets/$f"; done

echo "== verify"
fail=0
for f in "${FILES[@]}"; do
	a=$(sha256sum "$REPO/$f" | cut -d' ' -f1)
	b=$(sha256sum "$DEST/$f" | cut -d' ' -f1)
	if [ "$a" = "$b" ]; then echo "ok  $f $a"; else
		echo "MISMATCH $f"
		fail=1
	fi
done
for f in "${ASSETS[@]}"; do
	a=$(sha256sum "$REPO/assets/$f" | cut -d' ' -f1)
	b=$(sha256sum "$DEST/assets/$f" | cut -d' ' -f1)
	if [ "$a" = "$b" ]; then echo "ok  assets/$f $a"; else
		echo "MISMATCH assets/$f"
		fail=1
	fi
done
[ "$fail" -eq 0 ] || exit 1
echo "deployed to $DEST"

# Old install folder from the previous addon name. Reported, never removed:
# deleting an addon folder needs explicit user approval.
for old in ConsolePort_SoftTip ConsolePort_FishAssist; do
	if [ -d "$ADDONS/$old" ]; then
		echo "WARNING: $ADDONS/$old still exists (merged into ConsolePort Extra 0.12.0)."
		echo "WARNING: disable it in the addon list; running both folders loads two copies."
	fi
done
if [ -d "$ADDONS/ConsolePort_ExtraQuestButton" ]; then
	echo "WARNING: $ADDONS/ConsolePort_ExtraQuestButton still exists (old addon name)."
	echo "WARNING: running both folders loads two copies. Remove it manually after approval."
fi
