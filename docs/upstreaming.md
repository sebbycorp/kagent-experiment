# What it would take to upstream this

The lab patch is shaped to be reviewable, but it took shortcuts a kagent PR
could not. In rough order of importance:

## Must change

1. **Decide the API shape.** Options: keep a raw HTTP/WebSocket route beside
   `/mcp` (what the lab does), or define it properly. kagent's API is gRPC with
   policies registered per method in `DefaultMethodPolicies`; a hand-rolled HTTP
   route sits outside that table, so its access rule lives only in the handler.
   That needs an explicit decision and probably an entry in the architecture
   docs (`docs/architecture/sandboxes.md`).
2. **WebSocket authentication that works for every auth mode.** Cookie/proxy
   auth works as is. Bearer-token deployments need a ticket flow: a gRPC
   `CreateSandboxDesktopTicket` returning a short-lived, single-use,
   sandbox-scoped token that the browser puts in the WebSocket URL. Agent share
   tokens must keep granting nothing here (the service already rejects them).
3. **Replace the annotation with a typed field.** For example
   `SandboxTemplate.spec.desktop: {port: 6080}`. That is a v1alpha3 CRD change:
   regenerate deepcopy and the Helm CRDs, and it feeds the revision hash.
4. **Make the router CONNECT endpoint configurable.** Add a field next to
   `substrate.router_url` in `proto/kagent/config/v1/config.proto` and the Helm
   values, instead of deriving port 8444.
5. **E2E coverage.** kagent requires E2E tests for public endpoints and runtime
   behaviour: open the WebSocket against a real sandbox, assert the RFB greeting,
   assert 409 while suspended and that another owner is refused. The probe in
   `scripts/vnc-probe` is most of that test.
6. **Service-level tests for `DialDesktop`** with a fake router (authorization,
   not-ready, expired). The lab tests the handler and the CONNECT handshake, and
   relies on the existing suite for the shared authorization path.

## Should change

7. **Who owns the desktop image?** Either kagent publishes a reference desktop
   tools image, or documents the contract (HTTP + WebSocket on the desktop port,
   an idempotent start command) and leaves images to users.
8. **How the desktop starts.** The UI hard-codes `/usr/local/bin/start-desktop.sh`.
   That path should come from the template, or the guest should start it.
9. **Expiry and lifecycle in the viewer.** Show time remaining, handle
   suspend/expire gracefully, offer Resume.
10. **Observability.** Structured open/close logs, a session counter metric, and
    bytes relayed.
11. **Origin validation** against a configured public origin rather than the
    request host.
12. **MCP exposure.** Agents use sandboxes through MCP tools. A "screenshot"
    tool would give agents eyes on the desktop without VNC at all, and is
    probably more useful to an agent than a relay.

## For the agent and sharing features

13. **A real control lease.** Who is driving should be state in the sandbox
    service, with expiry, enforced where input is injected, instead of a marker
    file and a wrapper script in the image.
14. **A computer-use tool set.** `screenshot`, `click`, `type`, `scroll` and
    `clipboard` as MCP tools would replace prompt instructions about xdotool,
    cut the tool calls per action, and let the control lease be enforced
    server-side.
15. **Images for the Go ADK harness.** Either pass tool images to the model, or
    change `read_sandbox_file`'s description, which says "images you can see"
    on a harness where the model cannot.
16. **A link between a session and its sandboxes**, so the chat panel does not
    have to guess from the transcript.

17. **Agent access is a policy change, not just a feature.** Upstream denies
    verified agent callers sandbox access by design. Admitting them, bounded by
    their owner's permission and a per-sandbox list, needs a maintainer
    decision, an update RPC, E2E coverage, and a default for the stock
    `kagent-api` server so identification is not opt-in per agent.

## Open questions for maintainers

- Is a human-interactive desktop in scope for standalone sandboxes, or should
  it stay a documented recipe on top of the router's CONNECT listener?
- Should guest-port access be generalised (a `ports` list on the template and a
  `/api/sandboxes/{id}/ports/{port}` proxy), with the desktop as one consumer?
  The lab deliberately fixed one port to avoid deciding this.
- Should the relay live in the API server, or move to a gateway as the sandbox
  doc already suggests for execution traffic?
