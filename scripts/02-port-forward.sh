#!/usr/bin/env bash
# Hold the UI and controller port-forwards open. Ctrl-C stops both.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"

k -n kagent port-forward svc/kagent-ui "${LAB_UI_PORT}:8080" &
ui=$!
k -n kagent port-forward svc/kagent-controller "${LAB_API_PORT}:8083" &
api=$!
trap 'kill "$ui" "$api" 2>/dev/null || true' EXIT INT TERM

printf '\nUI:         http://localhost:%s\nController: http://localhost:%s\n\n' "$LAB_UI_PORT" "$LAB_API_PORT"
while kill -0 "$ui" 2>/dev/null && kill -0 "$api" 2>/dev/null; do sleep 1; done
