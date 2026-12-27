# Keeping Everything Updated

**Goal:** Learn how to keep your ACFS tools current.

---

## Why Updates Matter

Your VPS has 30+ tools installed. Each one gets improvements:
- Bug fixes and security patches
- New features and capabilities
- Better performance

Keeping things updated means:
- Fewer mysterious errors
- Better security
- Access to new agent features

---

## The Update Command

ACFS provides a single command to update everything:

```bash
acfs-update
```

That's it! This updates:
- System packages (apt)
- Shell tools (OMZ, P10K, plugins)
- Coding agents (Claude, Codex, Antigravity)
- Cloud CLIs (Wrangler, Supabase, Vercel)
- Language runtimes (Bun, Rust, uv)
- Agent Flywheel stack tools (ntm, slb, ubs, br, bv, etc.)

---

## Common Update Patterns

### Quick Agent Update

If you just want the latest agent versions:

```bash
acfs-update --agents-only
```

### Skip System Packages

apt updates can be slow. Skip them when you're in a hurry:

```bash
acfs-update --no-apt
```

### Preview Changes

See what would be updated without changing anything:

```bash
acfs-update --dry-run
```

### ACFS Self-Update Safety

`acfs-update` updates ACFS itself too. The first time, it turns `~/.acfs` into a git checkout. ACFS files that differ from the new version are replaced, and the old ones go to a dated folder in `~/.acfs/backups`.

To see what an update would do without changing anything:

```bash
acfs-update --dry-run
```

To update your tools and leave ACFS as it is:

```bash
acfs-update --no-self-update
```

If you installed before December 27, 2026, your updater skips ACFS itself, so fixes to ACFS don't reach you until you've run this once:

```bash
acfs-update --bootstrap-self-update
```

That older updater keeps no copies. If you've edited any ACFS files in `~/.acfs`, copy them somewhere else first.

---

## Automated Updates

For hands-off maintenance, use quiet mode:

```bash
acfs-update --yes --quiet --no-self-update
```

This runs without prompts, only shows errors, and leaves the ACFS tree itself alone.

**The control-plane boundary:** because `--no-self-update` leaves ACFS alone,
automated runs keep your stack tools current but never touch ACFS itself --
neither the git checkout nor the deployed runtime copies under `~/.acfs`
(`bin/acfs`, `bin/acfs-update`, the update libraries). Refresh the control plane
separately every so often: run `acfs-update` without `--no-self-update`, or
`git pull --rebase` the checkout and then run `acfs-update --shell-only` to
redeploy the runtime copies. `acfs doctor` warns (`updates.runtime_skew`) when
the checkout and the deployed runtime disagree.

You can add this to a cron job for weekly updates:

```bash
# Edit crontab
crontab -e

# Add this line for weekly Sunday 3am updates
0 3 * * 0 $HOME/.local/bin/acfs-update --yes --quiet --no-self-update >> $HOME/.acfs/logs/cron-update.log 2>&1
```

---

## Checking Update Logs

Every update is logged:

```bash
# List recent logs
ls -lt ~/.acfs/logs/updates/ | head -5

# View the most recent log
cat ~/.acfs/logs/updates/$(ls -1t ~/.acfs/logs/updates | head -1)

# Watch a running update
tail -f ~/.acfs/logs/updates/$(ls -1t ~/.acfs/logs/updates | head -1)
```

---

## Troubleshooting

### apt is locked

`acfs-update` waits up to 10 minutes while Ubuntu installs its own updates. If it still skips apt after that:

```bash
# See which process is holding the lock
sudo fuser -v /var/lib/dpkg/lock-frontend || true

# Wait for other apt operations to finish, then repair interrupted packages
sudo dpkg --configure -a
```

### Agent update failed

Retry the selected agents through the managed updater:

```bash
acfs-update --agents-only
```

The updater preserves your saved module choices. If a selected tool needs to
be reinstalled, use `acfs-update --force --agents-only`; this does not add
providers you omitted. Check the reported failure and update log before
retrying an authentication or network error.

### Shell tools won't update

Check git remote access:

```bash
git -C ~/.oh-my-zsh remote -v
```

---

## Quick Reference

| Command | What it does |
|---------|--------------|
| `acfs-update` | Update everything, including stack tools |
| `acfs-update --agents-only` | Just update agents |
| `acfs-update --no-apt` | Skip apt (faster) |
| `acfs-update --dry-run` | Preview changes |
| `acfs-update --yes --quiet --no-self-update` | Automated mode |
| `acfs-update --no-self-update` | Update your tools, leave ACFS itself alone |
| `acfs-update --help` | Full help |

---

## How Often to Update?

Recommendations:
- **Weekly**: Full update including stack
- **After issues**: If something breaks, update first
- **Before major work**: Get latest agent versions

---

## Next

Learn about managing multiple repositories with Repo Updater:

```bash
onboard 9
```

---

*Tip: Run `acfs-update --dry-run` right now to see what's out of date!*
