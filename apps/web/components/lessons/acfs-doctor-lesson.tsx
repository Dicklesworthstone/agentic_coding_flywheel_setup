"use client";

import {
  Activity,
  ClipboardCheck,
  Clock,
  Gauge,
  LayoutDashboard,
  Stethoscope,
} from "lucide-react";
import {
  CodeBlock,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function AcfsDoctorLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Keep your ACFS environment healthy with doctor checks, automated nightly updates, and
        workspace management.
      </GoalBanner>

      {/* Section 1: Why Maintenance Matters */}
      <Section title="Why Maintenance Matters" icon={<Activity className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          AI agents depend on correctly installed tools. A broken <Highlight>PATH</Highlight>,
          missing binary, or stale config can waste hours of debugging time. ACFS includes three
          maintenance systems that catch problems early, before they derail your work.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Stethoscope className="h-5 w-5" />}
              title="acfs doctor"
              description="Health checks for every installed component"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Clock className="h-5 w-5" />}
              title="Nightly updates"
              description="A user timer runs acfs update while you sleep"
              gradient="from-indigo-500/20 to-violet-500/20"
            />
            <FeatureCard
              icon={<LayoutDashboard className="h-5 w-5" />}
              title="Workspace"
              description="/data/projects plus NTM sessions that survive disconnects"
              gradient="from-primary/20 to-violet-500/20"
            />
            <FeatureCard
              icon={<Gauge className="h-5 w-5" />}
              title="SRPS"
              description="System resource protection under load"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Section 2: acfs doctor */}
      <Section title="acfs doctor" icon={<Stethoscope className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          The <Highlight>acfs doctor</Highlight> command runs health checks on every component
          installed by ACFS. It checks binary existence, version constraints, and configuration
          validity.
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Run full system health check
acfs doctor

# Example output:
# ✓ zsh ........................ 5.9
# ✓ oh-my-zsh ................. installed
# ✓ bun ....................... 1.2.1
# ✓ uv ........................ 0.5.2
# ✗ rust ...................... NOT FOUND
# ✓ go ........................ 1.23.0
# ✓ tmux ...................... 3.5a
# ✓ claude-code ............... 1.0.32
# ✓ ntm ....................... 2.1.0
# ...
#
# Results: 68/70 checks passed, 2 issues found

# Auto-fix discovered issues
acfs doctor --fix

# JSON output for programmatic use
acfs doctor --format json

# Preview fixes without applying them
acfs doctor --fix --dry-run

# Deeper functional checks (agent auth, service connections)
acfs doctor --deep`}
            showLineNumbers
          />
        </div>

        <div className="mt-6">
          <TipBox variant="tip">
            Run <InlineCode>acfs doctor</InlineCode> at the start of every session. It takes under 5
            seconds and catches issues before they waste hours of agent time.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Section 3: Nightly Auto-Updates */}
      <Section title="Nightly Auto-Updates" icon={<Clock className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          A per-user systemd timer runs <Highlight>acfs update</Highlight> every night (around
          4am). It first skips the run if the machine is overloaded or nearly out of disk, then
          updates your tools. ACFS&apos;s own scripts are not self-updated unless you opt in.
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Check nightly update status (a user timer: note --user, no sudo)
systemctl --user status acfs-nightly-update.timer

# View the most recent nightly log
ls -t ~/.acfs/logs/updates/nightly-*.log | head -1 | xargs tail -n 50

# Trigger a manual update now
acfs update

# What the nightly run does:
# 1. Skips if load is too high or disk is critically low (<2GB)
# 2. Low-risk cleanup if disk is tight (<5GB)
# 3. Runs acfs-update --yes --quiet (ACFS self-update off by default)
# 4. Logs to ~/.acfs/logs/updates/

# Disable nightly updates (not recommended)
systemctl --user disable --now acfs-nightly-update.timer

# Re-enable
systemctl --user enable --now acfs-nightly-update.timer`}
            showLineNumbers
          />
        </div>

        <div className="mt-6">
          <TipBox variant="warning">
            Don&apos;t disable nightly updates unless you have a specific reason. Tool version drift
            between agents causes subtle, hard-to-debug failures.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Section 4: Workspace Setup */}
      <Section title="Workspace Setup" icon={<LayoutDashboard className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          ACFS sets up a project folder and tmux/NTM so your agent sessions keep running when SSH
          disconnects. You can SSH back in and pick up exactly where you left off.
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Where things live after installation:
# /data/projects/          — Your projects (NTM's projects_base)
# ~/.acfs/                 — ACFS scripts, state and logs
# ~/.acfs/tmux/tmux.conf   — Tmux configuration
# ~/.acfs/zsh/acfs.zshrc   — Shell configuration

# Create a project (in /data/projects/myproject)
acfs newproj myproject

# Start agents in a named session (session name = project folder)
ntm spawn myproject --cc=1 --cod=1

# Reconnect after SSH drops
ntm attach myproject`}
            showLineNumbers
          />
        </div>

        <div className="mt-6">
          <TipBox variant="tip">
            The workspace is designed so you can SSH in, run{" "}
            <InlineCode>ntm attach myproject</InlineCode> (or <InlineCode>tmux attach</InlineCode>),
            and immediately start working.
            Agent sessions persist across disconnections.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Section 5: SRPS: Resource Protection */}
      <Section title="SRPS: Resource Protection" icon={<Gauge className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          The <Highlight>System Resource Protection Script</Highlight> keeps the VPS responsive
          when agents pile on builds. It installs the ananicy-cpp daemon with curated rules that
          lower the priority of compilers, bundlers, and test runners, plus sysctl tuning and the
          sysmoni monitor. It never kills processes automatically.
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Is the priority daemon running?
systemctl status ananicy-cpp

# Live per-process CPU/memory/IO view (q to quit)
sysmoni

# Which processes are currently deprioritized (nice > 0)?
check-throttled

# Quick SRPS diagnostics
srps-doctor

# After adding rules in /etc/ananicy.d/10-local/
srps-reload-rules`}
            showLineNumbers
          />
        </div>

        <div className="mt-6">
          <TipBox variant="info">
            SRPS pairs well with <Highlight>SBH</Highlight> (Storage Ballast Helper), which pre-allocates
            disk space as an emergency buffer. When disk fills up, SBH releases the ballast so the
            system can recover gracefully.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Section 6: The Health Checklist */}
      <Section
        title="The Health Checklist"
        icon={<ClipboardCheck className="h-5 w-5" />}
        delay={0.35}
      >
        <Paragraph>
          A practical maintenance routine that keeps your environment healthy with minimal effort.
        </Paragraph>

        <ul className="divide-y divide-border border-y border-border">
          <ChecklistItem
            frequency="Daily"
            task="Run acfs doctor at session start"
            detail="5 seconds"
          />
          <ChecklistItem
            frequency="Daily"
            task="Run check-throttled or sysmoni if system feels slow"
            detail="Quick resource check"
          />
          <ChecklistItem
            frequency="Weekly"
            task="Review journalctl --user -u acfs-nightly-update.service for update failures"
            detail="Catch silent errors"
          />
          <ChecklistItem
            frequency="Weekly"
            task="Run acfs update manually if nightly was disabled"
            detail="Stay current"
          />
          <ChecklistItem
            frequency="Monthly"
            task="Check disk space with df -h and clean old builds"
            detail="Prevent disk pressure"
          />
        </ul>

        <Paragraph>
          Five seconds of <InlineCode>acfs doctor</InlineCode> at session start prevents hours of
          debugging broken tools. Let the nightly timer handle updates so you can focus on building.
        </Paragraph>
      </Section>
    </div>
  );
}

// =============================================================================
// CHECKLIST ITEM
// =============================================================================
function ChecklistItem({
  frequency,
  task,
  detail,
}: {
  frequency: string;
  task: string;
  detail: string;
}) {
  return (
    <li className="grid grid-cols-[4.5rem_minmax(0,1fr)] gap-x-4 py-3 sm:grid-cols-[6rem_minmax(0,1fr)]">
      <span className="text-[0.9375rem] leading-relaxed text-muted-foreground">{frequency}</span>
      <div>
        <p className="font-semibold leading-snug text-foreground [overflow-wrap:anywhere]">{task}</p>
        <p className="mt-0.5 text-[0.9375rem] leading-relaxed text-muted-foreground">{detail}</p>
      </div>
    </li>
  );
}
