# Architecture

How a browser reaches a desktop running inside a kagent standalone sandbox, and
why it is built this way.

## The path, end to end

```mermaid
flowchart LR
    B["Browser<br/>noVNC client"] -- "WebSocket<br/>/api/sandboxes/{id}/vnc" --> N["UI pod<br/>nginx"]
    N -- "WebSocket<br/>(same path)" --> C["kagent controller<br/>desktop relay"]
    C -- "HTTP CONNECT, mTLS<br/>port 8444" --> R["Substrate router<br/>(atenet-router)"]
    R -- "CONNECT, mTLS" --> T["Worker pod<br/>atunnel"]
    T -- "HTTP + WebSocket<br/>port 6080" --> W["websockify"]
    subgraph S["Sandbox actor (gVisor)"]
        W -- "TCP 127.0.0.1:5900" --> V["x11vnc"]
        V --> X["Xvfb :1<br/>fluxbox, xterm, ..."]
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

## What was already there, and what this lab adds

Already in kagent and Substrate, used unchanged:

- **The Substrate router's CONNECT listener.** Port 8444 on `atenet-router`
  exists to reach an actor port other than the default 80: the client sends
  `CONNECT <name>:<port>` with an `ate-target-actor: <atespace>/<actor>` header,
  and the router carries HTTP inside the tunnel to that port. `kubectl ate proxy
  actor` uses the same listener.
- **The controller's router credentials.** The controller already holds a client
  certificate the router trusts, for the gRPC process and file calls.
- **The sandbox service's authorization.** Owner check, `READY` state check and
  expiry check, as `StartProcess` uses them.
- **nginx's `/api/` location.** It already forwards `Upgrade`/`Connection`.

Added by the patch in [`patches/`](../patches):

| Piece | Where | What it does |
| --- | --- | --- |
| `ActorPortDialer` | `go/core/internal/substrate/router.go` | Dials the router on 8444 with the existing TLS config and performs the `CONNECT` handshake |
| `Service.DialDesktop` | `go/core/internal/service/sandbox/desktop.go` | Authorizes the caller for the sandbox, then opens a tunnel to the fixed desktop port 6080 |
| Relay handler | `go/core/internal/sandboxdesktop/handler.go` | `GET /api/sandboxes/{id}/vnc`: authenticates, checks the origin, and reverse-proxies one WebSocket over the tunnel |
| Annotation key | `go/api/v1alpha3/sandboxtemplate_types.go` | `kagent.dev/desktop: "true"` marks a template as desktop-capable for the UI |
| Sandboxes page and desktop viewer | `ui/` | List/create/delete sandboxes; start the desktop and embed noVNC |

And outside kagent, in this repository: the desktop tools image and its
SandboxTemplate.

## Request sequence

```mermaid
sequenceDiagram
    autonumber
    participant B as Browser (noVNC)
    participant C as Controller
    participant DB as PostgreSQL
    participant R as Substrate router
    participant W as websockify (sandbox)
    participant V as x11vnc (sandbox)

    Note over B,C: Desktop page opens
    B->>C: gRPC-Web StartProcess [start-desktop.sh]
    C->>R: gRPC to guest on port 80
    Note over W,V: Xvfb, fluxbox, x11vnc, websockify start (idempotent)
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
    B->>V: key and pointer events
```

## Design decisions

### Why a CONNECT tunnel, and not the process API

The prompt for this lab suggested two techniques: tunnel through the existing
exec path, or dial the actor's network. Both were evaluated.

The exec path looks attractive because it needs no new connectivity: start
`socat - TCP:127.0.0.1:5900` with stdin enabled, feed it with
`WriteProcessInput`, and read it with `StreamProcessOutput`. It does not survive
contact with the guest's limits. The guest spools every process's output to disk
and **truncates it at 10 MiB per stream** (`DefaultMaxLogBytes` in
`agent-substrate/env`), and it kills processes after one hour. A VNC session
sends 10 MiB of framebuffer data in seconds. kagent also does not expose
`WriteProcessInput` today.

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
run twice. The UI runs it every time the desktop page opens.

## Component responsibilities

This follows the boundaries in kagent's `AGENTS.md`:

- The **transport handler** (`sandboxdesktop`) converts the wire format and calls
  one service operation. It holds no routing knowledge.
- The **sandbox service** owns authorization, state and expiry checks, as it
  does for process and file calls.
- The **Substrate client package** owns how the router is dialed.
- Nothing was added to the **store**, the **CRDs** or the **protobuf API**.

## Agents

An agent reaches the same desktop without VNC, through the sandbox process and
file tools on kagent's MCP server: screenshots out, synthetic input in. It
shares the X display with the person's VNC session. See
[agent-access.md](agent-access.md).
