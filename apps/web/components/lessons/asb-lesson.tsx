"use client";

import {
  CheckCircle,
  ChevronLeft,
  ChevronRight,
  Clock,
  FolderSync,
  Loader2,
  Play,
  RotateCcw,
  Save,
  Shield,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function AsbLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Back up and restore your AI agent configurations with Agent Settings Backup.
      </GoalBanner>

      {/* Section 1: What Is ASB */}
      <Section title="What Is ASB?">
        <Paragraph>
          <Highlight>ASB (Agent Settings Backup)</Highlight> is a smart backup tool for AI coding
          agent configuration folders. It backs up settings for Claude Code, Cursor, Codex CLI,
          Antigravity CLI (under ~/.gemini), and other agents, each into its own git repository
          under ~/.agent_settings_backups.
        </Paragraph>
        <Paragraph>
          When you provision a new machine or recover from a misconfiguration, ASB restores each
          agent&apos;s settings, skills, hooks, and preferences to any earlier commit or tag.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Save className="h-5 w-5" />}
            title="Multi-Agent Backup"
            description="One git repo per agent: Claude, Cursor, Codex, Gemini, and more"
          />
          <FeatureCard
            icon={<FolderSync className="h-5 w-5" />}
            title="One-Command Restore"
            description="Restore an agent to its latest backup, a commit, or a tag"
          />
          <FeatureCard
            icon={<Clock className="h-5 w-5" />}
            title="Versioned Snapshots"
            description="Keep historical snapshots of your config state"
          />
          <FeatureCard
            icon={<Shield className="h-5 w-5" />}
            title="Selective Restore"
            description="Restore one agent without touching the others"
          />
        </FeatureGrid>

        <InteractiveBackupRestore />
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands">
        <CommandList
          commands={[
            { command: "asb backup", description: "Create a backup of all agent settings" },
            {
              command: "asb restore claude",
              description: "Restore one agent from its latest backup (preview with --dry-run)",
            },
            { command: "asb list", description: "List agents and their backup status" },
            { command: "asb diff claude", description: "Show changes since last backup" },
          ]}
        />

        <TipBox>
          Run ASB backup before provisioning new machines or making major configuration changes to
          your agent setups.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Common Scenarios */}
      <Section title="Common Scenarios">
        <CodeBlock
          code={`# Back up all agent configs
asb backup

# Restore an agent (latest backup, or a commit/tag from asb history)
asb restore claude

# See what changed since last backup
asb diff claude`}
        />
      </Section>
    </div>
  );
}

// =============================================================================
// DATA & TYPES
// =============================================================================

interface AgentConfig {
  name: string;
  shortName: string;
  files: string[];
  sizeMB: number;
}

const AGENTS: AgentConfig[] = [
  {
    name: "Claude Code",
    shortName: "claude",
    files: ["CLAUDE.md", "settings.json", "skills/"],
    sizeMB: 2.4,
  },
  {
    name: "Cursor",
    shortName: "cursor",
    files: ["settings.json", "rules/", "mcp.json"],
    sizeMB: 1.8,
  },
  {
    name: "Codex CLI",
    shortName: "codex",
    files: ["config.toml", "AGENTS.md"],
    sizeMB: 0.9,
  },
  {
    name: "Antigravity / Gemini (~/.gemini)",
    shortName: "gemini",
    files: ["settings.json", "GEMINI.md"],
    sizeMB: 1.1,
  },
  {
    name: "Aider",
    shortName: "aider",
    files: [".aider.conf.yml", "conventions.md"],
    sizeMB: 0.6,
  },
  {
    name: "Cline",
    shortName: "cline",
    files: ["cline_mcp.json", "rules/"],
    sizeMB: 1.3,
  },
];

const TOTAL_SIZE_MB = AGENTS.reduce((sum, a) => sum + a.sizeMB, 0);

interface Scenario {
  id: string;
  label: string;
  description: string;
  command: string;
  terminalLines: string[];
  highlights: string;
}

const SCENARIOS: Scenario[] = [
  {
    id: "scheduled",
    label: "Scheduled Backup",
    description:
      "Automated daily backup commits every agent's config into its own git repository.",
    command: "asb schedule --cron --interval daily",
    terminalLines: [
      "$ asb schedule --cron --interval daily",
      "✓ Installed cron schedule (daily)",
      "",
      "# 08:00: cron runs asb backup",
      "Backing up 6 agents...",
      "  claude: committed a1b2c3d (Backup 2026-03-12 08:00)",
      "  cursor: committed 4e5f6a7 (Backup 2026-03-12 08:00)",
      "  codex: committed 8b9c0d1 (Backup 2026-03-12 08:00)",
      "  gemini: committed 2e3f4a5 (Backup 2026-03-12 08:00)",
      "  aider: no changes detected",
      "  cline: committed 6b7c8d9 (Backup 2026-03-12 08:00)",
      "Backup location: ~/.agent_settings_backups",
      "Scheduled backup complete!",
    ],
    highlights:
      "All configs captured on schedule as git commits, so every earlier state stays restorable.",
  },
  {
    id: "pre-deploy",
    label: "Pre-Deploy Snapshot",
    description: "Create a safety snapshot before deploying major agent configuration changes.",
    command: "asb tag claude pre-deploy-v3",
    terminalLines: [
      "$ asb backup claude",
      "✓ Created backup commit for claude",
      "✓ Backed up claude",
      "",
      "$ asb tag claude pre-deploy-v3",
      "✓ Tagged claude backup as 'pre-deploy-v3' (7b2f91a)",
      "",
      "$ asb history claude",
      "  7b2f91a  Backup claude: 2026-03-12 (3 files changed)  [pre-deploy-v3]",
      "  a1b2c3d  Backup claude: 2026-03-12 (1 files changed)",
      "  e3a4d82  Backup claude: 2026-03-11 (2 files changed)",
      "",
      "Safe to proceed with deployment!",
    ],
    highlights:
      "Tagged snapshots let you label important milestones and roll back to exact known states.",
  },
  {
    id: "disaster",
    label: "Disaster Recovery",
    description: "Recover all agent configs after catastrophic data loss or system reinstall.",
    command: "asb restore claude",
    terminalLines: [
      "# Fresh machine: bring back the exported per-agent archives",
      "$ asb import claude-backup-2026-03-12.tar.gz",
      "✓ Imported backup",
      "# (import cursor-backup-*, codex-backup-* the same way)",
      "",
      "$ asb restore claude",
      "Restoring claude from latest commit (a1b2c3d)...",
      "✓ Restored claude from backup",
      "",
      "$ asb restore cursor",
      "✓ Restored cursor from backup",
      "",
      "$ asb restore codex",
      "✓ Restored codex from backup",
      "Repeat for each agent you need back.",
    ],
    highlights: "Full disaster recovery restores every agent to its last known good state.",
  },
  {
    id: "selective",
    label: "Selective Restore",
    description: "Roll one agent back to a tagged commit without touching the other agents.",
    command: "asb restore claude pre-deploy-v3",
    terminalLines: [
      "$ asb --dry-run restore claude pre-deploy-v3",
      "Would restore claude to tag pre-deploy-v3 (7b2f91a)",
      "",
      "$ asb restore claude pre-deploy-v3",
      "Restoring claude from pre-deploy-v3...",
      "  ~/.claude/CLAUDE.md      -> restored",
      "  ~/.claude/skills/        -> restored",
      "  ~/.claude/settings.json  -> restored",
      "✓ Restored claude from backup",
      "",
      "Untouched: cursor, codex, gemini, aider, cline",
      "1 agent restored to its pre-deploy state",
    ],
    highlights: "Restore just what you need. Other agent configs remain untouched.",
  },
  {
    id: "migration",
    label: "Cross-VPS Migration",
    description: "Export a portable backup and import it on a completely new VPS.",
    command: 'asb export claude - | ssh new-vps "asb import -"',
    terminalLines: [
      "$ asb export claude",
      "✓ Exported claude",
      "Archive: claude-backup-2026-03-12.tar.gz (3.2 MB)",
      "",
      "$ scp claude-backup-*.tar.gz user@new-vps:~/",
      "Transferred: 3.2 MB -> new-vps",
      "",
      "$ ssh new-vps asb import claude-backup-*.tar.gz",
      "✓ Imported backup",
      "",
      "# Or stream it in one step:",
      '$ asb export claude - | ssh new-vps "asb import -"',
      "Then run asb restore claude on the new VPS",
    ],
    highlights: "Portable exports bundle everything needed to replicate your setup on any machine.",
  },
  {
    id: "verify",
    label: "Backup Verification",
    description:
      "Verify each backup repo's integrity, then check which live configs drifted since the last backup.",
    command: "asb verify",
    terminalLines: [
      "$ asb verify",
      "Running git fsck on 6 backup repos...",
      "✓ All backups verified: 6 OK",
      "# Live config vs last backup (asb diff <agent>, summarized):",
      "Agent       Backup      Live        Status",
      "----------- ----------- ----------- ------",
      "claude      sha256:7b2f sha256:7b2f  MATCH",
      "cursor      sha256:e3a4 sha256:e3a4  MATCH",
      "codex       sha256:1c9f sha256:1c9f  MATCH",
      "gemini      sha256:0d8e sha256:0d8e  MATCH",
      "aider       sha256:5a71 sha256:a2c3  DRIFT",
      "cline       sha256:b6f2 sha256:b6f2  MATCH",
      "",
      "5/6 agents match. 1 has drifted.",
      "Run: asb diff aider, then asb backup aider",
    ],
    highlights:
      "asb verify checks every backup repo; asb diff shows config drift so you know when to re-backup.",
  },
];

const TIMELINE_DATA = [
  { label: "Today 08:00", sizeMB: 3.2, tagged: true },
  { label: "Yesterday", sizeMB: 3.1, tagged: false },
  { label: "3 days ago", sizeMB: 3.0, tagged: false },
  { label: "1 week ago", sizeMB: 2.8, tagged: true },
  { label: "2 weeks ago", sizeMB: 2.5, tagged: false },
];

const MAX_TIMELINE_SIZE = Math.max(...TIMELINE_DATA.map((e) => e.sizeMB));

// Commits per agent repo (asb keeps full git history; nothing is pruned automatically).
const COMMIT_COUNTS = [
  { label: "claude", count: 42 },
  { label: "cursor", count: 31 },
  { label: "codex", count: 27 },
  { label: "Tagged", count: 2 },
];

const MAX_COMMITS = Math.max(...COMMIT_COUNTS.map((c) => c.count));

const CHECKSUM_DATA = [
  { agent: "claude", backupHash: "7b2f91a3", liveHash: "7b2f91a3" },
  { agent: "cursor", backupHash: "e3a4d822", liveHash: "e3a4d822" },
  { agent: "codex", backupHash: "1c9fb0e7", liveHash: "1c9fb0e7" },
  { agent: "gemini", backupHash: "0d8e4f19", liveHash: "0d8e4f19" },
  { agent: "aider", backupHash: "5a71c2d6", liveHash: "a2c39b01" },
  { agent: "cline", backupHash: "b6f2ea48", liveHash: "b6f2ea48" },
];

type AnimPhase = "idle" | "running" | "done";

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

const PANEL = "border-t border-border px-4 py-4 sm:px-5";
const PANEL_TITLE = "text-sm font-semibold text-foreground";

// =============================================================================
// MAIN INTERACTIVE COMPONENT
// =============================================================================

function InteractiveBackupRestore() {
  const [scenarioIndex, setScenarioIndex] = useState(0);
  const [phase, setPhase] = useState<AnimPhase>("idle");
  const [terminalVisibleCount, setTerminalVisibleCount] = useState(0);
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const scenario = SCENARIOS[scenarioIndex];
  const isVerify = scenario.id === "verify";
  const totalLines = scenario.terminalLines.length;
  const progress = phase === "done" ? 1 : terminalVisibleCount / totalLines;

  const clearTimers = useCallback(() => {
    for (const t of timersRef.current) clearTimeout(t);
    timersRef.current = [];
  }, []);

  useEffect(() => {
    return clearTimers;
  }, [clearTimers]);

  const resetScenario = useCallback(() => {
    clearTimers();
    setPhase("idle");
    setTerminalVisibleCount(0);
  }, [clearTimers]);

  const switchScenario = useCallback(
    (idx: number) => {
      if (idx === scenarioIndex && phase === "idle") return;
      resetScenario();
      setScenarioIndex(idx);
    },
    [scenarioIndex, phase, resetScenario],
  );

  const runScenario = useCallback(() => {
    if (phase === "running") return;
    resetScenario();
    setPhase("running");

    const lineDelay = 220;
    for (let i = 0; i < totalLines; i++) {
      timersRef.current.push(
        setTimeout(() => setTerminalVisibleCount(i + 1), (i + 1) * lineDelay),
      );
    }
    timersRef.current.push(setTimeout(() => setPhase("done"), (totalLines + 1) * lineDelay));
  }, [phase, totalLines, resetScenario]);

  // The checksum table fills in step with the rows the terminal prints (from line 7).
  const checksumRevealed =
    phase === "done" ? CHECKSUM_DATA.length : Math.max(0, terminalVisibleCount - 6);

  const showHistory = scenario.id === "scheduled" || scenario.id === "pre-deploy";
  const hasNext = scenarioIndex < SCENARIOS.length - 1;

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="flex items-center justify-between gap-4 border-b border-border px-4 py-2.5 sm:px-5">
        <div>
          <h3 className="font-mono text-sm font-bold text-foreground">
            Backup &amp; Restore Control Center
          </h3>
          <p className="mt-0.5 text-sm text-muted-foreground">Explore 6 scenarios step by step</p>
        </div>
        <button
          type="button"
          onClick={resetScenario}
          disabled={phase === "idle"}
          className={CONTROL_BUTTON}
        >
          <RotateCcw className="size-4" aria-hidden="true" />
          Reset
        </button>
      </div>

      {/* Scenarios */}
      <div className="grid grid-cols-2 border-b border-border px-2 py-1 sm:grid-cols-3 sm:px-3">
        {SCENARIOS.map((s, i) => (
          <button
            key={s.id}
            type="button"
            aria-label={`Scenario ${i + 1}: ${s.label}`}
            aria-current={i === scenarioIndex ? "step" : undefined}
            onClick={() => switchScenario(i)}
            className={cn(
              "min-h-11 rounded-sm px-2 text-left text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              i === scenarioIndex
                ? "font-semibold text-primary"
                : "text-muted-foreground hover:text-foreground",
            )}
          >
            {s.label}
          </button>
        ))}
      </div>

      {/* Description + controls */}
      <div className="flex flex-col gap-4 px-4 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-5">
        <div className="min-w-0 max-sm:min-h-[6rem]">
          <p className="font-semibold leading-snug text-foreground">{scenario.label}</p>
          <p className="mt-0.5 text-[0.9375rem] leading-relaxed text-muted-foreground">
            {scenario.description}
          </p>
        </div>
        <div className="flex shrink-0 gap-2">
          <button
            type="button"
            onClick={runScenario}
            disabled={phase === "running"}
            className={cn(
              CONTROL_BUTTON,
              "border-primary bg-primary text-primary-foreground hover:bg-primary/90 max-sm:flex-1",
            )}
          >
            {phase === "running" ? (
              <Loader2
                className="size-4 animate-spin motion-reduce:animate-none"
                aria-hidden="true"
              />
            ) : (
              <Play className="size-4" aria-hidden="true" />
            )}
            {phase === "running" ? "Running..." : phase === "done" ? "Replay" : "Run Scenario"}
          </button>
          {phase === "done" && hasNext && (
            <button
              type="button"
              onClick={() => switchScenario(scenarioIndex + 1)}
              className={cn(CONTROL_BUTTON, "max-sm:flex-1")}
            >
              Next Scenario
              <ChevronRight className="size-4" aria-hidden="true" />
            </button>
          )}
        </div>
      </div>

      <StateFlow scenarioId={scenario.id} phase={phase} progress={progress} />

      {/* Terminal */}
      <div className="border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 sm:px-5">
        <p className="mb-1 text-muted-foreground">asb terminal</p>
        {phase === "idle" ? (
          <>
            <p className="text-foreground [overflow-wrap:anywhere]">
              <span className="text-green">$ </span>
              {scenario.command}
            </p>
            <p className="mt-1 text-muted-foreground">
              Click &quot;Run Scenario&quot; to watch {scenario.label.toLowerCase()} in action
            </p>
          </>
        ) : (
          // Every line is laid out from the start so the panel never grows mid-run.
          scenario.terminalLines.map((line, i) => (
            <p
              key={`${i}-${line}`}
              className={cn(
                "[overflow-wrap:anywhere] sm:whitespace-pre-wrap",
                i >= terminalVisibleCount && "invisible",
                line.startsWith("$")
                  ? "text-foreground"
                  : line.includes("DRIFT") || line.includes("drift")
                    ? "text-amber"
                    : line.startsWith("✓")
                      ? "text-green"
                      : "text-muted-foreground",
              )}
            >
              {line || "\u00A0"}
            </p>
          ))
        )}
      </div>

      {/* What this scenario touches */}
      {isVerify ? (
        <ChecksumTable revealedCount={checksumRevealed} />
      ) : showHistory ? (
        <BackupHistory />
      ) : (
        <AgentStatus scenarioId={scenario.id} phase={phase} progress={progress} />
      )}

      {phase === "done" && (
        <div className={PANEL}>
          <p className="flex items-start gap-2 text-[0.9375rem] leading-relaxed text-foreground">
            <CheckCircle className="mt-1 size-4 shrink-0 text-green" aria-hidden="true" />
            {scenario.highlights}
          </p>
          <p className="mt-1 pl-6 text-sm text-muted-foreground">
            {hasNext
              ? "Try the next scenario or replay this one"
              : "All scenarios explored. Reset to revisit any scenario."}
          </p>
        </div>
      )}
    </div>
  );
}

// =============================================================================
// WHERE THE CONFIGS GO: machine on the left, store on the right
// =============================================================================

function StateFlow({
  scenarioId,
  phase,
  progress,
}: {
  scenarioId: string;
  phase: AnimPhase;
  progress: number;
}) {
  const isRestore = scenarioId === "disaster" || scenarioId === "selective";
  const isVerify = scenarioId === "verify";
  const isMigration = scenarioId === "migration";
  const action = isRestore
    ? "restore"
    : isVerify
      ? "verify"
      : isMigration
        ? "export"
        : "snapshot";

  return (
    <div className={PANEL}>
      <h4 className="sr-only">System State Diagram</h4>
      <div className="grid grid-cols-[auto_minmax(3rem,1fr)_auto] items-center gap-x-3 text-sm sm:gap-x-6">
        <div>
          <p className="font-semibold text-foreground">VPS System</p>
          <p className="text-muted-foreground">{AGENTS.length} agent configs</p>
          <p className="text-muted-foreground">{TOTAL_SIZE_MB.toFixed(1)} MB total</p>
        </div>

        <div className={phase === "idle" ? "text-muted-foreground" : "text-primary"}>
          <p className="text-center text-xs">{action}</p>
          <div className="flex items-center" aria-hidden="true">
            {isRestore && <ChevronLeft className="-mr-2.5 size-4 shrink-0" />}
            <span className="relative h-0.5 flex-1 bg-border">
              <span
                className={cn(
                  "absolute inset-y-0 bg-current transition-[width] duration-200 motion-reduce:transition-none",
                  isRestore ? "right-0" : "left-0",
                )}
                style={{ width: `${progress * 100}%` }}
              />
            </span>
            {!isRestore && <ChevronRight className="-ml-2.5 size-4 shrink-0" />}
          </div>
          <p
            className={cn(
              "min-h-4 text-center text-xs",
              isVerify ? "text-amber" : "text-green",
            )}
          >
            {phase === "done" && (isVerify ? "1 drift detected" : "Complete")}
          </p>
        </div>

        <div>
          <p className="font-semibold text-foreground">
            {isMigration ? "Portable Archive" : "Snapshot Store"}
          </p>
          <p className="text-muted-foreground">
            {isMigration ? ".tar.gz export" : "per-agent git repo"}
          </p>
          <p className="text-muted-foreground">commits + tags</p>
        </div>
      </div>
    </div>
  );
}

// =============================================================================
// SCENARIO PANELS
// =============================================================================

function HistoryRow({
  label,
  value,
  share,
  tagged,
}: {
  label: string;
  value: string;
  share: number;
  tagged?: boolean;
}) {
  return (
    <li className="grid grid-cols-[5.5rem_minmax(0,1fr)_4rem] items-center gap-3">
      <span className="text-muted-foreground">{label}</span>
      <span className="block h-1.5 overflow-hidden rounded-full bg-muted" aria-hidden="true">
        <span
          className={cn("block h-full", tagged ? "bg-primary" : "bg-muted-foreground")}
          style={{ width: `${share * 100}%` }}
        />
      </span>
      <span className="text-right font-mono text-xs text-foreground">{value}</span>
    </li>
  );
}

function BackupHistory() {
  return (
    <div className="grid border-t border-border max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
      <div className="min-w-0 px-4 py-4 sm:px-5">
        <h4 className={PANEL_TITLE}>Storage Timeline</h4>
        <ul className="mt-3 space-y-1.5 text-sm">
          {TIMELINE_DATA.map((entry) => (
            <HistoryRow
              key={entry.label}
              label={entry.label}
              value={`${entry.sizeMB} MB`}
              share={entry.sizeMB / MAX_TIMELINE_SIZE}
              tagged={entry.tagged}
            />
          ))}
        </ul>
        <p className="mt-3 text-sm text-muted-foreground">
          {TIMELINE_DATA.length} snapshots stored, full git history. Total:{" "}
          {TIMELINE_DATA.reduce((s, e) => s + e.sizeMB, 0).toFixed(1)} MB.{" "}
          <span className="text-primary">Tagged ones</span> are named milestones.
        </p>
      </div>

      <div className="min-w-0 px-4 py-4 sm:px-5">
        <h4 className={PANEL_TITLE}>Commits per Agent Repo</h4>
        <ul className="mt-3 space-y-1.5 text-sm">
          {COMMIT_COUNTS.map((entry) => (
            <HistoryRow
              key={entry.label}
              label={entry.label}
              value={String(entry.count)}
              share={entry.count / MAX_COMMITS}
              tagged={entry.label === "Tagged"}
            />
          ))}
        </ul>
      </div>
    </div>
  );
}

function ChecksumTable({ revealedCount }: { revealedCount: number }) {
  return (
    <div className={PANEL}>
      <h4 className={PANEL_TITLE}>Integrity Verification</h4>
      <table className="mt-2 w-full text-left font-mono text-xs text-muted-foreground">
        <thead>
          <tr className="border-b border-border *:py-1.5 *:font-normal">
            <th>Agent</th>
            <th>Backup</th>
            <th>Live</th>
            <th className="text-right">Status</th>
          </tr>
        </thead>
        <tbody>
          {CHECKSUM_DATA.map((row, i) => {
            const revealed = i < revealedCount;
            const match = row.backupHash === row.liveHash;
            const tone = !revealed ? undefined : match ? "text-green" : "font-bold text-amber";
            return (
              <tr key={row.agent} className="border-b border-border/50 *:py-1.5">
                <td className="text-foreground">{row.agent}</td>
                <td>{row.backupHash}</td>
                <td className={!match && revealed ? "text-amber" : undefined}>
                  {revealed ? row.liveHash : "........"}
                </td>
                <td className={cn("text-right", tone)}>
                  {!revealed ? "--" : match ? "OK" : "DRIFT"}
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}

function AgentStatus({
  scenarioId,
  phase,
  progress,
}: {
  scenarioId: string;
  phase: AnimPhase;
  progress: number;
}) {
  // Selective restore and the migration export both act on one agent (claude).
  const isSingleAgent = scenarioId === "selective" || scenarioId === "migration";

  return (
    <div className={PANEL}>
      <h4 className={PANEL_TITLE}>Agent Config Status</h4>
      <ul className="mt-2 divide-y divide-border/50">
        {AGENTS.map((agent, i) => {
          const isIncluded = !isSingleAgent || agent.shortName === "claude";
          const isActive = phase === "running" && progress > (i + 0.5) / AGENTS.length;
          const status =
            phase === "done"
              ? isIncluded
                ? "Restored"
                : "Skipped"
              : isActive && isIncluded
                ? "Processing..."
                : "Waiting";
          return (
            <li
              key={agent.shortName}
              className="grid grid-cols-[minmax(0,1fr)_auto] items-baseline gap-x-4 py-2 text-sm sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_4rem_6rem]"
            >
              <span className="text-foreground">{agent.name}</span>
              <span className="font-mono text-xs text-muted-foreground max-sm:row-start-2">
                {agent.files.join(", ")}
              </span>
              <span className="text-right font-mono text-xs text-muted-foreground max-sm:row-start-2">
                {agent.sizeMB} MB
              </span>
              <span
                className={cn(
                  "text-right max-sm:col-start-2 max-sm:row-start-1",
                  status === "Restored"
                    ? "text-green"
                    : status === "Processing..."
                      ? "text-primary"
                      : "text-muted-foreground",
                )}
              >
                {status}
              </span>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
