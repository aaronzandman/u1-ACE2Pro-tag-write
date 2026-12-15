#!/usr/bin/env bash
# u1-ACE2Pro-tag-write installer for the Snapmaker U1 (paxx12 Extended Firmware)
#
#   install / update:  curl -fsSL https://raw.githubusercontent.com/aaronzandman/u1-ACE2Pro-tag-write/main/install.sh | bash
#   uninstall:         curl -fsSL https://raw.githubusercontent.com/aaronzandman/u1-ACE2Pro-tag-write/main/install.sh | bash -s uninstall
#
# What it does
#   - backs up any file it is about to replace to <config>/backups/u1-ace2pro-tag-write/
#   - downloads the latest release into  <config>/extended/u1-ace2pro-tag-write/
#   - adds a one-line include at          <config>/extended/klipper/screen_tag_write.cfg
#   - adds an update entry at             <config>/extended/moonraker/u1-ace2pro-tag-write.cfg
#     so updates show in Fluidd/Mainsail (Settings > Software Updates)
#   - restarts Moonraker, and Klipper if the printer is idle
# Everything lives in the printer's config folder, which survives reboots.

set -euo pipefail

REPO="aaronzandman/u1-ACE2Pro-tag-write"
NAME="u1-ace2pro-tag-write"
ZIP_URL="https://github.com/${REPO}/releases/latest/download/${NAME}.zip"
MR="http://127.0.0.1:7125"
CURL=/usr/local/bin/curl
[ -x "$CURL" ] || CURL=curl

say()  { printf '\033[1;36m[tag-write]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[tag-write] %s\033[0m\n' "$*" >&2; exit 1; }

# --- find the config folder Moonraker uses --------------------------------------
CFG="$("$CURL" -fsS "$MR/server/files/roots" 2>/dev/null | python3 -c '
import json, sys
for r in json.load(sys.stdin)["result"]:
    if r["name"] == "config":
        print(r["path"])' 2>/dev/null || true)"
if [ -z "$CFG" ]; then
  for d in /home/lava/printer_data/config /oem/printer_data/config; do
    [ -d "$d" ] && CFG="$d" && break
  done
fi
[ -n "$CFG" ] && [ -d "$CFG/extended" ] || die "Can't find the printer config folder (is this a U1 on paxx12 Extended Firmware?)"

APP="$CFG/extended/$NAME"
STUB="$CFG/extended/klipper/screen_tag_write.cfg"
UM="$CFG/extended/moonraker/$NAME.cfg"

printer_idle() {
  local st
  st="$("$CURL" -fsS "$MR/printer/objects/query?print_stats=state" 2>/dev/null \
        | python3 -c 'import json,sys; print(json.load(sys.stdin)["result"]["status"]["print_stats"]["state"])' 2>/dev/null || echo unknown)"
  [ "$st" != "printing" ] && [ "$st" != "paused" ]
}

restart_services() {
  say "Restarting Moonraker..."
  "$CURL" -fsS -X POST "$MR/server/restart" >/dev/null 2>&1 || true
  for _ in $(seq 1 30); do
    sleep 2
    "$CURL" -fsS "$MR/server/info" >/dev/null 2>&1 && break
  done
  if printer_idle; then
    say "Restarting Klipper..."
    "$CURL" -fsS -X POST "$MR/printer/restart" >/dev/null 2>&1 || true
  else
    say "Printer is busy - restart Klipper yourself when the print is done."
  fi
}

# --- uninstall ------------------------------------------------------------------
if [ "${1:-}" = "uninstall" ]; then
  rm -rf "$APP"
  rm -f "$UM"
  [ -f "$STUB" ] && grep -q "$NAME\|_STW_CHECK" "$STUB" && rm -f "$STUB"
  say "Removed."
  restart_services
  exit 0
fi

# --- install / update -------------------------------------------------------------
command -v unzip >/dev/null || die "unzip not found"

# --- back up anything we are about to replace ---------------------------------------
# Copies of existing files go to <config>/backups/u1-ace2pro-tag-write/<date-time>/
# (visible in Fluidd/Mainsail). Nothing is backed up on a clean first install.
BK_ROOT="$CFG/backups/$NAME"
BK=""
backup() {   # backup <path>
  [ -e "$1" ] || return 0
  if [ -z "$BK" ]; then BK="$BK_ROOT/$(date +%Y%m%d-%H%M%S)"; mkdir -p "$BK"; fi
  local rel="${1#$CFG/}"
  mkdir -p "$BK/$(dirname "$rel")"
  cp -a "$1" "$BK/$rel"
}
backup "$APP"; backup "$STUB"; backup "$UM"
[ -n "$BK" ] && say "Backed up the existing files to $BK"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

say "Downloading latest release..."
"$CURL" -fsSL -o "$TMP/$NAME.zip" "$ZIP_URL" || die "Download failed: $ZIP_URL"
unzip -q -o "$TMP/$NAME.zip" -d "$TMP/pkg" || die "Couldn't unpack the release"
[ -f "$TMP/pkg/screen_tag_write.cfg" ] && [ -f "$TMP/pkg/release_info.json" ] || die "Release is missing files"

rm -rf "$APP"
mkdir -p "$APP"
cp "$TMP/pkg/screen_tag_write.cfg" "$TMP/pkg/release_info.json" "$APP/"
say "Installed $(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$APP/release_info.json") to $APP"

# Klipper only auto-includes extended/klipper/*.cfg, so point a small file there.
mkdir -p "$(dirname "$STUB")"
cat > "$STUB" <<EOF
# Installed by $NAME - the macro itself lives in ../$NAME/ and is kept up to date
# by Moonraker's update manager. Delete this file to disable it.
[include ../$NAME/screen_tag_write.cfg]
EOF

# Update-manager entry. Only add the [update_manager] base section if no other
# config already has one (Moonraker refuses duplicate sections).
mkdir -p "$(dirname "$UM")"
HAS_BASE=0
for f in "$CFG/moonraker.conf" "$CFG"/extended/moonraker/*.cfg; do
  [ -f "$f" ] && [ "$f" != "$UM" ] && grep -q '^\[update_manager\]' "$f" && HAS_BASE=1
done
{
  echo "# Installed by $NAME - lets Fluidd/Mainsail update it. Delete to remove."
  if [ "$HAS_BASE" = 0 ]; then
    echo "[update_manager]"
    echo "enable_system_updates: False"
    echo "refresh_interval: 24"
    echo
  fi
  echo "[update_manager $NAME]"
  echo "type: zip"
  echo "channel: stable"
  echo "repo: $REPO"
  echo "path: $APP"
  echo "is_system_service: False"
} > "$UM"

# The installer usually runs as root over SSH, but Moonraker runs as the config
# folder's owner and must be able to replace these files when it updates them.
OWNER="$(stat -c '%u:%g' "$CFG")"
chown -R "$OWNER" "$APP" "$STUB" "$UM" 2>/dev/null || true
[ -d "$BK_ROOT" ] && chown -R "$OWNER" "$CFG/backups" 2>/dev/null || true

restart_services
say "Done. Change a filament on the U1 screen with a tagged spool in the ACE to try it."
say "Updates: Fluidd/Mainsail > Settings > Software Updates (then restart Klipper)."
