# NTM: Your Agent Cockpit

**Goal:** Master NTM (Named Tmux Manager) for orchestrating agents.

<!-- acfs:onboard:ntm:start -->

---

## What Is NTM?

NTM organizes coding agents into persistent tmux sessions, with a pane for each
agent and a shell for you. You can detach, reconnect, and continue supervising
the same work.

**On your VPS, run `onboard 5` for instructions tailored to your installation.**
The installed lesson reads your saved module selection and Safe/Vibe mode,
checks which launch commands are available, and shows the applicable steps.
This page is a general reference; it does not establish which tools you selected
or whether a provider account is authenticated.

If NTM is not selected or is unavailable, use the selected agent instructions
from `onboard 4`. You can practice planning, implementation, and review directly
in that agent.

## Reuse Your Existing Workspace

If you already created the practice project, keep using it. For a selected,
available NTM installation, inspect the sessions before creating another one:

```bash
ntm list
```

If your `onboard-practice` session is listed, reconnect:

```bash
ntm attach onboard-practice
```

Use your actual session name if it differs. Detach with your configured tmux
prefix followed by `d` to return to this tutorial; the session keeps running.
Skip project creation when reusing that workspace.

If the project exists but its session has ended, you can continue directly in a
selected agent from that project directory. The project wizard requires a new
or empty directory, so use a different project name and path if you want to
practice creating another workspace.

## Create a Fresh Practice Workspace

Only when you need a new practice project, run:

```bash
acfs newproj my-first-project "$HOME/projects/my-first-project" --interactive
```

Review the project options. When NTM and a selected agent are available, the
final screen offers **[n] Start a multi-agent NTM workspace**. Choose that option,
use `onboard-practice` as the session name, and review the agent counts before
confirming. Start with one agent while learning the workflow.

The launcher checks your saved selection, the installed NTM's actual provider
support, and your saved Safe/Vibe policy. If a provider cannot be launched by
that NTM version, repair or update the selected tools, or open the provider
directly using `onboard 4`. The normal workspace option does not send a task
automatically.

Without NTM, the wizard's **[a] Open in a coding agent** option can open an
available selected provider directly. Review that provider's setup before
sending a task, and exit the agent when you want to return to the tutorial.

Complete any provider login inside its pane. Command availability does not
prove authentication. In Safe mode, keep the normal approval and sandbox
prompts; use the managed launcher for your saved policy.

## Give the Session a Small First Task

After creating or reattaching to your selected NTM workspace, inspect which
agent panes will receive a prompt. From your shell, you can send:

```bash
ntm send onboard-practice "Describe this project and propose one small improvement. Do not edit files yet."
```

`ntm send` targets the agents in that session. Sending a task can use provider
credits. Read the response before asking for an implementation, and give each
collaborator a distinct responsibility before adding parallel work.

When you run repository commands in your own shell, enter the existing project
first. For the practice path above:

```bash
cd "$HOME/projects/my-first-project"
```

Use your actual project path if different; creating a project in another
process does not change your current shell's directory.

## Session Navigation

Use your configured tmux prefix, followed by the key below:

| Key after the prefix | Action |
|----------------------|--------|
| `n` | Next window |
| `p` | Previous window |
| `z` | Zoom or unzoom the current pane |
| `d` | Detach and return to your shell |

For further practice, selected NTM installations also provide `ntm tutorial`.
Return to this lesson after detaching to continue the curriculum.

---

<!-- acfs:onboard:ntm:end -->

## Next

The real power is in the command palette:

```bash
onboard 6
```
