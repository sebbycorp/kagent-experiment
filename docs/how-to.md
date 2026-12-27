# How to give an agent a desktop

Everything on this page was run on the lab cluster on 2026-12-03.

There is no "attach" step. A sandbox and an agent are connected only through
you, the owner. Two things have to be true:

1. **The agent is able to use desktops.** That is set on the agent.
2. **The sandbox admits that agent.** That is set on the sandbox, when it is
   created.

## 1. Make an agent desktop-capable

An agent can use desktops when it has three things:

| What | Value | Why |
| --- | --- | --- |
| Tools | The sandbox tools from the `kagent-api-agent` MCP server | They are how it runs commands and reads screenshots. That server, unlike the stock `kagent-api`, identifies the agent, which is what a sandbox's access list is checked against |
| Harness | `codex-default` or `claude-default` | On `kagent-default` the model never receives screenshots and makes up what is on screen |
| Prompt | The desktop instructions | How to start the desktop, look, click, type, use the clipboard and wait when a person is driving |

### With YAML

[`manifests/agent-example.yaml`](../manifests/agent-example.yaml) is a complete
example. Copy it, rename `my-agent`, add your own instructions where marked.

```bash
kubectl --context kind-kagent-vnc apply -f manifests/remotemcpserver-kagent-api-agent.yaml   # once
kubectl --context kind-kagent-vnc apply -f manifests/agent-example.yaml
kubectl --context kind-kagent-vnc -n kagent wait agent/my-agent --for=condition=Ready --timeout=6m
```

The tools, the harness and the prompt can live in an `AgentTemplate` that the
`Agent` references, as in the example, so several agents can share them.

### In the UI

Agents → **New agent**:

1. **Name** the agent.
2. **Harness** → Existing harness → `codex-default`.
3. **Agent template** → Use existing → a desktop-capable template, such as
   `desktop-operator` or one you applied from the example.
4. **Create**.

Tested: an agent created this way, on `codex-default` with an existing
desktop-capable template, created and used its own private desktop.

The form also has **Define here**, with a model, a system prompt and an "MCP
server tools" picker, for building the template in the UI instead. That path was
looked at but not exercised.

## 2. Create a sandbox the agent may use

A sandbox cannot be created from YAML: it is not a Kubernetes resource. Use the
UI, the CLI, or the agent itself. Its access is chosen once, at creation.

| You want | UI: New desktop → Agent access | CLI |
| --- | --- | --- |
| Any of your agents can use it | All my agents | `kagent sandbox create desktop --request-id ID` |
| Only certain agents | Only chosen agents, pick them | `... --agent my-agent` (repeat `--agent`) |
| No agent, just you | Only chosen agents, pick none | `... --private` |

You can always open your own sandbox, whatever the setting.

### In the UI

Desktops → **New desktop** → template `kagent/desktop` → **Agent access** →
Create → **Open**.

### With the CLI

```bash
kagent sandbox create desktop --request-id my-desk --name my-desk --agent my-agent --ttl 8h

# Later: live two more hours from now, and let every agent in
kagent sandbox update <id> --ttl 2h --all-agents
```

### By asking the agent

In a conversation with a desktop-capable agent:

> Create a private desktop for yourself and start it.

It creates a sandbox that belongs to you and that only it, and you, can use.
Tested with `desktop-operator`, with an agent made from the YAML example, and
with an agent made in the UI. A sandbox an agent creates lasts one hour unless
you ask for longer (up to 24 hours).

## 3. Use it

Open a conversation with the agent and say what you want done. It lists the
sandboxes it is allowed to use and picks one; name the one you mean if there
are several. Click the monitor icon beside the chat to watch.

- **Watching**: the agent has the mouse and keyboard.
- **I'm driving**: you do, and the agent's input is refused until you switch
  back.

## Why an agent might not see a sandbox

| Cause | Fix |
| --- | --- |
| The sandbox is restricted and does not list that agent | Create a new sandbox that admits it; access cannot be changed |
| The agent has no sandbox tools | Add them to its template |
| The agent uses the stock `kagent-api` server | Bind it to `kagent-api-agent` |
| The agent is on `kagent-default` | It can act but not see; use `codex-default` or `claude-default` |
| The sandbox expired, or is suspended | Create or resume one |

Example of the first two at once: a sandbox restricted to `platform-agent` is
unusable in this lab, because that agent has neither the sandbox tools nor the
identified connection.

More on how this works: [agent-access.md](agent-access.md) and
[architecture.md](architecture.md#agent-access).
