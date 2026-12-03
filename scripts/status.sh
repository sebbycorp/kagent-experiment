#!/usr/bin/env bash
# Is the lab working? Checks every layer and prints ok or FAIL for each.
# Needs scripts/02-port-forward.sh running.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"

failed=0
check() {  # check "label" command...
  local label="$1"; shift
  if out="$("$@" 2>&1)"; then printf '  ok    %s\n' "$label"; else printf '  FAIL  %s\n        %s\n' "$label" "$(echo "$out" | tail -1)"; failed=1; fi
}
in_sandbox() { kagent_cli --timeout 60s sandbox exec "$sandbox_id" -- sh -c "$1"; }

echo "Cluster ($KUBE_CONTEXT)"
check "no pod is failing" bash -c "! kubectl --context $KUBE_CONTEXT get pods -A --no-headers | grep -Ev 'Running|Completed'"
check "desktop SandboxTemplate is Ready" k -n kagent wait sandboxtemplate/desktop --for=condition=Ready --timeout=5s
check "github EgressPolicy exists" k -n kagent get egresspolicy github
check "UI answers on :$LAB_UI_PORT" curl -fsS -o /dev/null "http://localhost:${LAB_UI_PORT}/sandboxes"

echo "Sandbox"
sandbox_id="$(cat "$LAB_ROOT/.sandbox-id" 2>/dev/null || true)"
check "a sandbox id is recorded (run 04-sandbox.sh)" test -n "$sandbox_id"
check "sandbox is READY" bash -c "'$KAGENT_REPO/go/core/bin/kagent-local' --api-url http://localhost:${LAB_API_PORT} sandbox get '$sandbox_id' | grep -q RUNTIME_STATE_READY"
check "desktop processes are running" in_sandbox 'for p in Xvfb fluxbox tint2 x11vnc websockify autocutsel; do pgrep -x "$p" >/dev/null || { echo "$p is not running; run start-desktop.sh"; exit 1; }; done'
check "relay reaches VNC through the UI" bash -c "cd '$LAB_ROOT/scripts' && go run ./vnc-probe 'http://localhost:${LAB_UI_PORT}/api/sandboxes/${sandbox_id}/vnc'"
check "relay reaches VNC through the controller" bash -c "cd '$LAB_ROOT/scripts' && go run ./vnc-probe 'http://localhost:${LAB_API_PORT}/api/sandboxes/${sandbox_id}/vnc'"
check "sandbox can reach github.com" in_sandbox 'test "$(curl -sS -m 10 -o /dev/null -w "%{http_code}" https://github.com)" = 200'
check "sandbox cannot reach example.com" in_sandbox '! curl -sS -m 6 -o /dev/null https://example.com'
printf '  --    driving: %s\n' "$(in_sandbox 'desktop-control status' 2>/dev/null | grep -E '^(human|agent)$' || echo unknown)"

echo "Agent"
if k -n kagent get agent desktop-operator >/dev/null 2>&1; then
  check "desktop-operator is Ready" k -n kagent wait agent/desktop-operator --for=condition=Ready --timeout=5s
else
  echo "  --    desktop-operator is not installed (optional; run 07-agent.sh)"
fi

[ "$failed" = 0 ] && echo "All checks passed." || { echo "Some checks failed."; exit 1; }
