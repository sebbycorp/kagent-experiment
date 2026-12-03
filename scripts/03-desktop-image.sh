#!/usr/bin/env bash
# Phases 2 and 3a: build the desktop tools image, pin its digest in the
# SandboxTemplate, apply it, and wait for kagent to prepare it.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"

tag="${DESKTOP_IMAGE_TAG:-v1}"
manifest="$LAB_ROOT/manifests/sandboxtemplate-desktop.yaml"

step "Build and push $DESKTOP_IMAGE_REPO:$tag"
docker build -t "$DESKTOP_IMAGE_REPO:$tag" "$LAB_ROOT/desktop-image"
docker push "$DESKTOP_IMAGE_REPO:$tag"

# Only a registry can give the digest Substrate requires.
digest="$(docker inspect --format '{{index .RepoDigests 0}}' "$DESKTOP_IMAGE_REPO:$tag" | sed 's/.*@//')"
step "Pin $digest in $(basename "$manifest")"
sed -i.bak -E "s|(image: ).*sandbox-desktop@sha256:[0-9a-f]{64}|\1${DESKTOP_IMAGE_REPO}@${digest}|" "$manifest" && rm -f "$manifest.bak"

step "Apply the SandboxTemplate and wait for its golden snapshot"
k apply -f "$LAB_ROOT/manifests/egresspolicy-github.yaml"
k apply -f "$manifest"
k -n kagent wait sandboxtemplate/desktop --for=condition=Ready --timeout=10m
k -n kagent get sandboxtemplate desktop
