# Agents on the desktop

Yes, an agent can use the same desktop a person sees, and it needs nothing new
from kagent to do it. Verified on 2026-12-03 with an OpenAI model.

## How it works

```mermaid
flowchart LR
    U["Person"] -- "chat" --> A["desktop-operator agent"]
    U -- "Open desktop (noVNC)" --> C["kagent controller"]
    A -- "MCP: start_sandbox_process,<br/>read_sandbox_file" --> C
    C --> S["Sandbox"]
    subgraph S["Sandbox"]
        X["Xvfb :1"]
        P["scrot / xdotool"] --> X
        V["x11vnc"] --> X
    end
```

The agent does not use VNC. It uses the sandbox tools kagent already exposes on
its `kagent-api` MCP server:

| The agent wants to | It calls | Which runs in the sandbox |
| --- | --- | --- |
| See the screen | `start_sandbox_process` then `read_sandbox_file` | `desktop-screenshot` (scrot), then the PNG comes back as an image |
| Click | `start_sandbox_process` | `xdotool mousemove X Y click 1` |
| Type | `start_sandbox_process` | `xdotool type "..."`, `xdotool key Return` |
| Open an app | `start_sandbox_process` | `lab-terminal`, `lab-browser`, `lab-files` |

Both the agent's processes and the person's VNC session attach to the same X
display, so the person watches the agent's windows appear and can take over the
mouse at any time.

## Ownership: whose sandbox is it?

A sandbox belongs to one identity. An agent calling the sandbox tools acts as
the person talking to it, so it lists and uses that person's sandboxes, and a
sandbox it creates shows up on that person's Sandboxes page. That is what makes
"watch the agent work" possible. In this lab everyone is `admin@kagent.dev`
(insecure auth mode); with real authentication, check that the harness
propagates the caller's identity to MCP before relying on this.

## The harness decides whether the agent can see

| Harness | Acts on the desktop | Sees screenshots |
| --- | --- | --- |
| `kagent-default` (Go ADK) | Yes (verified) | **No.** Tool images go to the chat UI only; the model never receives them. The agent invented a clock reading and window titles when asked |
| `codex-default` | Yes | **Yes** (verified: read the exact clock text and three window titles) |
| `claude-default` | Not tested | Expected yes; kagent's docs say Claude Code resizes tool images for its model |

The manifest in this repository uses `codex-default` for that reason.

## Try it

```bash
export OPENAI_API_KEY=...       # keep it out of files and out of git
./scripts/07-agent.sh
./scripts/07-agent.sh "Open the file manager and a terminal, then tell me what you see."
```

Or in the UI: Agents → desktop-operator → new conversation, with the sandbox's
desktop open in another tab.

## Limits

- **No internet in the sandbox**, so the agent cannot browse the web until an
  `EgressPolicy` is attached to the template.
- **Slow.** Every look is a process start, a screenshot and a file read; every
  click is another process start. Fine for a demo, not for fluent control.
- **Coordinates, not elements.** xdotool clicks pixels. The agent has to look
  again to learn whether a click did anything.
- **The agent can do anything the sandbox user can.** That is the point of a
  sandbox, but anything you put in `/data/workspace` is in its reach.
- **The model key** lives in the `kagent-openai` Secret in the lab cluster. It is
  not in this repository; rotate it if the cluster is shared.
