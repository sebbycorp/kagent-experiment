# kagent desktops — lab

A working lab that gives kagent **desktops**: graphical Linux machines that a
person and an AI agent can share. You open one from the Desktops page in the kagent UI, or beside
your conversation with an agent; the agent sees the same screen and can drive
it; and you decide who has the mouse.

![An agent conversation in kagent with a desktop beside it, showing Chromium on GitHub](docs/images/05-chat-panel.png)

![Creating a desktop in kagent, reaching GitHub from its terminal while example.com is blocked, opening Chromium, and switching between Watching and I'm driving](docs/images/06-demo.gif)

*A person driving a new desktop, recorded on kagent 1.1.1. Waits are shortened.*

**Status: works end to end on Kind, lab quality.** Rebuilt from nothing and
verified on 2026-12-27 against kagent v1.1.1 and Substrate v1.1.0, on an arm64
Mac with the gVisor sandbox class. An agent driving a desktop with a real model
was last run on 2026-12-03, on the version before 1.1.1. See
[what was verified](docs/findings.md#rebuild-on-kagent-111) and the
[security review](docs/security.md) before using it for anything real.

## What it does

| Capability | In short |
| --- | --- |
| **Desktop in the browser** | A Linux desktop, each in its own sandbox, shown in the kagent UI through noVNC. Files, Browser (Chromium) and Terminal on the bottom bar |
| **Desktop in the chat** | The same desktop opens in a side panel beside any agent conversation |
| **Agent access** | An agent sees the screen through screenshots and acts with synthetic mouse and keyboard input, using kagent's existing sandbox tools |
| **Take over and hand back** | "Watching" or "I'm driving": while you drive, the agent's input is refused and it is told to wait |
| **Copy and paste** | Text clipboard between your computer and the desktop, both ways; the agent can read and set it too |
| **Private or shared** | Each sandbox is shared with all your agents, or restricted to the agents you choose (or none). Change it at any time |
| **Lifetime you can extend** | Choose how long a desktop lives when you create it. It warns you ten minutes before it is deleted, with a button to add an hour |
| **Controlled network** | No outbound access by default; the lab allows GitHub only |
| **Tools included** | vim, nano, git, `gh`, curl, wget, jq, ripgrep, Python with pip and venv, make |

**Desktop or sandbox?** The UI says *desktop*. Underneath, a desktop is a kagent
`Sandbox` whose template has a graphical screen, and kagent's own names are kept:
the API, the CLI (`kagent sandbox`), the agent tools (`create_sandbox`) and the
`SandboxTemplate` resource.

## Architecture

```mermaid
flowchart LR
    subgraph You["Your computer"]
        BR["Browser<br/>kagent UI + noVNC"]
    end

    subgraph K["kagent"]
        UI["UI<br/>nginx"]
        CT["Controller<br/>API, MCP tools,<br/>desktop relay"]
        AG["Agent"]
    end

    subgraph ATE["Substrate"]
        RT["Router"]
        EG["Egress gateway"]
    end

    subgraph SB["Sandbox (gVisor)"]
        GU["kagent guest<br/>:80"]
        WS["websockify<br/>:6080"]
        DE["Desktop<br/>Xvfb + apps"]
    end

    GH["github.com"]

    BR -- "1 watch and drive<br/>(WebSocket)" --> UI --> CT
    CT -- "CONNECT tunnel" --> RT --> WS --> DE
    AG -- "2 see and act<br/>(MCP tools)" --> CT
    CT -- "gRPC" --> RT --> GU --> DE
    DE -- "3 browse<br/>(allowed sites)" --> EG --> GH
```

Nothing reaches a sandbox port directly. There are three paths, and each one
goes through a component that already enforces kagent's rules.

### 1. The viewing path: a person watches and drives

The browser opens a WebSocket to a new controller endpoint,
`GET /api/sandboxes/{id}/vnc`. The controller checks that the sandbox is yours,
ready and unexpired, exactly as it does for running a command. It then opens an
HTTP `CONNECT` tunnel through the Substrate router to port 6080 in the sandbox
and relays the WebSocket over it. Inside, `websockify` bridges to `x11vnc`,
which exports an `Xvfb` display.

The router already had a listener for reaching a non-default sandbox port, and
the controller already held credentials for it, so **Substrate and the sandbox
guest are unchanged**. The caller's credentials are stripped before anything
reaches the sandbox, and requests from another site are refused.

### 2. The tool path: an agent sees and acts

The agent does not use VNC. It uses the sandbox tools kagent already exposes to
agents: it runs `desktop-screenshot` and reads the image back to see, and runs
`xdotool` to click and type. Both attach to the same display the person is
watching, so each sees what the other does.

Two details decide whether this works:

- **The harness.** The model only receives screenshots on harnesses that pass
  tool images to it (Codex, Claude). On the default `kagent` harness the agent
  can act but cannot see, and will make up what is on screen.
- **Identity.** The controller has to know *which agent* is calling to apply a
  sandbox's access list. For calls to the controller, the egress gateway
  replaces an agent's `Authorization` header with that agent's signed token; the
  controller verifies it and resolves the conversation, the Agent, and the
  person it acts for. Agents that use sandboxes are bound to an MCP server entry
  that sends that header.

### 3. The egress path: the sandbox reaches the internet

A sandbox has no outbound network by default. The desktop template selects one
`EgressPolicy`, so programs inside reach GitHub and nothing else. The gateway
intercepts TLS, so the browser is told to trust kagent's egress certificate.

### Inside the sandbox

kagent replaces the image's entrypoint with its own guest, so a sandbox boots
with one process. The desktop is a set of ordinary processes started on demand
by one idempotent script: `Xvfb`, a window manager, the bar, `x11vnc`, a
clipboard bridge and `websockify`. The UI runs that script whenever a desktop is
opened, which is also how it comes back after a suspend.

Files under `/data/workspace` and the browser's profile survive suspend and
resume. Everything is gone when the sandbox is deleted or expires.

### Sharing one desktop

| Mechanism | How it works | Strength |
| --- | --- | --- |
| **Who is driving** | The viewer goes view-only or not, and marks the sandbox; a wrapper around `xdotool` refuses the agent's input while a person drives | A convention inside the image, not a kagent permission |
| **Clipboard** | noVNC and `x11vnc` carry text in; `autocutsel` bridges text out | Plain text; shared with the agent |
| **Which sandbox the chat shows** | The panel finds sandbox IDs in the conversation, else your newest desktop sandbox, with a picker | A guess; kagent has no such link |
| **Which agents may use a sandbox** | An access list stored on the sandbox and enforced in the sandbox service | Enforced by the controller, for identified agents |

The full picture, with sequence diagrams and the reasoning behind each choice,
is in **[docs/architecture.md](docs/architecture.md)**.

## What was changed, and where

| Where | Change |
| --- | --- |
| kagent controller | The desktop relay endpoint; a tunnel dialer for the router; agent access on sandboxes; agents identified on the sandbox tools |
| kagent UI | A Desktops page; the desktop viewer; the chat side panel; the agent access option |
| kagent API | One new message and two fields for sandbox agent access (additive) |
| This repository | The desktop image, the `SandboxTemplate`, `EgressPolicy`, MCP server entry and agent, and the scripts |
| Not changed | Substrate, the sandbox guest, CRDs, the database schema |

The kagent changes are the patches in [`patches/`](patches), on top of the `v1.1.1`
tag. The branch
[`feat/sandbox-desktop-vnc`](https://github.com/sebbycorp/kagent/tree/feat/sandbox-desktop-vnc)
of a fork holds the previous version, on `83dab32e`: no rename, no 1.1.1. No pull request has been opened against kagent.

## Documentation

| Document | What it covers |
| --- | --- |
| [docs/architecture.md](docs/architecture.md) | The whole system: paths, what runs in the sandbox, storage, sharing, identity, design decisions |
| [docs/setup-guide.md](docs/setup-guide.md) | Rebuild the lab from nothing, phase by phase, with troubleshooting |
| [docs/how-to.md](docs/how-to.md) | Step by step: make an agent desktop-capable and give it a sandbox, in the UI, YAML or CLI |
| [docs/agent-access.md](docs/agent-access.md) | How an agent uses the desktop; taking over; private and shared sandboxes |
| [docs/security.md](docs/security.md) | Security review: what is open, accepted and mitigated |
| [docs/findings.md](docs/findings.md) | What was tested and how, what was learned, known limitations |
| [docs/kagent-changes.md](docs/kagent-changes.md) | PR-style description of the kagent changes |
| [docs/upstreaming.md](docs/upstreaming.md) | What a real kagent contribution would still need |

| Directory | Contents |
| --- | --- |
| [`desktop-image/`](desktop-image) | Dockerfile, start script, launchers and helpers for the desktop image |
| [`manifests/`](manifests) | `SandboxTemplate`, `EgressPolicy`, the identified MCP server entry, the `desktop-operator` agent, and an example agent to copy |
| [`scripts/`](scripts) | Numbered scripts for each phase, a status check, and a raw WebSocket probe |
| [`patches/`](patches) | The kagent changes, whole and split into controller and UI |

## Quick start

Needs Docker (about 8 GB free memory), kind 0.33+, kubectl, helm, Go 1.27+ and
make. Full walkthrough in the [setup guide](docs/setup-guide.md).

```bash
# 1. kagent at the tested commit, with the patch applied
git clone https://github.com/kagent-dev/kagent.git ~/src/kagent-vnc-lab/kagent
cd ~/src/kagent-vnc-lab/kagent && git checkout v1.1.1
git apply /path/to/kagent-experiment/patches/kagent-sandbox-desktop.patch

# 2. Cluster, Substrate, kagent (builds the controller and UI, pulls the rest)
cd /path/to/kagent-experiment
./scripts/01-cluster-and-install.sh

# 3. In a second terminal, leave this running
./scripts/02-port-forward.sh

# 4. Desktop image + SandboxTemplate, then a sandbox with the desktop started
./scripts/03-desktop-image.sh
./scripts/04-desktop.sh

# 5. Prove the relay without a browser, then use the UI
./scripts/05-probe.sh
open http://localhost:18080/desktops      # click "Open"

# 6. Optional: an agent that operates the desktop (needs a real model key)
export OPENAI_API_KEY=...                  # never commit it
./scripts/07-agent.sh

# Any time: check that everything is working
./scripts/status.sh
```

## Known limitations (short version)

- **The lab runs kagent with authentication off**, and VNC has no password.
  Access control is the controller's sandbox ownership check, nothing more.
- **Agent access needs the agent to be identified.** It applies to agents bound
  to the `kagent-api-agent` MCP server. With authentication off, an agent bound
  to the stock `kagent-api` is seen as you and sees every sandbox.
- **The take-over lock is cooperative.** It blocks the agent's normal input
  tool; it is not a kagent permission, and closing the browser tab while driving
  keeps the agent waiting for up to three minutes.
- **An agent on the default `kagent` harness cannot see screenshots** and will
  invent what is on screen. Use the Codex or Claude harness.
- **The browser reaches GitHub only**, and runs with its own sandbox off.
- **Suspend and resume stop the desktop.** `/data` survives; processes do not.
  The page offers Resume, and starts the desktop again by itself after one.
- **Bearer-token deployments cannot authenticate the desktop WebSocket**
  (browsers cannot set headers on one). Cookie or proxy authentication works.
- **Fixed 1280x800 screen**, scaled in the browser; text-only clipboard; no audio.

The full list, with what each would take to fix, is in
[docs/findings.md](docs/findings.md#known-limitations).
