#!/usr/bin/env bash
# Hold the UI and controller port-forwards open. Ctrl-C stops both.
#
# A port-forward is bound to the pod it started against and dies when that pod
# is replaced, so each one is restarted in a loop.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"

forward() {
  while true; do
    k -n kagent port-forward "svc/$1" "$2" >/dev/null 2>&1 || true
    sleep 1
  done
}

forward kagent-ui "${LAB_UI_PORT}:8080" &
ui=$!
forward kagent-controller "${LAB_API_PORT}:8083" &
api=$!
trap 'kill "$ui" "$api" 2>/dev/null || true; pkill -f "port-forward svc/kagent-(ui|controller) (${LAB_UI_PORT}|${LAB_API_PORT})" 2>/dev/null || true' EXIT INT TERM

printf '\nUI:         http://localhost:%s\nController: http://localhost:%s\n\n(Ctrl-C to stop)\n' "$LAB_UI_PORT" "$LAB_API_PORT"
wait
