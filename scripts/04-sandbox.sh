#!/usr/bin/env bash
# Phase 3b: create a sandbox from the desktop template, start the desktop with
# `kagent sandbox exec`, and confirm the VNC ports are listening.
# Needs scripts/02-port-forward.sh running in another terminal.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"

request_id="${REQUEST_ID:-desktop-$(date +%s)}"

step "Create a sandbox (request id $request_id)"
sandbox_id="$(kagent_cli sandbox create desktop --request-id "$request_id" --name desktop-lab --ttl "${SANDBOX_TTL:-8h}" -o json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("id") or d["sandbox"]["id"])')"
echo "sandbox: $sandbox_id"
echo "$sandbox_id" > "$LAB_ROOT/.sandbox-id"

step "Start the desktop inside it"
kagent_cli sandbox exec "$sandbox_id" -- /usr/local/bin/start-desktop.sh

step "Ports listening inside the sandbox"
kagent_cli sandbox exec "$sandbox_id" -- ss -ltn

printf '\nOpen http://localhost:%s/sandboxes and click "Open desktop", or run scripts/05-probe.sh\n' "$LAB_UI_PORT"
