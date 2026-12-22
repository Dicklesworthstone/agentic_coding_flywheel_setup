"use client";

import {
  Check,
  Circle,
  Copy,
  GitBranch,
  Loader2,
  Package,
  Play,
  Server,
  Shield,
  Terminal,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { cn, copyTextToClipboard } from "@/lib/utils";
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

export function DsrLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Ship releases locally when GitHub Actions is throttled with Doodlestein Self-Releaser.
      </GoalBanner>

      {/* Section 1: What Is DSR */}
      <Section title="What Is DSR?" icon={<Package className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>DSR (Doodlestein Self-Releaser)</Highlight> is fallback release infrastructure
          for when GitHub Actions is throttled or unavailable. It builds release artifacts locally
          using <code>act</code> (local GitHub Actions runner) and publishes them directly.
        </Paragraph>
        <Paragraph>
          When CI is backed up or your Actions minutes are exhausted, DSR lets you cut a release
          from your local machine with the same reproducibility as CI.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Server className="h-5 w-5" />}
            title="Local Builds"
            description="Run GitHub Actions workflows locally via act"
          />
          <FeatureCard
            icon={<Package className="h-5 w-5" />}
            title="Release Artifacts"
            description="Build and publish release binaries"
          />
          <FeatureCard
            icon={<GitBranch className="h-5 w-5" />}
            title="Cross-Platform"
            description="Linux via act; macOS and Windows natively on your build hosts over SSH"
          />
          <FeatureCard
            icon={<Shield className="h-5 w-5" />}
            title="CI Parity"
            description="Same workflow definitions as your real CI"
          />
        </FeatureGrid>
      </Section>

      <InteractiveReleasePipeline />

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            {
              command: "dsr release <tool> <version>",
              description: "Upload the built artifacts as a GitHub release",
            },
            {
              command: "dsr build --repo ntm",
              description: "Build a tool's artifacts without publishing",
            },
            { command: "dsr status", description: "Health, config, signing and last-run summary" },
            { command: "dsr --help", description: "Show all options" },
          ]}
        />

        <TipBox>
          DSR is a safety net, not a replacement for CI. Use it when Actions is down or throttled
          and you need to ship now.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Common Scenarios */}
      <Section title="Common Scenarios" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <CodeBlock
          code={`# Check host health, config and the last run
dsr status

# Build release artifacts locally
dsr build --repo ntm

# Upload the built artifacts as a GitHub release (the tag must exist)
dsr release ntm 1.2.3

# Or run the whole pipeline: check -> build -> release
dsr fallback ntm`}
        />
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Types & Constants
// ---------------------------------------------------------------------------

type PipelinePhase =
  | "idle"
  | "building"
  | "signing"
  | "checksums"
  | "uploading"
  | "publishing"
  | "done";

interface PlatformTarget {
  label: string;
  sizeKb: number;
}

interface ToolScenario {
  id: string;
  label: string;
  toolName: string;
  version: string;
  description: string;
  command: string;
  targets: PlatformTarget[];
  checksumPrefix: string;
}

interface TerminalLine {
  text: string;
  type: "command" | "output" | "info" | "success" | "warning";
  id: number;
}

const PLATFORM_TARGETS: PlatformTarget[] = [
  { label: "linux/amd64", sizeKb: 14200 },
  { label: "linux/arm64", sizeKb: 13800 },
  { label: "darwin/amd64", sizeKb: 15100 },
  { label: "darwin/arm64", sizeKb: 14600 },
];

const TOOL_SCENARIOS: ToolScenario[] = [
  {
    id: "ntm",
    label: "NTM Release",
    toolName: "ntm",
    version: "v2.4.1",
    description: "Named Tmux Manager release with cross-platform binaries",
    command: "dsr release ntm 2.4.1",
    targets: PLATFORM_TARGETS,
    checksumPrefix: "a3f8c2",
  },
  {
    id: "ubs",
    label: "UBS Release",
    toolName: "ubs",
    version: "v1.8.0",
    description: "Ultimate Bug Scanner packaging for all platforms",
    command: "dsr release ubs 1.8.0",
    targets: PLATFORM_TARGETS,
    checksumPrefix: "e7d1b9",
  },
  {
    id: "bv",
    label: "BV Release",
    toolName: "bv",
    version: "v3.1.2",
    description: "Beads Viewer release with integrity checks",
    command: "dsr release bv 3.1.2",
    targets: PLATFORM_TARGETS.slice(0, 2),
    checksumPrefix: "4b2e7a",
  },
  {
    id: "cass",
    label: "CASS Release",
    toolName: "cass",
    version: "v4.0.0",
    description: "Coding Agent Session Search with signed artifacts",
    command: "dsr release cass 4.0.0 --verify-tag",
    targets: PLATFORM_TARGETS,
    checksumPrefix: "f9c3d5",
  },
  {
    id: "cm",
    label: "CM Release",
    toolName: "cm",
    version: "v2.2.3",
    description: "CASS Memory System with incremental update",
    command: "dsr release cm 2.2.3",
    targets: PLATFORM_TARGETS.slice(0, 3),
    checksumPrefix: "8d4f1e",
  },
  {
    id: "batch",
    label: "Full Fallback Pipeline",
    toolName: "ntm",
    version: "v2025.03",
    description: "Check, build, sign, and release in one run when Actions is throttled",
    command: "dsr fallback ntm --version 2025.03",
    targets: PLATFORM_TARGETS,
    checksumPrefix: "c1a9e6",
  },
];

/** In the order the run goes through them. */
const PIPELINE_STAGES: { label: string; phase: PipelinePhase }[] = [
  { label: "Build", phase: "building" },
  { label: "Sign", phase: "signing" },
  { label: "Verify", phase: "checksums" },
  { label: "Upload", phase: "uploading" },
  { label: "Publish", phase: "publishing" },
];

const PHASE_TEXT: Record<PipelinePhase, string> = {
  idle: "Ready to release",
  building: "Building artifacts...",
  signing: "Signing artifacts...",
  checksums: "Calculating checksums...",
  uploading: "Uploading to GitHub...",
  publishing: "Creating release...",
  done: "Release complete",
};

const TERMINAL_LINE_COLORS: Record<TerminalLine["type"], string> = {
  command: "text-foreground",
  output: "text-muted-foreground",
  info: "text-muted-foreground",
  success: "text-green",
  warning: "text-amber",
};

// ---------------------------------------------------------------------------
// Main Interactive Component
// ---------------------------------------------------------------------------

function InteractiveReleasePipeline() {
  const [activeScenario, setActiveScenario] = useState(0);
  const [phase, setPhase] = useState<PipelinePhase>("idle");
  const [isDraft, setIsDraft] = useState(true);
  const [buildProgress, setBuildProgress] = useState<number[]>(() => [0, 0, 0, 0]);
  const [checksumRevealed, setChecksumRevealed] = useState(false);
  const [terminalLines, setTerminalLines] = useState<TerminalLine[]>([]);
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);
  const intervalsRef = useRef<ReturnType<typeof setInterval>[]>([]);
  const terminalRef = useRef<HTMLDivElement>(null);

  const scenario = TOOL_SCENARIOS[activeScenario];
  const isRunning = phase !== "idle" && phase !== "done";
  const stageIndex =
    phase === "done"
      ? PIPELINE_STAGES.length
      : PIPELINE_STAGES.findIndex((stage) => stage.phase === phase);

  const clearAllTimers = useCallback(() => {
    timersRef.current.forEach(clearTimeout);
    intervalsRef.current.forEach(clearInterval);
    timersRef.current.length = 0;
    intervalsRef.current.length = 0;
  }, []);

  useEffect(() => clearAllTimers, [clearAllTimers]);

  // Auto-scroll terminal
  useEffect(() => {
    if (terminalRef.current) {
      terminalRef.current.scrollTop = terminalRef.current.scrollHeight;
    }
  }, [terminalLines]);

  const addTerminalLine = useCallback((text: string, type: TerminalLine["type"] = "output") => {
    setTerminalLines((prev) => [...prev, { text, type, id: Date.now() + Math.random() }]);
  }, []);

  const resetPipeline = useCallback(() => {
    clearAllTimers();
    setPhase("idle");
    setBuildProgress([0, 0, 0, 0]);
    setChecksumRevealed(false);
    setTerminalLines([]);
  }, [clearAllTimers]);

  const startPipeline = useCallback(() => {
    if (isRunning) return;
    resetPipeline();

    const { toolName, version, targets, command } = scenario;
    const after = (ms: number, fn: () => void) => timersRef.current.push(setTimeout(fn, ms));

    const publish = () => {
      setPhase("done");
      addTerminalLine(
        `[publish] ${toolName} ${version} ${isDraft ? "draft" : "release"} created`,
        "success",
      );
      addTerminalLine(
        `[dsr] https://github.com/acfs/${toolName}/releases/tag/${version}`,
        "info",
      );
    };

    const upload = () => {
      setPhase("uploading");
      addTerminalLine("[upload] Uploading to GitHub release...", "command");
      after(400, () => {
        setPhase("publishing");
        addTerminalLine("[release] Uploading to GitHub Releases...", "command");
        after(400, publish);
      });
    };

    const checksums = () => {
      setPhase("checksums");
      addTerminalLine("[checksum] Calculating SHA256 hashes...", "command");
      after(600, () => {
        setChecksumRevealed(true);
        addTerminalLine("[checksum] checksums.yaml updated", "success");
        after(400, upload);
      });
    };

    const sign = () => {
      setPhase("signing");
      addTerminalLine("[sign] Generating Ed25519 signatures...", "command");
      after(1000, () => {
        addTerminalLine("[sign] Artifacts signed successfully", "success");
        after(400, checksums);
      });
    };

    // Use setTimeout to avoid synchronous state update in the callback scope
    after(50, () => {
      setPhase("building");
      addTerminalLine(`$ ${command}`, "command");
      addTerminalLine(`[dsr] Starting release for ${toolName} ${version}`, "info");
      addTerminalLine("[dsr] CI is throttled - switching to local build mode", "warning");

      // Build phase: one progress bar per platform
      let completedBuilds = 0;
      targets.forEach((target, tIdx) => {
        const steps = 25;
        const stepDuration = (800 + tIdx * 400) / steps;
        let step = 0;

        addTerminalLine(`[build] Compiling ${toolName} for ${target.label}...`, "output");

        const interval = setInterval(() => {
          step++;
          setBuildProgress((prev) =>
            prev.map((pct, i) => (i === tIdx ? Math.min((step / steps) * 100, 100) : pct)),
          );
          if (step >= steps) {
            clearInterval(interval);
            completedBuilds++;
            addTerminalLine(`[build] ${target.label} done (${target.sizeKb}KB)`, "success");
            if (completedBuilds === targets.length) after(400, sign);
          }
        }, stepDuration);
        intervalsRef.current.push(interval);
      });
    });
  }, [isRunning, scenario, isDraft, addTerminalLine, resetPipeline]);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 border-b border-border px-4 py-3">
        <h3 className="font-mono text-sm font-bold text-foreground">
          Release Pipeline Control Room
        </h3>
        <p className="text-sm text-amber">CI throttled: Actions minutes exhausted</p>
      </div>

      <div className="grid grid-cols-2 gap-px border-b border-border bg-border sm:grid-cols-3">
        {TOOL_SCENARIOS.map((s, idx) => (
          <button
            key={s.id}
            type="button"
            aria-pressed={idx === activeScenario}
            disabled={isRunning}
            onClick={() => {
              resetPipeline();
              setActiveScenario(idx);
            }}
            className={cn(
              "min-h-11 px-4 py-2 text-left text-sm font-semibold leading-snug transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring enabled:hover:bg-muted disabled:cursor-not-allowed",
              idx === activeScenario ? "bg-muted text-primary" : "bg-card text-foreground",
            )}
          >
            {s.label}
          </button>
        ))}
      </div>

      {/* Command and controls */}
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 px-4 py-3">
        <div className="min-w-0">
          <p className="font-mono text-sm text-foreground">
            <span className="text-green">$</span> {scenario.command}
          </p>
          <p className="mt-0.5 text-sm text-muted-foreground">
            {scenario.description}, {scenario.version}
          </p>
        </div>
        <div className="flex items-center gap-4 max-sm:w-full max-sm:justify-between">
          <button
            type="button"
            role="switch"
            aria-checked={isDraft}
            aria-label="Draft release"
            disabled={isRunning}
            onClick={() => setIsDraft(!isDraft)}
            className="flex min-h-11 items-center gap-2 rounded-md text-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:cursor-not-allowed"
          >
            <span className={isDraft ? "text-foreground" : "text-muted-foreground"}>Draft</span>
            <span aria-hidden="true" className="relative h-5 w-9 rounded-full border border-input">
              <span
                className={cn(
                  "absolute top-0.5 size-3.5 rounded-full bg-primary transition-[left]",
                  isDraft ? "left-0.5" : "left-[1.125rem]",
                )}
              />
            </span>
            <span className={isDraft ? "text-muted-foreground" : "text-foreground"}>Final</span>
          </button>
          <button
            type="button"
            onClick={startPipeline}
            disabled={isRunning}
            className="flex min-h-11 min-w-36 items-center justify-center gap-2 rounded-md bg-primary px-5 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:cursor-not-allowed disabled:bg-muted disabled:text-muted-foreground"
          >
            {isRunning && (
              <Loader2
                className="size-3.5 animate-spin motion-reduce:animate-none"
                aria-hidden="true"
              />
            )}
            {isRunning ? "Releasing..." : phase === "done" ? "Run Again" : "Start Release"}
          </button>
        </div>
      </div>

      {/* Stages, from the local act runner to the GitHub release */}
      <div className="border-t border-border px-4 py-3">
        <p className="flex justify-between gap-4 text-sm text-muted-foreground">
          <span>Local machine, act runner</span>
          <span className={cn("text-right", phase === "done" && "text-green")}>
            GitHub {isDraft ? "draft release" : "final release"}
          </span>
        </p>
        <ol className="mt-2 grid grid-cols-5 gap-1.5 text-xs">
          {PIPELINE_STAGES.map((stage, idx) => {
            const isComplete = stageIndex > idx;
            const isActive = stageIndex === idx;
            return (
              <li
                key={stage.label}
                aria-current={isActive ? "step" : undefined}
                className={cn(
                  "border-t-2 pt-1.5",
                  isComplete
                    ? "border-green text-foreground"
                    : isActive
                      ? "border-primary text-primary"
                      : "border-border text-muted-foreground",
                )}
              >
                {stage.label}
              </li>
            );
          })}
        </ol>
      </div>

      <TargetRows
        targets={scenario.targets}
        progress={buildProgress}
        checksumPrefix={scenario.checksumPrefix}
        revealed={checksumRevealed}
      />

      <div
        ref={terminalRef}
        tabIndex={0}
        role="region"
        aria-label="dsr output (scrollable)"
        className="h-48 overflow-y-auto border-t border-border bg-background px-4 py-3 font-mono text-xs leading-relaxed [overflow-wrap:anywhere] focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
      >
        {terminalLines.length === 0 && (
          <p className="text-muted-foreground">Waiting for release command...</p>
        )}
        {terminalLines.map((line) => (
          <p key={line.id} className={TERMINAL_LINE_COLORS[line.type]}>
            {line.text}
          </p>
        ))}
      </div>

      <div className="flex min-h-[4.25rem] items-center justify-between gap-4 border-t border-border px-4 py-3 text-sm">
        {phase === "done" ? (
          <>
            <p className="text-muted-foreground">
              <span className="font-semibold text-green">
                {scenario.toolName} {scenario.version} {isDraft ? "draft" : "release"} published.
              </span>{" "}
              {scenario.targets.length} platform artifacts built and published locally via DSR.
            </p>
            <button
              type="button"
              onClick={resetPipeline}
              className="min-h-11 rounded-md border border-border px-3 font-medium text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
            >
              Reset
            </button>
          </>
        ) : (
          <p className="text-muted-foreground">{PHASE_TEXT[phase]}</p>
        )}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// One row per build target: progress, then its checksum
// ---------------------------------------------------------------------------

function TargetRows({
  targets,
  progress,
  checksumPrefix,
  revealed,
}: {
  targets: PlatformTarget[];
  progress: number[];
  checksumPrefix: string;
  revealed: boolean;
}) {
  // Generate stable per-target hashes from the prefix
  const hashes = useMemo(
    () =>
      targets.map((t, i) => {
        const seed = checksumPrefix + t.label + i;
        let hash = "";
        for (let j = 0; j < 64; j++) {
          const code = seed.charCodeAt(j % seed.length);
          hash += ((code * (j + 7) * (i + 3)) % 16).toString(16);
        }
        return hash;
      }),
    [targets, checksumPrefix],
  );

  const [copiedIdx, setCopiedIdx] = useState<number | null>(null);
  const copyResetTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (copyResetTimerRef.current) clearTimeout(copyResetTimerRef.current);
    };
  }, []);

  const handleCopy = useCallback(async (hash: string, idx: number) => {
    const copiedOk = await copyTextToClipboard(hash);
    if (!copiedOk) return;
    setCopiedIdx(idx);
    if (copyResetTimerRef.current) clearTimeout(copyResetTimerRef.current);
    copyResetTimerRef.current = setTimeout(() => {
      setCopiedIdx(null);
      copyResetTimerRef.current = null;
    }, 1500);
  }, []);

  return (
    <div className="border-t border-border">
      <p className="flex justify-between gap-4 px-4 pb-1 pt-3 text-sm font-semibold text-foreground">
        <span>Build Targets</span>
        <span>
          SHA-256 Checksums{revealed && <span className="font-normal text-green"> verified</span>}
        </span>
      </p>
      <ul className="divide-y divide-border font-mono text-xs text-muted-foreground">
        {targets.map((target, idx) => {
          const pct = progress[idx] || 0;
          const state = pct >= 100 ? "done" : pct > 0 ? "active" : "pending";
          const Icon = state === "done" ? Check : state === "active" ? Loader2 : Circle;
          return (
            <li
              key={target.label}
              className="grid grid-cols-[9.5rem_minmax(0,1fr)_2.75rem] items-center gap-x-3 pl-4 sm:grid-cols-[12.5rem_minmax(0,1fr)_2.75rem]"
            >
              <div>
                <p className="flex items-center gap-2">
                  <Icon
                    aria-hidden="true"
                    className={cn(
                      "size-3 shrink-0",
                      state === "done" && "text-green",
                      state === "active" &&
                        "animate-spin text-primary motion-reduce:animate-none",
                    )}
                  />
                  <span className="text-foreground">{target.label}</span>
                  <span className="ml-auto max-sm:hidden">
                    {state === "done"
                      ? `${target.sizeKb}KB`
                      : state === "active"
                        ? `${Math.round(pct)}%`
                        : "--"}
                  </span>
                </p>
                <div aria-hidden="true" className="mt-1 h-0.5 rounded-full bg-border">
                  <div
                    className={cn(
                      "h-full rounded-full",
                      state === "done" ? "bg-green" : "bg-primary",
                    )}
                    style={{ width: `${pct}%` }}
                  />
                </div>
              </div>
              <span className="truncate">{revealed ? hashes[idx] : "•".repeat(64)}</span>
              <button
                type="button"
                disabled={!revealed}
                onClick={() => handleCopy(hashes[idx], idx)}
                aria-label={
                  copiedIdx === idx
                    ? `Copied ${target.label} checksum`
                    : `Copy ${target.label} checksum`
                }
                className="flex size-11 items-center justify-center transition-colors enabled:hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring disabled:invisible"
              >
                {copiedIdx === idx ? (
                  <Check className="size-3.5 text-green" />
                ) : (
                  <Copy className="size-3.5" />
                )}
              </button>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
