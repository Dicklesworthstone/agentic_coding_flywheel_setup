# Welcome to ACFS

**Goal:** Understand what you have and what you're about to learn.

---

> Prefer the web version? Visit https://agent-flywheel.com/learn for the Learning Hub,
> or return to the setup wizard at https://agent-flywheel.com/wizard/os-selection.

## What You Now Have

You've set up an **agentic engineering workstation** with the modules you chose.

Your installation can include:

- **A beautiful terminal** with zsh, Oh My Zsh, and Powerlevel10k
- **Modern CLI tools** like lsd, bat, ripgrep, fzf, and zoxide
- **Language runtimes** for JavaScript (Bun), Python (uv), Rust, and Go
- **Selected coding agents**, with provider-specific login steps
- **The Agent Flywheel stack** for agent coordination and memory

The core agent and workflow lessons (`onboard 4` through `onboard 7`) use your
saved selection and safety mode. They show which selected commands are available
and what needs repair or authentication before you can start working.

---

## The Mental Model

Think of your setup like this:

```
Your laptop (cockpit) --SSH--> VPS (the engine room)
                                 |
                                 +-- tmux sessions (persistence)
                                 |
                                 +-- coding agents (the workers)
                                 |
                                 +-- NTM (the orchestrator)
```

Your laptop is just the remote control. The real work happens on the VPS.

If your SSH connection drops? No problem. Your work continues in tmux.

---

## What This Tutorial Will Teach You

1. **Linux basics** - navigating the filesystem
2. **SSH fundamentals** - staying connected
3. **tmux essentials** - persistent sessions
4. **Agent commands** - authenticating and using your selected providers
5. **NTM mastery** - orchestrating multiple agents
6. **The flywheel workflow** - putting it all together

---

## Ready?

Run the next lesson:

```bash
onboard 1
```

Or continue in the TUI menu.

---

*Tip: If you ever break something, you can delete this VPS and re-run ACFS. That's the beauty of VPS development!*
