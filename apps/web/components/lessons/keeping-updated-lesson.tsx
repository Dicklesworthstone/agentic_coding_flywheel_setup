"use client";

import {
  AlertTriangle,
  ArrowRight,
  CheckCircle2,
  Clock,
  FileText,
  Loader2,
  Minus,
  Play,
  RefreshCw,
  RotateCcw,
  Terminal,
  Wrench,
  X,
  XCircle,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useInView } from "@/components/motion";
import { cn } from "@/lib/utils";
import {
  BulletList,
  CodeBlock,
  CommandList,
  DiagramScroller,
  Divider,
  GoalBanner,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function KeepingUpdatedLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Learn how to keep your ACFS tools current.</GoalBanner>

      {/* Why Updates Matter */}
      <Section title="Why Updates Matter" icon={<Zap className="h-5 w-5" />} delay={0.1}>
        <Paragraph>Your VPS has 30+ tools installed. Each one gets improvements:</Paragraph>

        <div className="mt-6">
          <BulletList
            items={[
              "Bug fixes and security patches",
              "New features and capabilities",
              "Better performance",
            ]}
          />
        </div>

        <Paragraph>Keeping things updated means:</Paragraph>
        <BulletList
          items={[
            "Fewer mysterious errors",
            "Better security",
            "Access to new agent features",
          ]}
        />
      </Section>

      <Divider />

      {/* The Update Command */}
      <Section title="The Update Command" icon={<RefreshCw className="h-5 w-5" />} delay={0.15}>
        <Paragraph>ACFS provides a single command to update everything:</Paragraph>

        <div className="mt-6">
          <CodeBlock code="acfs-update" />
        </div>

        <Paragraph>This updates:</Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          <RuledRow label="System packages" detail="apt" />
          <RuledRow label="Shell tools" detail="OMZ, P10K, plugins" />
          <RuledRow
            label="Coding agents"
            detail="Claude, Codex, Antigravity (+ omp, Grok, OpenCode if installed)"
          />
          <RuledRow label="Cloud CLIs" detail="Wrangler, Supabase, Vercel" />
        </dl>

        <div className="mt-8">
          <InteractiveUpdatePipeline />
        </div>
      </Section>

      <Divider />

      {/* Common Update Patterns */}
      <Section title="Common Update Patterns" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <div className="space-y-6">
          <UpdatePattern
            title="Quick Agent Update"
            description="If you just want the latest agent versions:"
            command="acfs-update --agents-only"
          />

          <UpdatePattern
            title="Skip System Packages"
            description="apt updates can be slow. Skip them when you're in a hurry:"
            command="acfs-update --no-apt"
          />

          <UpdatePattern
            title="Preview Changes"
            description="See what would be updated without changing anything:"
            command="acfs-update --dry-run"
          />

          <UpdatePattern
            title="Skip Stack Tools"
            description="The Agent Flywheel stack (ntm, slb, ubs, etc.) is included by default. Skip it when you want a faster run:"
            command="acfs-update --no-stack"
          />

          <UpdatePattern
            title="Hold One Tool Back"
            description="If one tool ships a regression, pin just that tool instead of pausing all updates (acfs holds lists holds; acfs unhold releases one):"
            command='acfs hold br --reason "regression in latest release"'
          />
        </div>
      </Section>

      <Divider />

      {/* Automated Updates */}
      <Section title="Automated Updates" icon={<Clock className="h-5 w-5" />} delay={0.25}>
        <Paragraph>For hands-off maintenance, use quiet mode:</Paragraph>

        <div className="mt-6">
          <CodeBlock code="acfs-update --yes --quiet --no-self-update" />
        </div>

        <Paragraph>
          This runs without prompts, only shows errors, and leaves the ACFS tree itself alone. The
          shipped nightly timer runs exactly this.
        </Paragraph>

        <div className="mt-6">
          <TipBox variant="info">
            The control-plane boundary: with --no-self-update, automated runs update your stack
            tools but never ACFS itself -- not the git checkout, and not the deployed runtime copies
            under ~/.acfs (acfs, acfs-update, the update libraries). Refresh the control plane
            separately every so often: run acfs-update without --no-self-update, or git pull the
            checkout and then run acfs-update --shell-only to redeploy the runtime copies. acfs
            doctor warns when the checkout and the deployed runtime disagree.
          </TipBox>
        </div>

        <div className="mt-6">
          <TipBox variant="tip">You can add this to a cron job for weekly updates.</TipBox>
        </div>

        <div className="mt-6">
          <CodeBlock
            code={`# Edit crontab
crontab -e

# Add this line for weekly Sunday 3am updates
0 3 * * 0 $HOME/.local/bin/acfs-update --yes --quiet --no-self-update >> $HOME/.acfs/logs/cron-update.log 2>&1`}
          />
        </div>
      </Section>

      <Divider />

      {/* Checking Update Logs */}
      <Section title="Checking Update Logs" icon={<FileText className="h-5 w-5" />} delay={0.3}>
        <Paragraph>Every update is logged:</Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# List recent logs
ls -lt ~/.acfs/logs/updates/ | head -5

# View the most recent log
cat ~/.acfs/logs/updates/$(ls -1t ~/.acfs/logs/updates | head -1)

# Watch a running update
tail -f ~/.acfs/logs/updates/$(ls -1t ~/.acfs/logs/updates | head -1)`}
            showLineNumbers
          />
        </div>
      </Section>

      <Divider />

      {/* Troubleshooting */}
      <Section title="Troubleshooting" icon={<AlertTriangle className="h-5 w-5" />} delay={0.35}>
        <div className="space-y-6">
          <TroubleshootingCard
            title="apt is locked"
            description='If you see "apt is locked by another process":'
            solution={`# See which process is holding the lock
sudo fuser -v /var/lib/dpkg/lock-frontend || true

# Wait for other apt operations to finish, then repair interrupted packages
sudo dpkg --configure -a`}
          />

          <TroubleshootingCard
            title="Agent update failed"
            description="Try updating directly:"
            solution={`# Claude (acfs-update itself re-runs the checksum-pinned claude.ai installer)
claude update

# Codex
bun install -g --trust @openai/codex@latest

# Antigravity
agy update`}
          />

          <TroubleshootingCard
            title="Shell tools won't update"
            description="Check git remote access:"
            solution="git -C ~/.oh-my-zsh remote -v"
          />
        </div>
      </Section>

      <Divider />

      {/* Quick Reference */}
      <Section title="Quick Reference">
        <CommandList
          commands={[
            { command: "acfs-update", description: "Update everything, including stack tools" },
            { command: "acfs-update --no-stack", description: "Skip stack tools (faster)" },
            { command: "acfs-update --agents-only", description: "Just update agents" },
            { command: "acfs-update --no-apt", description: "Skip apt (faster)" },
            { command: "acfs-update --dry-run", description: "Preview changes" },
            {
              command: "acfs-update --yes --quiet --no-self-update",
              description: "Automated mode (leaves ACFS itself alone)",
            },
            { command: "acfs-update --help", description: "Full help" },
          ]}
        />
      </Section>

      <Divider />

      {/* How Often to Update */}
      <Section title="How Often to Update?" icon={<Clock className="h-5 w-5" />} delay={0.45}>
        <Paragraph>Recommendations:</Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          <RuledRow label="Weekly" detail="Full update including stack" />
          <RuledRow label="After issues" detail="If something breaks, update first" />
          <RuledRow label="Before major work" detail="Get latest agent versions" />
        </dl>
      </Section>

      <Divider />

      {/* Congratulations */}
      <Section title="Congratulations!">
        <Paragraph>You have completed the ACFS onboarding. You now have:</Paragraph>
        <BulletList
          items={[
            "A fully configured development VPS",
            "Three coding agents",
            "A complete coordination toolstack",
            "The knowledge to use it all",
          ]}
        />
        <Paragraph highlight>Go build something.</Paragraph>
      </Section>
    </div>
  );
}

// =============================================================================
// RULED ROW - A name and what it covers, inside a ruled <dl>
// =============================================================================
function RuledRow({ label, detail }: { label: string; detail: string }) {
  return (
    <div className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[11rem_minmax(0,1fr)]">
      <dt className="font-semibold text-foreground">{label}</dt>
      <dd className="text-muted-foreground">{detail}</dd>
    </div>
  );
}

// =============================================================================
// UPDATE PATTERN
// =============================================================================
function UpdatePattern({
  title,
  description,
  command,
}: {
  title: string;
  description: string;
  command: string;
}) {
  return (
    <div>
      <h3 className="font-semibold text-foreground">{title}</h3>
      <p className="mb-3 mt-1 max-w-[65ch] text-muted-foreground">{description}</p>
      <CodeBlock code={command} />
    </div>
  );
}

// =============================================================================
// TROUBLESHOOTING CARD
// =============================================================================
function TroubleshootingCard({
  title,
  description,
  solution,
}: {
  title: string;
  description: string;
  solution: string;
}) {
  return (
    <div>
      <h3 className="font-semibold text-foreground">{title}</h3>
      <p className="mb-3 mt-1 max-w-[65ch] text-muted-foreground">{description}</p>
      <CodeBlock code={solution} />
    </div>
  );
}

// =============================================================================
// INTERACTIVE UPDATE PIPELINE — Multi-Repo Operations Center
// =============================================================================

type RepoSyncStatus = "idle" | "syncing" | "updated" | "conflict" | "error" | "manual";

interface RepoNode {
  id: string;
  name: string;
  shortName: string;
  versionFrom: string;
  versionTo: string;
  category: "system" | "shell" | "agent" | "cloud" | "stack";
  dependsOn: string[];
}

const REPOS: RepoNode[] = [
  {
    id: "apt",
    name: "System Packages",
    shortName: "apt",
    versionFrom: "24.04.1",
    versionTo: "24.04.2",
    category: "system",
    dependsOn: [],
  },
  {
    id: "omz",
    name: "Oh My Zsh",
    shortName: "OMZ",
    versionFrom: "abc1234",
    versionTo: "def5678",
    category: "shell",
    dependsOn: ["apt"],
  },
  {
    id: "p10k",
    name: "Powerlevel10k",
    shortName: "P10K",
    versionFrom: "1.19.0",
    versionTo: "1.20.0",
    category: "shell",
    dependsOn: ["omz"],
  },
  {
    id: "plugins",
    name: "ZSH Plugins",
    shortName: "Plugins",
    versionFrom: "v0.8.1",
    versionTo: "v0.9.0",
    category: "shell",
    dependsOn: ["omz"],
  },
  {
    id: "claude",
    name: "Claude Code",
    shortName: "Claude",
    versionFrom: "1.0.47",
    versionTo: "1.0.48",
    category: "agent",
    dependsOn: ["apt"],
  },
  {
    id: "codex",
    name: "OpenAI Codex",
    shortName: "Codex",
    versionFrom: "0.1.24",
    versionTo: "0.1.25",
    category: "agent",
    dependsOn: ["apt"],
  },
  {
    id: "agy",
    name: "Antigravity CLI",
    shortName: "agy",
    versionFrom: "1.0.11",
    versionTo: "1.0.12",
    category: "agent",
    dependsOn: ["apt"],
  },
  {
    id: "wrangler",
    name: "Wrangler",
    shortName: "Wrnglr",
    versionFrom: "3.91.0",
    versionTo: "3.92.0",
    category: "cloud",
    dependsOn: ["apt"],
  },
  {
    id: "supabase",
    name: "Supabase CLI",
    shortName: "Supa",
    versionFrom: "1.200.3",
    versionTo: "1.201.0",
    category: "cloud",
    dependsOn: ["apt"],
  },
  {
    id: "vercel",
    name: "Vercel CLI",
    shortName: "Vercel",
    versionFrom: "37.8.0",
    versionTo: "37.9.0",
    category: "cloud",
    dependsOn: ["apt"],
  },
  {
    id: "ntm",
    name: "NTM Stack",
    shortName: "NTM",
    versionFrom: "1.38.1",
    versionTo: "1.39.0",
    category: "stack",
    dependsOn: ["apt"],
  },
  {
    id: "dcg",
    name: "DCG Tools",
    shortName: "DCG",
    versionFrom: "0.17.0",
    versionTo: "0.17.1",
    category: "stack",
    dependsOn: ["apt"],
  },
];

interface Scenario {
  id: string;
  label: string;
  description: string;
  command: string;
  repoSequence: { repoId: string; finalStatus: RepoSyncStatus; delay: number; errorMsg?: string }[];
  terminalLines: string[];
}

const SCENARIOS: Scenario[] = [
  {
    id: "routine",
    label: "Routine Sync",
    description: "Standard update across all components. Everything pulls cleanly.",
    command: "acfs-update",
    repoSequence: [
      { repoId: "apt", finalStatus: "updated", delay: 0 },
      { repoId: "omz", finalStatus: "updated", delay: 400 },
      { repoId: "p10k", finalStatus: "updated", delay: 600 },
      { repoId: "plugins", finalStatus: "updated", delay: 700 },
      { repoId: "claude", finalStatus: "updated", delay: 500 },
      { repoId: "codex", finalStatus: "updated", delay: 600 },
      { repoId: "agy", finalStatus: "updated", delay: 700 },
      { repoId: "wrangler", finalStatus: "updated", delay: 900 },
      { repoId: "supabase", finalStatus: "updated", delay: 1000 },
      { repoId: "vercel", finalStatus: "updated", delay: 1100 },
      { repoId: "ntm", finalStatus: "updated", delay: 1300 },
      { repoId: "dcg", finalStatus: "updated", delay: 1400 },
    ],
    terminalLines: [
      "$ acfs-update",
      "[apt] Fetching package lists...",
      "[apt] 3 packages upgraded",
      "[shell] Pulling oh-my-zsh latest... done",
      "[shell] Pulling p10k... done",
      "[shell] Pulling zsh-plugins... done",
      "[agents] Claude Code (verified installer) updated",
      "[agents] codex updated to 0.1.25",
      "[agents] agy updated to 1.0.12",
      "[cloud] wrangler 3.91.0 -> 3.92.0",
      "[cloud] supabase 1.200.3 -> 1.201.0",
      "[cloud] vercel 37.8.0 -> 37.9.0",
      "[stack] ntm 1.38.1 -> 1.39.0",
      "[stack] dcg 0.17.0 -> 0.17.1",
      "All 12 components updated successfully!",
    ],
  },
  {
    id: "breaking",
    label: "Breaking Change",
    description:
      "A major version bump in Wrangler introduces breaking API changes. The updater detects this and pauses.",
    command: "acfs-update",
    repoSequence: [
      { repoId: "apt", finalStatus: "updated", delay: 0 },
      { repoId: "omz", finalStatus: "updated", delay: 400 },
      { repoId: "p10k", finalStatus: "updated", delay: 600 },
      { repoId: "plugins", finalStatus: "updated", delay: 700 },
      { repoId: "claude", finalStatus: "updated", delay: 500 },
      { repoId: "codex", finalStatus: "updated", delay: 600 },
      { repoId: "agy", finalStatus: "updated", delay: 700 },
      {
        repoId: "wrangler",
        finalStatus: "error",
        delay: 900,
        errorMsg: "BREAKING: v4.0.0 requires Node 22+",
      },
      { repoId: "supabase", finalStatus: "updated", delay: 1000 },
      { repoId: "vercel", finalStatus: "updated", delay: 1100 },
      { repoId: "ntm", finalStatus: "updated", delay: 1300 },
      { repoId: "dcg", finalStatus: "updated", delay: 1400 },
    ],
    terminalLines: [
      "$ acfs-update",
      "[apt] 3 packages upgraded",
      "[shell] All shell tools updated",
      "[agents] All agents updated",
      "[cloud] wrangler 3.91.0 -> 4.0.0",
      "WARNING: wrangler 4.0.0 is a major version bump!",
      "  Breaking: Requires Node.js >= 22.0.0",
      "  Current: Node.js 20.11.0",
      "[cloud] Pinning wrangler@3.92.0 (safe)",
      "[stack] ntm, dcg updated",
      "Recommendation: Run 'nvm install 22' first",
      "11/12 components updated, 1 needs attention",
    ],
  },
  {
    id: "conflict",
    label: "Version Hold",
    description:
      "You pinned Supabase CLI with acfs hold after a bad release. The updater skips it, names the hold, and updates everything else.",
    command: "acfs-update",
    repoSequence: [
      { repoId: "apt", finalStatus: "updated", delay: 0 },
      { repoId: "omz", finalStatus: "updated", delay: 400 },
      { repoId: "p10k", finalStatus: "updated", delay: 600 },
      { repoId: "plugins", finalStatus: "updated", delay: 700 },
      { repoId: "claude", finalStatus: "updated", delay: 500 },
      { repoId: "codex", finalStatus: "updated", delay: 600 },
      { repoId: "agy", finalStatus: "updated", delay: 700 },
      { repoId: "wrangler", finalStatus: "updated", delay: 900 },
      {
        repoId: "supabase",
        finalStatus: "conflict",
        delay: 1000,
        errorMsg: "Held by acfs hold (regression in 1.201.0)",
      },
      { repoId: "vercel", finalStatus: "updated", delay: 1100 },
      { repoId: "ntm", finalStatus: "updated", delay: 1300 },
      { repoId: "dcg", finalStatus: "updated", delay: 1400 },
    ],
    terminalLines: [
      "$ acfs-update",
      "[apt] 3 packages upgraded",
      "[shell] All shell tools updated",
      "[agents] All agents updated",
      "[cloud] wrangler updated",
      "[cloud] supabase: HELD at 1.200.3 (reason: regression in 1.201.0)",
      "[cloud] vercel updated",
      "[stack] ntm 1.38.1 -> 1.39.0",
      "11/12 components updated, 1 held (acfs holds lists it; acfs unhold supabase releases it)",
    ],
  },
  {
    id: "automerge",
    label: "Auto-Merge",
    description:
      "Git-based tools (OMZ, plugins) have local modifications. The updater auto-merges cleanly via stash/pop.",
    command: "acfs-update",
    repoSequence: [
      { repoId: "apt", finalStatus: "updated", delay: 0 },
      { repoId: "omz", finalStatus: "updated", delay: 600 },
      { repoId: "p10k", finalStatus: "updated", delay: 800 },
      { repoId: "plugins", finalStatus: "updated", delay: 900 },
      { repoId: "claude", finalStatus: "updated", delay: 500 },
      { repoId: "codex", finalStatus: "updated", delay: 600 },
      { repoId: "agy", finalStatus: "updated", delay: 700 },
      { repoId: "wrangler", finalStatus: "updated", delay: 900 },
      { repoId: "supabase", finalStatus: "updated", delay: 1000 },
      { repoId: "vercel", finalStatus: "updated", delay: 1100 },
      { repoId: "ntm", finalStatus: "updated", delay: 1300 },
      { repoId: "dcg", finalStatus: "updated", delay: 1400 },
    ],
    terminalLines: [
      "$ acfs-update",
      "[apt] 3 packages upgraded",
      "[shell] omz: local modifications detected",
      "[shell] omz: git stash -> pull -> stash pop",
      "[shell] omz: Auto-merge successful!",
      "[shell] p10k: clean pull",
      "[shell] plugins: git stash -> pull -> stash pop",
      "[shell] plugins: Auto-merge successful!",
      "[agents] All agents updated cleanly",
      "[cloud] All cloud CLIs updated",
      "[stack] All stack tools updated",
      "All 12 components updated (2 auto-merged)!",
    ],
  },
  {
    id: "manual",
    label: "Manual Intervention",
    description:
      "A merge conflict in OMZ custom config cannot be auto-resolved. The updater flags it for manual fix.",
    command: "acfs-update",
    repoSequence: [
      { repoId: "apt", finalStatus: "updated", delay: 0 },
      {
        repoId: "omz",
        finalStatus: "manual",
        delay: 600,
        errorMsg: "Merge conflict in custom/themes",
      },
      { repoId: "p10k", finalStatus: "updated", delay: 800 },
      { repoId: "plugins", finalStatus: "updated", delay: 900 },
      { repoId: "claude", finalStatus: "updated", delay: 500 },
      { repoId: "codex", finalStatus: "updated", delay: 600 },
      { repoId: "agy", finalStatus: "updated", delay: 700 },
      { repoId: "wrangler", finalStatus: "updated", delay: 900 },
      { repoId: "supabase", finalStatus: "updated", delay: 1000 },
      { repoId: "vercel", finalStatus: "updated", delay: 1100 },
      { repoId: "ntm", finalStatus: "updated", delay: 1300 },
      { repoId: "dcg", finalStatus: "updated", delay: 1400 },
    ],
    terminalLines: [
      "$ acfs-update",
      "[apt] 3 packages upgraded",
      "[shell] omz: local modifications detected",
      "[shell] omz: git stash -> pull -> stash pop",
      "CONFLICT: Auto-merge failed in custom/themes/",
      "  Fix: cd ~/.oh-my-zsh && git mergetool",
      "  Or:  git checkout --theirs custom/themes/",
      "[shell] p10k, plugins updated",
      "[agents] All agents updated",
      "[cloud] All cloud CLIs updated",
      "[stack] All stack tools updated",
      "11/12 updated, 1 needs manual merge",
    ],
  },
  {
    id: "fleet",
    label: "Unattended Run",
    description:
      "Simulates the non-interactive mode used by cron and nightly timers: no prompts, minimal output, every category in order.",
    command: "acfs-update --yes --quiet",
    repoSequence: [
      { repoId: "apt", finalStatus: "updated", delay: 0 },
      { repoId: "claude", finalStatus: "updated", delay: 300 },
      { repoId: "omz", finalStatus: "updated", delay: 500 },
      { repoId: "p10k", finalStatus: "updated", delay: 600 },
      { repoId: "plugins", finalStatus: "updated", delay: 650 },
      { repoId: "codex", finalStatus: "updated", delay: 700 },
      { repoId: "agy", finalStatus: "updated", delay: 800 },
      { repoId: "wrangler", finalStatus: "updated", delay: 1000 },
      { repoId: "supabase", finalStatus: "updated", delay: 1100 },
      { repoId: "vercel", finalStatus: "updated", delay: 1200 },
      { repoId: "ntm", finalStatus: "updated", delay: 1400 },
      { repoId: "dcg", finalStatus: "updated", delay: 1500 },
    ],
    terminalLines: [
      "$ acfs-update --yes --quiet",
      "[fleet] Category 1/4: System packages (non-interactive, no prompts)",
      "[apt] 3 packages upgraded",
      "[fleet] Category 2/4: Shell + Agents",
      "[shell] All shell tools synced",
      "[agents] Claude, Codex, Antigravity updated",
      "[fleet] Smoke check (--version)... all binaries green",
      "[fleet] Category 3/4: Cloud CLIs",
      "[cloud] Wrangler, Supabase, Vercel updated",
      "[fleet] Smoke check (--version)... all binaries green",
      "[fleet] Category 4/4: Stack tools",
      "[stack] NTM, DCG updated",
      "Update complete: 12/12 components, exit code 0",
    ],
  },
];

/** Colour means status only; `color` is the same colour for the SVG graph. */
const STATUS_COLORS: Record<RepoSyncStatus, { text: string; color: string }> = {
  idle: { text: "text-muted-foreground", color: "var(--border)" },
  syncing: { text: "text-primary", color: "var(--primary)" },
  updated: { text: "text-green", color: "var(--green)" },
  conflict: { text: "text-amber", color: "var(--amber)" },
  error: { text: "text-destructive", color: "var(--destructive)" },
  manual: { text: "text-amber", color: "var(--amber)" },
};

const STAGE_STEP_DURATION = 800;

function InteractiveUpdatePipeline() {
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { amount: 0.15 });
  const [activeScenario, setActiveScenario] = useState(0);
  const [repoStatuses, setRepoStatuses] = useState<Record<string, RepoSyncStatus>>(() =>
    Object.fromEntries(REPOS.map((r) => [r.id, "idle" as RepoSyncStatus])),
  );
  const [repoErrors, setRepoErrors] = useState<Record<string, string>>({});
  const [isRunning, setIsRunning] = useState(false);
  const [terminalOutput, setTerminalOutput] = useState<string[]>([]);
  const [selectedRepo, setSelectedRepo] = useState<string | null>(null);
  const [showGraph, setShowGraph] = useState(false);
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);
  const terminalRef = useRef<HTMLDivElement>(null);
  const progressRef = useRef<HTMLDivElement>(null);

  const scenario = SCENARIOS[activeScenario];

  const clearAllTimers = useCallback(() => {
    timersRef.current.forEach((t) => clearTimeout(t));
    timersRef.current = [];
  }, []);

  const scheduleTimer = useCallback((cb: () => void, delay: number) => {
    const t = setTimeout(() => {
      timersRef.current = timersRef.current.filter((x) => x !== t);
      cb();
    }, delay);
    timersRef.current.push(t);
    return t;
  }, []);

  const resetAll = useCallback(() => {
    clearAllTimers();
    setRepoStatuses(Object.fromEntries(REPOS.map((r) => [r.id, "idle" as RepoSyncStatus])));
    setRepoErrors({});
    setIsRunning(false);
    setTerminalOutput([]);
    setSelectedRepo(null);
  }, [clearAllTimers]);

  const runScenario = useCallback(() => {
    resetAll();
    setIsRunning(true);

    const seq = scenario.repoSequence;
    const lines = scenario.terminalLines;

    // Add the command line immediately
    scheduleTimer(() => {
      setTerminalOutput([lines[0]]);
    }, 50);

    // Schedule terminal output lines
    const lineDelay = (seq[seq.length - 1].delay + STAGE_STEP_DURATION) / (lines.length - 1);
    for (let i = 1; i < lines.length; i++) {
      const lineIndex = i;
      scheduleTimer(
        () => {
          setTerminalOutput((prev) => [...prev, lines[lineIndex]]);
        },
        lineIndex * lineDelay + 100,
      );
    }

    // Schedule repo status transitions
    for (const step of seq) {
      const stepCopy = step;
      // Start syncing
      scheduleTimer(() => {
        setRepoStatuses((prev) => ({ ...prev, [stepCopy.repoId]: "syncing" }));
      }, stepCopy.delay + 100);

      // Finish with final status
      scheduleTimer(() => {
        setRepoStatuses((prev) => ({ ...prev, [stepCopy.repoId]: stepCopy.finalStatus }));
        if (stepCopy.errorMsg) {
          setRepoErrors((prev) => ({ ...prev, [stepCopy.repoId]: stepCopy.errorMsg as string }));
        }
      }, stepCopy.delay + STAGE_STEP_DURATION);
    }

    // Mark complete
    const totalDuration = seq[seq.length - 1].delay + STAGE_STEP_DURATION + 200;
    scheduleTimer(() => {
      setIsRunning(false);
    }, totalDuration);
  }, [resetAll, scenario, scheduleTimer]);

  // Scroll terminal to bottom on new output
  useEffect(() => {
    if (terminalRef.current) {
      const el = terminalRef.current;
      setTimeout(() => {
        el.scrollTop = el.scrollHeight;
      }, 10);
    }
  }, [terminalOutput]);

  // Cleanup on unmount
  useEffect(() => {
    return () => {
      clearAllTimers();
    };
  }, [clearAllTimers]);

  // Reset when scenario changes
  useEffect(() => {
    const t = setTimeout(() => resetAll(), 0);
    return () => clearTimeout(t);
  }, [activeScenario, resetAll]);

  // Derived stats
  const updatedCount = Object.values(repoStatuses).filter((s) => s === "updated").length;
  const errorCount = Object.values(repoStatuses).filter(
    (s) => s === "error" || s === "conflict" || s === "manual",
  ).length;
  const syncingCount = Object.values(repoStatuses).filter((s) => s === "syncing").length;
  const totalProgress = ((updatedCount + errorCount) / REPOS.length) * 100;
  const allDone =
    !isRunning && updatedCount + errorCount === REPOS.length && updatedCount + errorCount > 0;

  return (
    <div ref={ref} className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header bar */}
      <div className="flex items-center gap-3 border-b border-border px-4 py-3">
        <code className="min-w-0 flex-1 truncate font-mono text-sm text-foreground">
          <span className="text-green">$</span> {scenario.command}
        </code>
        <span
          className={cn(
            "font-mono text-xs",
            isRunning ? "text-primary" : allDone ? "text-green" : "text-muted-foreground",
          )}
        >
          {isRunning ? "RUNNING" : allDone ? "DONE" : "READY"}
        </span>
      </div>

      {/* Scenario selector stepper */}
      <div className="p-4">
        <p className="mb-2 text-sm font-semibold text-foreground">Scenario</p>
        <div className="grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
          {SCENARIOS.map((s, i) => (
            <button
              key={s.id}
              type="button"
              onClick={() => {
                if (!isRunning) {
                  setActiveScenario(i);
                }
              }}
              disabled={isRunning}
              className={cn(
                "min-h-11 rounded-md border px-3 text-sm font-medium transition-colors disabled:cursor-not-allowed",
                activeScenario === i
                  ? "border-primary text-primary"
                  : "border-border text-muted-foreground hover:text-foreground disabled:opacity-50",
              )}
            >
              {s.label}
            </button>
          ))}
        </div>
        <p className="mt-3 text-sm leading-relaxed text-muted-foreground">{scenario.description}</p>
      </div>

      {/* Health Dashboard */}
      <div className="border-t border-border p-4">
        <div className="mb-2 flex items-center justify-between gap-3">
          <p className="text-sm font-semibold text-foreground">Health Dashboard</p>
          <button
            type="button"
            onClick={() => setShowGraph(!showGraph)}
            className="min-h-11 rounded-md border border-border px-3 text-sm text-muted-foreground transition-colors hover:text-foreground"
          >
            {showGraph ? "Grid" : "Graph"}
          </button>
        </div>

        {showGraph ? (
          <DependencyGraph repoStatuses={repoStatuses} />
        ) : (
          <RepoGrid
            repoStatuses={repoStatuses}
            repoErrors={repoErrors}
            selectedRepo={selectedRepo}
            onSelectRepo={setSelectedRepo}
            active={inView}
          />
        )}
      </div>

      {/* Version Comparison Panel (when a repo is selected) */}
      <AnimatePresence>
        {selectedRepo && (
          <motion.div
            initial={{ opacity: 0, height: 0 }}
            animate={{ opacity: 1, height: "auto" }}
            exit={{ opacity: 0, height: 0 }}
            transition={{ type: "spring", stiffness: 200, damping: 25 }}
            className="overflow-hidden"
          >
            <VersionComparisonPanel
              repoId={selectedRepo}
              status={repoStatuses[selectedRepo]}
              errorMsg={repoErrors[selectedRepo]}
              onClose={() => setSelectedRepo(null)}
            />
          </motion.div>
        )}
      </AnimatePresence>

      {/* Mini Terminal */}
      <div className="border-t border-border p-4">
        <p className="mb-2 text-sm font-semibold text-foreground">Live Output</p>
        <div
          ref={terminalRef}
          tabIndex={0}
          role="region"
          aria-label="Live output"
          className="h-36 overflow-y-auto rounded-md border border-border bg-background p-3 font-mono text-xs"
        >
          {terminalOutput.length === 0 ? (
            <span className="text-muted-foreground">Press &quot;Run Scenario&quot; to start...</span>
          ) : (
            terminalOutput.map((line, i) => (
              <TerminalLine key={`${scenario.id}-line-${i}`} line={line} index={i} />
            ))
          )}
        </div>
      </div>

      {/* Success / Warning banner */}
      <AnimatePresence>
        {allDone && (
          <motion.div
            initial={{ opacity: 0, height: 0 }}
            animate={{ opacity: 1, height: "auto" }}
            exit={{ opacity: 0, height: 0 }}
            transition={{ type: "spring", stiffness: 200, damping: 25 }}
            className="overflow-hidden"
          >
            <p
              className={cn(
                "flex items-center gap-2 px-4 pb-4 text-sm font-semibold",
                errorCount > 0 ? "text-amber" : "text-green",
              )}
            >
              {errorCount > 0 ? (
                <>
                  <AlertTriangle className="size-4 shrink-0" aria-hidden="true" />
                  {updatedCount} updated, {errorCount} need attention
                </>
              ) : (
                <>
                  <CheckCircle2 className="size-4 shrink-0" aria-hidden="true" />
                  All {REPOS.length} components updated
                </>
              )}
            </p>
          </motion.div>
        )}
      </AnimatePresence>

      {/* Bottom bar: progress + controls */}
      <div className="flex items-center justify-between gap-4 border-t border-border px-4 py-3">
        <div className="flex-1">
          <div className="flex items-center justify-between mb-1.5">
            <span className="text-xs text-muted-foreground">
              {allDone
                ? "Complete"
                : isRunning
                  ? `Syncing... ${updatedCount + errorCount}/${REPOS.length}`
                  : "Ready"}
            </span>
            <div className="flex items-center gap-3">
              {syncingCount > 0 && (
                <span className="flex items-center gap-1 text-xs text-primary">
                  <Loader2 className="size-3 motion-safe:animate-spin" />
                  {syncingCount} active
                </span>
              )}
              {errorCount > 0 && <span className="text-xs text-amber">{errorCount} issues</span>}
              <span className="text-xs text-muted-foreground">{Math.round(totalProgress)}%</span>
            </div>
          </div>
          <div ref={progressRef} className="h-1.5 overflow-hidden rounded-full bg-muted">
            <motion.div
              className={cn("h-full rounded-full", errorCount > 0 ? "bg-amber" : "bg-green")}
              initial={{ width: "0%" }}
              animate={{ width: `${totalProgress}%` }}
              transition={{ type: "spring", stiffness: 100, damping: 20 }}
            />
          </div>
        </div>

        {allDone || (!isRunning && updatedCount + errorCount > 0) ? (
          <button
            type="button"
            onClick={resetAll}
            className="flex min-h-11 shrink-0 items-center gap-2 rounded-md border border-border px-4 text-sm font-semibold text-foreground transition-colors hover:bg-muted"
          >
            <RotateCcw className="size-4" aria-hidden="true" />
            Reset
          </button>
        ) : (
          <button
            type="button"
            onClick={runScenario}
            disabled={isRunning}
            className="flex min-h-11 shrink-0 items-center gap-2 rounded-md bg-primary px-4 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 disabled:cursor-not-allowed disabled:opacity-50"
          >
            <Play className="size-4" aria-hidden="true" />
            Run Scenario
          </button>
        )}
      </div>
    </div>
  );
}

// =============================================================================
// REPO GRID — Animated repo tiles with status indicators
// =============================================================================

function RepoGrid({
  repoStatuses,
  repoErrors,
  selectedRepo,
  onSelectRepo,
  active,
}: {
  repoStatuses: Record<string, RepoSyncStatus>;
  repoErrors: Record<string, string>;
  selectedRepo: string | null;
  onSelectRepo: (id: string | null) => void;
  active: boolean;
}) {
  return (
    <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
      {REPOS.map((repo) => {
        const status = repoStatuses[repo.id];
        const isSelected = selectedRepo === repo.id;
        const hasError = repoErrors[repo.id];

        return (
          <button
            key={repo.id}
            type="button"
            onClick={() => onSelectRepo(isSelected ? null : repo.id)}
            className={cn(
              "flex min-h-11 min-w-0 items-center gap-2.5 rounded-md border px-3 py-2 text-left transition-colors",
              isSelected
                ? "border-primary"
                : hasError
                  ? "border-amber/50 hover:bg-muted"
                  : "border-border hover:bg-muted",
            )}
          >
            <RepoStatusIcon status={status} active={active} />
            <span className="min-w-0">
              <span className="block truncate text-sm font-medium text-foreground">
                {repo.shortName}
              </span>
              <span className="block text-xs text-muted-foreground">{repo.category}</span>
            </span>
          </button>
        );
      })}
    </div>
  );
}

// =============================================================================
// REPO STATUS ICON — One icon per status
// =============================================================================

const STATUS_ICONS: Record<RepoSyncStatus, typeof Minus> = {
  idle: Minus,
  syncing: Loader2,
  updated: CheckCircle2,
  conflict: AlertTriangle,
  error: XCircle,
  manual: Wrench,
};

function RepoStatusIcon({ status, active }: { status: RepoSyncStatus; active: boolean }) {
  const Icon = STATUS_ICONS[status];
  return (
    <Icon
      aria-hidden="true"
      className={cn(
        "size-4 shrink-0",
        STATUS_COLORS[status].text,
        status === "syncing" && active && "motion-safe:animate-spin",
      )}
    />
  );
}

// =============================================================================
// SVG DEPENDENCY GRAPH — Shows repo relationships
// =============================================================================

function DependencyGraph({ repoStatuses }: { repoStatuses: Record<string, RepoSyncStatus> }) {
  // Layout: position repos in a tree-like graph
  const positions: Record<string, { x: number; y: number }> = {
    apt: { x: 250, y: 25 },
    omz: { x: 80, y: 75 },
    p10k: { x: 30, y: 130 },
    plugins: { x: 110, y: 130 },
    claude: { x: 210, y: 75 },
    codex: { x: 290, y: 75 },
    agy: { x: 370, y: 75 },
    wrangler: { x: 450, y: 75 },
    supabase: { x: 190, y: 130 },
    vercel: { x: 350, y: 130 },
    ntm: { x: 160, y: 185 },
    dcg: { x: 400, y: 185 },
  };

  return (
    <div className="overflow-hidden rounded-md border border-border bg-background p-2">
      <DiagramScroller label="Update dependency graph" minWidth={500}>
      <svg
        viewBox="0 0 500 230"
        className="w-full h-auto"
        aria-label="Dependency graph of update components"
      >
        {/* Draw dependency edges */}
        {REPOS.map((repo) =>
          repo.dependsOn.map((depId) => {
            const from = positions[depId];
            const to = positions[repo.id];
            if (!from || !to) return null;
            const depStatus = repoStatuses[depId];
            const isActive = depStatus === "syncing" || depStatus === "updated";
            return (
              <line
                key={`${depId}-${repo.id}`}
                x1={from.x}
                y1={from.y + 12}
                x2={to.x}
                y2={to.y - 12}
                stroke={isActive ? "var(--green)" : "var(--border)"}
                strokeOpacity={isActive ? 0.5 : 1}
                strokeWidth={1}
                strokeDasharray={isActive ? "none" : "3 3"}
              />
            );
          }),
        )}

        {/* Draw repo nodes */}
        {REPOS.map((repo) => {
          const pos = positions[repo.id];
          if (!pos) return null;
          const status = repoStatuses[repo.id];

          return (
            <g key={repo.id}>
              {/* Hollow while it is still being worked on */}
              <circle
                cx={pos.x}
                cy={pos.y}
                r={12}
                fill={status === "syncing" ? "var(--card)" : STATUS_COLORS[status].color}
                stroke={STATUS_COLORS[status].color}
                strokeWidth={1.5}
              />

              {/* Label */}
              <text
                x={pos.x}
                y={pos.y + 29}
                textAnchor="middle"
                fill={status === "idle" ? "var(--muted-foreground)" : "var(--foreground)"}
                fontSize={12}
                className="font-mono"
              >
                {repo.shortName}
              </text>
            </g>
          );
        })}
      </svg>
      </DiagramScroller>
    </div>
  );
}

// =============================================================================
// VERSION COMPARISON PANEL — old -> new versions with changelog
// =============================================================================

function VersionComparisonPanel({
  repoId,
  status,
  errorMsg,
  onClose,
}: {
  repoId: string;
  status: RepoSyncStatus;
  errorMsg?: string;
  onClose: () => void;
}) {
  const repo = REPOS.find((r) => r.id === repoId);
  if (!repo) return null;

  const changelogs: Record<string, string[]> = {
    apt: [
      "Security patches for openssl",
      "Updated ca-certificates bundle",
      "Performance fix for dpkg",
    ],
    omz: ["New git aliases added", "Faster startup time", "Fixed autocompletion for bun"],
    p10k: ["Nerd Font v3 icon support", "Improved segment rendering"],
    plugins: [
      "zsh-autosuggestions: better history matching",
      "zsh-syntax-highlighting: new themes",
    ],
    claude: ["Improved tool use reliability", "Faster streaming responses", "New /compact command"],
    codex: ["Multi-file editing support", "Better error recovery", "Sandbox improvements"],
    agy: ["Pinned to Gemini 4 Neon (XHigh)", "DCG hook integration", "Terminal settings refreshed"],
    wrangler: ["D1 export support", "Hyperdrive GA", "Pages build caching"],
    supabase: ["Edge Functions v2", "Branching GA", "Realtime improvements"],
    vercel: ["Fluid compute support", "Faster deploys", "Improved DX for monorepos"],
    ntm: ["Pi (pi) agent harness support", "Pipeline until: loops", "Encrypted support bundles"],
    dcg: ["Custom-pack lookaround fix", "install.sh works without python3", "cookie advisory fix"],
  };

  const changes = changelogs[repoId] ?? ["No changelog available"];

  return (
    <div className="border-t border-border p-4 text-sm">
      <div className="flex items-center justify-between gap-3">
        <p>
          <span className="font-semibold text-foreground">{repo.name}</span>{" "}
          <span className={cn("ml-1 font-mono text-xs", STATUS_COLORS[status].text)}>{status}</span>
        </p>
        <button
          type="button"
          onClick={onClose}
          aria-label={`Close ${repo.name} details`}
          className="-mr-3 flex size-11 items-center justify-center rounded-md text-muted-foreground transition-colors hover:text-foreground"
        >
          <X className="size-4" aria-hidden="true" />
        </button>
      </div>

      {/* Version comparison */}
      <p className="flex flex-wrap items-center gap-x-3 gap-y-1 text-muted-foreground">
        <span>
          Current <code className="font-mono text-foreground">{repo.versionFrom}</code>
        </span>
        <ArrowRight className="size-4 shrink-0" aria-hidden="true" />
        <span>
          Target <code className="font-mono text-foreground">{repo.versionTo}</code>
        </span>
      </p>

      {/* Error message */}
      {errorMsg && <p className="mt-2 font-mono text-xs text-destructive">{errorMsg}</p>}

      {/* Changelog */}
      <p className="mt-3 font-semibold text-foreground">Changelog highlights</p>
      <ul className="mt-1 space-y-1 text-muted-foreground">
        {changes.map((change) => (
          <li key={change}>{change}</li>
        ))}
      </ul>

      {/* Dependencies */}
      {repo.dependsOn.length > 0 && (
        <p className="mt-3 text-muted-foreground">
          Depends on{" "}
          <span className="font-mono text-foreground">
            {repo.dependsOn
              .map((depId) => REPOS.find((r) => r.id === depId)?.shortName ?? depId)
              .join(", ")}
          </span>
        </p>
      )}
    </div>
  );
}

// =============================================================================
// TERMINAL LINE — color-coded output line
// =============================================================================

function TerminalLine({ line, index }: { line: string; index: number }) {
  const getLineColor = (text: string) => {
    if (text.startsWith("$")) return "text-foreground";
    if (text.startsWith("WARNING") || text.startsWith("CONFLICT")) return "text-amber";
    if (text.includes("error") || text.includes("BREAKING")) return "text-destructive";
    if (
      text.includes("updated") ||
      text.includes("done") ||
      text.includes("success") ||
      text.includes("Complete") ||
      text.includes("complete")
    )
      return "text-green";
    if (text.startsWith("  ")) return "text-muted-foreground";
    if (
      text.includes("Recommendation") ||
      text.includes("Fix:") ||
      text.includes("Or:") ||
      text.includes("Resolution")
    )
      return "text-foreground";
    return "text-muted-foreground";
  };

  return (
    <motion.div
      initial={{ opacity: 0, x: -6 }}
      animate={{ opacity: 1, x: 0 }}
      transition={{ type: "spring", stiffness: 300, damping: 25, delay: index * 0.02 }}
      className={`leading-relaxed ${getLineColor(line)}`}
    >
      {line}
    </motion.div>
  );
}
