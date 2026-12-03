#!/usr/bin/env bash
# Rebuild the controller and UI images from $KAGENT_REPO and restart them.
# Use after changing kagent code. Restart scripts/02-port-forward.sh afterwards:
# a port-forward is bound to the pod it started against.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"
cd "$KAGENT_REPO"

step "Build controller and UI"
make build-controller build-ui KIND_CLUSTER_NAME="$KIND_CLUSTER_NAME"

step "Restart"
k -n kagent rollout restart deploy/kagent-controller deploy/kagent-ui
k -n kagent rollout status deploy/kagent-controller --timeout=5m
k -n kagent rollout status deploy/kagent-ui --timeout=5m
