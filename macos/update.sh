#!/bin/bash
# update.sh DATA_DIR : offer the newest game release. Any failure leaves the installed version untouched.
# FF6HD_UPDATE=yes installs without asking, =no skips the check.
R="$(cd "$(dirname "$0")" && pwd)"; DATA="$1"
API="${FF6HD_API:-https://api.github.com/repos/saieno/FF6-HD2D/releases/latest}"
[ "$FF6HD_UPDATE" = no ] && exit 0
CUR="$(cat "$DATA/game/current" 2>/dev/null || cat "$R/game/VERSION")"
T="$(mktemp -d)" || exit 0; trap 'rm -rf "$T"' EXIT
note(){ echo "[update] $1"; }
fail(){ note "$1"; [ -z "$FF6HD_UPDATE" ] && osascript -e 'on run a' -e 'activate' -e 'display dialog ("The update was not installed: " & item 1 of a & return & return & "Starting your current version.") with title "FF6 HD-2D" buttons {"OK"} default button 1 giving up after 30' -e 'end run' "$1" >/dev/null 2>&1; exit 0; }
curl -fsSL -m 5 -A ff6hd-updater -o "$T/r.json" "$API" || { note "could not check for updates"; exit 0; }
get(){ plutil -extract "$1" raw -o - "$T/r.json" 2>/dev/null; }
NEW="$(get tag_name)"
[[ "$NEW" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { note "unreadable release info"; exit 0; }
[ "$NEW" = "$CUR" ] && { note "$CUR is current"; exit 0; }
[ "$NEW" = "$(cat "$DATA/game/skip" 2>/dev/null)" ] && { note "$NEW skipped by user"; exit 0; }
i=0; URL=; while N="$(get assets.$i.name)" && [ -n "$N" ]; do
  case "$N" in *windows*x86_64*.zip) URL="$(get assets.$i.browser_download_url)"; SUM="$(get assets.$i.digest)";; esac; i=$((i+1)); done
[ -n "$URL" ] || { note "$NEW has no Windows build"; exit 0; }
if [ "$FF6HD_UPDATE" != yes ]; then
  ANS="$(osascript -e 'on run a' -e 'activate' -e 'button returned of (display dialog ("Version " & item 1 of a & " is available. You have " & item 2 of a & "." & return & return & "Your saves will be backed up first.") with title "FF6 HD-2D" buttons {"Skip This Version", "Later", "Update"} default button "Update" giving up after 60)' -e 'end run' "$NEW" "$CUR" 2>/dev/null)"
  case "$ANS" in Update) ;; Skip*) mkdir -p "$DATA/game"; echo "$NEW" > "$DATA/game/skip"; exit 0;; *) exit 0;; esac
  osascript -e 'display notification "Downloading the update. The game will start when it is done." with title "FF6 HD-2D"' >/dev/null 2>&1
fi
[[ "$SUM" == sha256:* ]] || fail "the release has no checksum."
curl -fsSL --connect-timeout 10 -m 600 -A ff6hd-updater -o "$T/g.zip" "$URL" || fail "the download failed."
[ "sha256:$(shasum -a 256 "$T/g.zip" | cut -d' ' -f1)" = "$SUM" ] || fail "the download did not match its checksum."
mkdir -p "$DATA/game" "$T/x"; ditto -xk "$T/g.zip" "$T/x" || fail "the archive could not be opened."
EXE="$(find "$T/x" -name ff6hd.exe -type f | head -1)"; [ -n "$EXE" ] || fail "the archive has no ff6hd.exe."
STAGE="$DATA/game/.staging-$$"; rm -rf "$STAGE"
cp -R "$(dirname "$EXE")" "$STAGE" && cp -p "$R"/driver/win/*.dll "$STAGE/" || { rm -rf "$STAGE"; fail "the files could not be copied."; }
for d in "$DATA"/prefix/drive_c/users/*/AppData/Roaming/ff6-hd2d; do
  for k in saves states; do [ -d "$d/$k" ] || continue
    B="$DATA/backups/$(date +%Y%m%d-%H%M%S)-before-$NEW"; mkdir -p "$B" && cp -R "$d/$k" "$B/" || { rm -rf "$STAGE"; fail "your saves could not be backed up."; }
  done; done
[ -e "$DATA/game/$NEW" ] && rm -rf "$DATA/game/$NEW"
mv "$STAGE" "$DATA/game/$NEW" && echo "$NEW" > "$DATA/game/current.tmp" && mv "$DATA/game/current.tmp" "$DATA/game/current" || fail "the new version could not be saved."
note "updated $CUR -> $NEW"
