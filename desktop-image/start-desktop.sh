#!/usr/bin/env bash
# Start the sandbox desktop: Xvfb on :1, fluxbox, a launcher bar, x11vnc on 127.0.0.1:5900 and
# websockify on 0.0.0.0:6080. Safe to run again: it exits early if the desktop
# is already up.
#
# Everything is detached and logs to files, so the `kagent sandbox exec` that
# runs this returns as soon as the ports are listening.
set -euo pipefail

export DISPLAY="${DISPLAY:-:1}"
GEOMETRY="${DESKTOP_GEOMETRY:-1280x800x24}"
VNC_PORT=5900
WEB_PORT=6080
STATE_DIR="${DESKTOP_STATE_DIR:-/tmp/desktop}"
mkdir -p "$STATE_DIR"

listening() { ss -ltnH "sport = :$1" 2>/dev/null | grep -q .; }

if listening "$WEB_PORT" && listening "$VNC_PORT"; then
  echo "desktop already running (vnc :$VNC_PORT, websocket :$WEB_PORT)"
  exit 0
fi

# Detach from the caller's session and stdio so the processes outlive this script.
spawn() {
  local name="$1"; shift
  setsid nohup "$@" >"$STATE_DIR/$name.log" 2>&1 </dev/null &
  echo $! >"$STATE_DIR/$name.pid"
}

wait_for() {
  local what="$1" check="$2"
  for _ in $(seq 1 100); do
    if eval "$check"; then return 0; fi
    sleep 0.1
  done
  echo "timed out waiting for $what; see $STATE_DIR/*.log" >&2
  exit 1
}

rm -f "/tmp/.X${DISPLAY#:}-lock"
spawn xvfb Xvfb "$DISPLAY" -screen 0 "$GEOMETRY" -nolisten tcp
wait_for "Xvfb" "xdpyinfo -display $DISPLAY >/dev/null 2>&1"

spawn fluxbox fluxbox
# Dark blue backdrop. Set after fluxbox, which paints the root window as it starts.
sleep 0.5
hsetroot -add '#0a1a3a' -add '#123a78' -gradient 315 >/dev/null 2>&1 || true

# The bar at the bottom holds the Files, Browser and Terminal launchers. The
# desktop starts empty; nothing is opened until someone asks for it.
spawn tint2 tint2 -c /etc/xdg/tint2/tint2rc
spawn tint2-launchers tint2 -c /etc/xdg/tint2/tint2rc-launchers

# Lab settings: no password, loopback only. websockify is the only way in, and
# the kagent controller is the only thing that can reach websockify.
#
# For every new viewer, x11vnc's VNC library probes each file descriptor up to
# the process limit. The sandbox allows a million, which under gVisor took four
# seconds per connection. It needs only a handful.
spawn x11vnc bash -c 'ulimit -n 1024; exec x11vnc "$@"' x11vnc -display "$DISPLAY" -rfbport "$VNC_PORT" -localhost -forever -shared -nopw -quiet
wait_for "x11vnc" "listening $VNC_PORT"

# Clipboard out of the desktop: VNC reads the X cut buffer, and applications
# use the CLIPBOARD and PRIMARY selections. autocutsel keeps them in step.
spawn autocutsel-clipboard autocutsel -selection CLIPBOARD
spawn autocutsel-primary autocutsel -selection PRIMARY

# The heartbeat keeps an idle desktop connected: the UI's nginx drops a
# connection that is silent for ui.nginx.proxyReadTimeout.
spawn websockify websockify --heartbeat=30 "0.0.0.0:$WEB_PORT" "127.0.0.1:$VNC_PORT"
wait_for "websockify" "listening $WEB_PORT"

echo "desktop started (display $DISPLAY, vnc :$VNC_PORT, websocket :$WEB_PORT)"
