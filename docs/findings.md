# Findings

## Rebuild on kagent 1.1.1

On 2026-12-27, from an empty cluster: kagent v1.1.1 plus the patch, Substrate
v1.1.0, gVisor sandbox class, macOS arm64.

| Checked | Result |
| --- | --- |
| Install, template, desktop, raw probe, `status.sh` (scripts 01 to 05) | Pass; script 01 took 6 min 12 s with the Kind cluster already created |
| In Chromium: create a desktop, open it, type into a terminal, Watching / I'm driving | Pass |
| Agent input refused while a person drives | Pass (exit 75) |
| The driving claim lapses after the browser is closed | Pass, twice. Checked every 15 s the second time: `human` at 2 min 44 s, `agent` at 2 min 59 s |
| Desktop panel beside a conversation; Conversation details dialog | Pass |
| 426 plain GET, 403 foreign origin and other port, 404 other user, 409 suspended | Pass |
| Suspend and resume keep `/data/workspace`; opening the desktop in the UI starts it again | Pass, 2.9 s to picture |
| A desktop page left open across a suspend and resume | Says the desktop is suspended and offers Resume; connects by itself once it is resumed, from the page or elsewhere |
| Connecting to the relay after a resume, without the UI | `502` until `start-desktop.sh` is run, as designed |
| GitHub reachable, example.com not | Pass |
| Change the lifetime and the agent access of a running desktop, in the UI and with `sandbox update`; another user gets `NotFound`, a deleted sandbox is refused | Pass |
| Agents are refused `UpdateSandbox` and the desktop connection, and lose open calls with their access | Pass, in unit tests only: it needs an identified agent |
| Expiry warning, and extending by an hour | Pass |
| The connection drops while the desktop is open | Pass: reconnects by itself, 4.1 s with the VNC bridge killed |
| `desktop-operator` and the example agent become Ready | Pass |
| Unit tests: affected Go packages, all 1706 UI tests, 442 Helm tests | Pass |

**Not repeated on 1.1.1:** anything that needs a model, because no model key was
available. That is rows 17 to 19, 25, 27, 31, 33, 34, 36, 37 and 39 below, where
an agent acts, sees the screen, or is held to an access list. Run
`scripts/07-agent.sh` with a key to repeat the core of it.

| Time | Before | Now |
| --- | --- | --- |
| Script 01 | about 15 min, cluster creation included | 6 min 12 s, after about 1 min to create the cluster |
| Open a new desktop, click to picture | 6.8 s | 2.3 to 2.8 s |
| Reconnect to a running desktop | 5.1 s | 0.7 to 1.6 s |
| Desktop image, compressed | 475 MB | 447 MB |

## What was verified before, on 1.0.0-rc3

All on one machine (macOS arm64, Docker Desktop), Kind cluster `kagent-vnc`,
kagent `a34958f3` plus the patch, Substrate v1.1.0-alpha1, gVisor sandbox class,
(the branch was later rebased onto `83dab32e`, which adds one CI-only commit;
it builds and passes unit tests there but the lab was not redeployed from it),
on 2026-12-03.

| # | Claim | How it was checked | Result |
| --- | --- | --- | --- |
| 1 | Cluster, Substrate and kagent install from source | `scripts/01-cluster-and-install.sh`; all pods Running, WorkerPool ready | Pass |
| 2 | A sandbox runs commands | `kagent sandbox exec` running `id`, `uname`, `python3` | Pass (`4.19.0-gvisor`, uid 65532) |
| 3 | The desktop stack runs under gVisor | `start-desktop.sh` via exec; `ps` shows Xvfb, fluxbox, xterm, x11vnc, websockify | Pass |
| 4 | VNC ports listen in the sandbox | `ss -ltn` via exec: 5900 on loopback, 6080 on all interfaces | Pass |
| 5 | A raw WebSocket client reaches VNC through the controller | `scripts/vnc-probe` (stdlib Go, no noVNC) reads `RFB 003.008` | Pass, via nginx and direct |
| 6 | Plain GET is refused | `curl` without upgrade headers | `426` |
| 7 | Another user cannot open the desktop | Upgrade request with a different `X-User-Id` | `404` |
| 8 | A cross-site page cannot open the desktop | Upgrade request with a foreign `Origin` | `403` |
| 9 | Suspended sandbox | Upgrade request while suspended | `409` |
| 10 | Browser flow: create sandbox in UI → Open → GUI | Chromium driven by Playwright; screenshots in `docs/images/` | Pass |
| 11 | The UI starts the desktop itself | Opened the desktop of a sandbox created seconds earlier in the UI, never exec'd into | Pass |
| 12 | Keyboard input reaches the sandbox | Typed `echo ... > /data/workspace/from-browser.txt` in the browser, read the file back with `kagent sandbox exec` | Pass |
| 13 | The session outlives the router's 60 s request timeout | Left the viewer open; still `Connected` and updating after about 110 s | Pass |
| 15 | Files, Browser and Terminal launch from the bar | Clicked each launcher through the kagent UI in Chromium; screenshot shows all three windows | Pass |
| 16 | Chromium runs under gVisor | Started through `lab-browser` (with `--no-sandbox`); GitHub rendered with a trusted certificate. Firefox ESR was used first and also ran, with its own sandbox enabled | Pass |
| 27 | Opening a page when the browser is already open | Started the browser, then ran `lab-browser URL` again: exit 0, one window, two tabs. Repeated through the agent: it reported one window and two tabs, and a window count in the sandbox agreed | Pass |
| 28 | The browser profile survives suspend and resume | Suspended and resumed a sandbox; the stale profile lock was cleared and Chromium started on the same profile with its history file present | Pass |
| 17 | An agent can act on the desktop | `desktop-operator` opened a terminal and typed a command with xdotool; the file it wrote was read back with `kagent sandbox exec` | Pass |
| 18 | An agent can see the desktop | Asked for the bar's clock text and window titles, which only the screenshot contains. Codex harness: all correct. `kagent` harness: invented | Pass on Codex only |
| 19 | Agent and person share one sandbox | The agent found and used the sandbox created by the CLI user, and its windows appeared in the browser viewer | Pass |
| 20 | GitHub is reachable, other sites are not | `curl` in the sandbox: github.com 200, api.github.com 200, example.com fails. The browser rendered a GitHub repository page fully styled | Pass |
| 21 | Paste from my computer into the desktop | Clicked Paste to desktop in the UI; `desktop-clipboard get` in the sandbox returned the text | Pass |
| 22 | Copy from the desktop to my computer | `desktop-clipboard set` in the sandbox; the browser's clipboard then held the text and the Copy button enabled | Pass |
| 23 | "I'm driving" marks human control | Opened the desktop page; `desktop-control status` printed `human` | Pass |
| 24 | "Watching" sends no input and hands back | Switched to Watching, typed a command in the viewer; status was `agent` and the command's file was never created | Pass |
| 25 | The agent is blocked while a person drives | Marked human control, asked the agent to type; xdotool exited 75, the agent reported it was waiting, no file was written | Pass |
| 26 | Desktop panel inside an agent conversation | Opened a conversation, clicked the monitor icon; panel connected in Watching mode on the right sandbox | Pass |
| 29 | The setup guide works from nothing | Deleted the cluster and ran scripts 01, 02, 03, 04, 05, 07 and `status.sh` in order with no manual steps; every status check passed and the agent read the screen correctly | Pass |
| 30 | Command-line tools work in the sandbox | Checked 19 commands are present; `git clone` from GitHub over HTTPS, `curl` to api.github.com, a scripted vim edit and `python3 -m venv` all succeeded | Pass |
| 31 | A sandbox restricted to an agent is invisible to another agent | Two agents, four sandboxes (shared, private, one per agent). Each agent listed only the shared ones and its own; `get_sandbox` on the others returned nothing | Pass |
| 32 | A private sandbox admits no agent but still its owner | The owner listed and deleted it from the CLI and UI; neither agent could see it | Pass |
| 33 | An agent can create a sandbox only it may use | `create_sandbox` with `private: true`: the sandbox belonged to the user and listed only that agent | Pass |
| 34 | An agent on the identified connection can still do everything | `desktop-operator` on `kagent-api-agent` started the desktop, opened a page, took and read a screenshot | Pass |
| 35 | The access option in the UI | Created a sandbox restricted to one agent from the dialog; the table showed "1 agent" | Pass |
| 36 | The example agent YAML works | Applied `manifests/agent-example.yaml`, created a sandbox restricted to it with `--agent`, and the agent started the desktop and read the screen | Pass |
| 37 | An agent can be made desktop-capable in the UI | Created an agent in the New agent form (`codex-default`, an existing desktop-capable template); it created and used its own private desktop | Pass |
| 38 | The origin check compares host and port | Upgrade requests through the UI: matching origin 101, same host on another port 403, another site 403 | Pass |
| 39 | An agent cannot replay a create request to obtain a private sandbox | The owner created a private sandbox; an agent repeated the identical request with the same request ID and got nothing, and could not list it | Pass |
| 40 | The viewer still connects after the header filtering | Opened the desktop in Chromium through the UI; connected, and no cookies were set on the origin | Pass |
| 14 | Unit tests | `go test` for `sandboxdesktop`, `substrate`, `service/sandbox`, `api/...`; UI typecheck, lint, build, 1311 unit tests | Pass (see note) |

Not verified:

- **Sessions longer than a couple of minutes**, and behaviour at sandbox expiry
  (the code sets a connection deadline at `expires_at`; it was not waited out).
- **Any auth mode other than `insecure`.** The handler uses the same
  authenticator as `/mcp`, but trusted-proxy and OIDC were not exercised.
- **amd64, and the microVM sandbox class.**
- **Signing in to GitHub (browser or `gh auth login`), pushing, and SSH.** Anonymous page loads, `curl` and an HTTPS clone were tested. SSH to GitHub will not work: egress allows HTTPS only. `pip install` will not work either: PyPI is not in the egress policy.
- **The clipboard fallback text box, fullscreen dialogs, and the narrow-screen layout of the chat panel** (unit-tested or CSS only, not exercised live).
- **Non-text clipboard content, and text outside Latin-1.** VNC's basic clipboard is Latin-1.
- **The transcript scan against a long real conversation.** The panel chose the right sandbox in the cases tried; with one desktop sandbox it cannot choose wrongly.
- **The Claude harness** as a desktop operator, and any long multi-step agent task.
- **Mouse input** beyond clicking to focus the terminal.
- **Multiple controller replicas, router restarts, actor moving between workers.**
- **The Vite dev server proxying the WebSocket to a live controller.** `ws: true`
  was added to the dev proxy; only the nginx path was tested live.
- kagent's E2E suite, `make -C go lint`, `make proto-breaking` and `helm unittest` were not run. The `grpcserver` Go suite could not run here: it needs Kubernetes test binaries that are not installed.
- **Agent access with authentication on**, and with more than two agents.

Note on UI unit tests: on Node 26 the suite needs
`NODE_OPTIONS=--no-experimental-webstorage` or four suites fail on
`window.localStorage`. Three of those four files are untouched by this change,
so it looks like a Node 26 incompatibility rather than something this change
introduced, but a clean tree was not tested to confirm that.

## What was learned

### A huge file limit made every connection slow

x11vnc took more than four seconds to greet each viewer, and none of its options
changed that. Its VNC library counts open files on every new connection by
probing each descriptor number up to the process limit. The sandbox's limit is
1,048,576, and under gVisor each probe is slow. `start-desktop.sh` starts x11vnc
with a limit of 1,024, which cut the greeting from 4.2 s to 0.2 s.

### The connectivity already existed

The lab prompt assumed there was "no native port-forward for guest ports" and
suggested building a tunnel out of the exec API. There is in fact a supported
path: the Substrate router has a CONNECT listener (port 8444, `connect-tls`)
whose stated purpose is reaching an actor port other than 80. The kagent
controller already holds a client certificate that listener accepts (the
router's `networkAuthorization` rule allows exactly
`spiffe://cluster.local/ns/kagent/sa/kagent-controller`). So the whole backend
is about 80 lines of dialing code plus a reverse-proxy handler.

### The exec tunnel would not have worked

The guest truncates each process's output at 10 MiB and kills processes after an
hour. A tunnel built on `StreamProcessOutput` would die within seconds of real
framebuffer traffic. See [architecture.md](architecture.md#why-a-connect-tunnel-and-not-the-process-api).

### The router is agentgateway now, and WebSockets pass

Substrate v1.1.0-alpha1 runs agentgateway as the router dataplane (v1.0.0 used
Envoy). Its config terminates CONNECT on 8444 and routes the inner HTTP through
the same `substrateIngress` policy as ordinary traffic. The policy has
`requestTimeout: 60s`; an upgraded WebSocket was observed to live past that.

### The CONNECT authority must be a plain host

First attempt sent `CONNECT kagent/session-<id>:6080` and got
`400 Bad Request` (`connect tunnel error: invalid URI` in the router log). The
authority only carries the port; the actor is selected by the
`ate-target-actor: <atespace>/<actor>` header. The fix was to send the actor name
without its atespace as the host.

### gVisor runs an X desktop without special handling

Xvfb, x11vnc (with its default shared-memory use), fluxbox and websockify all
started first try as an unprivileged user. Two cosmetic things showed up:
`ss` prints a netlink warning, and fluxbox opens an error dialog unless a
wallpaper setter (`hsetroot`) is installed.

### The default agent harness is blind to screenshots

`read_sandbox_file` returns PNGs as MCP image content, and the tool description
says "images you can see". With the `kagent` (Go ADK) harness that is not true
for the model: `go/adk/pkg/mcp/images.go` strips tool images and attaches them
to the A2A result for the chat UI, "so the model and session never see them".
The agent then answered a question about the screen confidently and wrongly (it
reported a clock reading and window titles that were not there). Switching the
same agent to the `codex-default` harness made it read the screen correctly.

### x11vnc carries the clipboard one way

Pasting from the browser into the desktop worked with x11vnc alone. Copying
inside the desktop did not reach the browser: applications put text on the X
`CLIPBOARD` selection, and VNC reads the X cut buffer. Running `autocutsel` for
both `CLIPBOARD` and `PRIMARY` bridges them. A related trap: `xclip -i` stays
alive to serve the selection and keeps its caller's output stream open, so a
`kagent sandbox exec` that runs it never returns unless xclip's output is
redirected.

### The egress gateway works for a real browser

Sandbox egress goes through a TLS-intercepting gateway. Browsers ignore the
`SSL_CERT_FILE`-style variables kagent sets. Chromium trusts certificates in the
user's NSS database, so `lab-browser` imports kagent's trust bundle
(`/run/kagent/egress/trust-bundle.pem`) with `certutil` before the first start.
(Firefox needed a policy file instead; both worked.)
With that and an `EgressPolicy`, GitHub loads normally. A page needs its asset
hosts too: `github.com` alone would render unstyled.

### A launcher must be safe to run twice

The first browser launcher passed Firefox `--no-remote`, which forces a new
instance. With the browser already open, an agent asked to "open a new page"
ran the launcher again and got "Firefox is already running". The launcher is
now the one way to reach the browser, and a second call hands its URL to the
running instance. Chromium does this by default when the profile directory
matches. Because the profile is on the durable volume, the launcher also clears
the profile lock that a suspend leaves behind, or Chromium would refuse the
profile as in use.

### Chrome is not available on ARM Linux

Google Chrome has no Linux ARM build, so on an Apple Silicon host the browser
is Chromium. Its own sandbox does not start under gVisor as an unprivileged
user, so it runs with `--no-sandbox`; the kagent sandbox is the isolation.

### Agents were anonymous to the sandbox tools

An agent's MCP calls to kagent's own API carried no identity. With
authentication off the controller filed them under the default user, which is
why "the agent uses my sandbox" worked at all, and why nothing could tell two
agents apart. The fix was not new machinery but a header: the egress gateway
already swaps an agent's `Authorization` header for a signed token on calls to
the controller, and the controller already verifies such tokens. Agents simply
were not sending a header to swap.

Two follow-on changes were needed. kagent's authorizer refused verified agent
callers any sandbox access, and the code that forwards a caller's credentials to
the sandbox rejected them too (an agent's token must not leave the controller,
so for agents nothing is forwarded).

### kagent's sandbox tools hide errors from the model

A refused `get_sandbox` came back to the agent as an object with empty fields,
and a refused `list_sandboxes` as an empty list, rather than as an error. That
is how the existing MCP tools report failures; it is harmless here but it made
the first probe confusing.

### A commit changes the image version

kagent derives an image's version from git. Committing the lab's changes moved
the version, so a rebuilt controller was pushed under a new tag the cluster was
not running, and the fix appeared not to work. Pointing the cluster at the new
tag failed too: the controller refuses to start when its version differs from
the installed harness images. `06-redeploy.sh` now builds under the version the
cluster already runs.

### The golden snapshot is not a problem for a desktop

kagent snapshots the template with only its guest running, and the desktop is
started afterwards by exec, so no X process is ever checkpointed or restored.
(kagent's own setup script notes a Python runtime dying with SIGILL on snapshot
restore on arm64; this design never restores GUI processes.)

### A fresh install cannot prepare sandboxes until the guest image is set

`config.sandboxes.guestImage` is empty in the chart's defaults. Nothing in
kagent's Makefile wires a digest into the install. `scripts/01-cluster-and-install.sh` does that.

### Port-forwards die on every rollout

`kubectl port-forward svc/...` binds to one pod. After a controller rollout the
first symptom was `unexpected EOF` from the probe, which looked like a relay bug
and was not.

## Known limitations

| Limitation | Why | What it would take |
| --- | --- | --- |
| No VNC password; `x11vnc -nopw` | Lab. The only route to 6080 is through the controller, which checks ownership | Keep it that way, or generate a per-sandbox password the controller injects |
| kagent runs in `insecure` auth mode | Default of the dev install: identity is a header or `admin@kagent.dev` | Test with trusted-proxy/OIDC before any shared use |
| Bearer-token UIs cannot authenticate | Browsers cannot set headers on a WebSocket; only cookies and the URL are available | A short-lived, single-use ticket: the UI fetches it over gRPC and passes it in the WebSocket URL |
| Suspend/resume stops the desktop | Sandbox snapshots are volumes-only; resume starts a fresh guest. Verified: `/data` persisted, `/tmp` and all processes did not, relay returned `503` (`502` when repeated on 1.1.1) until the desktop was restarted | Nothing in the relay; the UI re-runs the start script on open and on Reconnect. Unsaved GUI state is lost by design |
| The viewer drops when the sandbox is suspended or expires | The actor is gone | Show the sandbox state next to the viewer and offer Resume |
| Desktop processes may hit the guest's limits | The start script detaches them, but the guest's process timeout (1 h default) and 10-process cap apply to tracked processes | Verify over a multi-hour session; if needed, have the guest exempt detached daemons |
| CONNECT port 8444 is hard-coded | No config field; it is derived from `substrate.routerUrl`'s host | Add `substrate.routerConnectUrl` to the config proto and Helm values |
| Desktop port 6080 and path `/websockify` are fixed | Deliberate, to avoid a general port proxy | A typed `spec.desktop.port` on SandboxTemplate if images need to differ |
| Desktop capability is an annotation | Avoided a CRD change for the lab | A typed field (kagent's guide prefers typed fields for user-facing behaviour) |
| Fixed 1280x800, scaled client-side | x11vnc does not resize the X screen on request | TigerVNC (`Xvnc`) supports remote resize; then set `resizeSession` in noVNC |
| No audio, no file drag-and-drop | Not built | Files can use the existing upload API |
| One relay hop per viewer through the controller | Simple and keeps the controller as broker | Fine for a few sessions; for many, relay from a gateway instead of the API server |
| No session metrics, tracing or audit log | The handler deliberately skips the request span (sessions are long) | Log open/close with user, sandbox and byte counts |
| Egress is GitHub only | Lab choice. Everything else is blocked (verified) | Add origins to an `EgressPolicy` the template selects |
| The browser runs with `--no-sandbox` | Chromium's sandbox needs kernel features gVisor does not give an unprivileged process | Acceptable inside a sandbox whose job is isolation; revisit on the microVM class |
| Agents on the `kagent` harness cannot see the screen | That harness withholds tool images from the model | Use Codex or Claude harnesses; or pass images to the model in the Go ADK; or add OCR to the image for a text-only view |
| Agent access can be sidestepped by an unidentified agent | An agent bound to the stock `kagent-api` server sends no identity; with authentication off the controller treats it as the user | Turn authentication on (untested here), or make the stock server send the header too, which changes how every agent's Session tools are authorized |
| Withdrawing an agent's access leaves its processes running | Its next call is refused and calls it has open end within five seconds, but what it started inside the sandbox carries on | Kill them when access is withdrawn |
| A desktop cannot outlive the operator's maximum | 24 hours since creation by default (`sandboxes.maxTtl`); an extension past it is cut to it | Raising the limit, which kagent caps at 24 hours |
| An identified agent cannot list templates | The authorizer allows it to read a named SandboxTemplate, not to list them. `list_sandbox_templates` was not tested on this path | Add a list scope for templates |
| The take-over lock is cooperative | A marker file plus an `xdotool` wrapper in the image. The wrapper refuses chained subcommands, script files and stdin while a person drives (an earlier version checked only the first word and could be bypassed with `search ... type`). It still is not a security boundary: everything in the sandbox runs as one user, so a process can call `/usr/bin/xdotool` or remove the marker. kagent knows nothing about it | A real control lease in the sandbox service, enforced where input is injected |
| A closed tab keeps the agent waiting for up to three minutes | Hand-back runs on disconnect, dropped connection and page leave, but not when the tab is killed. The claim then lapses: the viewer repeats it every 45 s and `desktop-control` ignores one older than three minutes | A control lease in the sandbox service |
| The chat-to-sandbox link is a guess | The panel scans the conversation for sandbox IDs and falls back to the newest desktop sandbox | A first-class association between a session and the sandboxes it uses |
| Every conversation page polls the sandbox list | Needed to enable the Desktop button when a sandbox appears | Push or on-demand refresh |
| Agent input is blind coordinates | xdotool clicks pixels; nothing confirms a click landed except the next screenshot | A purpose-built computer-use tool set (screenshot, click, type, scroll) exposed over MCP |
| Software rendering only | No GPU in the sandbox | Out of scope |
