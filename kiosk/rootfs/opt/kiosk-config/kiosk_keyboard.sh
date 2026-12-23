#!/bin/sh
export DISPLAY=:0

LOG="/config/kiosk_keyboard.log"
KB_RECT="124 508 776 260"

log() {
  echo "$(date '+%H:%M:%S') $*" >> "$LOG"
}

start_button() {
  if ! ps -eo args 2>/dev/null | grep '/config/kiosk_button.py' | grep -v grep >/dev/null 2>&1; then
    /usr/bin/python3 /config/kiosk_button.py >> /config/kiosk_button.log 2>&1 &
  fi
}

onboard_running() {
  ps -eo args 2>/dev/null | grep '/usr/bin/onboard' | grep -v grep >/dev/null 2>&1
}

kill_onboard() {
  for p in $(ps -eo pid,args 2>/dev/null | grep '/usr/bin/onboard' | grep -v grep | awk '{print $1}'); do
    kill "$p" 2>/dev/null
  done
  sleep 0.25
  for p in $(ps -eo pid,args 2>/dev/null | grep '/usr/bin/onboard' | grep -v grep | awk '{print $1}'); do
    kill -9 "$p" 2>/dev/null
  done
  sleep 0.1
}

onboard_service_ready() {
  timeout 1 dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner string:org.onboard.Onboard 2>/dev/null | grep -q 'boolean true'
}

# Prints 1 if visible, 0 if hidden, unknown if the DBus call fails/times out.
get_visible() {
  out=$(timeout 2 dbus-send --session --print-reply --dest=org.onboard.Onboard /org/onboard/Onboard/Keyboard org.freedesktop.DBus.Properties.Get string:org.onboard.Onboard.Keyboard string:Visible 2>/dev/null) || {
    echo unknown
    return 1
  }
  if echo "$out" | grep -q 'boolean true'; then
    echo 1
  else
    echo 0
  fi
  return 0
}

dbus_call() {
  timeout 2 dbus-send --session --type=method_call --dest=org.onboard.Onboard /org/onboard/Onboard/Keyboard "org.onboard.Onboard.Keyboard.$1" >/dev/null 2>&1
}

repaint_kb() {
  /usr/bin/python3 /config/kiosk_repaint.py full >/dev/null 2>&1
}

configure_onboard() {
  dconf write /org/onboard/layout "'/usr/share/onboard/layouts/Small.onboard'"
  dconf write /org/onboard/theme "'/usr/share/onboard/themes/Blackboard.theme'"
  dconf write /org/onboard/theme-settings/color-scheme "'/usr/share/onboard/themes/Charcoal.colors'"
  dconf write /org/onboard/keyboard/show-click-buttons true
  dconf write /org/onboard/auto-show/enabled false
  dconf write /org/onboard/auto-show/tablet-mode-detection-enabled false
  dconf write /org/onboard/start-minimized true
  dconf write /org/onboard/window/force-to-top true
  dconf write /org/onboard/window/landscape/height 256
  dconf write /org/onboard/window/landscape/width 768
  dconf write /org/onboard/window/landscape/x 128
  dconf write /org/onboard/window/landscape/y 512
}

start_onboard_warm() {
  configure_onboard
  LD_PRELOAD=/config/libgdk_unsandboxed.so /usr/bin/onboard >/tmp/onboard.log 2>&1 &
  i=0
  while [ "$i" -lt 50 ]; do
    if onboard_service_ready; then
      break
    fi
    sleep 0.1
    i=$((i + 1))
  done
  if ! onboard_service_ready; then
    log "onboard service not ready"
    return 1
  fi
  dbus_call Hide
  sleep 0.25
  repaint_kb
  sleep 0.15
  repaint_kb
  log "onboard warm ready visible=$(get_visible 2>/dev/null)"
  return 0
}

ensure_onboard_warm() {
  if onboard_running; then
    state=$(get_visible 2>/dev/null)
    if [ "$state" = "1" ] || [ "$state" = "0" ]; then
      return 0
    fi
    log "onboard unresponsive, restarting"
    kill_onboard
  else
    log "onboard not running, starting"
  fi
  start_onboard_warm
}

# The floating button must always exist, including on add-on startup.
start_button

MODE="${1:-toggle}"
if [ "$MODE" = "ensure" ]; then
  ensure_onboard_warm
  exit 0
fi
if [ "$MODE" = "repaint" ]; then
  repaint_kb
  exit 0
fi

state=$(get_visible 2>/dev/null)

if [ "$MODE" = "hide" ] || { [ "$MODE" = "toggle" ] && [ "$state" = "1" ]; }; then
  if [ "$state" = "1" ]; then
    dbus_call Hide
    repaint_kb
    sleep 0.12
    repaint_kb
    log "hide"
  fi
  exit 0
fi

# show
if ! onboard_running || [ "$state" = "unknown" ] || [ "$state" != "0" ]; then
  kill_onboard
  start_onboard_warm
fi
if ! dbus_call Show; then
  log "show failed, restarting onboard"
  kill_onboard
  start_onboard_warm
  dbus_call Show
fi
log "show"
exit 0
