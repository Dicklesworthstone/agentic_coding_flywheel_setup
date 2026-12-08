# Your Agent Commands

**Goal:** Login to your coding agents and understand the shortcuts.

---

<!-- acfs:onboard:agents:start -->

## Your Selected Agents

ACFS installs the agents you select. Run `onboard 4` on your VPS to see the
providers selected in your saved installation, their actual executable paths,
and the next login or repair step for each one. An installed command does not
mean that its account is authenticated.

This reference covers the available provider families. Follow only the entries
you selected; the installed lesson omits the others.

| Agent | Interactive command | Managed ACFS Zsh shortcut |
|-------|---------------------|--------------------------|
| Claude Code | `claude` | `cc` |
| Codex CLI | `codex` | `cod` |
| Antigravity CLI | `agy-locked` | `agy` |

The shortcuts are available when the ACFS Zsh configuration is selected and
loaded. Antigravity always uses the locked launcher, including when you use a
different shell.

## Your Saved Safety Mode

The managed launchers read your installation's saved Safe or Vibe policy.
Safe mode preserves the provider's approval and sandbox defaults. Vibe mode
uses the explicitly selected ACFS launch policy. The installed lesson shows
which policy applies; a malformed checkpoint must be repaired before these
launchers can proceed.

Use the interactive commands above for provider defaults, or the managed
shortcuts for your saved ACFS policy. You do not need to copy permission-bypass
flags from a tutorial.

## First Login For Each Selected Provider

Open the authentication guide from the `onboard` menu for instructions matched
to your installation. The examples below are for selected, installed providers.

### Claude Code

```bash
claude auth login
```

Follow the CLI's authentication prompts for the account you intend to use.

### Codex CLI

For a headless VPS, the installed CLI may offer device authentication:

```bash
codex login --device-auth
```

Check the installed version's login options and follow its instructions:

```bash
codex login --help
```

### Antigravity CLI

```bash
agy-locked
```

Follow the CLI's authentication prompts. This is the ACFS model-locked launcher;
use it even when the ACFS Zsh shortcuts are unavailable.

For an explicit one-shot task, Antigravity takes its prompt through `-p`:

```bash
agy-locked -p "Describe this project without editing files."
```

Run this only when you are ready to send a task to your selected provider.

## Optional Credential Backups

If you selected CAAM, the installed lesson provides backup commands for its
supported providers that are also selected in your installation. After logging
in, save a named backup and review the accounts you have registered:

```bash
caam ls
```

CAAM is optional. If it was not selected, authenticate directly with your
selected provider; you do not need account switching to complete this lesson.

## Try One Small Task

Open one selected agent in a project directory. Ask it to describe the project
without editing files, then read its response before requesting changes.
Starting a provider task may use your account's quota or credits. Viewing the
installed lesson itself does not contact providers or start an agent.

## Quick Tips

1. **Start simple** - Let agents do small tasks first
2. **Be specific** - Clear instructions get better results
3. **Check the output** - Agents can make mistakes
4. **Use multiple agents** - Different agents have different strengths

---

## Practice This Now

Display the instructions for this installation:

```bash
onboard 4
```

Complete the listed login steps. If a selected executable is missing, follow
the displayed repair guidance before continuing.

---

## Team Profiles & Secret Slots

If your organization uses a shared ACFS team profile (`acfs-team-profile.json`):

1. **Shared Defaults, Not Credentials:** Team profiles define default module lists, shell preferences, and required service accounts—they **never** store secret values or tokens.
2. **Secret Slots:** Each team member supplies their own required credentials using the selected provider's supported login or credential configuration. Keep secret values out of the shared profile and project files.
3. **Safe Support Bundles:** When generating diagnostics with `acfs support-bundle`, only validated install choices and service-account slot requirements are included. Secret values, provider details, machine addresses, and the raw profile are not collected.

---

<!-- acfs:onboard:agents:end -->

## Next

Now let's learn the workspace workflow for your selected agents:

```bash
onboard 5
```
