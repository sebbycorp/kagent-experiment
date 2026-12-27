# kagent changes (PR-style description)

Base: `kagent-dev/kagent` `v1.1.1`. Full diff:
[`patches/kagent-sandbox-desktop.patch`](../patches/kagent-sandbox-desktop.patch)
(most of it UI, fixtures, generated code and `yarn.lock`). The branch
[`feat/sandbox-desktop-vnc`](https://github.com/sebbycorp/kagent/tree/feat/sandbox-desktop-vnc)
of a fork holds the previous version, on `83dab32e`: no rename, no 1.1.1. No pull request has been
opened against kagent.

## feat(sandbox): relay a sandbox desktop to the browser over WebSocket

### Summary

Adds `GET /api/sandboxes/{id}/vnc`, a WebSocket endpoint on the controller that
relays to port 6080 inside a standalone sandbox through the Substrate router's
CONNECT listener, and a Desktops page in the UI with an embedded noVNC viewer.

The protobuf API gains sandbox agent access (additive). One line of the
nginx config changes (the UI forwards the browser's Host). No change to CRDs,
SQL, the sandbox guest, or Substrate.

### Controller (`go/`: 4 existing files touched, 4 new files)

| File | Change |
| --- | --- |
| `core/internal/substrate/router.go` | New `ActorPortDialer`: dials `<router host>:8444` with the same CA and client certificate as `RouterTransport`, sends `CONNECT <actor>:<port>` with the caller's headers, and returns the tunnel as a `net.Conn`. Refuses a non-https router URL. |
| `core/internal/substrate/router_connect_test.go` | New. The handshake sends the route and passes later bytes both ways (including bytes that arrive with the response); a refused CONNECT is an error. |
| `core/internal/service/sandbox/guest.go` | Refactor only: `GuestDialer.headers` and `Service.guestTarget` are extracted from `context` and `guestAccess` so the gRPC path and the desktop path share one authorization and one routing-header builder. `GuestDialer` also holds an `ActorPortDialer`. |
| `core/internal/service/sandbox/desktop.go` | New `Service.DialDesktop(ctx, sandboxID)`: requires `update` on the sandbox (same as `StartProcess`), requires `READY` and unexpired, dials the fixed `DesktopPort = 6080`, and sets the connection deadline to the sandbox's expiry. |
| `core/internal/sandboxdesktop/handler.go` | New package. Authenticates with the shared `AuthnMiddleware`; answers a non-upgrade request with `426`; rejects a foreign `Origin` with `403`; maps service errors to HTTP statuses; then reverse-proxies one request over the tunnel to `/websockify`, forwarding only the WebSocket handshake headers. |
| `core/internal/sandboxdesktop/handler_test.go` | New. Bytes relay both ways and the caller's `Authorization`/`Cookie` do not reach the sandbox; plain GET gets `426` without dialing; cross-site origin gets `403` without dialing; a service denial is returned as `403`. |
| `core/pkg/app/app.go` | Registers the route on the existing HTTP mux (two lines). |
| `api/v1alpha3/sandboxtemplate_types.go` | Adds the constant `SandboxTemplateDesktopAnnotation = "kagent.dev/desktop"`. No schema change. |

Status codes: `101` on success; `400` bad id; `401`; `403` denied or foreign
origin; `404` not the caller's sandbox; `409` not ready, suspended or expired;
`426` not a WebSocket request; `502`/`503` nothing answering on the desktop port.

### UI (`ui/`)

| Area | Change |
| --- | --- |
| Dependency | `@novnc/novnc` 1.7.0 (pinned) and `@types/novnc__novnc`. noVNC is lazy-loaded into its own chunk (about 57 kB gzipped), not the main bundle. |
| API layer | Five operations following the existing registry: `sandboxes.list`, `.get`, `.create`, `.delete`, `.startDesktop`. `startDesktop` calls `ProcessService.StartProcess` with `/usr/local/bin/start-desktop.sh` and polls `GetProcess` until exit, sending the `kagent-sandbox-id` metadata header on each call. |
| `src/api/sandboxDesktopUrl.ts` | Builds the `ws:`/`wss:` URL from the API base, so a re-pointed API or a UI base path moves the desktop with it. |
| `src/pages/desktops/` | `DesktopsPage` (list, state, expiry, delete; leaves out sandboxes whose template has no desktop), `NewDesktopDialog` (desktop templates only, the only Ready one preselected, stable request id across retries), `DesktopPage`. |
| `src/components/sandbox-desktop/` | `DesktopViewer` (the only noVNC importer; `scaleViewport` on, `resizeSession` off, disconnects on unmount) and `DesktopSession` (start, connect, status, Reconnect, Disconnect, fullscreen, 20 s connect timeout). |
| Routing and nav | `/desktops` and `/desktops/:id`; a "Desktops" nav entry. |
| Feature gate | "Open" is offered only for a `READY` sandbox whose template has `kagent.dev/desktop: "true"`. The desktop page re-checks this for typed URLs. |
| Mock mode | Fakes and fixtures for the new operations, and the desktop page states that there is no desktop in mock mode rather than pretending. |
| `vite.config.ts` | `ws: true` on the dev server's `/api` proxy. |
| Take-over toggle | `DesktopSession` has Watching / I'm driving. It sets noVNC's `viewOnly` and calls the new `sandboxes.setDesktopControl` operation, which runs `desktop-control human` or `desktop-control agent` in the sandbox. Hands back on disconnect, dropped connection and unmount, and repeats a driving claim every 45 s so the sandbox can drop it when the tab is closed. |
| Clipboard | Paste to desktop (`rfb.clipboardPasteFrom`, with a text-box fallback when the browser refuses clipboard read) and Copy from desktop (RFB `clipboard` event). |
| Chat panel | `ConversationDesktopPanel`, lazy-loaded from a monitor icon on `AgentConversationPage`. Picks the sandbox by scanning the transcript (text and tool payloads) for the caller's desktop sandbox IDs, else the newest; has a picker. Takes two thirds of the width beside the chat. Not on the shared-conversation page. |

### Sandbox agent access

| File | Change |
| --- | --- |
| `proto/kagent/api/v1/sandboxes.proto` (+ generated Go and TypeScript) | New `SandboxAgentAccess { restricted, agents }`; `agent_access` on `Sandbox` and `CreateSandboxRequest`; `UpdateSandbox`, which moves the expiry or replaces the agent access. Additive. |
| `core/internal/service/sandbox/service.go` | Every operation resolves a `caller`: an owner, and for a verified runtime caller the Agent it is. `authorized` and `List` refuse or hide sandboxes that do not admit that Agent. An agent creating a restricted sandbox is the only agent admitted. |
| `core/internal/database/sandboxes.go` | `UpdateSandbox`, under the row lock. Refuses a sandbox that has expired or is being deleted, and cuts the lifetime to the operator's maximum since creation. Only the creator calling directly may use it; the service refuses agents. |
| `core/internal/service/sandbox/guest.go` | A runtime caller's credential is not forwarded to the router. An agent's open call is authorized again every five seconds, and ended once it is no longer admitted. `DialDesktop` refuses agents. |
| `core/internal/runtimeauth/authorizer.go` | Verified agent callers may use `Sandbox` and read `SandboxTemplate`, exactly as far as their Session's creator may. **This reverses an upstream test that denied agents sandbox access.** |
| `core/internal/mcp/sandboxes.go` | `create_sandbox` takes `private`. |
| `core/cli/internal/commands/sandbox/sandbox.go` | `--agent` (repeatable) and `--private` on `sandbox create`; `sandbox update` with those, `--all-agents` and `--ttl`. |
| `core/pkg/app/app.go` | Wires the calling-Agent resolver into the sandbox service. |
| UI | Agent access and lifetime in the New desktop dialog and a Settings dialog, a warning before expiry, Resume, automatic reconnection, an "Agent access" column, and a marker in the chat panel's picker. |
| Tests | `access_test.go` for the admission rules; `authorizer_test.go` for agents following their owner's permission. |

### Test plan

- [x] `go test ./core/internal/sandboxdesktop/ ./core/internal/substrate/ ./core/internal/service/sandbox/ ./api/...`
- [x] `go vet` on the changed packages
- [x] `yarn typecheck`, `yarn lint` (0 errors), `yarn build`
- [x] `yarn test` (1706 tests; needs `NODE_OPTIONS=--no-experimental-webstorage` on Node 26)
- [x] Manual, on Kind: raw WebSocket probe through nginx and direct; 426/403/404/409 cases; browser create → Open → type into xterm
- [x] `make helm-test` (442 tests), `buf lint`, `buf breaking` against `v1.1.1`
- [ ] `make -C go lint`, `make -C go e2e` (not run)
- [ ] Auth modes other than `insecure` (not run)

### Reviewer notes

- The route is plain HTTP on the mux, not a gRPC method, so it has no entry in
  `DefaultMethodPolicies`. Its access rule is `Service.DialDesktop`.
- The handler is intentionally not wrapped in `otelhttp`: a session lasts as long
  as the sandbox.
- Port 8444 is a constant derived from `substrate.routerUrl`.
- See [upstreaming.md](upstreaming.md) for what a real PR would still need.
