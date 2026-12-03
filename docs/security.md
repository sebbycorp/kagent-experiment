# Security review

What to know before this is used by anyone other than its author, or with
credentials that matter. Written on 2026-12-03 from reading the code and running
the lab; it is a review, not a penetration test.

Status is one of: **open**, **accepted** (a deliberate lab choice), or
**mitigated**.

## Must fix before shared use

| # | Concern | Why it matters | Status |
| --- | --- | --- | --- |
| 1 | kagent runs with authentication off | Identity is a request header, so anyone who can reach the UI or controller can act as any user and open any desktop. Every other control rests on this | Accepted for the lab. The desktop has not been tested with real authentication |
| 2 | A model API key was pasted into a chat and stored in a cluster Secret | It is in that conversation's history | Open: rotate the key |
| 3 | An agent with a logged-in browser can be steered by what it reads | A web page (an issue, a README) can carry instructions aimed at the agent. The agent has the signed-in session, the clipboard and the workspace, and GitHub is itself a way to send data out | Open. Use a throwaway account with minimal permissions |
| 4 | Screenshots of the desktop are attached to the conversation | Sharing that conversation by link may show the recipient the screen. What a share link exposes was not tested | Open |

## Fixable in the code

| # | Concern | Why it matters | Status |
| --- | --- | --- | --- |
| 5 | The sandbox could set cookies on the kagent site | The relay passed the sandbox's WebSocket handshake response headers to the browser unfiltered | Mitigated: only WebSocket headers of a 101 response are returned; any other answer becomes a 502 with none of the sandbox's headers or body |
| 6 | The sandbox can write to the user's clipboard | Copy-out happens automatically when something is copied in the desktop, so untrusted code could swap in a command for the user to paste | Open. Write only on a click |
| 7 | The origin check ignored ports | Another web app on the same hostname and a different port could open the desktop | Mitigated: host and port are compared with the Host the browser sent, which nginx forwards. Scheme is not compared, and there is no configured public origin |
| 16 | An agent could replay another caller's sandbox create request | A request ID is scoped to the owner, not to an agent, so a replay returned the first caller's sandbox without checking agent access | Mitigated: a replay that does not admit the calling agent is an idempotency conflict |
| 8 | A desktop session outlives the login | Once connected it stays open until the sandbox expires, even after logout or loss of access. No audit log, no connection limit | Open |
| 9 | The take-over lock could be bypassed by chaining commands | `xdotool search ... type ...` passed a first-word check | Mitigated: the wrapper now rejects input subcommands anywhere, script files and stdin |

## Accept or redesign

| # | Concern | Why it matters | Status |
| --- | --- | --- | --- |
| 10 | The browser's own sandbox is off | Chromium runs with `--no-sandbox` under gVisor. A page that escapes the renderer gets everything in the kagent sandbox: session cookies, files, clipboard. gVisor protects the cluster, not the data inside | Accepted |
| 11 | Browser logins are on the durable volume | Session cookies are also in sandbox snapshots in object storage | Accepted for convenience; move the profile off `/data` to undo |
| 12 | The take-over lock and clipboard are cooperative | Everything in the sandbox runs as one user, so the agent could remove the lock or call the real input tool; anything pasted is readable by the agent | Accepted. Real enforcement needs a control lease in kagent |
| 13 | The GitHub allow-list is broad | `*.githubusercontent.com` serves content anyone can upload. The egress gateway decrypts all sandbox traffic, so the cluster operator can see what is typed into sites | Accepted for testing |
| 14 | Agents shared every sandbox | A second, less trusted agent could reach a logged-in desktop | Mitigated for identified agents: a sandbox can be restricted to chosen agents. See the caveat below |
| 15 | No VNC password; unpinned packages | VNC relies entirely on the controller's ownership check; the image installs whatever Debian serves that day | Accepted |

## Caveat on agent access (14)

Restricting a sandbox to chosen agents only binds agents the controller can
identify. An agent identifies itself when it is bound to the `kagent-api-agent`
MCP server, which makes the egress gateway stamp its calls with a signed token.
An agent bound to the stock `kagent-api` sends no identity. With authentication
off the controller then treats it as the user, and it sees every sandbox,
restricted or not. Turning authentication on should refuse such calls instead;
that was not tested.

The change also reverses an upstream decision: kagent's authorizer refused
verified agent callers any sandbox access. They are now allowed exactly as far
as the person they act for, narrowed by each sandbox's access list.

## What the design does get right

- Nothing reaches a sandbox port directly. The controller brokers the desktop
  and the tools; the egress gateway is the only way out.
- The desktop endpoint uses the same ownership, state and expiry checks as the
  process API, on a fixed port a caller cannot choose.
- The caller's `Authorization` header and cookies are stripped before the
  request reaches the sandbox. A test asserts this.
- A foreign `Origin` is refused, and another user gets "not found".
- An agent's signed token is never forwarded into a sandbox.
- An agent's permission is never wider than its owner's.
