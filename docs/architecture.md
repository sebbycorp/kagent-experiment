# Architecture

How a person and an agent share a graphical desktop that runs inside a kagent
standalone sandbox, and why it is built this way.

Everything here describes what is running in the lab cluster. What was tested,
and how, is in [findings.md](findings.md).

## The system at a glance

```mermaid
flowchart LR
    subgraph You["Your computer"]
        BR["Browser<br/>kagent UI + noVNC"]
    end

    subgraph K["kagent namespace"]
        UI["UI pod<br/>nginx"]
        CT["Controller<br/>API, MCP, desktop relay"]
        AG["Agent<br/>(desktop-operator)"]
    end

    subgraph ATE["Substrate (ate-system)"]
        RT["Router"]
        EG["Egress gateway"]
    end

    subgraph SB["Sandbox actor (gVisor)"]
        GU["kagent guest<br/>port 80"]
        WS["websockify<br/>port 6080"]
        DE["Desktop<br/>Xvfb, apps"]
    end

    GH["github.com"]

    BR -- "1. watch and drive<br/>WebSocket" --> UI --> CT
    CT -- "CONNECT tunnel :8444" --> RT --> WS --> DE
    AG -- "2. see and act<br/>MCP tools" --> CT
    CT -- "gRPC :443" --> RT --> GU --> DE
    DE -- "3. browse<br/>allowed sites only" --> EG --> GH
```

There are three independent paths into and out of the sandbox, and all three
pass through components that already enforce kagent's rules:

| # | Path | Used by | Carries |
| --- | --- | --- | --- |
| 1 | **Viewing path** | A person's browser | The screen out, mouse and keyboard in, clipboard both ways |
| 2 | **Tool path** | An agent (and the UI, to start the desktop) | Commands in, output and files (including screenshots) out |
| 3 | **Egress path** | Programs inside the sandbox | HTTPS to sites an `EgressPolicy` allows |

Nothing reaches a sandbox port directly. The controller is the only broker for
paths 1 and 2, and the Substrate egress gateway is the only way out for path 3.

## Path 1: the viewing path

```mermaid
flowchart LR
    B["Browser<br/>noVNC client"] -- "WebSocket<br/>/api/sandboxes/{id}/vnc" --> N["UI pod<br/>nginx"]
    N -- "WebSocket<br/>(same path)" --> C["kagent controller<br/>desktop relay"]
    C -- "HTTP CONNECT, mTLS<br/>port 8444" --> R["Substrate router"]
    R -- "CONNECT, mTLS" --> T["Worker pod<br/>atunnel"]
    T -- "HTTP + WebSocket<br/>port 6080" --> W["websockify"]
    subgraph S["Sandbox"]
        W -- "TCP 127.0.0.1:5900" --> V["x11vnc"]
        V --> X["Xvfb :1"]
    end
```

| Hop | Protocol | Who authenticates whom |
| --- | --- | --- |
| Browser → nginx | WebSocket over the UI origin | Whatever fronts the UI (nothing in this lab; oauth2-proxy in a real install) |
| nginx → controller | WebSocket, HTTP/1.1 | The controller's normal authenticator, the same one gRPC-Web and `/mcp` use |
| controller → router | HTTP `CONNECT` inside TLS on port 8444 | mTLS: the router only admits the controller's SPIFFE ID |
| router → worker (atunnel) | `CONNECT` inside mTLS | Substrate-internal pod identities |
| atunnel → websockify | Plain HTTP, then WebSocket, on port 6080 | None; nothing else can reach that port |
| websockify → x11vnc | Raw RFB over loopback TCP | None (`-nopw`, loopback only) |

The RFB bytes are never interpreted between the browser and websockify. The
controller, the router and atunnel each copy an opaque upgraded stream.

### Opening a desktop

```mermaid
sequenceDiagram
    autonumber
    participant B as Browser (noVNC)
    participant C as Controller
    participant DB as PostgreSQL
    participant R as Substrate router
    participant W as websockify (sandbox)
    participant V as x11vnc (sandbox)

    Note over B,C: Desktop page or chat panel opens
    B->>C: gRPC-Web StartProcess [start-desktop.sh]
    C->>R: gRPC to guest on port 80
    Note over W,V: Xvfb, fluxbox, bar, x11vnc, websockify start (idempotent)
    B->>C: GET /api/sandboxes/{id}/vnc (Upgrade: websocket)
    C->>C: authenticate, check Origin
    C->>DB: load sandbox for this owner, state READY, not expired
    C->>R: CONNECT session-{id}:6080 + ate-target-actor (mTLS, :8444)
    R-->>C: 200 Connection established
    C->>W: GET /websockify (Upgrade: websocket), credentials stripped
    W-->>C: 101 Switching Protocols
    C-->>B: 101 Switching Protocols
    W->>V: TCP connect 127.0.0.1:5900
    V-->>B: "RFB 003.008" ... framebuffer updates
    B->>C: StartProcess [desktop-control human or agent]
    B->>V: key and pointer events (only while "I'm driving")
```

## Path 2: the tool path (agents)

An agent does not use VNC. It uses the sandbox tools kagent already exposes on
its `kagent-api` MCP server, which call the same sandbox service as the CLI and
the UI.

```mermaid
sequenceDiagram
    autonumber
    participant U as Person (chat)
    participant A as Agent (Codex harness)
    participant C as Controller (MCP)
    participant G as Guest (sandbox)
    participant X as X display :1

    U->>A: "Open the browser and tell me what you see"
    A->>C: list_sandboxes
    C-->>A: the person's READY desktop sandbox
    A->>C: start_sandbox_process [sh -c "setsid nohup lab-browser ... &"]
    C->>G: StartProcess
    G->>X: browser window appears, or a new tab if it is open
    A->>C: start_sandbox_process [desktop-screenshot]
    G->>X: scrot captures the screen to /data/workspace/screenshot.png
    A->>C: read_sandbox_file screenshot.png
    C-->>A: PNG, as an image the model can see
    A->>C: start_sandbox_process [xdotool mousemove X Y click 1]
    G->>X: synthetic click (refused if a person is driving)
    A-->>U: what it did and what the screenshot showed
```

Three things make this work, and each is a place it can fail:

- **The tools.** The agent's template binds the sandbox tools from `kagent-api`.
- **The harness.** The model only sees screenshots on harnesses that pass tool
  images to it. The default `kagent` harness shows them to the human in chat and
  withholds them from the model, so that agent acts blind and invents what is on
  screen. The lab uses `codex-default`.
- **The image.** `scrot`, `xdotool`, `xclip` and the `desktop-*` helpers are
  installed in the tools image; the agent's prompt tells it how to use them.

Details and the test results: [agent-access.md](agent-access.md).

## Path 3: the egress path

A sandbox has no outbound network by default. The `desktop` SandboxTemplate
selects one `EgressPolicy`, `github`, so programs inside can reach GitHub and
nothing else.

```mermaid
flowchart LR
    FF["Chromium / curl / git<br/>in the sandbox"] -- "HTTPS" --> EG["Substrate egress gateway<br/>terminates TLS, checks policy"]
    EG -- "allowed: github.com,<br/>*.githubassets.com, ..." --> GH["GitHub"]
    EG -. "anything else: refused" .-> XX["other sites"]
```

The gateway intercepts TLS, so clients must trust its certificate authority.
kagent mounts that trust bundle at `/run/kagent/egress/trust-bundle.pem` and
points the usual environment variables at it, which covers `curl` and `git`.
Chromium ignores those variables and trusts the user's NSS database instead,
so the browser launcher imports the bundle with `certutil` before first start.

## Inside the sandbox

kagent replaces the image's entrypoint with its own guest, so the sandbox boots
with exactly one process. Everything else is started on demand by
`start-desktop.sh`, through the process API.

```mermaid
flowchart TB
    subgraph SB["Sandbox, all as user 65532"]
        G["kagent-sandbox-guest<br/>port 80: process and file API"]

        subgraph Started["Started by start-desktop.sh"]
            X["Xvfb<br/>display :1, 1280x800"]
            F["fluxbox<br/>window manager"]
            P1["tint2<br/>bar: windows + clock"]
            P2["tint2<br/>centered launchers"]
            V["x11vnc<br/>127.0.0.1:5900"]
            AC["autocutsel x2<br/>clipboard bridge"]
            W["websockify<br/>0.0.0.0:6080"]
        end

        subgraph Apps["Started by a click or by the agent"]
            T["Terminal (xterm)"]
            BW["Browser (Chromium)"]
            FM["Files (pcmanfm)"]
        end

        subgraph Tools["Run per call"]
            S["desktop-screenshot (scrot)"]
            XD["xdotool wrapper"]
            CB["desktop-clipboard (xclip)"]
            DC["desktop-control"]
        end
    end

    G --> Started
    G --> Tools
    V --> X
    W --> V
    Apps --> X
    Tools --> X
```

### Where files live

| Location | Survives suspend and resume | Survives delete or expiry |
| --- | --- | --- |
| `/data/workspace` (the durable volume) | Yes (tested) | No |
| `/tmp`, including the desktop's logs and the control marker | No (tested) | No |
| `/data/browser/profile` (the browser's logins, history, bookmarks) | Yes (tested) | No |
| `/home/nonroot` | No by design: it is part of the image (not tested for this folder) | No |

The Terminal and Files launchers open in `/data/workspace`, and the browser
downloads to `/data/workspace/Downloads`. Resume starts a fresh
guest, so the desktop's processes are gone too; the UI starts them again when
the desktop is opened. To keep a file beyond the sandbox, copy it out with
`kagent sandbox download`.

## Sharing the desktop between a person and an agent

Both attach to the same X display, so both can move the same mouse. Two small
mechanisms keep that orderly.

### Who is driving

```mermaid
stateDiagram-v2
    [*] --> Agent: sandbox starts or resumes
    Agent --> Human: person picks "I'm driving"
    Human --> Agent: person picks "Watching", disconnects, or leaves the page
    note right of Agent
        Viewer is view-only.
        Agent's xdotool works.
    end note
    note right of Human
        Viewer sends input.
        Agent's xdotool exits 75.
    end note
```

- The viewer sets noVNC's view-only flag, which is what stops or allows the
  **person's** input.
- The viewer also runs `desktop-control human` or `desktop-control agent` in the
  sandbox. That writes or removes a marker file, `/tmp/desktop/human-control`.
- A wrapper named `xdotool`, ahead of the real one on `PATH`, checks the marker.
  While it exists the wrapper refuses anything that sends input or changes a
  window, including chained subcommands, script files and stdin, and prints a
  message telling the agent to stop and wait. Read-only queries still work.

This is a convention inside the image, not a kagent permission. Everything in
the sandbox runs as one user, so a process could bypass it. It keeps a
well-behaved agent out of the person's way; it is not a security boundary.

### Clipboard

| Direction | How |
| --- | --- |
| Your computer → desktop | noVNC sends the text over VNC; x11vnc puts it on the X selections |
| Desktop → your computer | Applications copy to the X `CLIPBOARD` selection; `autocutsel` mirrors it to the cut buffer VNC reads; noVNC raises a clipboard event |
| Agent | `desktop-clipboard get` and `set`, which use `xclip` on the same selections |

Plain text only. The clipboard is one shared thing: whatever you paste to the
desktop, the agent can read.

### The desktop inside a conversation

kagent has no link between a conversation and a sandbox; they are independent
resources that share only an owner. The chat panel infers one:

1. Load the caller's sandboxes; keep those that are `READY` and whose template
   has the annotation `kagent.dev/desktop: "true"`.
2. Scan the conversation, newest first, for sandbox IDs (in message text and in
   tool-call arguments and results). The first that matches wins.
3. Otherwise use the newest eligible sandbox.
4. Keep that choice until the person changes it in the picker.

## Identity and ownership

A sandbox belongs to one identity. Every path above checks it:

- The viewing path and the tool path both end in the sandbox service, which
  loads the sandbox **for the caller** and refuses anyone else (404).
- An agent calling the sandbox tools acts as the person talking to it. That is
  why the agent finds the person's sandbox, and why a sandbox the agent creates
  appears on that person's Sandboxes page.
- By default a sandbox is not tied to an agent: every agent the person talks to
  sees it. A sandbox can instead be restricted, at creation, to a list of
  agents. See [agent access](#agent-access) below.
- Agent share links grant no sandbox access, so the shared-conversation page has
  no desktop panel.

In this lab kagent runs in `insecure` auth mode and everyone is
`admin@kagent.dev`. The ownership model is real; the identities are not.

### Agent access

```mermaid
flowchart LR
    A["Agent runtime"] -- "MCP call with any<br/>Authorization header" --> EG["Egress gateway"]
    EG -- "header replaced by the<br/>agent's signed token" --> C["Controller"]
    C -- "verify token, load conversation" --> ID["owner = conversation's creator<br/>agent = the Agent it runs"]
    ID --> S{"Sandbox service"}
    S -- "owned by owner AND<br/>agent admitted" --> OK["allowed"]
    S -- "otherwise" --> NO["not found"]
    P["Person (UI, CLI)"] -- "own identity" --> S
```

A sandbox stores `agent_access`: unrestricted, or restricted to a list of
agents. The sandbox service resolves every caller to an owner and, for an agent,
to the Agent it is. A person is admitted to their own sandboxes always. An agent
is admitted to its owner's sandboxes that are unrestricted or that list it. The
check sits in the one function every sandbox operation goes through, so listing,
reading, lifecycle, processes, files and the desktop relay are all covered.

An agent's permission is never wider than its owner's: the authorizer asks the
question as the owner first, and the access list can only narrow the answer.

This reverses one upstream decision on purpose. kagent's authorizer refused
verified agent callers any sandbox access, expecting agents to reach sandboxes
with the user's own credentials. That model cannot tell agents apart, which is
exactly what an access list needs.

## What already existed, and what this lab adds

Already in kagent and Substrate, used unchanged:

- **The Substrate router's CONNECT listener** (port 8444), whose purpose is
  reaching an actor port other than the default 80.
- **The controller's router credentials**: a client certificate the router
  trusts.
- **The sandbox service's authorization**: owner, `READY` state and expiry.
- **The process and file APIs**, over gRPC and MCP.
- **nginx's `/api/` location**, which already forwards WebSocket upgrades.
- **`EgressPolicy`** and the egress gateway.
- **The agent harnesses** and the `kagent-api` MCP server.

Added to kagent by the patch in [`patches/`](../patches):

| Piece | Where | What it does |
| --- | --- | --- |
| `ActorPortDialer` | `go/core/internal/substrate/router.go` | Dials the router on 8444 with the existing TLS config and performs the `CONNECT` handshake |
| `Service.DialDesktop` | `go/core/internal/service/sandbox/desktop.go` | Authorizes the caller for the sandbox, then opens a tunnel to the fixed desktop port 6080 |
| Relay handler | `go/core/internal/sandboxdesktop/handler.go` | `GET /api/sandboxes/{id}/vnc`: authenticates, checks the origin, and reverse-proxies one WebSocket over the tunnel |
| Agent access | `proto/kagent/api/v1/sandboxes.proto`, `go/core/internal/service/sandbox/service.go`, `go/core/internal/runtimeauth/authorizer.go` | `agent_access` on a sandbox; the service resolves the calling Agent and applies it; verified agent callers may use sandboxes as far as their owner may |
| Annotation key | `go/api/v1alpha3/sandboxtemplate_types.go` | `kagent.dev/desktop: "true"` marks a template as desktop-capable for the UI |
| Sandboxes page | `ui/src/pages/sandboxes/` | List, create and delete sandboxes; open a desktop |
| Desktop viewer | `ui/src/components/sandbox-desktop/` | noVNC session, Watching / I'm driving, clipboard, fullscreen |
| Chat panel | `ui/src/components/sandbox-desktop/ConversationDesktopPanel.tsx` | The same viewer beside an agent conversation |

Added outside kagent, in this repository:

| Piece | Where |
| --- | --- |
| Desktop tools image | [`desktop-image/`](../desktop-image) |
| `SandboxTemplate`, `EgressPolicy`, and the `desktop-operator` agent | [`manifests/`](../manifests) |
| Install and verification scripts | [`scripts/`](../scripts) |

The protobuf API gains one message and two fields (sandbox agent access). No
change to CRDs, SQL, Helm templates, nginx config, the sandbox guest, or
Substrate. The access setting needs no migration: a sandbox's record is stored
as its whole protobuf message.

## Design decisions

### Why a CONNECT tunnel, and not the process API

Two techniques were considered for the viewing path: tunnel through the
existing exec API, or reach the sandbox port through the router.

The exec path looks attractive because it needs no new connectivity: start
`socat - TCP:127.0.0.1:5900` with stdin enabled, feed it with
`WriteProcessInput`, and read it with `StreamProcessOutput`. It does not survive
the guest's limits. The guest spools every process's output to disk and
**truncates it at 10 MiB per stream**, and it kills processes after one hour. A
VNC session sends 10 MiB of framebuffer data in seconds. kagent also does not
expose `WriteProcessInput` today.

The router's CONNECT listener is the supported way to reach a non-default actor
port, needs no change to Substrate or to the guest, and has no byte limit.

### Why websockify stays in the sandbox

The router documents that only HTTP(S) is supported inside a CONNECT tunnel, not
raw TCP: it parses the inner bytes as HTTP so that every request can resume and
re-route the actor. So the thing listening on the sandbox port has to speak
HTTP. websockify does (HTTP upgrade to WebSocket, then RFB), which also means
the controller relays a standard WebSocket and never needs to understand RFB.

### Why the port is fixed

`DialDesktop` only ever dials port 6080. A caller cannot pass a port. An
endpoint that proxied to an arbitrary sandbox port would be a general tunnel
into the workload and deserves its own API and policy review; a desktop needs
exactly one port.

### Why credentials are stripped at the controller

The sandbox runs untrusted code. The relay forwards only the WebSocket
handshake headers (`Connection`, `Upgrade`, `Sec-WebSocket-*`). The caller's
`Authorization` header and cookies stop at the controller, so a process
listening on 6080 in the sandbox never sees them. A unit test asserts this.

### Why there is an Origin check

Browsers do not apply the same-origin policy to WebSockets and they attach
cookies to cross-site WebSocket handshakes. Behind a cookie-based auth proxy,
any web page could otherwise open the user's sandbox desktop. The handler
rejects a request whose `Origin` names a different host than the request's
`Host`.

### Why the desktop is started by exec, not by the image

kagent replaces the image's `ENTRYPOINT`/`CMD` with its own guest binary, and
`SandboxTemplate` has no startup command by design. The golden snapshot is also
taken with only the guest running. So the desktop is a set of ordinary
processes started on demand through `StartProcess`, by a script that is safe to
run twice. The UI runs it every time a desktop is opened.

### Why the agent uses screenshots and xdotool, not VNC

The agent already has a way to run commands and read files in the sandbox. A
screenshot is a file and a click is a command, so nothing new had to be exposed
to give it eyes and hands. Speaking RFB from the agent would mean a VNC client
inside the harness and a second consumer of the relay. The cost is speed: every
look and every click is a separate tool call.

### Why Chromium, and why one launcher

Google Chrome has no Linux ARM build, so on an Apple Silicon host the browser is
Chromium, the same engine. Its own sandbox cannot start under gVisor as an
unprivileged user, so it runs with `--no-sandbox`; the kagent sandbox is the
isolation boundary.

Everything that opens the browser, whether a click on the bar, the right-click
menu or the agent, goes through one script, `lab-browser`. The first call starts
Chromium; a later call hands its URL to the running window as a new tab and
exits. That is what lets a person and an agent share one browser, with its tabs
and logins, instead of the agent failing or starting a second copy. The script
also keeps the profile on the durable volume, clears the profile lock a suspend
leaves behind, and imports kagent's egress certificate before the first start.

### Why the take-over lock lives in the image

kagent has no concept of "who is driving a desktop", and adding one means a new
API and state in the sandbox service. A marker file and a wrapper script give
the behaviour with no kagent change, at the price of being a convention rather
than an enforced permission. The upgrade path is in
[upstreaming.md](upstreaming.md).

## Component responsibilities

This follows the boundaries in kagent's `AGENTS.md`:

- The **transport handler** (`sandboxdesktop`) converts the wire format and calls
  one service operation. It holds no routing knowledge.
- The **sandbox service** owns authorization, state and expiry checks, as it
  does for process and file calls.
- The **Substrate client package** owns how the router is dialed.
- Nothing was added to the **store** or the **CRDs**. The **protobuf API** gains
  the sandbox agent access message; the rule itself lives in the sandbox service.
