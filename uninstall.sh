#!/usr/bin/env bash
# u1-ACE2Pro-tag-write uninstaller for the Snapmaker U1 (paxx12 Extended Firmware)
#
#   curl -fsSL https://raw.githubusercontent.com/aaronzandman/u1-ACE2Pro-tag-write/main/uninstall.sh | bash
#
# Removes everything the installer (or a manual install) put on the printer:
#   <config>/extended/u1-ace2pro-tag-write/            the macro + release info
#   <config>/extended/klipper/screen_tag_write.cfg      the include (or a manually uploaded copy)
#   <config>/extended/moonraker/u1-ace2pro-tag-write.cfg  the update-manager entry
# then restarts Moonraker, and Klipper if the printer is idle. Nothing else is touched.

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
removed=0
if [ -d "$APP" ]; then rm -rf "$APP"; say "Removed $APP"; removed=1; fi
if [ -f "$UM" ]; then rm -f "$UM"; say "Removed $UM"; removed=1; fi
# only delete the klipper file if it is ours (installer include or the macro itself)
if [ -f "$STUB" ]; then
  if grep -q "$NAME\|_STW_CHECK" "$STUB"; then rm -f "$STUB"; say "Removed $STUB"; removed=1
  else say "Left $STUB alone - it isn't from this project"; fi
fi
# Put back a file of the same name that was there before the first install, if the
# installer saved one and it wasn't part of this project.
BK_ROOT="$CFG/backups/$NAME"
if [ -d "$BK_ROOT" ]; then
  FIRST="$(ls -1d "$BK_ROOT"/*/ 2>/dev/null | sort | head -1)"
  for f in "extended/klipper/screen_tag_write.cfg" "extended/moonraker/$NAME.cfg"; do
    if [ -n "$FIRST" ] && [ -f "$FIRST$f" ] && ! grep -q "$NAME\\|_STW_CHECK" "$FIRST$f" && [ ! -e "$CFG/$f" ]; then
      cp -a "$FIRST$f" "$CFG/$f"; say "Restored your original $f from the backup"; removed=1
    fi
  done
  say "Backups kept in $BK_ROOT (delete that folder if you don't need them)"
fi
if [ "$removed" = 0 ]; then
  say "Nothing to remove - it isn't installed."
  exit 0
fi
restart_services
say "Uninstalled."
