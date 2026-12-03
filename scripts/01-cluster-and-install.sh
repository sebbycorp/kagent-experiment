#!/usr/bin/env bash
# Phase 1: Kind cluster, local registry, Substrate, and kagent built from $KAGENT_REPO.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"
cd "$KAGENT_REPO"

# kind switches the current kubectl context to the new cluster. Put it back:
# every lab command names its context explicitly.
previous_context="$(kubectl config current-context 2>/dev/null || true)"

step "Kind cluster '$KIND_CLUSTER_NAME' and the local registry on :5001"
make create-kind-cluster KIND_CLUSTER_NAME="$KIND_CLUSTER_NAME"
[ -n "$previous_context" ] && kubectl config use-context "$previous_context" >/dev/null

step "Build every kagent image from this checkout and push to the local registry"
make build KIND_CLUSTER_NAME="$KIND_CLUSTER_NAME"

step "Install Substrate, the development PostgreSQL, and kagent"
make kagent-cli-deploy KIND_CLUSTER_NAME="$KIND_CLUSTER_NAME" KIND_KUBECONFIG="$KIND_KUBECONFIG"

step "Enable sandboxes: pin the locally built guest image by digest"
# The chart ships with config.sandboxes.guestImage empty, and a SandboxTemplate
# cannot be prepared without it. Only a registry can give the digest.
# Sandboxes also get 2 GiB instead of the default 1, so the browser has room.
version="$(git describe --tags --always 2>/dev/null | grep v || echo "v0.0.0-$(git rev-parse --short HEAD)")"
guest_digest="$(docker buildx imagetools inspect "localhost:5001/kagent-dev/kagent/sandbox-guest:${version}" | awk '/^Digest:/{print $2}')"
helm --kube-context "$KUBE_CONTEXT" -n kagent upgrade kagent "dist/kagent-${version}.tgz" --reuse-values \
  --set "config.sandboxes.guestImage=localhost:5001/kagent-dev/kagent/sandbox-guest@${guest_digest}" \
  --set config.sandboxes.memory=2Gi --wait --timeout 5m >/dev/null
echo "guest image: sandbox-guest@${guest_digest}"

step "Wait for the control plane"
k -n kagent rollout status deploy/kagent-controller --timeout=5m
k -n kagent rollout status deploy/kagent-ui --timeout=5m
k -n kagent get pods
