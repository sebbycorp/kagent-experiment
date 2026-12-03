# kagent sandbox desktop (VNC in the browser) — lab

A working lab that adds a browser-accessible desktop to kagent **standalone
sandboxes**: create a sandbox in the kagent UI, click **Open desktop**, and use
a GUI running inside the sandbox through noVNC.

![An agent conversation in kagent with the sandbox desktop beside it, showing Chromium on GitHub](docs/images/05-chat-panel.png)

The desktop has three things on its bottom bar: **Files**, **Browser** (Chromium)
and **Terminal**. An **agent can use the same desktop**: it sees it through
screenshots and drives it with synthetic mouse and keyboard input, while a
person watches in the browser. See [Agents on the desktop](docs/agent-access.md).

The desktop also opens **inside an agent conversation**, beside the chat. There
you can watch, take the mouse and keyboard ("I'm driving", which blocks the
agent's input until you hand back), and copy and paste between your computer and
the desktop.

Each sandbox is either **shared with all your agents** or **restricted to the
agents you choose** (or to none, which keeps it to yourself). You can always use
your own sandbox. See [Private and shared sandboxes](docs/agent-access.md#private-and-shared-sandboxes).

**Status: works end to end on Kind, lab quality.** Verified on 2026-12-03
against kagent `main` at `a34958f3` (v1.0.0-rc3-97) and Substrate
v1.1.0-alpha1, on an arm64 Mac with the gVisor sandbox class. See
[what was verified](docs/findings.md#what-was-verified).

## How it works, in one paragraph

Nothing can reach a sandbox port directly; the kagent controller is the broker.
The controller gets a new endpoint, `GET /api/sandboxes/{id}/vnc`, which
authorizes the caller exactly like the existing process API, opens an HTTP
`CONNECT` tunnel through the Substrate router to port 6080 in the sandbox, and
relays the browser's WebSocket over it. Inside the sandbox, `websockify` bridges
that WebSocket to `x11vnc`, which exports an `Xvfb` display. The router's
CONNECT listener already existed for exactly this purpose, so **Substrate, the
sandbox guest, the CRDs, the protobuf API and the nginx config are unchanged.**

```
Browser (noVNC) ──ws──▶ UI nginx ──ws──▶ kagent controller ──CONNECT/mTLS──▶ Substrate router
                                                                                   │
                         Xvfb ◀── x11vnc ◀──tcp:5900── websockify ◀──ws:6080──── sandbox
```

Details and the reasoning behind each choice: [docs/architecture.md](docs/architecture.md).

## What is in this repository

| Path | What |
| --- | --- |
| [`docs/architecture.md`](docs/architecture.md) | The data path, sequence diagram, and design decisions |
| [`docs/setup-guide.md`](docs/setup-guide.md) | Recreate the lab from nothing, step by step |
| [`docs/agent-access.md`](docs/agent-access.md) | How an agent sees and drives the desktop, and which harness can |
| [`docs/findings.md`](docs/findings.md) | What was verified, what was learned, known limitations |
| [`docs/security.md`](docs/security.md) | Security review: what is open, accepted and mitigated |
| [`docs/kagent-changes.md`](docs/kagent-changes.md) | PR-style description of the controller and UI changes |
| [`docs/upstreaming.md`](docs/upstreaming.md) | What it would take to land this in kagent |
| [`patches/`](patches) | The kagent changes as patches against `a34958f3` |
| [`desktop-image/`](desktop-image) | Dockerfile and start script for the desktop tools image |
| [`manifests/`](manifests) | The desktop `SandboxTemplate`, the GitHub `EgressPolicy`, and the `desktop-operator` agent |
| [`scripts/`](scripts) | Numbered scripts for each phase, and a raw WebSocket probe |

## Quick start

Needs Docker (about 8 GB free memory), kind 0.33+, kubectl, helm, Go 1.27+,
make, and Node 24+ with Corepack. Full walkthrough in the
[setup guide](docs/setup-guide.md).

```bash
# 1. kagent at the tested commit, with the patch applied
git clone https://github.com/kagent-dev/kagent.git ~/src/kagent-vnc-lab/kagent
cd ~/src/kagent-vnc-lab/kagent && git checkout a34958f3
git apply /path/to/kagent-experiment/patches/kagent-sandbox-desktop.patch

# 2. Cluster, Substrate, kagent (builds every image; about 15 minutes cold)
cd /path/to/kagent-experiment
./scripts/01-cluster-and-install.sh

# 3. In a second terminal, leave this running
./scripts/02-port-forward.sh

# 4. Desktop image + SandboxTemplate, then a sandbox with the desktop started
./scripts/03-desktop-image.sh
./scripts/04-sandbox.sh

# 5. Prove the relay without a browser, then use the UI
./scripts/05-probe.sh
open http://localhost:18080/sandboxes      # click "Open desktop"

# Any time: check that everything is working
./scripts/status.sh

# 6. Optional: an agent that operates the desktop (needs a real model key)
export OPENAI_API_KEY=...                  # never commit it
./scripts/07-agent.sh
```

## Known limitations (short version)

- **No VNC password and the lab runs kagent in `insecure` auth mode.** Access
  control is the controller's sandbox ownership check, nothing more.
- **Suspend/resume stops the desktop.** `/data` survives; processes and `/tmp` do
  not. The UI restarts the desktop when the page is opened again.
- **Bearer-token deployments cannot authenticate the WebSocket** (browsers cannot
  set headers on one). Cookie/proxy auth works.
- **The CONNECT port (8444) is derived from the router URL**, not configured.
- **Fixed 1280x800 screen**, scaled in the browser; no clipboard or audio.
- **The browser reaches GitHub only.** Sandboxes have no egress by default; the
  lab attaches an `EgressPolicy` for GitHub. Every other site fails to load.
- **Agent access needs the agent to be identified.** It applies to agents bound
  to the `kagent-api-agent` MCP server. With kagent's authentication off, an
  agent bound to the stock `kagent-api` is seen as you and sees every sandbox.
- **The take-over lock is cooperative.** It blocks the agent's `xdotool`; it is
  not a kagent permission, and closing the browser tab while driving leaves the
  agent locked out until someone hands back.
- **An agent on the default `kagent` harness cannot see screenshots** and will
  invent what is on screen. Use the Codex or Claude harness.

The full list, with what each one would take to fix, is in
[docs/findings.md](docs/findings.md#known-limitations).
