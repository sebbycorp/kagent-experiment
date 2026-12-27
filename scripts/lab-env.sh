# Settings shared by every lab script. Source it; do not run it.
#
# KAGENT_REPO is a checkout of kagent with patches/ applied (see README).
export KAGENT_REPO="${KAGENT_REPO:-$HOME/src/kagent-vnc-lab/kagent}"

# The kagent release the patch sits on, and the version this build calls itself.
# The version is fixed, not taken from git, so a new commit does not rename images.
export KAGENT_RELEASE="${KAGENT_RELEASE:-1.1.1}"
export KAGENT_VERSION="${KAGENT_VERSION:-v${KAGENT_RELEASE}-desktops}"
export KIND_CLUSTER_NAME="${KIND_CLUSTER_NAME:-kagent-vnc}"
export KIND_KUBECONFIG="${KIND_KUBECONFIG:-$HOME/src/kagent-vnc-lab/kind-config}"
export KUBE_CONTEXT="kind-${KIND_CLUSTER_NAME}"

# The installer wants a model provider key. Sandboxes never call a model, so a
# placeholder is enough for the desktop itself. The desktop-operator agent
# (scripts/07-agent.sh) needs a real one: export OPENAI_API_KEY before running.
# Never write a real key into this file.
export MODEL_PROVIDER="${MODEL_PROVIDER:-openAI}"
export OPENAI_API_KEY="${OPENAI_API_KEY:-lab-placeholder}"

# Local ports for the two port-forwards. Not 8080/8083, so the lab can run
# beside another kagent cluster.
export LAB_UI_PORT="${LAB_UI_PORT:-18080}"
export LAB_API_PORT="${LAB_API_PORT:-18083}"

export DESKTOP_IMAGE_REPO="${DESKTOP_IMAGE_REPO:-localhost:5001/kagent-lab/sandbox-desktop}"

LAB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export LAB_ROOT

k() { kubectl --context "$KUBE_CONTEXT" "$@"; }
kagent_cli() { "$KAGENT_REPO/go/core/bin/kagent-local" --api-url "http://localhost:${LAB_API_PORT}" --gateway-url "http://localhost:${LAB_API_PORT}" "$@"; }
step() { printf '\n\033[1;36m==> %s\033[0m\n' "$1"; }
