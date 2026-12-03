#!/usr/bin/env bash
# Give an agent the desktop: store a real model key in the cluster, create the
# desktop-operator agent, and ask it to look at the screen.
# Needs scripts/02-port-forward.sh running and OPENAI_API_KEY exported.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"

if [ "$OPENAI_API_KEY" = "lab-placeholder" ]; then
  echo "export a real OPENAI_API_KEY first; the agent calls a model" >&2
  exit 1
fi

step "Store the model key in the kagent-openai Secret"
k -n kagent create secret generic kagent-openai --from-literal=OPENAI_API_KEY="$OPENAI_API_KEY" \
  --dry-run=client -o yaml | k apply -f - >/dev/null

step "Create the desktop-operator agent"
k apply -f "$LAB_ROOT/manifests/remotemcpserver-kagent-api-agent.yaml"
k apply -f "$LAB_ROOT/manifests/agent-desktop-operator.yaml"
k -n kagent wait agent/desktop-operator --for=condition=Ready --timeout=10m

step "Ask it what is on the screen"
session="$(kagent_cli agent session create --agent desktop-operator -o json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("id") or d["session"]["id"])')"
echo "session: $session"
kagent_cli --timeout 8m agent invoke --session "$session" --task "${1:-Use the existing READY desktop sandbox. Take a screenshot, read it, and tell me the date and time shown on the bottom bar and which windows are open. Do not change anything.}"

printf '\nKeep talking to it: kagent agent invoke --session %s --task "..."\nor in the UI under Agents > desktop-operator.\n' "$session"
