#!/usr/bin/env bash
# Phase 1: Kind cluster, local registry, Substrate, and kagent. The controller
# and UI are built from $KAGENT_REPO; everything else is the released image.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"
cd "$KAGENT_REPO"

# kind switches the current kubectl context to the new cluster. Put it back:
# every lab command names its context explicitly.
previous_context="$(kubectl config current-context 2>/dev/null || true)"

step "Kind cluster '$KIND_CLUSTER_NAME' and the local registry on :5001"
make create-kind-cluster KIND_CLUSTER_NAME="$KIND_CLUSTER_NAME"
[ -z "$previous_context" ] || kubectl config use-context "$previous_context" >/dev/null

# The patch changes only the controller and the UI. The agent runtimes and the
# sandbox guest are the released images, pinned by digest and pulled by the node.
step "Resolve the kagent $KAGENT_RELEASE runtime images"
released="ghcr.io/kagent-dev/kagent"
metadata="$KAGENT_REPO/build/runtime-images"
mkdir -p "$metadata"
for image in golang-adk claude-harness codex-harness sandbox-guest; do
  digest="$(docker buildx imagetools inspect "$released/$image:$KAGENT_RELEASE" | awk '/^Digest:/{print $2}')"
  [ -n "$digest" ] || { echo "no digest for $released/$image:$KAGENT_RELEASE" >&2; exit 1; }
  # The chart pins runtimes by the digest recorded here, as after `make build`.
  printf '{"containerimage.digest": "%s"}\n' "$digest" > "$metadata/$image.json"
  echo "$image@$digest"
done
guest_image="$released/sandbox-guest@$digest"   # the last one resolved

step "Build the controller and UI as $KAGENT_VERSION"
make buildx-create
make -j2 build-controller build-ui VERSION="$KAGENT_VERSION"

step "Install Substrate, the development PostgreSQL, and kagent"
make kagent-cli-deploy KIND_CLUSTER_NAME="$KIND_CLUSTER_NAME" KIND_KUBECONFIG="$KIND_KUBECONFIG" VERSION="$KAGENT_VERSION" \
  GOLANG_ADK_IMG="$released/golang-adk:$KAGENT_RELEASE" \
  CLAUDE_HARNESS_IMG="$released/claude-harness:$KAGENT_RELEASE" \
  CODEX_HARNESS_IMG="$released/codex-harness:$KAGENT_RELEASE"

step "Enable sandboxes: pin the guest image by digest"
# The chart ships with config.sandboxes.guestImage empty, and a SandboxTemplate
# cannot be prepared without it.
# Sandboxes also get 2 GiB instead of the default 1, so the browser has room.
helm --kube-context "$KUBE_CONTEXT" -n kagent upgrade kagent "dist/kagent-${KAGENT_VERSION}.tgz" --reuse-values \
  --set "config.sandboxes.guestImage=$guest_image" \
  --set config.sandboxes.memory=2Gi --wait --timeout 5m >/dev/null
echo "guest image: $guest_image"

step "Wait for the control plane"
k -n kagent rollout status deploy/kagent-controller --timeout=5m
k -n kagent rollout status deploy/kagent-ui --timeout=5m
k -n kagent get pods
