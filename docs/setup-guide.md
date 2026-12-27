# Setup guide

Recreates the lab from nothing. Phases 1 to 5 were last run on 2026-12-27 on
macOS (arm64) with Docker Desktop; the scripts are what produced the results in
[findings.md](findings.md).

## Prerequisites

| Tool | Version used | Note |
| --- | --- | --- |
| Docker with Buildx | 29.5 | Give it at least 8 GB of memory |
| kind | 0.33.0 | |
| kubectl | 1.34 | |
| helm | 3.19 | |
| Go | 1.27 | Builds the CLI and runs the probe |
| Node + Corepack | 24+ | Only for UI work outside Docker; the image build brings its own |
| make, git, python3 | any | |

No model provider key is needed for the desktop itself. The installer insists
on one, so the scripts pass a placeholder; sandboxes never call a model. Only
Phase 6, the agent, needs a real key.

## The short version

```bash
./scripts/01-cluster-and-install.sh     # Phase 1   about 8 minutes cold
./scripts/02-port-forward.sh            # leave running in a second terminal
./scripts/03-desktop-image.sh           # Phase 2
./scripts/04-desktop.sh                 # Phase 3
./scripts/05-probe.sh                   # Phase 4
open http://localhost:18080/desktops   # Phase 5
OPENAI_API_KEY=... ./scripts/07-agent.sh  # Phase 6, optional
./scripts/status.sh                     # any time: is everything working?
```

Each phase is explained below.

## Settings

`scripts/lab-env.sh` holds every setting. Override by exporting before you run a
script.

| Variable | Default | Meaning |
| --- | --- | --- |
| `KAGENT_REPO` | `~/src/kagent-vnc-lab/kagent` | Patched kagent checkout |
| `KAGENT_RELEASE` | `1.1.1` | The kagent release the patch sits on; its runtime images are used as published |
| `KAGENT_VERSION` | `v1.1.1-desktops` | What the patched build calls itself |
| `KIND_CLUSTER_NAME` | `kagent-vnc` | Kind cluster; the kubectl context is `kind-kagent-vnc` |
| `LAB_UI_PORT` / `LAB_API_PORT` | `18080` / `18083` | Local ports for the UI and controller |
| `DESKTOP_IMAGE_REPO` | `localhost:5001/kagent-lab/sandbox-desktop` | Where the desktop image is pushed |

The scripts never change your current kubectl context. Every command names
`kind-kagent-vnc` explicitly.

## Phase 0: a patched kagent checkout

```bash
git clone https://github.com/kagent-dev/kagent.git ~/src/kagent-vnc-lab/kagent
cd ~/src/kagent-vnc-lab/kagent
git checkout v1.1.1
git apply <this-repo>/patches/kagent-sandbox-desktop.patch
```

`patches/controller-only.patch` and `patches/ui-only.patch` are the same change
split in two, for reading.

## Phase 1: cluster and base install

```bash
./scripts/01-cluster-and-install.sh
```

What it does, using kagent's own Makefile:

1. `make create-kind-cluster` — a one-node Kind cluster on `kindest/node:v1.37.0`,
   MetalLB, and a local registry at `localhost:5001` (reused if it exists).
2. `make build-controller build-ui` — builds the two images the patch changes
   and pushes them to the local registry, as `v1.1.1-desktops`. The Go ADK, the
   harnesses and the **sandbox guest** are kagent's released 1.1.1 images, pinned
   by digest: the patch does not touch them.
3. `make kagent-cli-deploy` — builds the CLI and runs `kagent install`, which
   installs the CRDs, the PodCertificate controller, a development PostgreSQL,
   Substrate (`ate-system` namespace) and kagent (`kagent` namespace).
4. **Raises sandbox memory to 2 GiB** (`config.sandboxes.memory`; the default 1 GiB
   is tight for a browser).
5. **Sets `config.sandboxes.guestImage`.** The chart ships it empty, and no
   SandboxTemplate can be prepared without it. The script sets the digest of
   the released guest image and runs `helm upgrade --reuse-values`.

Check:

```bash
kubectl --context kind-kagent-vnc -n kagent get pods,workerpool
# controller, ui, tools, postgresql Running; workerpool kagent-default READY 1
```

Then, in a second terminal, hold the port-forwards open:

```bash
./scripts/02-port-forward.sh     # UI on :18080, controller on :18083
```

## Phase 2: the desktop tools image

```bash
./scripts/03-desktop-image.sh
```

Builds [`desktop-image/Dockerfile`](../desktop-image/Dockerfile) (Debian
bookworm-slim, pinned by digest), pushes it, writes the resulting
digest into [`manifests/sandboxtemplate-desktop.yaml`](../manifests/sandboxtemplate-desktop.yaml),
applies the template and waits for `Ready`.

The image (about 447 MB) contains:

| Purpose | Packages |
| --- | --- |
| Display and remote access | Xvfb, x11vnc, websockify (the noVNC client is part of the kagent UI) |
| Window manager and bar | fluxbox, tint2 (two panels: window list + clock, and centered launchers), hsetroot for the dark blue backdrop |
| The three desktop apps | xterm (**Terminal**), Chromium (**Browser**), pcmanfm (**Files**) |
| For agents | scrot and a `desktop-screenshot` helper, xdotool, xclip and a `desktop-clipboard` helper |
| Sharing with a person | `desktop-control` (who is driving) and an `xdotool` wrapper that enforces it; autocutsel so copying in the desktop reaches the browser |
| Command line | vim (`vi`), nano, less; curl, wget, git, `gh` (GitHub CLI), ssh client; jq, ripgrep, tree, zip/unzip; Python 3 with pip and venv; make; htop |

The desktop starts empty. The three launchers sit in the middle of the bottom
bar; open windows appear at its left and the date and time at its right. The
same three are on the right-click menu of the desktop.

![Empty desktop with the launcher bar](images/02-desktop-empty.png)

Rules the image follows, because of how kagent runs it:

- **It only supplies programs.** kagent replaces `ENTRYPOINT`/`CMD` with its
  guest binary, so nothing in the image starts by itself.
- **Everything is pre-installed.** A sandbox has no outbound network by default.
- **It runs as UID 65532**, the same as kagent's guest image.
- **Nothing durable outside `/data`.** `/data` is mounted over at runtime; the
  desktop keeps its PID files and logs in `/tmp/desktop`.

The script also applies [`manifests/egresspolicy-github.yaml`](../manifests/egresspolicy-github.yaml),
which the template selects, so the sandbox can reach GitHub and nothing else.
Remove `egressPolicyRefs` from the template for a sandbox with no network.

![Chromium in the sandbox with two GitHub tabs](images/04-browser-github.png)

**About the browser.** It is Chromium, not Google Chrome: Google does not ship
Chrome for Linux on ARM, and a sandbox on an Apple Silicon machine is ARM.
Always start it with `lab-browser [URL]`. The first call starts the browser; any
later call opens its URL as a new tab in the same window and exits, so it never
fails with "already running" and never starts a second browser. Its profile is
on the durable volume (`/data/browser/profile`), so logins and history survive
suspend and resume, and downloads go to `/data/workspace/Downloads`.

`Ready` means Substrate booted the template once and took its golden snapshot.
That took 18 seconds here.

## Phase 3: a sandbox with a running desktop

```bash
./scripts/04-desktop.sh
```

Equivalent to:

```bash
kagent sandbox create desktop --request-id desktop-1 --name desktop-lab --ttl 8h
kagent sandbox exec <id> -- /usr/local/bin/start-desktop.sh
kagent sandbox exec <id> -- ss -ltn
```

Expected output of the last command:

```
LISTEN 0  0    0.0.0.0:6080   0.0.0.0:*     <- websockify
LISTEN 0  0  127.0.0.1:5900   0.0.0.0:*     <- x11vnc
LISTEN 0  0          *:80           *:*     <- kagent guest
```

(`Cannot open netlink socket: Protocol not supported` is gVisor declining one of
`ss`'s queries; the listing is still correct.)

[`start-desktop.sh`](../desktop-image/start-desktop.sh) is idempotent, detaches
everything it starts, and returns once both ports are listening.

## Phase 4: the controller relay

The patched controller serves `GET /api/sandboxes/{id}/vnc`. Prove it with a
WebSocket client that has no browser and no noVNC in it:

```bash
./scripts/05-probe.sh
```

```
==> Through the UI's nginx (the path a browser takes)
handshake: 101 Switching Protocols
first frame: opcode=2 payload="RFB 003.008\n"
OK: VNC server reached through the kagent controller
```

`RFB 003.008` is the greeting x11vnc sends, so that one line shows the whole
chain is connected.

## Phase 5: the UI

Open <http://localhost:18080/desktops>.

- **New desktop** creates one. If there is one Ready desktop template it is
  already chosen; templates without a desktop are not offered.
- **Open** appears for Ready sandboxes whose template carries the
  annotation `kagent.dev/desktop: "true"`. It runs `start-desktop.sh` through
  the process API, then connects noVNC. You do not need to have started the
  desktop yourself.
- The viewer has a status tag and a row of icon buttons: paste, copy, reconnect,
  disconnect and fullscreen. Hover one for its name.
- **Watching / I'm driving** decides who has the mouse and keyboard. Watching
  sends nothing from your side. I'm driving sends your input and blocks the
  agent's until you switch back, disconnect or leave the page.
- **Paste to desktop** sends your clipboard's text to the desktop's clipboard;
  press Ctrl+V there (Shift+Insert in the terminal). **Copy from desktop** brings
  back whatever was last copied inside it. The browser may ask for clipboard
  permission the first time; if it refuses, a text box appears instead.
- In an agent conversation, the monitor icon beside the chat opens the same
  desktop in a side panel. It picks the sandbox the conversation mentions, or
  your newest desktop sandbox, and has a picker to change it.

![Desktops list](images/01-desktops-page.png)

## Phase 6: an agent on the desktop (optional)

```bash
export OPENAI_API_KEY=...        # a real key; keep it out of files
./scripts/07-agent.sh
```

This writes the key into the `kagent-openai` Secret, applies
[`manifests/agent-desktop-operator.yaml`](../manifests/agent-desktop-operator.yaml)
and asks the agent what is on the screen. Open the same sandbox's desktop in the
UI to watch it work. Details: [agent-access.md](agent-access.md).

### Give the desktop to an agent of your own

The step-by-step version, for the UI, YAML and CLI, is in [how-to.md](how-to.md).


There is nothing to attach. Any agent gets the desktop by having the sandbox
tools, a harness that can see, and instructions. Sandboxes come from the one
`desktop` SandboxTemplate, which every agent and person shares.

```yaml
apiVersion: api.kagent.dev/v1alpha3
kind: AgentTemplate
metadata:
  name: my-agent
  namespace: kagent
spec:
  modelConfig:
    name: default-model-config
  systemPrompt: |
    ...your agent's own instructions...
    ...plus the desktop instructions from manifests/agent-desktop-operator.yaml...
  tools:
    - mcp:
        server:
          kind: RemoteMCPServer
          name: kagent-api-agent
        tools: [list_sandboxes, create_sandbox, get_sandbox,
                start_sandbox_process, get_sandbox_process, read_sandbox_outputs,
                read_sandbox_file, write_sandbox_file]
---
apiVersion: api.kagent.dev/v1alpha3
kind: Agent
metadata:
  name: my-agent
  namespace: kagent
spec:
  template:
    ref:
      name: my-agent
  harnessRef:
    name: codex-default      # or claude-default; not kagent-default
```

A sandbox belongs to the person, not the agent: every agent you talk to sees the
same sandboxes you do.

## Private and shared sandboxes

```bash
# shared with all your agents (the default)
kagent sandbox create desktop --request-id a1 --name shared

# only desktop-operator may use it
kagent sandbox create desktop --request-id a2 --name mine --agent desktop-operator

# no agent at all
kagent sandbox create desktop --request-id a3 --name just-me --private
```

The same choice is in the UI under New desktop, Agent access. It applies to
agents bound to the `kagent-api-agent` MCP server, which `07-agent.sh` installs
and `desktop-operator` uses. Why that matters: [agent-access.md](agent-access.md#private-and-shared-sandboxes).

## Where your files go

| Save it in | After suspend and resume | After the sandbox is deleted or expires |
| --- | --- | --- |
| `/data/workspace` | Still there | Gone |
| The browser's profile (`/data/browser/profile`): logins, history, bookmarks | Still there | Gone |
| Anywhere else (`/tmp`, the home folder) | Gone | Gone |

The Terminal and Files launchers open in `/data/workspace`, and the browser
downloads to `/data/workspace/Downloads`.
Sandboxes made by `04-desktop.sh` last 8 hours (`SANDBOX_TTL`), and kagent's
maximum is 24. To keep a file, copy it out:

```bash
kagent sandbox download <id> /data/workspace/report.txt ./report.txt
```

## Is it working?

```bash
./scripts/status.sh
```

It checks, in order: pods, the template, the egress policy, the agent, the
sandbox, the relay on both paths, the desktop's processes, GitHub egress, and
who is driving. Every line should say `ok`.

## Iterating on kagent code

```bash
./scripts/06-redeploy.sh         # rebuild controller + UI, restart both
```

The port-forwards reconnect on their own a few seconds after a rollout. An open
desktop drops and needs Reconnect.

For UI-only work, `cd $KAGENT_REPO/ui && KAGENT_UI_DEV_CONTROLLER_URL=http://127.0.0.1:18083 yarn dev`
proxies `/api` (including the WebSocket) to the port-forwarded controller.

## Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| SandboxTemplate never becomes Ready | `config.sandboxes.guestImage` is empty, or the image is not digest-pinned | `kubectl -n kagent get sandboxtemplate desktop -o yaml` and read the `Ready` condition |
| Probe says `409` | Sandbox is suspended, still creating, or expired | `kagent sandbox get <id>`; resume or recreate |
| Probe says `502`/`503` | Nothing is listening on 6080. Normal after a resume, which starts the sandbox without its desktop | Open the desktop in the UI, or run `start-desktop.sh` in the sandbox |
| The page stays on Disconnected after a resume | An open page does not reconnect by itself | Click Reconnect |
| Probe says `404` | Not your sandbox (different `--user-id`) | Use the creating identity |
| `connection refused` on 18080/18083 right after a rollout | The port-forward is reconnecting to the new pod | Wait a few seconds; if it persists, restart `02-port-forward.sh` |
| The browser shows "This site can't be reached" | The site is not in an `EgressPolicy` the template selects (the lab allows GitHub only) | Add the origin to `manifests/egresspolicy-github.yaml` or another policy |
| The agent says input was not sent | A person is driving, or closed the tab less than three minutes ago | Switch to Watching, wait, or `kagent sandbox exec <id> -- desktop-control agent` |
| "Paste to desktop" does nothing | The browser is waiting on a clipboard permission prompt | Allow it, or deny it to get the text box |
| The agent describes things that are not on screen | It runs on the `kagent` harness, which does not pass images to the model | Use `codex-default` or `claude-default` |
| A file you saved is gone after resume | It was outside `/data/workspace` | Save there; see [Where your files go](#where-your-files-go) |
| Desktop logs | | `kagent sandbox exec <id> -- sh -c 'tail /tmp/desktop/*.log'` |
| Relay logs | | `kubectl -n kagent logs deploy/kagent-controller \| grep desktop` |

## Teardown

```bash
./scripts/99-teardown.sh         # deletes the Kind cluster; leaves the registry
```
