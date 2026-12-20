#!/usr/bin/env bash
# Reconcile asynchronous lock/unlock callbacks with Hypridle's current state.
set -eu

event=$1
busctl=$2
systemctl=$3
flock=$4
hyprctl=$5

exec 9>"$XDG_RUNTIME_DIR/hyprlock-idle-sync.lock"
"$flock" 9

state=$("$busctl" --user call org.freedesktop.ScreenSaver \
  /org/freedesktop/ScreenSaver org.freedesktop.ScreenSaver GetActive)

case "$state" in
  'b true')
    case "$event" in
      lock)
        # A new lock gets a fresh ten-minute timer, even after a quick re-lock.
        "$systemctl" --user restart hyprlock-idle.service
        ;;
      unlock) "$systemctl" --user start hyprlock-idle.service ;;
      timeout) "$hyprctl" dispatch dpms off ;;
      *) exit 1 ;;
    esac
    ;;
  'b false')
    if [ "$event" != timeout ]; then
      "$systemctl" --user stop hyprlock-idle.service
      "$hyprctl" dispatch dpms on
    fi
    ;;
  *)
    printf 'Unexpected lock state: %s\n' "$state" >&2
    exit 1
    ;;
esac
