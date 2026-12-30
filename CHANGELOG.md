# Changelog

All notable changes to the [Agentic Coding Flywheel Setup (ACFS)](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup) project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Each version links to its GitHub Release (where one exists) or to the tag comparison. Representative commits are linked for traceability.

---

## [Unreleased](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.12.4...HEAD)

## [v0.12.4](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.12.3...v0.12.4) -- 2026-12-30

> Source only: there are no binaries to download. This version repairs the installation on Omarchy, which stopped after a few seconds with the command on the website.

### Changed

- The [Omarchy page](https://agent-flywheel.com/omarchy) shows what `acfs doctor` really reports there, and says that some tools add their own lines to your `.zshrc`.

### Fixed

- **The installer works on Omarchy again.** It asks "Proceed with ACFS install?" before it changes anything, but with the version of `gum` that Omarchy ships, you couldn't see that question. If you pressed `y` anyway, the installer gave up a second later with "ACFS installation failed!": it checked your base packages as root and had never asked for your password. Now the question is there, and `sudo` asks once. If it failed for you, run the same command again.
- On Arch and Omarchy, an installation without errors no longer ends with "Installation Finished With Failures". The installer looked for Oh My Zsh, which it leaves out there on purpose.
- On Arch and Omarchy, a second run and `--only` or `--skip` install system packages with pacman, like the first run does. Before, they left those packages to you, so running the command again couldn't finish an interrupted installation.
- The installer no longer hangs at Markdown Web Browser when you start `install.sh` from a local copy. MDWB's own installer asked a question that you couldn't see and waited forever. This happened on Ubuntu too, but not with `curl | bash`.
- Markdown Web Browser (`mdwb`) installs on Arch and Omarchy. Since v0.12.3 it took them for Ubuntu and failed.
- The installer no longer stops for two minutes at DCG. DCG's own installer asked whether it should add a check to your shell and waited for an answer, on Ubuntu too.
- If something on your Arch machine makes `sudo` keep asking for your password, the installer names the files that can cause it and shows how to fix it. Before, it only said that the account wasn't ready.
- If the installation brings a new kernel on Arch, Docker can't start until you restart. The installer says so now, instead of reporting an error.
- On Arch, `jq` installs even if you haven't updated your system for weeks. The installer asked for a version that the mirrors no longer had.
- `acfs support-bundle` works on a plain Arch system. It needs the `hostname` command, which Arch doesn't include, so the installer adds it.
- After a clean installation with `--mode safe` on Arch, `acfs doctor` no longer warns that it couldn't inspect the `sudo` rules. It checks whether `sudo` asks for your password.
- A successful `curl | bash` installation that asks you questions no longer ends with the warning "child quiescence is not proven". It says that its temporary files are still there and that you can delete them.
- `acfs info` shows "Arch Linux" on Arch, not "Ubuntu unknown (unknown)".
- On Ubuntu 26.04, `acfs credential-preflight` skips binary files again. It took most of them for text, searched them line by line and counted them as checked.
- `acfs provenance` shows which SLB you have, not "unknown", and it lists the Antigravity CLI instead of the retired Gemini CLI.

## [v0.12.3](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.12.2...v0.12.3) -- 2026-12-30

> Source only: there are no binaries to download. This version keeps your account's password out of the installation log and repairs `--mode safe`. Please read the Security entry if ACFS created your `ubuntu` account.

### Changed

- A first visit to the website downloads 50 KB less before its text looks right: the font of the running text no longer brings a second width and letter variants that no page uses. Nothing looks different.
- The troubleshooting page now covers `Could not resolve hostname`, which you get when the command still says `YOUR_VPS_IP`, and `Bad owner or permissions` on your SSH config file.

### Security

- **The installer no longer writes your account's password into its log.** When it creates the `ubuntu` account, it generates a password and shows it once. Since January 26, 2026 it also saved it in `~/.acfs/logs/install-*.log`, which every account on the server could read. Run `acfs-update` to close those logs to other accounts and remove the password from them; if you installed ACFS before December 27, 2026, run `acfs-update --bootstrap-self-update` instead. If you installed with `--mode safe`, the log may be the only place where you can still find the password, so it stays there until you type it for `acfs-update` in a terminal. Servers whose `ubuntu` account already existed aren't affected. If you sent anyone a support bundle made before May 7, 2026, change the password: since then, bundles leave it out.

### Fixed

- **With `--mode safe`, ACFS no longer trips over the password that `sudo` asks for.** SLB, MDWB and SRPS failed to install, and the nightly update reported five failures. SLB and MDWB now install without your password. SRPS can't, so if root runs the installer, ACFS skips it and tells you to install it as yourself.
- After an installation with `--mode safe`, `acfs-update` asks for your password once if you run it in a terminal. Until now it never updated system packages there, not even when you were at the keyboard. The nightly update can't ask, so it leaves system packages, Go, lazygit, lazydocker and SRPS alone and says so.
- `acfs-update` updates SLB. The installer didn't record which SLB it had installed, so the updater took it for your own copy and never touched it. On a server you already have, run `ACFS_FORCE_SLB_UPDATE=1 acfs-update --stack-only` once.
- After an installation with `--mode safe`, the last screen shows root how to set the password that `sudo` asks for. Until now, you were locked out of `sudo` if you missed the generated one or your provider had created the account without a password.
- **If you have a command with `https://acfs.sh` in it, don't run it.** The README, and the installer when it couldn't look up its own version, told you to resume with `curl … https://acfs.sh | bash`. That domain leads nowhere at the moment, and whoever runs it could change that. Both now use the installer in this repository.
- If you start the installer from a folder such as `/root`, which the target account can't read, it now ends with the one command that helps. Before, it went on to suggest resuming from the same folder, which could never work.
- Started from a local copy, the installer's banner says "Local copy". It used to name the newest commit on GitHub, even when the copy was older.
- After you run the installer again with the same version, `acfs undo --list` says "Installed ACFS 0.12.2 again", not "Upgraded ACFS from 0.12.2 to 0.12.2".

## [v0.12.2](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.12.1...v0.12.2) -- 2026-12-28

> Source only: there are no binaries to download. This version repairs what happens after the first install: running the installer again, resuming it, choosing your own tools, and undoing changes.

### Changed

- The wizard, the README and the login message after an Ubuntu upgrade give shorter install times: 15 to 25 minutes instead of 25 to 35. Two of the slowest steps no longer compile anything, and a full install measured with 8 CPUs and 16 GB of memory took 11.4 minutes.
- The wizard and the README show what a server costs month to month: $48.00 for Contabo's 64 GB plan, not about $43. Contabo's order form preselects 24 months, which is $921.60 at checkout, so the steps now say to choose 1 month, and what a server in the US costs extra. The pictures of Contabo's and OVH's pages are new, and one shows that choice.

### Fixed

- `bv`, `caam`, `csctf` and `s2p` install when GitHub refuses to say what their newest release is. It does that after 60 requests an hour from one IP address, which a server behind a shared address can reach before the install even starts. `bv` and `caam` are required, so the whole installation counted as failed.
- Markdown Web Browser (`mdwb`) installs on ARM servers. The Chrome build it used had no ARM version, so this one tool failed there. The fix was tested on an emulated ARM server, not yet on real ARM hardware. The installer also no longer says that RCH is compiled on ARM, which it hasn't been since RCH publishes ARM builds.
- Tailscale, Vault and, on Ubuntu 22.04 and 24.04, PostgreSQL install when you rerun or resume an installation, or choose your own tools. On a server where root had never used `gpg`, they failed with "/root/.gnupg: directory does not exist". Repairs by `acfs-update` failed the same way.
- `--strict` works. The installer accepted it but ran an ordinary install, which goes on after a failed tool and only lists it at the end. Now the run stops after the first phase in which a tool fails, optional ones included, and prints the command that resumes it.
- Reruns and resumed installations no longer print an error after installing `br` and `ms`. Both tools were fine; the installer tried them in a folder where they had no data yet. A phase without any selected tools now says "not selected" instead of "user skipped".
- After you rerun or resume the installer as root, your own account can use the installer, `acfs undo` and `acfs doctor --fix` again. They failed with "Permission denied", because the record of what ACFS changed belonged to root. If that happened to you, run `acfs-update` or the installer: after that, the commands take the record back by themselves, or show you how if `sudo` asks for a password.
- `acfs doctor` no longer calls Antigravity broken after an installation that stopped early. It lacked the file it compares the launcher with.
- When a tool is installed but doesn't work, the summary at the end names it. Until now you only saw something like "8/9 Stack", and had to find the tool in the log.
- If root starts `install.sh` from a copy of the repository in a closed folder such as `/root`, the installer says so at once and shows how to move it. Until now it ran to the end and reported working tools as broken, because the `ubuntu` account couldn't read its files. The usual `curl` command never had this problem.
- The installer's `--help` names every option (16 were missing, such as `--ref`, `--skip-cloud` and `--strict`) and shows an install command that works. The old one had an address that doesn't exist.
- An Ubuntu upgrade no longer ends because one request failed while the server had just rebooted: ACFS tries the package list update and the check for a new release up to three times.
- After an Ubuntu upgrade, `/etc/update-manager/release-upgrades` has your own setting again. If it said `never` or `normal`, ACFS changed it to `lts` for the upgrade and left it that way.
- The wizard and the README follow an upgrade with `sudo journalctl`. Without `sudo`, an account outside the `adm` group sees nothing.
- The demos in the website's lessons work with a finger. On phones, buttons in 48 lessons were 20 to 38 pixels high, some labels were cut off, and wide drawings didn't show that they go on. Two dead links in the guide are gone.
- `acfs doctor` gives a tool 10 seconds to print its version, not 2. On a busy or just booted server it warned about healthy tools and suggested installing them again.
- `acfs doctor` stops a check that hangs as root. Its time limit couldn't reach processes started through `sudo`, so the check went on in the background.
- On Ubuntu 22.04, the fleet tools promote and publish tested candidates. They asked Git for output that version 2.34 doesn't have, and stopped with "local_git_refused". Only combining two histories that both have new commits still needs Git 2.38 or newer, and `--integrate` now says so.

## [v0.12.1](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.12.0...v0.12.1) -- 2026-12-27

> Source only: there are no binaries to download. Use this version instead of v0.12.0. That one mostly fails to upgrade Ubuntu 22.04 and 24.04 servers to 26.04 ("Cannot reach archive.ubuntu.com"), and installs that stay on 22.04 stop after a few seconds.

### Changed

- Installs finish sooner: saving the progress of each of the roughly 300 steps takes about a quarter of the time, and printing a progress line no longer starts `gum`. The lines are in color again. (`b2d79f65`, `4bd0cb13`)
- An install ends with one closing message instead of two, also when something failed. It fits a window of 80 columns, shows the total time, and its commands can be copied without a frame around them. (`a5799132`, `df2d8b05`)
- When tools fail to update because GitHub's hourly limit for your IP address is used up, `acfs-update` says so and names the time to run it again. (`76c2fc20`)
- `ast-grep` comes ready-made from its makers' release, checked against a checksum in ACFS, instead of being compiled for many minutes. `acfs-update` does the same: it no longer compiles every new version, and keeps yours if it's newer than the one ACFS has checked. Cargo compiles `ast-grep` only on a processor without such a build, or during an install when the download fails. (`79e711cc`)
- Markdown Web Browser (`mdwb`) brings its image library ready-made. Its installer no longer adds the 277 packages of `libvips-dev` or compiles anything. (`25f83be9`)

### Fixed

- Installs on Ubuntu 22.04 and 24.04 start again when you use the wizard's command, which upgrades Ubuntu first. Most of Ubuntu's archive servers now refuse the address that ACFS used to test your connection, so the install stopped with "Cannot reach archive.ubuntu.com". It now asks for a file that apt itself downloads, and tries more than once. The pre-flight check and `acfs doctor --deep` had the same problem. (`ef239f73`)
- After an Ubuntu upgrade, the installation starts by itself, and now you can see that. Each login says it's running and asks you not to start it again, or that it stopped and how to look at the end. The message goes away after a clean install. `sudo journalctl -t acfs -o cat -f` follows the upgrade and the installation. (`1c714a50`, `41ab925e`, `a0e35830`)
- The wizard and the troubleshooting page say that a server can refuse SSH for ten minutes or longer in the middle of an Ubuntu upgrade, and that you shouldn't restart it then. (`c7e81309`, `94605223`)
- The installer waits while a new server installs its own updates, for up to 20 minutes, and says so. Until now it gave up after a few seconds, with "Critical issues must be resolved before installation" or "A working system jq is required". An Ubuntu upgrade waits the same way, also after a reboot. `acfs update` waits up to 10 minutes instead of 2.
- Running the installer again on a finished server no longer prints the whole help of `acfs-update` and `acfs doctor`. The pre-flight check no longer suggests removing nvm, which ACFS itself uses for Node.js, or starting fresh when ACFS is already there. (`4082d4f0`)
- The installer no longer warns about "apt/dpkg activity" on every server that has no `jq` yet, and the pre-flight check no longer suggests stopping `unattended-upgrades`, Ubuntu's security updates.
- When an optional tool fails to install, the installer shows the last lines of what its installer said. Until now it said only "failed (non-critical)". For required steps it now shows the end of long output, where the error is, instead of the beginning.
- `acfs-update` skips Agent Mail again when the newest version is already installed. Since a change to Agent Mail's own installer in December, every update downloaded and installed it again.
- Without a systemd user session, as in a container, an update no longer blocks the ones after it. Agent Mail's server, started during the update, kept the update lock, so every later `acfs-update` stopped with "another update holds this target home".
- `acfs doctor` no longer lists a tool whose install failed under "Intentionally Skipped", with "user choice" as the reason. The tool's own check already says what's missing and how to fix it.
- Tools whose own installer uses apt, such as SRPS, wait while Ubuntu's daily upgrade holds the package lock. Until now they failed at once. ACFS sets this in `/etc/apt/apt.conf.d/50-acfs-lock-timeout`, so any `apt-get` on the machine that sets no limit itself waits up to 10 minutes. (`927555b9`)
- `acfs update` names the file when the saved state of your installation can't be read. Until now it said only "Expecting value: line 1 column 30". (`927555b9`)
- A first install sets up SSH keepalive, which keeps idle connections from dropping, and the `agents` workspace. Until now only a second install did. (`d2b0ed45`)
- `agents` opens its tmux session itself, in your own shell. Until now the installer started it: an install piped into another command never ended, and every later tmux session kept the installer's environment. The quick reference shows the keys ACFS really uses, such as `Ctrl-a d`. (`d2b0ed45`)
- The pre-flight check no longer warns "Cannot determine disk space" and "Conflict checks skipped" on a server that has only root. (`0fc4ed0f`)
- Installs that stay on Ubuntu 22.04 work again. They stopped after a few seconds, because 22.04's older `jq` rejected one of our queries, and before that because 22.04 has no `minisign` package. ACFS now installs Ubuntu 24.04's signed package there; everything else still comes from 22.04. The older `jq` also made session export fail, saved logins show as unknown, and task labels disappear from swarm packets. It also takes no answer for a yes, so `acfs doctor --fix` could have repaired Agent Mail without its confirmation that this was safe.
- New servers get the newest finished Node.js release. Since October 29, nodejs.org also lists test versions of Node 27, and the installer picked one of those. If yours did, the next `acfs-update` switches new shells to the finished release and leaves the test version installed.
- `acfs-update` no longer ends with "ast-grep: an older copy shadows the update" on servers set up before December 26. UBS's installer had put an older `ast-grep` into `~/.local/bin`; the update now renames that one to `ast-grep.prev`.
- `--only acfs.doctor` works on a new server. Until now, a small selection like that failed with "install: Permission denied". (`38e1abad`)
- `--only` also works on a new Ubuntu 22.04 server. It stopped in the first step with "log_detail: command not found". (`79e711cc`)
- After you rerun the installer for only some of your saved modules, `acfs continue` shows a command that finishes the rest. Until now it could keep showing the command of an earlier failed run, which never cleared "Installation incomplete". (`61500243`)

## [v0.12.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.11.6...v0.12.0) -- 2026-12-27

> Source only, like every ACFS release: there are no binaries to download. If you installed with the one-line command before December 27, 2026, run `acfs-update --bootstrap-self-update` once: until then, `acfs-update` updates your tools but skips ACFS itself.

### Changed

- `acfs-update` now updates ACFS itself on installs from the website too, with no extra option. The first time, it turns `~/.acfs` into a git checkout and keeps every ACFS file it replaces in `~/.acfs/backups`. The nightly timer still leaves ACFS alone, and so does `--no-self-update`. (`ed96dae5`)
- Installs finish sooner: ripgrep, bat, fd, lsd and dust come from Ubuntu's packages and are only compiled when Ubuntu has no package for one. `bat` and `fd` work under those names in scripts and for agents too. (`4f813b2b`)
- `cc` starts Claude Opus 5.6. `cod` starts `gpt-6.3-astra` at persistent reasoning effort. (`a724b474`, `647bd6c0`)
- Most third-party installers, uv's included, are pinned to URLs that don't change, so an upstream edit no longer stops them. Antigravity, Claude Code and Grok still come from their makers' own addresses: when one of those scripts changes, ACFS skips that tool until the new version is approved. (`d3a0adbc`, `7aefe965`)
- AADC is still opt-in, and now installs from a verified release binary instead of building with Cargo. (`714493f4`)
- `cc`, `cod`, `agy`, guided projects and swarm panes all start with the mode and modules you chose at install time. (`f9104210`, `69662eaf`, `be2b57ee`)
- agent-flywheel.com has a new design, loads much faster, and has the slide deck at `/presentation` and a guide for a local Ubuntu VM at `/local-vm`. (`5f1b4d8d`, `6e97fbbc`, `823434f5`)

### Added

- Antigravity works in swarms: `acfs swarm` can launch, recover and hand work to it. `acfs newproj` can connect it to Agent Mail, and its model choice survives updates. (`6a028179`, `513f2c5e`, `9d9dfe78`, `fcf737ac`)
- `acfs newproj` sets up Rust and Go projects as well as Python and TypeScript. (`a53a6205`)
- `acfs onboard` shows the lessons for the tools you installed, and helps you sign in to every agent you selected. (`7ff655ae`, `8904be65`)
- `acfs doctor --fix --prompt` asks before each repair, and `--only module:<id>` repairs one module. (`a79174d7`, `efd0b05a`)
- `acfs session` exports conversations straight from the CASS archive. (`35d6bccd`)
- `acfs update` maintains LazyGit and LazyDocker. With `--force` it also reinstalls missing or broken Tailscale, Vault, PostgreSQL 18, Oh My Zsh, Bun, uv and command-line tools you selected. (`608f1316`, `3a4b2eaa`, `37705933`, `dd624277`, `369cb8c7`)
- `acfs continue` lists the post-install checks that still have to pass, and how to retry them. (`051f3fff`)
- `acfs notifications agents on` sends a message to your phone when Claude Code or Codex finishes or needs you. (`1417e232`)
- Plugins: reviewed archives and pinned release files can be installed, and an interrupted install recovers. (`92e88a5e`, `45b07085`, `2715e95b`)

### Fixed

- An install of selected modules no longer leaves `~/.acfs/tmux` and `~/.acfs/zsh` owned by root. On such an install every update of ACFS stopped with "Permission denied"; `acfs-update` now repairs the folders. (`ed96dae5`, `4f813b2b`)
- Ubuntu 26.04: timeouts stop the whole process tree, and swarm durations no longer run backwards. (`94f07a6f`, `a75619da`, `6bb3fef4`)
- An install that's cut off by a reboot, a closed connection or a crash continues with the same plan and modules. (`18585937`, `8d58ba52`, `6e685efd`)
- Resuming an install no longer breaks the `acfs` command. If yours answers "cannot use custom runtime checkpoint", run `acfs-update --bootstrap-self-update` once. It replaces ACFS's own files in `~/.acfs`, so copy any edits you made there first. (`d92e204a`)
- The resume command that an install prints picks up installers approved in the meantime. If an older install printed yours, use the install command from the website instead. (`d92e204a`)
- When a phase of the install fails, you see which tools failed and why, that the installer goes on, and how to log in. (`d92e204a`)
- An install and an update of the same account can't run at the same time. (`e03182f0`)
- Minimal images: the installer brings its own sudo, Python and jq, and Agent Mail no longer makes it end with an error where there's no user systemd. (`2c92afb7`, `e8365884`, `0bc04108`, `d92e204a`)
- The installer installs Docker Compose. Until now it asked Ubuntu for a package that isn't there, and moved on. (`9836fe75`)
- Without `--yes`, `curl … | bash` went silent after the question about your SSH key. You see its progress and errors again. (`9836fe75`)
- `acfs update` checks that every tool it replaced still runs, and keeps the old one if the new one fails. (`6268e981`, `f67c5ae0`, `5a428d9b`)
- `acfs update` no longer picks an alpha of Node, refuses Grok's self-updated files, rebuilds unchanged Cargo tools, or restarts a busy `rch` for nothing. (`eb5f2365`, `477605b8`, `ffe83820`, `fa7165a0`)
- `acfs update` repairs a Rust nightly that a failed `rustup update` left without Cargo. (`a951dce8`)
- `acfs update` no longer stops at the shell tools when one of them fails. With Atuin installed, an invalid `~/.claude/settings.json` was enough to miss every stack update and the summary. (`dadf3a03`)
- `acfs update --dry-run` leaves Atuin's launcher and your agents' hooks alone. (`dadf3a03`)
- A `NODE_VERSION` or `METHOD` you've set for something else no longer changes how `acfs update` installs nvm. (`dadf3a03`)
- Root can run `acfs` and `acfs-update` for another account's installation again, from `/root` too. (`d92e204a`)
- `acfs update` skips GitHub extensions while you aren't signed in to GitHub, instead of reporting a failure. (`d92e204a`)
- Installing or repairing UBS no longer adds an older second `ast-grep`, and `acfs doctor --fix` no longer lets it change Claude's settings. (`d92e204a`)
- `acfs info` says which tools aren't installed. (`d92e204a`)
- Custom installation folders keep their settings through login, updates and `acfs doctor`. (`8c58f0d7`, `923ee2e3`, `cff41e56`)
- `agy` starts with the model name that agy 1.6.4 expects, so `agy --print` works again. (`c50fc6c5`)
- `acfs swarm status` reads Agent Mail's file reservations, so `acfs swarm doctor` can name the stale ones and print a command that releases them. (`6bb3fef4`)
- The `scripts/swarm-fleet-*.py` commands work on btrfs. Most of them refused their own new files there, with "unexpected_state_member" or "state_changed_during_operation". (`fe1a5f47`)
- `acfs swarm inventory` no longer flushes every disk on Ubuntu 26.04 each time it saves. On a busy server an import took seconds longer. (`cdd0b4c0`)
- `acfs doctor` no longer warns about `mdwb` when it works, or calls Go broken when you start it in a folder your account can't enter. (`41a34d08`, `2080ee54`)
- `acfs changelog` shows what your last update brought. (`6bb3fef4`)
- Ctrl+C quits the `acfs onboard` menu, and its menus show up again in plain terminals. (`6bb3fef4`, `83bb367f`)

### Security

- Support bundles hide session cookies, passwords in command lines and credentials behind JSON escapes. (`6188b23c`, `ce668178`)
- Support bundles no longer contain the titles of your open tasks or the names of the agents working on them. If you've attached one to a public issue, look at its `swarm_status.json`. (`33296ea9`)
- Swarm packets and sanitized session exports hide more kinds of credentials, OAuth tokens and HTTP headers among them. (`74580c3f`, `3afbd02a`)
- If a tool's checksum doesn't match, hold that tool. Editing `checksums.yaml` on an installed system does nothing, and the docs now say so. (`7a362144`)

## [v0.11.6](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.11.5...v0.11.6) -- 2026-11-24

> Source-only installer release, matching the existing ACFS publication venue (no uploaded binary assets).

### Agent Mail, Doctor & CLI Reliability

- **Harden Agent Mail readiness probes, detached fallback, and two-binary symlink repair** (`eb35b9fb`, `d9edccfa`, `290866b8`) -- hardened `/health/readiness` retry/probe paths across `scripts/lib/stack.sh`, `scripts/lib/acfs-services.sh`, `scripts/lib/doctor.sh`, and `acfs.manifest.yaml`; detached `doctor_fix.sh` non-systemd fallback launches via `setsid`; added two-binary (`am` + `mcp-agent-mail`) symlink repair, merged backup metadata, accurate per-link journal/fix summaries, target verification after fresh installation, and subshell-wrapped `--undo` rollback commands in `scripts/lib/doctor_fix.sh`.
- **Wire `zstd` and `minisign` into `cli.modern`** (`eb35b9fb`) -- ensured modern CLI bootstrap installs both `zstd` and `minisign` alongside archive/verification tooling (regenerated into `scripts/generated/install_cli.sh`, `scripts/generated/doctor_checks.sh`, and `scripts/generated/manifest_index.sh`).

### Installation-Intent Binding, Status & Wizard Hardening

- **Bind diagnosis, repair, daemon lifecycle, updates, and `newproj` to saved installation intent** (`b5db8910`..`455bd6a4`) -- preserved Safe vs. Vibe installation mode and target-account ownership across resume/repair flows, `acfs doctor` / `doctor --fix` / `--undo`, `acfs services`, Bun/native agent updates, and `newproj` workspace handoffs; kept refused recovery and preview commands from recording failure state; reported failed and partial installation checkpoints across status output formats; and added release-preserving existing-VPS wizard setup with SSH handoff.
- **Align clean-Ubuntu unit suites with hardened fail-closed semantics** (`290866b8`) -- updated clean-Ubuntu unit test fixtures and source-contract assertions (`test_ubuntu_upgrade_main.py`, `test_resume_state_gate.py`, `test_changelog_export_status.sh`, `test_bun_install_env.bats`, `test_update.bats`, `test_doctor_fix.sh`) without weakening assertions.
- **Regenerated manifest & 122-entry internal script checksums** -- zero manifest drift across all 75 modules, 464 semantic drift contract checks, and 48/48 verified upstream installer pins.

## [v0.11.5](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.11.4...v0.11.5) -- 2026-11-23

> Source-only installer release, matching the existing ACFS publication venue (no uploaded binary assets).

### Installer & Doctor Reliability

- **Detach non-systemd `stack.mcp_agent_mail` background fallback with `setsid`** -- updated `launch_agent_mail_fallback` in `acfs.manifest.yaml` (regenerated into `scripts/generated/install_stack.sh`) and `install.sh` to launch `am serve-http` via `setsid nohup` when `setsid` is available, preventing the verified bootstrap process-group quiescence check (`_acfs_wait_for_bootstrap_group_quiescence`) from failing non-systemd/container `curl|bash` installs while the healthy Agent Mail daemon remains running.
- **Retry Agent Mail readiness probe briefly after liveness succeeds** -- updated `stack.mcp_agent_mail` verification (`acfs.manifest.yaml` / `scripts/generated/manifest_index.sh`) and `scripts/lib/doctor.sh` to retry `/health/readiness` briefly once `/health/liveness` responds `200 OK`, tolerating Agent Mail's bounded readiness-cache lazy refresh (`503 database_probe_stale` on the first request after idle expiry during finalization) while still failing closed if readiness does not recover. Covered by new regressions in `tests/unit/test_stack_agent_mail_mask.sh`.
- **Regenerated manifest & 121-entry internal script checksums** -- zero manifest drift across all 75 modules, 461 drift contract checks, and 48/48 verified upstream installer pins.

## [v0.11.4](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.11.3...v0.11.4) -- 2026-11-23

> Source-only installer release, matching the existing ACFS publication venue (no uploaded binary assets).

### Installer Reliability

- **Fix `stack.mcp_agent_mail` abort under `set -euo pipefail` when `lsof` inspects an unoccupied port 8765** -- guarded `agent_mail_port_holder` in `acfs.manifest.yaml` (regenerated into `scripts/generated/install_stack.sh`) and both port-holder diagnostic probes in `install.sh` against `lsof`/`ss` returning exit status 1 when port `8765` is free and against early-closing `head` pipes (`SIGPIPE`), and simplified the `systemctl --user` fallback branch check. Fixes fresh installs on minimal Ubuntu 24.04 container/VPS images that have `lsof` without `ss` (`iproute2`), with regression tests in `tests/unit/test_stack_agent_mail_mask.sh`.
- **Regenerated manifest & 121-entry internal script checksums** -- zero manifest drift across all 75 modules, 461 drift contract checks, and 48/48 verified upstream installer pins (`dcg v0.17.1`, `xf v0.5.1`, `fmd v0.8.1`, `bv v0.28.0`, `ntm v1.39.0`, `mcp_agent_mail v0.3.41`, and the rest of the flywheel stack).

## [v0.11.3](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.11.2...v0.11.3) -- 2026-11-23

> Source-only installer release, matching the existing ACFS publication venue (no uploaded binary assets).

### Verified Checksums & Ecosystem Alignment

- **All 48/48 verified installer checksums match live upstream** -- includes the validated `dcg` installer checksum update (`7d1cbbfa`, SHA-256 `d882e6fe510df5d2f9d29b93f108f23c4cb36931bfe9c2f01f5c047ca3e8a9dd`) delivering the `v0.17.1` stripped-container no-`python3` hook-merge fix, plus regenerated manifest provenance and the 121-entry internal script integrity ledger with zero drift.
- **Ecosystem releases verified live** -- confirmed latest upstream installer pins and live release artifacts for `dcg v0.17.1`, `xf v0.5.1`, `fmd v0.8.1`, `bv v0.28.0`, and `ntm v1.39.0` (alongside `frankenpandas v0.7.1`, `frankenmermaid v0.6.1`, `mcp_agent_mail v0.3.41`, `asupersync v0.7.0`, `slb v0.6.2`, `sbh v0.8.0`, `ee v0.19.0`, `br v0.7.6`, `cm v0.6.0`, `pt v2.4.2`, `fsfs v1.13.0`, `pi v0.9.0`, `s2p v0.3.5`, `brenner_bot v0.5.0`, `rano v0.2.2`, and `ms v0.4.0`).

### Dependencies & Web Maintenance

- **Web workspace patch/minor dependency updates** -- updated `@tanstack/react-query`, `@tanstack/react-query-persist-client`, and `@tanstack/query-sync-storage-persister` from `5.108.3` to `5.108.4` (`query-core` GC timer cleanup) and `lucide-react` from `1.77.0` to `1.78.0`, with 0 vulnerabilities reported across 640 packages (`bun audit`).

## [v0.11.2](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.11.1...v0.11.2) -- 2026-11-23

> Source-only installer release, matching the existing ACFS publication venue (no uploaded binary assets).

### Verified Checksums & Ecosystem Alignment

- **All 48/48 verified installer checksums match live upstream** -- authorized and pinned external `agents.grok` (`https://x.ai/cli/install.sh`) to audited SHA-256 `bdd23859b10bd0c1492ffc3443e8413b73a9b09966d48d4d3fa32121043956fc` ([#522](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues/522)), published refreshed `fsfs` checksum (`449f40792b91c8afe1dd12a1c1aa617714d11c9b28bf390bf27ccae3f8039728`), and regenerated manifest provenance and the 121-entry internal script integrity ledger with zero drift.
- **Wave tool alignment verified live** -- confirmed all upstream installer pins and live release artifacts including `slb v0.6.2`, `sbh v0.8.0`, `dcg v0.17.0`, `bv v0.27.0`, `ee v0.19.0`, `fmd v0.8.0`, `mcp_agent_mail v0.3.41`, `xf v0.5.0`, `rano v0.2.2`, `brenner_bot v0.5.0`, `pi v0.9.0`, `s2p v0.3.5`, `fsfs v1.13.0`, `ms v0.4.0`, `cm v0.6.0`, `pt v2.4.2`, and `br v0.7.6`.

### Installer, Doctor, Wizard, Plugin & Swarm Fixes

- **Module scope & Bun repair (`0a08d96b`)** -- preserve resolved module scope across base package installation and recover stranded Bun global links only for owned, selected modules.
- **Explicit doctor severity (`a48c81bb`)** -- fail missing explicitly requested stack/utility tools (`dcg`, `mcp_agent_mail`, `ru`, `br`, `ms`, `rch`, nightly timers) while preserving default/legacy warnings and excluded-module skips.
- **Web wizard scope lowering (`78117c72`)** -- lower explicit defaults-only Safe and Vibe mode profiles to the mode-free Full selector so prior subset checkpoints cannot silently override reviewed default installs.
- **Plugin dependency phase ordering (`4ff40495`)** -- order validated dependency closures by phase stably across selected branches.
- **Antigravity launcher & settings accounting (`e39071cb`)** -- report locked-launcher and bounded settings-priming failures through `run_cmd`, honor `--abort-on-failure`, and avoid installing launchers for absent agents without `--force`.
- **Swarm packet secret redaction (`40630f95`)** -- redact encoded provider tokens, PEM blocks, password-bearing URL userinfo, and Cookie/Set-Cookie values inside JSON and Markdown swarm packets.

## [v0.11.1](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.10.0...v0.11.1) -- 2026-11-23

> Supersedes `v0.11.0` (which tagged `84d4ef23` before the release commit landed). Over 900 commits since v0.10.0. Source-only installer release, matching the existing ACFS publication venue (no uploaded binary assets).

### Installer, Scope & Reliability

- **End-to-end saved module scope** -- resolved module selection now persists cleanly across retries, bootstrap recovery, smoke checks, onboarding, `acfs update`, and provisioning packets without leaking unselected modules or prerequisites into managed scope.
- **Hardened `acfs doctor` & targeted repairs** -- added validated targeted repairs with `acfs doctor --fix --only`, nightly update health reporting next to rollback checks, bounded readiness/startup probes that keep interrupted probes inconclusive, and manual-repair reporting for broken launchers.
- **Safer updates & service drift recovery** -- added opt-in restart of stale services detected by drift checks, Codex/Claude launcher repair with pre-success verification, shell-tool restoration with per-step verification, target-account boundary enforcement, and `umask 0002` runtime permission repair before bootstrap admission.
- **Guided first-project creation & agent defaults** -- connected verified installations to guided `acfs newproj` workflows with isolated Beads storage and reviewed GitHub/`ru` registration; updated default launcher pins for `agy` (Gemini 4 Neon XHigh) and `cod` (gpt-6.2-sol xhigh).
- **Swarm, fleet & cloud workflows** -- added batched immutable receipt reads, offline dispatch recovery audits, parallel fleet observation with append-only watch evidence, verified memory ceilings (`capacity`), and Markdown agent setup briefs for cloud environments.
- **Manifest & quality fixes** -- resolved ShellCheck warning in `scripts/lib/status.sh`, fixed `declare -gA` scoping in `scripts/lib/state.sh` and `scripts/lib/update.sh`, tightened the `toolchain.bun_only` word boundary in `scripts/lib/policy_lint.sh`, updated the bounded `verify_run_as` manifest test assertion, and fixed the trailing syntax error in `tests/unit/test_swarm_fleet_receipt_batch.py`.

### Verified Checksums & Ecosystem Alignment

- **All 47/48 verified installer checksums match live upstream**, including every ACFS-distributed flywheel tool refreshed in this release cycle (`cm`, `mcp_agent_mail`, `fmd`, `bv`, `ee`, `pt`, `fsfs`, `s2p`, `pi`, `brenner_bot`, `rano`, `xf`, `ms`, `slb`, plus `ru`, `dcg`, `dsr`, `rch`, `ubs`, `casr`, `asb`, `srps`).
- **External authorization boundary preserved** -- optional, disabled-by-default `agents.grok` (`https://x.ai/cli/install.sh`) remains on its reviewed pin pending explicit human authorization in [#522](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues/522); this release does not silently authorize unreviewed third-party installer bytes.
- Added exact reviewed-subset external checksum authorization, private checksum evidence export/verification, and offline monitor diagnostics.

### Web (`apps/web`) & Dependencies

- Upgraded website and manifest workspace dependencies (`next` 16.4.6, `react`/`react-dom` 19.3.1, `@next/third-parties` 16.4.6, `@tanstack/*` 5.108.3, `framer-motion` 14.14.0, `lucide-react` 1.77.0, `three` 0.187.0, `tailwindcss` 4.3.5, `eslint` 10.15.0, `zod` 4.6.7, `@playwright/test` 1.65.1) with **0 `bun audit` vulnerabilities** across 640 packages.
- Web wizard improvements: preserved team profile constraints, tailored account sign-in guidance to selected installations, and connected verified installs to first-project onboarding.

### Verification Summary

- Manifest & generated artifact drift: `scripts/check-manifest-drift.sh --json` clean (0 drift across 121 internal checksums, 75 manifest modules, and 461 semantic contract checks).
- Bash syntax & linting: `bash -n` 142/142 clean; warning-level `shellcheck -S warning` 142/142 clean (0 warnings, 0 errors); `scripts/tests/lint_declare_scoping.sh` 74/74 clean; `tests/unit/test_policy_lint.sh` 9/9 pass.
- Suites: `@acfs/manifest` type-check + 1170/1170 non-skipped `bun test` pass (5 root-only skips, 0 failures); `@acfs/web` type-check, lint (0 errors), 1119/1119 unit tests (1 skip, 0 failures), and production Next.js build pass; root Ubuntu upgrade orchestration tests 127/127 pass in `ubuntu:24.04`; `tests/vm/bootstrap_offline_checks.sh` passes in `ubuntu:24.04`.
- External checker (`automated_flywheel_setup_checker` v0.1.0): `validate`, `list`, and `check --dry-run --local` pass; `--check-urls --check-hashes` reports 48/48 reachable URLs and 47/48 matching hashes (only optional `grok`, tracked in [#522](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues/522)).

## [v0.10.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.9.0...v0.10.0) -- 2026-10-02

- Ordinary installs preserve supported Ubuntu 22.04/24.04 LTS releases. An OS
  release upgrade requires an explicit `--target-ubuntu=26.04` (or another
  supported LTS destination); `--skip-ubuntu-upgrade` takes precedence in either
  argument order. Non-root sudo, Docker, and WSL installs no longer enter the
  root-only, reboot-capable upgrade phase by default.
- The system checkpoint gate still blocks unfinished or malformed upgrades
  before any package changes. A sudo user can now validate a completed
  root-only checkpoint through an absolute, privileged read of the fixed system
  path, without changing its permissions or trusting inherited runner paths.
- Real CLI, orchestration, and root-only checkpoint regressions cover the new
  default, explicit upgrade ordering, skip precedence, and preserved evidence.
  README recipes distinguish LTS retention from opt-in upgrade qualification.
- Qualification limits are tracked in [#426](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues/426).
  The complete web suite reports 803 passes and 48 failures: 43 stop at an
  incomplete test import allowlist, and five are fixture or expectation
  mismatches. Affected behavior remains unqualified by those tests. The manifest
  suite reports 959 passes, four failures, and five skips under a normal user
  with umask 0022;
  the remaining failures concern non-default plugin publication/schema fixtures
  and two process timeout assertions. These suites are not fully green.
  Existing resume harnesses also need updated checkpoint schemas and helper
  extraction. External installer checksum changes remain subject to explicit
  authorization; this release does not authorize new upstream bytes.
- A real Ubuntu 24.04 factory qualification retained 24.04 and passed all eight
  critical smoke checks, but the full installer exited 1 because the UV and DCG
  checksum guards refused changed upstream installers. The guest-local published
  checker passed `validate`, `list`, and `check --dry-run --local`. Repeat-install,
  zero-warning doctor, and subsequent service assertions were not reached;
  opt-in Ubuntu 26.04 upgrade remains unqualified. See
  [#427](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues/427).
  The exact v0.9.0 and current stock checksum guards both reject today's same
  upstream bytes and current pinned checksums. This component comparison does
  not establish full-factory parity: the v0.9.0 factory run disconnected during
  its guest kernel reboot before reaching those installers.

## [v0.9.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.9.0) -- 2026-09-04

> 57 commits since v0.8.0 (2026-08-25 through 2026-09-04). Installer-only release, like every ACFS release: the deliverable is that this tag installs. Pinned install: `curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/v0.9.0/install.sh" | bash -s -- --yes --mode vibe --ref v0.9.0`.

### Update & service reliability

- **`acfs services` repairs partial sessions** (GH #381, #382, #383) -- `start` on an existing `acfs-svc` session relaunches only the panes whose process is not running (`acfs services repair` is the same operation under its own name), `restart` preflights every managed binary against the post-install smoke checks before stopping anything and named services restart independently (`acfs services restart cass`), managed binaries are resolved from the ACFS install directories as well as `PATH`, and running-binary drift (a live service still executing a replaced, deleted inode) is detected from `/proc/<pid>/exe` and reported by `services status`, `services drift`, `acfs doctor` and the end of `acfs update` ([`7c4e3462`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7c4e3462))
- **Per-tool holds, post-install rollback and partial-failure exit codes** (GH #357) -- `acfs hold <tool> --reason R [--version X] [--expiry D] [--owner O]`, `acfs unhold <tool>` and `acfs holds`; a fresh install that fails its smoke check is rolled back to the retained `.prev` binary with a backoff that `--force` overrides; `acfs doctor` reports every hold and every rolled-back tool; `acfs update` exits 0 / 1 / 2 for success / total failure / partial failure ([`00be20a9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/00be20a9), [`7c102849`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7c102849))
- **Per-tool smoke probes with a headless-safe fallback chain** (GH #378) -- `--version` then `--help` then `version`, with per-tool overrides for fsfs, mdwb and pfr; a binary that executes but rejects every probe is `unsupported` and kept, only a `broken` verdict (timeout, cannot execute, signal, traceback) rolls back ([`4567aad8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/4567aad8))
- **Agent Mail liveness (3 s) and readiness (10 s) probes are split** and "alive, readiness slow" is reported distinctly (GH #362) ([`b8292ff8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b8292ff8)); the custom MCP Agent Mail update block honours holds (GH #377)
- **minisign is provisioned on upgraded hosts** (GH #375) because the `mcp_agent_mail` >= 0.3.31 and `caam` >= 0.1.18 installers verify release signatures and fail closed without it; `acfs doctor` reports it under Core tools ([`0a1a6b66`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0a1a6b66), [`b6036d09`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b6036d09), [`705dd024`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/705dd024))
- **`acfs update` is serialized with a per-UID flock** on a deterministic lock path, guarded for sourced contexts (GH #347) ([`045d0400`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/045d0400), [`ccfa1c87`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/ccfa1c87), [`aa923d6d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/aa923d6d))
- `refresh_checksums` no longer clobbers a tracked `checksums.yaml` on git-checkout installs (GH #364) and replaced local `acfs.zshrc` edits are flagged (GH #359) ([`2fda8528`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2fda8528)); `acfs changelog --since 30d` parses durations instead of crashing (GH #376)
- Manual service lifecycle and the nightly control-plane boundary are documented; `acfs doctor` detects checkout-vs-runtime skew (GH #360) ([`e5807b7b`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e5807b7b)); the atuin daemon socket check and the managed-loader atuin init land (GH #359) ([`0c645fde`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0c645fde))

### Installer

- **`--only` / `--only-phase` / `--skip` are enforced on the legacy Arch paths, SRPS auto-skips off apt** (GH #350) and nvm's npm-prefix exit 11 no longer fails a successful node install (GH #351) ([`b4a9f9dc`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b4a9f9dc))
- **Stack-phase success is no longer reported when `--only` modules fail** (GH #373) ([`d88e6280`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/d88e6280)); `TERM` survives the sanitized verified-installer environment (GH #370); `CARGO_TARGET_DIR` is resolved in the four cargo-build-and-cp installs (GH #371); the base package batch provisions `libsqlite3-dev` (GH #372) and `minisign`
- **Antigravity's default model is Gemini 3.8 Flash (High)** -- `agy-locked`, `agy_model_guard.sh`, the manifest launcher settings, the ntm config template, `acfs info`, the docs and the web copy all move from 3.7 ([`3b66d00d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3b66d00d), [`cd1c7854`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/cd1c7854))
- atuin's daemon socket is pinned under `~/.local/share/atuin/` (GH #358), the atuin guard reads `/proc/$PPID/comm` instead of forking `ps` twice per command (GH #359), the cosign check is version-aware (GH #367) and the checksum monitor accepts bun's `bunx` hardlink (GH #355) ([`03ade8da`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/03ade8da))
- Support bundles redact identity paths so real bundles pass the fail-closed gate (GH #369) ([`5b2f1a78`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5b2f1a78)); bun wrappers and the monitor put the pinned Bun on the clean-environment `PATH` ([`93d07d81`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/93d07d81), [`2788aa16`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2788aa16))

### Release gate & checksums

- **`VERSION` must equal `install.sh`'s `ACFS_VERSION`** -- `scripts/release-doctor.sh` gates on it after v0.8.0 shipped with a stale `VERSION` (GH #352) ([`81ac331c`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/81ac331c))
- **`scripts/check-manifest-drift.sh --fix` regenerates, commits and pushes drifted generated checksums** and no longer refuses a clean tree ([`25a9638f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/25a9638f), [`18a84749`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/18a84749))
- Installer pins re-verified against live upstream: twelve in one sweep (GH #374), cass / grok / fmd (GH #361, #366), sbh after its asset renaming, atuin / br / dcg / mcp_agent_mail, and the web manifest provenance hash kept in sync ([`0a1a6b66`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0a1a6b66), [`babca45c`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/babca45c), [`8975eb4a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/8975eb4a), [`cbd80302`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/cbd80302))
- Checksum monitor: the monitor host's pinned Bun is tracked (1.3.8 -> 1.4.0), umask-002 checkouts and clean clones survive, distro-managed coreutils targets are accepted, and validator namerefs no longer shadow the caller's arrays ([`dc57e05e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/dc57e05e), [`4be857be`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/4be857be), [`f631dba9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f631dba9), [`fbe6b4b4`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/fbe6b4b4))

### Web (apps/web)

- UI/UX audit follow-through: light-mode dark islands, accessibility names, targets and scroll regions, honest claims, guide heading levels, a `transition-all` sweep, the wizard's Linux skip and mobile dock, and manifest types ([`57e590ac`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/57e590ac), [`e53341b9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e53341b9), [`d8f2c0dc`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/d8f2c0dc))
- Setup wizard flow, step validation and command-card ergonomics; OS selection, accounts wizard and the coordination diagram; glossary, troubleshooting, workflow and tool deep-dive pages ([`eeda34b5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/eeda34b5), [`0623e3c8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0623e3c8), [`4eb87304`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/4eb87304))
- The lesson sidebar stays visible and remembers its scroll position (GH #356); wizard screenshots ship with the site instead of 404ing raw URLs (GH #363); Fragment keys, an intersection observer for the terminal and SVG hydration precision ([`b9448756`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b9448756), [`1d053cfd`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1d053cfd), [`86a3dc25`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/86a3dc25))

## [v0.8.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.8.0) -- 2026-08-25

> **The installer works again.** `v0.7.0` failed its own integrity check before doing anything: the committed `internal_checksums.sh` ledger was stale relative to covered files, and it asserted membership for `install.sh` itself, which arrives via `curl | bash` and is structurally never inside the bootstrap archive it downloads. This tag regenerates the ledger in the same commit as the `ACFS_VERSION` bump (the bump is itself a change to a covered file) and adds a pre-commit hook against content drift. Verified at `f659b12a` in a clean `ubuntu:22.04` container on `linux/amd64` with the exact README command, piped and never saved to disk: 0 integrity failures, 0 install failures, and both `--print` and `--yes --mode vibe --dry-run` complete cleanly. No downloadable assets: the deliverable is that this tag installs. Known limitations recorded on the release: the hook is not retroactive for existing clones, and it catches content drift, not membership drift.

## [v0.7.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.7.0) -- 2026-06-26

> **ACFS Update Reliability Release.** `acfs update` owns the MCP Agent Mail readiness loop instead of failing on the upstream installer's remote HTTP probe, Agent Mail service validation uses readiness-aware health probes with a longer startup window, DCG stack updates survive transient installer failures and always re-register the Claude Code hook with `dcg install --force`, and `AGENTS.md` mandates verification with the [automated flywheel setup checker](https://github.com/Dicklesworthstone/automated_flywheel_setup_checker) before a release. Everything below shipped in this tag as well.


> 427 commits since v0.6.0 (2026-02-02 through 2026-03-21). Internal version bumped to 0.7.0 in [`729822e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/729822eb).

### Agent Guide (GH #314)

- **ACFS-owned agent guide storage** -- the flywheel agent guide is now generated only under `~/.acfs/docs/flywheel-agent-guide.md`; ACFS no longer automatically writes `/AGENTS.md`, and `/data/projects/AGENTS.md` is seeded from the ACFS-owned template (`~/.acfs/docs/AGENTS.workspace.md`) only when absent and never overwritten
- **`acfs agents` command** -- `update` regenerates the canonical guide; `install --codex-global | --workspace | --root | --project DIR | --to PATH` explicitly deploys it, creating destinations only when absent and writing a `<dest>.acfs-new` merge candidate on collision; `path` prints the canonical location
- **Correct user context for tool detection** -- the generator resolves the target user (via `SUDO_USER`/`ACFS_TARGET_USER`) and prepends the user's tool dirs (`~/.local/bin`, `~/go/bin`, ...) to PATH, so `acfs update` run through sudo no longer reports user-local tools as "not installed"; the updater and installer now invoke the generator as the target user instead of root
- **newproj beads hardening (GH #315)** -- `br init` failures during project creation now surface their reason (stderr no longer discarded) and the TUI shows a visible "skipped" state instead of silently resetting the step

### Installer & CLI

- **`acfs services` command** for unified daemon management -- start/stop/restart Agent Mail, CM, and the CASS indexer from one place ([`2d48c4b`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2d48c4b1))
- **`--only` and `--only-phase` flags** allow selective tool or phase installation on fresh VPS installs, with OR semantics when combined ([`da096a7`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/da096a7c), [`287dc59`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/287dc596))
- **`--stack-only` flag** for `acfs update` to update only Agent Flywheel stack tools ([`6199da1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/6199da18))
- **`loginctl enable-linger`** so `systemctl --user` services survive SSH disconnects on fresh installs ([`fff5933`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/fff59332))
- **Verified installer framework** -- `install_asset_from_path` helper, DSR migrated to verified installer, 13 missing tool installers added ([`bcd4734`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/bcd47348), [`e81279f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e81279fa))
- **Version + commit hash shown** in `acfs update` output for traceability ([`711c06a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/711c06a8))
- **8 new stack tools integrated** across install, update, and E2E test surfaces ([`7629cf1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7629cf11))
- **Atomic file writes** for workflow templates; CR stripped earlier in redirect parsing ([`1b0fb6a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1b0fb6ac))
- **Curl timeouts** added to prevent indefinite hangs during installs and updates ([`46a1bb9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/46a1bb9c), [`47ff6a6`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/47ff6a6e))
- **`acfs update` self-update orphan recovery** and MDWB `--yes` flag ([`bb62f5f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/bb62f5f8))
- Fixed `--only` flag overriding resume skip logic; fixed Gemini `trustedFolders` format ([`831add0`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/831add05))
- Fixed missing tools phase 5 dispatch ([`729822e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/729822eb))
- Fixed duplicate `esac` causing syntax error on fresh installs ([`3ddba53`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3ddba53e))
- Fixed symlink repair path for agent-mail binary ([`7717fdd`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7717fdd7))
- Fixed dots in usernames and added agent-mail flag corrections ([`e81279f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e81279fa))
- Restored accidentally deleted verified installer functions ([`137f7b9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/137f7b94))
- Resolved `acfs update` failures from unbound variable and untracked files ([`1f76ef9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1f76ef9e))
- Corrected four `acfs doctor` secondary checks that always warned ([`17093da`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/17093dab))

### Agent Mail

- **MCP Agent Mail as systemd managed service** -- replaces tmux-spawn with proper systemd unit, `LimitNOFILE=65536`, `Restart=always`, backend auto-detection ([`17d2fd4`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/17d2fd47), [`a806cc5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a806cc5a))
- **Service lifecycle overhaul** -- target-context execution, expanded manifest drift detection ([`5db9a70`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5db9a708))
- **Switched from Python to Rust installer** ([`e9cdfb1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e9cdfb1e))
- Fixed `--dest` vs `--dir` and removed invalid `--no-start` flag ([`fbbaaa3`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/fbbaaa3e), [`18192b9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/18192b9f))
- Health endpoint polling for success detection ([`42f3ad0`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/42f3ad0b))
- Spurious `--` separator removed from s2p and brenner_bot installer args ([`4e8129d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/4e8129de))

### Web Application

- **Complete Guide rewrite** -- converged on narrative-post style with interactive visualizations, exhibit panels, and QuickNav across multiple iterations ([`700b2c2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/700b2c20), [`5d77488`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5d774887), [`f7cd53f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f7cd53f7))
- **Core Flywheel page** (`/core-flywheel`) with 4 new interactive visualizations and dedicated OG/Twitter share images ([`478c56f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/478c56f6), [`a59fea1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a59fea19))
- **15 new lesson components** for the onboarding Learning Hub, covering RCH, WezTerm, Brenner, GIIL, S2P, and 7 utility tools ([`fd30a07`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/fd30a07a), [`3552ce6`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3552ce6a))
- **Persistent wizard state** -- VPS checklist and checked-services state survive page reloads ([`df5b451`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/df5b4515), [`b0c16e3`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b0c16e3e))
- **Research-driven feature planning** section in Complete Guide ([`f429d92`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f429d923))
- **Zod schema validators** for VPS wizard IP validation, replacing inline regex ([`0fc907c`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0fc907cb))
- **TanStack Query** for user preference hooks, replacing local `useState` ([`9bed651`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9bed6515))
- **`/core_flywheel` route renamed to `/core-flywheel`** for URL consistency ([`0cd2bb8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0cd2bb86))
- **Accessibility overhaul** -- focus states, contrast, ARIA labels, reduced motion, touch targets, escape-key modals ([`f302394`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f3023941), [`2e7068a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2e7068aeb), [`8831d4f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/8831d4fe))
- **Premium UI polish** -- bottom sheet with swipe gestures, EmptyState component, CodeBlock line hover, fluid display typography tokens ([`2dee1e8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2dee1e81), [`a3e557d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a3e557de), [`b4ebc96`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b4ebc966))
- OG/Twitter metadata added for social sharing cards across all pages ([`cf89907`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/cf899071), [`df0ff5e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/df0ff5e6))
- Fixed keyboard handlers gated on viewport visibility to prevent multi-viz conflicts ([`903180b`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/903180b8))
- Model references updated in lesson components ([`f966b3d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f966b3dc))
- `node` to `bun` symlink removed ([`d988e73`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/d988e735))

### Manifest & Security

- **Manifest schema hardening** -- pre-install checks, extended drift detection, topo-sort consolidation ([`2b8ddb7`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2b8ddb70), [`08cc1df`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/08cc1df8))
- **Internal script integrity verification** at install time ([`3fb952a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3fb952ad))
- **`KNOWN_INSTALLERS` URLs synced from `checksums.yaml`** at load time to prevent drift ([`9c0b631`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9c0b6311))
- **GitHub Actions hardened** against script injection and race conditions ([`3312d8b`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3312d8b9), [`1df8159`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1df8159a))
- **Shell scripts hardened** against unsafe inputs and edge cases ([`e6031c9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e6031c99))
- `systemctl --user` pre-check applied to manifest source ([`f1f8276`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f1f8276e))

### Shell & Scripting

- **Deep codebase audit** (3 rounds) fixed 16+ bugs across scripts and web ([`f733392`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f733392b), [`3b1cbbf`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3b1cbbf4), [`eb8b5c4`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/eb8b5c45))
- **`fd` alias no longer shadows `find`**; fzf keybinding disable var corrected ([`0b09aef`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0b09aef1))
- **POSIX regex compatibility**, SLB source build, model reference updates ([`1e389fe`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1e389fe7))
- **Onboard: sparse lesson numbers** supported; progress file validated with file locking ([`46dd0d7`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/46dd0d71))
- Bash arithmetic hardened across test scripts and installer ([`d50cb58`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/d50cb584), [`5b04cd6`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5b04cd66))
- `br-agent-instructions` canonical markers added to generated `CLAUDE.md` ([`dff802d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/dff802d8))
- `gmi` alias converted to auto-update+patch function; `uca` alias hardened ([`5ba4916`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5ba49169))
- Subprocess spawns reduced in state management and apt install for performance ([`99f1023`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/99f10238))

### Testing

- **Expanded test suites** -- E2E, unit, and VM tests for installer, doctor, newproj, and web ([`5d1b2f2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5d1b2f28), [`e851325`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e8513250))
- **Comprehensive tests for 9 new Agent Flywheel tools** ([`0ce1d0c`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0ce1d0cc))
- POSIX-correct grep patterns (`grep -qiE` instead of `grep -qi 'A\|B'`) ([`ee925a1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/ee925a19))

### Infrastructure

- **Systemd timer** for daily unattended `acfs-update` ([`18c52d8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/18c52d8d))
- **Automated manifest drift detection** and auto-fix script ([`1e34eb6`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1e34eb69))
- **ntfy.sh push notifications** for agent task lifecycle with debouncing ([`32c718e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/32c718e4), [`f171fca`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f171fca2))
- MIT + OpenAI/Anthropic Rider license adopted ([`a6b3bbe`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a6b3bbe0))
- GitHub social preview image added ([`6afb503`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/6afb5036))

---

## [v0.6.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.6.0) -- 2026-02-02

> 308 commits since v0.5.0. [Compare with v0.5.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.5.0...v0.6.0).

### Binary Rename (bd to br)

- **Complete `bd` to `br` migration** across the entire project -- the `beads_rust` binary is now exclusively `br` everywhere ([`1d7fd86`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1d7fd866))
- Removed stale `alias br='bun run'` from older ACFS versions using `whence -p br` detection ([`1d7fd86`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1d7fd866))
- CLI flags renamed: `--no-bd` to `--no-br`; env vars renamed: `AGENTS_ENABLE_BD` to `AGENTS_ENABLE_BR` ([`1d7fd86`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1d7fd866))
- Bead IDs (`bd-XXXX`) preserved as historical identifiers

### Expanded Tool Ecosystem

- **5 new tools integrated**: APR, JFP, Process Triage, X Archive Search, Meta Skill (MS) ([`2ad1fe9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2ad1fe96), [`d6884fe`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/d6884fe4))
- **SRPS (System Resource Protection Script)** added to flywheel stack ([`b813d1d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b813d1df), [`017ccfd`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/017ccfd5))
- WezTerm Automata (WA) and Brenner Bot lesson components and test suites ([`f746315`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f7463155), [`25c3a2d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/25c3a2d3))
- BR and RCH integration tests, onboarding lessons, and installer overhaul ([`127db22`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/127db221), [`dd9996b`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/dd9996b9))
- Comprehensive TL;DR page showcasing all flywheel tools ([`ca3e95a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/ca3e95a5))

### Installer Hardening

- **Crash-safe change recording and undo system** for autofix ([`8d28a12`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/8d28a12d))
- **`--pin-ref` flag** for pinned installations with wizard command builder integration ([`2cd7c72`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2cd7c72b), [`8cb670c`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/8cb670c1))
- **Pre-flight warning auto-fix system** ([`654c2d4`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/654c2d43))
- **Shell completion scripts** for bash and zsh ([`f511fb6`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f511fb68))
- **Stderr log file capture** and **JSON summary emission** ([`b88e424`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b88e424b), [`f67bbf1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f67bbf19))
- **`needrestart` apt hook disabled** to prevent installation hangs ([`68fbb8a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/68fbb8ad))
- **Batch cargo installs** optimization ([`ec45b76`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/ec45b76e))
- **ACFS self-update** as first operation in update command with self-update orphan recovery ([`97f15b5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/97f15b56))
- Tool installation tracking for failed tools ([`1e2a8c5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/1e2a8c57))
- Silent exit on Ubuntu 25.04 (bash 5.3+) prevented ([`18bb3bb`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/18bb3bbf))
- NTM command palette wired during installation ([`cfd9ff3`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/cfd9ff3d))
- Claude Code switched to `latest` channel ([`5b975a8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5b975a8f))

### Web Application

- **Dynamic OG images** for social sharing ([`b720937`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b7209374))
- **Comprehensive OG images** for all sections including lessons ([`47ca275`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/47ca275d))
- **Dark/light/system theme toggle** ([`5f19854`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5f198546))
- **VPS provider comparison table** ([`cfc3c49`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/cfc3c496))
- **Personalized command builder panel** with pinned ref toggle ([`efd6338`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/efd63384), [`8cb670c`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/8cb670c1))
- **Contextual help button** with per-step troubleshooting ([`993b7b0`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/993b7b01))
- **Copy-to-clipboard** on all wizard code blocks ([`0fbec04`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0fbec04c))
- **Centralized step validation** before navigation ([`a3111d9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a3111d9e))
- **Manifest-driven web generation** with web metadata consumed from manifest ([`f20c6d2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f20c6d2f))
- Vercel monorepo deployment configuration ([`8fe3a45`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/8fe3a452))
- Zod 4 migration ([`5a51fa1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5a51fa18))
- Wizard step 5 UX improvement for VPS IP entry ([`98959a3`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/98959a31))

### Doctor & Diagnostics

- **`acfs doctor --fix` and `--dry-run` modes** for automatic remediation ([`c6238fa`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/c6238fa0))
- **`acfs status` one-line health summary** ([`9d13efcb`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9d13efcb))
- **`acfs support-bundle`** diagnostic collection with redaction rules ([`77da131`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/77da131e), [`cde5241`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/cde5241a))
- **Per-module fix suggestions** with mode awareness ([`dd0d4fc`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/dd0d4fc7))
- **Network health checks** in `--deep` mode ([`bf772ea`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/bf772ea0))
- ARM64 Linux meta_skill detection in doctor ([`dd2d121`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/dd2d1213))
- Critical bugs fixed in deep cloud auth checks ([`2272d2a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2272d2a4))

### Shell & Scripting

- **TOON output format support** and `--stats` flag for `acfs info` ([`3a0b15e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3a0b15e2), [`883baae`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/883baaea))
- **Dynamic lesson discovery** in onboard TUI ([`df66cea`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/df66cea3))
- **File locking and Ubuntu upgrade tracking** in state management ([`83f240d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/83f240d8))
- Visual indicators added to log output functions ([`a746886`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a7468864))
- `echo -e` replaced with `printf` throughout for robust logging ([`81147304`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/81147304), [`e0775f8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e0775f82))
- Session export sanitization enhanced ([`2c5b1e4`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2c5b1e41))
- Hardened CLI argument parsing to reject flag-like values as option arguments ([`b094694`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b094694c))

### Security

- **Composite pre-commit hook** to prevent manifest drift ([`513758a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/513758a7))
- **Strict canary + release checksum gate** CI workflow ([`15540a7`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/15540a7d))
- **Cross-repo installer notification system** via GitHub Actions ([`893680f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/893680f0))
- **Repo-dispatch workflow templates** for tool repos ([`be32a64`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/be32a648))
- Checksums auto-refreshed before stack updates ([`847d3fc`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/847d3fc9))
- JSON checksum verification log leakage prevented ([`202975a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/202975ac))
- Race condition in atomic writes prevented by setting ownership before rename ([`27d5fc9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/27d5fc96))

### Testing & CI

- **Comprehensive E2E test infrastructure** including Playwright tests and CI verification ([`4e341c0`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/4e341c07), [`4146aa3`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/4146aa31))
- **Unit tests expanded** with command stubbing and improved assertion helpers ([`37bfed2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/37bfed29), [`2f58044`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2f580442))
- **Functional smoke tests** for flywheel tools ([`289e0dd`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/289e0dd4))
- **Pipefail and TTY safety linters** ([`b09a6fa`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b09a6fab))
- TOON integration tests workflow ([`90ccf65`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/90ccf65e))
- CI: SLB installed via `.deb` to avoid GitHub API rate limits ([`75a91c5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/75a91c50))
- CI: apt preferred for zoxide to avoid rate limits ([`7b3b535`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7b3b5357))

---

## [v0.5.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.5.0) -- 2026-01-11

> 97 commits since v0.4.0. [Compare with v0.4.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.4.0...v0.5.0).

### DCG (Destructive Command Guard) -- Full Integration

- Complete DCG integration across website, installer, and onboarding ([`36ea411`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/36ea4116), [`26ca3d2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/26ca3d2e))
- New DCG lesson in onboarding TUI and flywheel loop lesson ([`ee2b8bf`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/ee2b8bfd), [`3a94748`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3a94748d))
- 88+ passing DCG tests covering edge cases, allow-once workflow, pack config, performance benchmarks, DCG+SLB layered safety ([`6d6df2f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/6d6df2f3), [`98d53ad`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/98d53adf), [`c217bdf`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/c217bdfd))
- Old Python `git_safety_guard` removed -- DCG supersedes it ([`f1fd501`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f1fd501f))

### RU (Repo Updater) -- Full Integration

- RU tool page added to learn section and webapp flywheel ([`cf8643b`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/cf8643b2))
- RU lesson component with structural tests and Playwright E2E tests ([`904ba8e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/904ba8e8), [`fb4fc3d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/fb4fc3dc))
- RU doctor and update integration tests ([`72746b9`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/72746b91))
- RU integrated into installer CI workflow ([`789d0e0`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/789d0e09))

### Onboarding

- **File locking for concurrent operations** prevents race conditions in progress tracking ([`9b34186`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9b341867))
- **Dynamic lesson counts** derived from array length for maintainability ([`9b34186`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9b341867))
- Lesson count updated from 9 to 11 (adding RU and DCG) ([`153d56e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/153d56eb))
- Certificate and help text updated with RU/DCG skills ([`02a19ea`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/02a19ea9))

### Web Application

- **Error boundary for lesson rendering** catches JS errors with recovery UI ([`94566fb`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/94566fbi))
- **IPv6 zone ID validation** rejects zone IDs (like `%eth0`) in VPS IP input ([`98c16e7`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/98c16e75))
- `maxDelay` cap for stagger animations ([`692c857`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/692c8575))
- `prefers-reduced-motion` respected in button animations ([`c82fde1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/c82fde12))
- Tool page split into server and client components ([`539cd66`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/539cd668))
- Comprehensive `flywheel.ts` unit tests ([`4cb9dcd`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/4cb9dcd8))

### Security & Reliability

- Category name validation in manifest to prevent injection ([`9c0e779`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9c0e7791))
- Error handling improvements in `acfs_chown_tree` ([`66bc4af`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/66bc4af1))
- Manifest cycle detection consolidated (removed duplicate implementation) ([`cb05753`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/cb05753c))
- Unused `fallback_url` field removed from manifest schema ([`69d3e84`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/69d3e844))
- Nested hook structures handled in DCG removal ([`c2863bb`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/c2863bb7))
- LTS version format handled in upgrade detection ([`e90c3f8`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e90c3f88))

---

## [v0.4.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.4.0) -- 2026-01-08

> 3 substantive commits since v0.3.0. [Compare with v0.3.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.3.0...v0.4.0).

### New Flywheel Tools

- **Destructive Command Guard (DCG)** -- Rust-based Claude Code PreToolUse hook blocking dangerous git/fs commands with sub-millisecond latency. Replaces the simpler Python-based `git_safety_guard` ([`b770c9f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b770c9fa))
- **Repo Updater (RU)** -- 17K-line Bash tool for multi-repo sync plus AI-driven commit automation ([`b770c9f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b770c9fa))

### New Utilities

- **giil (Get Image from Internet Link)** -- downloads cloud-hosted images for visual debugging in SSH/headless environments ([`b770c9f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b770c9fa))
- **csctf (Chat Shared Conversation to File)** -- converts AI chat share links to Markdown/HTML archives with full formatting preservation ([`b770c9f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b770c9fa))

### Maintenance

- All documentation updated to reflect 10-tool stack
- Checksums added and verified for all 4 new installers
- Installer scripts regenerated from manifest
- Fixed test framework pollution of `/data/projects` ([`a7a94d3`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a7a94d35))

---

## [v0.3.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.3.0) -- 2026-01-07

> 29 commits since v0.2.0. [Compare with v0.2.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.2.0...v0.3.0).

### Security

- **Critical fix: command injection in `validate_directory()`** -- the old `eval echo "$dir"` for tilde expansion could allow arbitrary command execution; replaced with safe pattern matching ([`6c6e899`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/6c6e8996))

### TUI Wizard for Project Creation

- **Complete interactive TUI** with 9 screens: Welcome, Project Name, Directory, Tech Stack, Features, AGENTS.md Preview, Confirmation, Progress, and Success ([`540102a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/540102a2), [`e971e12`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e971e124))
- **Smart AGENTS.md generation** with tech stack detection for Python, Node.js, Rust, Go, Ruby, PHP, Java ([`ee1cf43`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/ee1cf435), [`7da31c7`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7da31c77))
- TUI core framework with state management and navigation engine ([`5cd1921`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5cd1921f))
- Error handling and recovery infrastructure ([`490b223`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/490b223d))
- Detailed logging infrastructure ([`9b29b04`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9b29b04a))
- `.gitignore`, `.ubsignore`, and AGENTS.md templates included by default ([`6c993f7`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/6c993f74))
- Usage: `newproj --interactive` (TUI) or `newproj myproject ./path` (CLI)

### Testing Infrastructure

- **284 unit tests** using bats-core framework ([`04f740e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/04f740ed))
- **53 E2E tests** covering happy paths, navigation, and error recovery ([`a28ebd1`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a28ebd13))
- Expect-based TUI testing for full interactive workflow verification

### Bug Fixes

- ASCII box alignment in welcome screen ([`ee6d755`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/ee6d7553))
- File tree rendering for nested paths ([`068c571`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/068c571f))
- Tech stack display name in confirmation screen ([`9850cc5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9850cc5a))
- Safe arithmetic increment to avoid `set -e` failures ([`45f30b2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/45f30b2c))
- Unconfigured git user handled gracefully ([`7c93951`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7c93951a))
- SSH keepalive check and newproj install message corrected ([`a770657`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/a770657014))
- Claude auth and PostgreSQL role doctor checks fixed ([`7fa199a`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7fa199a6))

---

## [v0.2.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.2.0) -- 2026-01-06

> 21 commits since v0.1.0. [Compare with v0.1.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/compare/v0.1.0...v0.2.0).

### Documentation

- **README expanded by 1,000+ lines** with detailed technical documentation covering every major system component:
  - Tmux configuration deep dive with agent workflow optimizations ([`53f6c72`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/53f6c720))
  - Wizard state management (TanStack Query architecture with optimistic updates) ([`53f6c72`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/53f6c720))
  - Generated manifest index and validation system ([`3bc33a2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3bc33a25))
  - Learning Hub, CI/CD automation, generator architecture ([`5bafe16`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/5bafe16d))
  - Provider guides (Contabo, OVH, Hetzner comparison) ([`3bc33a2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3bc33a25))
  - Test harness API documentation ([`3bc33a2`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/3bc33a25))

### Shell Experience

- **6 new Oh-My-Zsh plugins** added: python, pip, tmux, tmuxinator, systemd, rsync ([`387c825`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/387c825d))

### Analytics

- Comprehensive GA4 acquisition tracking and diagnostics ([`15f93cd`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/15f93cd8))

### Bug Fixes

- Gemini CLI tmux compatibility: terminal detection and heredoc syntax ([`b7fe883`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b7fe8834), [`42ad104`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/42ad1041))
- `jq` alternative operator (`//`) treating `false` as falsy ([`b973229`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/b9732296))
- CI: YAML lint, shellcheck, and SSH key TTY issues resolved ([`9506bf5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9506bf53))
- E2E: strict mode violations and flaky navigation test timing ([`0fa6dcf`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/0fa6dcf4))

### Maintenance

- Obsolete CASS robot wrapper code removed ([`8db8543`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/8db8543e))

---

## [v0.1.0](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/releases/tag/v0.1.0) -- 2026-01-03

> Initial public release. 1,572 commits of foundational development.

### Core Infrastructure

- **One-liner installer** (`curl | bash`) that transforms a fresh Ubuntu VPS into a fully-configured agentic coding environment in ~30 minutes ([`aaf0a58`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/aaf0a587))
- **Idempotent execution** -- interrupted installs resume automatically from the last completed phase
- **Manifest-driven architecture** -- `acfs.manifest.yaml` as single source of truth with TypeScript parser (Zod) and code generation ([`31a5923`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/31a59233), [`142eaff`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/142eaff0))
- **Security verification** -- SHA256 checksum verification for all upstream installers with fail-closed semantics ([`bc41158`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/bc41158b), [`9dba55f`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/9dba55fc))

### Agent System

- **Three-tier agent support**: Claude Code, Codex CLI, and Gemini CLI ([`865d6e5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/865d6e5c))
- **Named Tmux Manager (NTM)** -- agent cockpit for managing coding sessions
- **Unified Session Search (CASS)** -- search across all agent session history
- **Procedural Memory (CM)** -- persistent context system for agents
- **Auth Switching (CAAM)** -- instant switching between API keys
- **Security Guardrails (SLB)** -- two-person rule enforcement for dangerous commands

### Shell Environment

- Modern shell setup: zsh + oh-my-zsh + powerlevel10k theme
- All language runtimes: bun, uv/Python, Rust, Go
- Cloud CLIs: Vault, Wrangler, Supabase, Vercel
- 20+ developer tools (ripgrep, fd, bat, delta, gh, etc.)
- Optimized tmux configuration with Catppuccin theme and vim-style copy mode

### Web Application

- **Wizard website** at [agent-flywheel.com](https://agent-flywheel.com) built with Next.js 16 + bun workspaces ([`2b320e0`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2b320e05))
- 10-step interactive wizard guiding beginners from laptop to running AI agents ([`6c0bbe3`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/6c0bbe30) through [`aa9f043`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/aa9f043a))
- Jargon tooltip component (desktop hover, mobile bottom sheet)
- CommandCard component with copy and checkbox state ([`fba5969`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/fba59691))
- Stepper navigation component ([`33c3714`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/33c37149))

### Diagnostics & Updates

- **`acfs doctor`** -- self-healing diagnostic system with `--json` output ([`2fca17d`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/2fca17de))
- **`acfs update`** -- component update command ([`e6d310b`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/e6d310bc))
- **Interactive onboarding TUI** with gum support and progress tracking ([`d96659e`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/d96659ec))

### Installer Libraries

- Modular library scripts: `cli_tools.sh`, `languages.sh`, `agents.sh`, `stack.sh`, `cloud_db.sh` ([`43f59f0`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/43f59f0b), [`d779651`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/d7796510), [`865d6e5`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/865d6e5c), [`f40adca`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/f40adca1), [`7b14fbd`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/7b14fbde))
- Cloud/database phase with Vault, Wrangler, Supabase CLI ([`47d6138`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/47d61386))
- VPS provider setup guides for OVH, Contabo, Hetzner ([`8c725ed`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/8c725edc))

### CI/CD

- Installer CI workflow with doctor integration ([`4664d79`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/4664d79b))
- Docker integration test script ([`c0873bd`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/c0873bdb))
- Fail-fast remote `curl|bash` subshells ([`fd677f7`](https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/commit/fd677f7a))
