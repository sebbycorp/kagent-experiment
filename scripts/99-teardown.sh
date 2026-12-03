#!/usr/bin/env bash
# Delete the lab cluster. The local registry container is shared and left alone.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lab-env.sh"
kind delete cluster --name "$KIND_CLUSTER_NAME"
