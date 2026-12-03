#!/usr/bin/env bash
# Phase 4 check: a raw WebSocket client reaches the VNC server through the UI's
# nginx and the controller relay. Needs scripts/02-port-forward.sh running.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"

sandbox_id="${1:-$(cat "$LAB_ROOT/.sandbox-id")}"
cd "$LAB_ROOT/scripts"

step "Through the UI's nginx (the path a browser takes)"
go run ./vnc-probe "http://localhost:${LAB_UI_PORT}/api/sandboxes/${sandbox_id}/vnc"

step "Straight to the controller"
go run ./vnc-probe "http://localhost:${LAB_API_PORT}/api/sandboxes/${sandbox_id}/vnc"
