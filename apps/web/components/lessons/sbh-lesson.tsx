"use client";

import {
  Activity,
  AlertTriangle,
  ChevronLeft,
  ChevronRight,
  HardDrive,
  RotateCcw,
  Shield,
} from "lucide-react";
import { useState } from "react";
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

export function SbhLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Protect your disk from pressure spikes with Storage Ballast Helper.</GoalBanner>

      {/* Section 1: What Is SBH */}
      <Section title="What Is Storage Ballast Helper?">
        <Paragraph>
          <Highlight>SBH (Storage Ballast Helper)</Highlight> is a cross-platform disk-pressure
          defense tool designed for AI coding workloads. It pre-allocates a &ldquo;ballast&rdquo;
          file that can be released when disk space runs critically low, buying time to clean up.
        </Paragraph>
        <Paragraph>
          Agent coding sessions generate enormous amounts of build artifacts, logs, and caches. SBH
          monitors disk usage and automatically releases ballast when pressure exceeds configurable
          thresholds.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<HardDrive className="h-5 w-5" />}
            title="Ballast Files"
            description="Pre-allocated space released under pressure"
          />
          <FeatureCard
            icon={<Activity className="h-5 w-5" />}
            title="Monitoring"
            description="Continuous disk usage tracking with alerts"
          />
          <FeatureCard
            icon={<AlertTriangle className="h-5 w-5" />}
            title="Auto-Release"
            description="Ballast freed automatically at critical thresholds"
          />
          <FeatureCard
            icon={<Shield className="h-5 w-5" />}
            title="Safe Recovery"
            description="Prevents out-of-space crashes and data loss"
          />
        </FeatureGrid>

        <InteractiveDiskPressure />
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands">
        <CommandList
          commands={[
            { command: "sbh status", description: "Show disk usage and ballast state" },
            {
              command: "sbh ballast provision",
              description: "Create (or rebuild) the configured ballast files",
            },
            {
              command: "sbh ballast release 1",
              description: "Release one ballast file to free space now",
            },
            {
              command: "sbh ballast replenish",
              description: "Re-create released ballast after cleanup",
            },
          ]}
        />

        <TipBox>
          Create ballast files on machines running multi-agent swarms, where parallel cargo builds
          and npm installs can exhaust disk space unexpectedly.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Common Scenarios */}
      <Section title="Common Scenarios">
        <CodeBlock
          code={`# Check current disk pressure
sbh status

# Create ballast on a new machine (size comes from the sbh config)
sbh ballast provision

# Release one ballast file when disk is full
sbh ballast release 1

# Zero-write emergency recovery when writes are already failing
sbh emergency`}
        />
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Interactive Disk Pressure Monitoring Dashboard
// ---------------------------------------------------------------------------

interface MountPoint {
  path: string;
  totalGb: number;
  usedGb: number;
}

interface DiskCategory {
  name: string;
  sizeGb: number;
}

interface AlertEntry {
  time: string;
  message: string;
  severity: "info" | "warn" | "critical" | "success";
}

interface Scenario {
  id: string;
  label: string;
  description: string;
  mounts: MountPoint[];
  categories: DiskCategory[];
  alerts: AlertEntry[];
  terminalLines: string[];
  ballastStatus: "reserved" | "released";
  ballastGb: number;
}

const BALLAST_CAPACITY_GB = 7;

const SCENARIOS: Scenario[] = [
  {
    id: "normal",
    label: "Normal",
    description: "System running smoothly. All mount points healthy with ballast reserved.",
    mounts: [
      { path: "/", totalGb: 50, usedGb: 28.4 },
      { path: "/home", totalGb: 100, usedGb: 42.1 },
      { path: "/tmp", totalGb: 10, usedGb: 1.8 },
      { path: "/var/log", totalGb: 20, usedGb: 6.3 },
    ],
    categories: [
      { name: "Build artifacts", sizeGb: 12.5 },
      { name: "Node modules", sizeGb: 8.2 },
      { name: "Docker images", sizeGb: 14.3 },
      { name: "Logs", sizeGb: 6.3 },
      { name: "Cargo cache", sizeGb: 5.8 },
      { name: "Ballast", sizeGb: 7.0 },
      { name: "Other", sizeGb: 24.5 },
    ],
    alerts: [
      { time: "14:32", message: "sbh status: all mounts healthy", severity: "info" },
      {
        time: "14:30",
        message: "Ballast verified: 7.0 GB at /var/lib/sbh/ballast",
        severity: "info",
      },
      { time: "14:28", message: "Disk monitor started, checking every 30s", severity: "info" },
    ],
    terminalLines: [
      "$ sbh status",
      "SBH Storage Ballast Helper v0.8.0",
      "",
      "Mount    Used     Total    Pct   Status",
      "/        28.4 GB  50.0 GB  57%   OK",
      "/home    42.1 GB  100 GB   42%   OK",
      "/tmp     1.8 GB   10.0 GB  18%   OK",
      "/var/log 6.3 GB   20.0 GB  32%   OK",
      "",
      "Ballast: 7.0 GB reserved at /var/lib/sbh/ballast",
      "Auto-release: when disk pressure turns orange",
    ],
    ballastStatus: "reserved",
    ballastGb: 7.0,
  },
  {
    id: "log-growth",
    label: "Log Growth",
    description: "Agent logs growing rapidly. /var/log approaching warning threshold.",
    mounts: [
      { path: "/", totalGb: 50, usedGb: 34.7 },
      { path: "/home", totalGb: 100, usedGb: 58.3 },
      { path: "/tmp", totalGb: 10, usedGb: 4.2 },
      { path: "/var/log", totalGb: 20, usedGb: 17.6 },
    ],
    categories: [
      { name: "Build artifacts", sizeGb: 18.2 },
      { name: "Node modules", sizeGb: 12.4 },
      { name: "Docker images", sizeGb: 19.8 },
      { name: "Logs", sizeGb: 17.6 },
      { name: "Cargo cache", sizeGb: 9.1 },
      { name: "Ballast", sizeGb: 7.0 },
      { name: "Other", sizeGb: 30.7 },
    ],
    alerts: [
      { time: "15:47", message: "/var/log at 88% - approaching threshold", severity: "warn" },
      { time: "15:44", message: "Log growth rate: 2.1 GB/hr detected", severity: "warn" },
      { time: "15:40", message: "Agent swarm generating verbose debug logs", severity: "info" },
    ],
    terminalLines: [
      "$ sbh status",
      "SBH Storage Ballast Helper v0.8.0",
      "",
      "Mount    Used     Total    Pct   Status",
      "/        34.7 GB  50.0 GB  69%   OK",
      "/home    58.3 GB  100 GB   58%   OK",
      "/tmp     4.2 GB   10.0 GB  42%   OK",
      "/var/log 17.6 GB  20.0 GB  88%   WARNING",
      "",
      "Ballast: 7.0 GB reserved at /var/lib/sbh/ballast",
      "! Log growth rate: 2.1 GB/hr",
    ],
    ballastStatus: "reserved",
    ballastGb: 7.0,
  },
  {
    id: "cleanup",
    label: "Cleanup",
    description: "SBH's scored cleanup removed stale build artifacts and caches.",
    mounts: [
      { path: "/", totalGb: 50, usedGb: 31.2 },
      { path: "/home", totalGb: 100, usedGb: 48.7 },
      { path: "/tmp", totalGb: 10, usedGb: 2.1 },
      { path: "/var/log", totalGb: 20, usedGb: 8.4 },
    ],
    categories: [
      { name: "Build artifacts", sizeGb: 10.1 },
      { name: "Node modules", sizeGb: 12.4 },
      { name: "Docker images", sizeGb: 19.8 },
      { name: "Logs", sizeGb: 8.4 },
      { name: "Cargo cache", sizeGb: 9.1 },
      { name: "Ballast", sizeGb: 7.0 },
      { name: "Other", sizeGb: 23.6 },
    ],
    alerts: [
      { time: "16:02", message: "Cleanup complete: freed 19.2 GB total", severity: "success" },
      { time: "16:01", message: "Removed idle target/ dirs: freed 9.2 GB", severity: "success" },
      {
        time: "16:00",
        message: "Removed stale build artifacts: freed 8.1 GB",
        severity: "success",
      },
      { time: "15:59", message: "Removed stale node_modules caches: freed 2.1 GB", severity: "info" },
    ],
    terminalLines: [
      "$ sbh clean --yes",
      "Scanning for reclaimable space...",
      "",
      "Removed:  target/ (idle 9d)    -9.2 GB",
      "Removed:  build/artifacts/*    -8.1 GB",
      "Removed:  node_modules/.cache  -2.1 GB",
      "",
      "Total freed: 19.2 GB",
      "All mount points now healthy.",
      "Ballast: 7.0 GB intact",
    ],
    ballastStatus: "reserved",
    ballastGb: 7.0,
  },
  {
    id: "docker-prune",
    label: "Docker Prune",
    description: "Docker images consuming massive space. Pruning unused layers and volumes.",
    mounts: [
      { path: "/", totalGb: 50, usedGb: 46.8 },
      { path: "/home", totalGb: 100, usedGb: 72.4 },
      { path: "/tmp", totalGb: 10, usedGb: 7.9 },
      { path: "/var/log", totalGb: 20, usedGb: 12.1 },
    ],
    categories: [
      { name: "Build artifacts", sizeGb: 15.3 },
      { name: "Node modules", sizeGb: 14.8 },
      { name: "Docker images", sizeGb: 42.6 },
      { name: "Logs", sizeGb: 12.1 },
      { name: "Cargo cache", sizeGb: 11.2 },
      { name: "Ballast", sizeGb: 7.0 },
      { name: "Other", sizeGb: 36.2 },
    ],
    alerts: [
      { time: "17:15", message: "/ at 94% - nearing critical threshold!", severity: "warn" },
      { time: "17:14", message: "Docker using 42.6 GB across 23 images", severity: "warn" },
      { time: "17:13", message: "Recommending: docker system prune", severity: "info" },
    ],
    terminalLines: [
      "$ sbh status --verbose",
      "WARNING: / at 94% usage",
      "",
      "Largest consumers:",
      "  Docker images    42.6 GB  (23 images)",
      "  Node modules     14.8 GB  (6 projects)",
      "  Build artifacts  15.3 GB",
      "",
      "$ docker system prune -af",
      "Deleted 18 images, 4 volumes",
      "Reclaimed: 28.3 GB",
    ],
    ballastStatus: "reserved",
    ballastGb: 7.0,
  },
  {
    id: "cache-purge",
    label: "Cache Purge",
    description: "Build caches from parallel agent sessions filling disk. Purging stale entries.",
    mounts: [
      { path: "/", totalGb: 50, usedGb: 47.2 },
      { path: "/home", totalGb: 100, usedGb: 91.3 },
      { path: "/tmp", totalGb: 10, usedGb: 8.6 },
      { path: "/var/log", totalGb: 20, usedGb: 14.8 },
    ],
    categories: [
      { name: "Build artifacts", sizeGb: 28.7 },
      { name: "Node modules", sizeGb: 22.1 },
      { name: "Docker images", sizeGb: 24.5 },
      { name: "Logs", sizeGb: 14.8 },
      { name: "Cargo cache", sizeGb: 31.4 },
      { name: "Ballast", sizeGb: 7.0 },
      { name: "Other", sizeGb: 33.4 },
    ],
    alerts: [
      { time: "18:22", message: "/home at 91% - CRITICAL soon", severity: "critical" },
      { time: "18:21", message: "Cargo cache: 31.4 GB from 8 concurrent builds", severity: "warn" },
      { time: "18:20", message: "Running: cargo cache --autoclean-expensive", severity: "info" },
      { time: "18:19", message: "Node cache: 22.1 GB across 12 workspaces", severity: "warn" },
    ],
    terminalLines: [
      "$ sbh scan /home",
      "Top consumers in /home:",
      "  ~/.cargo/registry  31.4 GB",
      "  node_modules/      22.1 GB",
      "  target/            28.7 GB",
      "",
      "$ sbh clean --target-free 20 --yes",
      "Purging Cargo registry (keeping latest)...",
      "Purging node_modules (stale > 7d)...",
      "Freed: 41.2 GB from cache purge",
    ],
    ballastStatus: "reserved",
    ballastGb: 7.0,
  },
  {
    id: "emergency",
    label: "Emergency",
    description: "CRITICAL: Disk full. Ballast auto-released. Emergency recovery in progress.",
    mounts: [
      { path: "/", totalGb: 50, usedGb: 42.5 },
      { path: "/home", totalGb: 100, usedGb: 94.7 },
      { path: "/tmp", totalGb: 10, usedGb: 9.8 },
      { path: "/var/log", totalGb: 20, usedGb: 19.4 },
    ],
    categories: [
      { name: "Build artifacts", sizeGb: 32.1 },
      { name: "Node modules", sizeGb: 24.8 },
      { name: "Docker images", sizeGb: 38.2 },
      { name: "Logs", sizeGb: 19.4 },
      { name: "Cargo cache", sizeGb: 28.9 },
      { name: "Ballast", sizeGb: 0.0 },
      { name: "Other", sizeGb: 23.0 },
    ],
    alerts: [
      {
        time: "19:01",
        message: "EMERGENCY: Ballast released! 7 GB freed on /",
        severity: "critical",
      },
      { time: "19:00", message: "/ hit 99% - auto-release triggered!", severity: "critical" },
      { time: "18:59", message: "Agent writes failing: ENOSPC errors", severity: "critical" },
      { time: "18:58", message: "All cleanup strategies executing...", severity: "warn" },
    ],
    terminalLines: [
      "$ sbh ballast release 7",
      "Released 7 ballast files (7.0 GiB)",
      "",
      "Root / now at 85% (was 99%)",
      "$ sbh emergency /data/projects --yes",
      "",
      "Running emergency cleanup...",
      "  stale target/ dirs         -4.2 GB",
      "  stale node_modules caches  -8.1 GB",
      "",
      "$ sbh ballast replenish  # after cleanup",
    ],
    ballastStatus: "released",
    ballastGb: 0.0,
  },
];

const CONTROL_BUTTON =
  "inline-flex min-h-11 min-w-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

const PANEL = "min-w-0 px-4 py-4 sm:px-5";
const PANEL_TITLE = "text-sm font-semibold text-foreground";

/** Marks drawn on every usage bar; the same numbers decide the status word and colour. */
const THRESHOLDS = { elevated: 75, warning: 90, critical: 95 };

function usageStatus(pct: number): { label: string; text: string; bar: string } {
  if (pct >= THRESHOLDS.critical)
    return { label: "Critical", text: "text-destructive", bar: "bg-destructive" };
  if (pct >= THRESHOLDS.warning) return { label: "Warning", text: "text-amber", bar: "bg-amber" };
  if (pct >= THRESHOLDS.elevated) return { label: "Elevated", text: "text-amber", bar: "bg-amber" };
  return { label: "Healthy", text: "text-green", bar: "bg-green" };
}

const SEVERITY: Record<AlertEntry["severity"], { mark: string; tone: string }> = {
  info: { mark: "-", tone: "text-muted-foreground" },
  warn: { mark: "!", tone: "text-amber" },
  critical: { mark: "!!!", tone: "text-destructive" },
  success: { mark: "+", tone: "text-green" },
};

function UsageBar({
  pct,
  tone,
  marks = false,
}: {
  pct: number;
  tone: string;
  marks?: boolean;
}) {
  return (
    <span className="relative block h-1.5 bg-muted" aria-hidden="true">
      <span
        className={cn(
          "block h-full transition-[width] duration-500 motion-reduce:transition-none",
          tone,
        )}
        style={{ width: `${pct}%` }}
      />
      {marks &&
        Object.values(THRESHOLDS).map((mark) => (
          <span
            key={mark}
            className="absolute -inset-y-0.5 w-px bg-muted-foreground"
            style={{ left: `${mark}%` }}
          />
        ))}
    </span>
  );
}

function InteractiveDiskPressure() {
  const [scenarioIdx, setScenarioIdx] = useState(0);
  const scenario = SCENARIOS[scenarioIdx];

  const total = scenario.mounts.reduce((s, m) => s + m.totalGb, 0);
  const used = scenario.mounts.reduce((s, m) => s + m.usedGb, 0);
  const overallPct = Math.round((used / total) * 100);
  const overall = usageStatus(overallPct);

  const categories = [...scenario.categories].sort((a, b) => b.sizeGb - a.sizeGb);
  const categoryTotal = categories.reduce((s, c) => s + c.sizeGb, 0);
  const isReleased = scenario.ballastStatus === "released";

  const step = (delta: number) =>
    setScenarioIdx((prev) => (prev + delta + SCENARIOS.length) % SCENARIOS.length);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">
          Disk Pressure Monitoring Dashboard
        </h3>
        <p className="mt-0.5 text-sm text-muted-foreground">
          Step through scenarios to see how SBH monitors, warns, and recovers from disk pressure
        </p>
      </div>

      {/* Scenarios */}
      <div className="grid grid-cols-2 border-b border-border px-2 py-1 sm:grid-cols-3 sm:px-3">
        {SCENARIOS.map((s, i) => (
          <button
            key={s.id}
            type="button"
            onClick={() => setScenarioIdx(i)}
            aria-pressed={i === scenarioIdx}
            className={cn(
              "min-h-11 rounded-sm px-2 text-left text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              i === scenarioIdx
                ? "font-semibold text-primary"
                : "text-muted-foreground hover:text-foreground",
            )}
          >
            {s.label}
          </button>
        ))}
      </div>

      {/* Description + controls */}
      <div className="flex flex-col gap-4 border-b border-border px-4 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-5">
        <p className="min-w-0 text-[0.9375rem] leading-relaxed text-foreground max-sm:min-h-[4.5rem] sm:min-h-12">
          {scenario.description}
        </p>
        <div className="flex shrink-0 gap-2">
          <button
            type="button"
            onClick={() => step(-1)}
            aria-label="Previous scenario"
            className={CONTROL_BUTTON}
          >
            <ChevronLeft className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={() => step(1)}
            aria-label="Next scenario"
            className={CONTROL_BUTTON}
          >
            <ChevronRight className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={() => setScenarioIdx(0)}
            disabled={scenarioIdx === 0}
            className={cn(CONTROL_BUTTON, "max-sm:flex-1")}
          >
            <RotateCcw className="size-4" aria-hidden="true" />
            Reset to Normal
          </button>
        </div>
      </div>

      {/* Totals */}
      <div className="grid border-b border-border max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
        <div className={PANEL}>
          <div className="flex items-baseline justify-between gap-3">
            <h4 className={PANEL_TITLE}>Overall Usage</h4>
            <span className={cn("text-sm font-semibold", overall.text)}>{overall.label}</span>
          </div>
          <p className="mb-2 mt-1 text-sm text-muted-foreground">
            <span className={cn("mr-2 font-mono text-2xl font-bold", overall.text)}>
              {overallPct}%
            </span>
            aggregate, {used.toFixed(1)} of {total} GB
          </p>
          <UsageBar pct={overallPct} tone={overall.bar} marks />
        </div>

        <div className={PANEL}>
          <div className="flex items-baseline justify-between gap-3">
            <h4 className={PANEL_TITLE}>Ballast</h4>
            <span
              className={cn(
                "text-sm font-semibold",
                isReleased ? "text-destructive" : "text-green",
              )}
            >
              {isReleased ? "Released" : "Reserved"}
            </span>
          </div>
          <p className="mb-2 mt-1 min-h-10 text-sm text-muted-foreground">
            {isReleased
              ? "Ballast released. Run sbh ballast replenish after cleanup."
              : `${scenario.ballastGb.toFixed(1)} GB reserved at /var/lib/sbh/ballast. Auto-releases under disk pressure.`}
          </p>
          <UsageBar pct={(scenario.ballastGb / BALLAST_CAPACITY_GB) * 100} tone="bg-green" />
        </div>
      </div>

      {/* Where the space is */}
      <div className="grid border-b border-border max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
        <div className={PANEL}>
          <h4 className={PANEL_TITLE}>Mount Points</h4>
          <ul className="mt-3 space-y-4">
            {scenario.mounts.map((mount) => {
              const pct = Math.round((mount.usedGb / mount.totalGb) * 100);
              const status = usageStatus(pct);
              return (
                <li key={mount.path} className="font-mono text-xs">
                  <div className="mb-1.5 flex items-baseline justify-between gap-3">
                    <span className="text-foreground">{mount.path}</span>
                    <span className="text-muted-foreground">
                      {mount.usedGb.toFixed(1)}/{mount.totalGb} GB{" "}
                      <span className={cn("font-bold", status.text)}>({pct}%)</span>
                    </span>
                  </div>
                  <UsageBar pct={pct} tone={status.bar} marks />
                </li>
              );
            })}
          </ul>
          <p className="mt-4 text-sm text-muted-foreground">
            Marks at {THRESHOLDS.elevated}%, {THRESHOLDS.warning}% and {THRESHOLDS.critical}%
            critical.
          </p>
        </div>

        <div className={PANEL}>
          <div className="flex items-baseline justify-between gap-3">
            <h4 className={PANEL_TITLE}>Breakdown</h4>
            <span className="font-mono text-xs text-muted-foreground">
              {categoryTotal.toFixed(0)} GB total used
            </span>
          </div>
          <ul className="mt-3 space-y-2 text-sm">
            {categories.map((cat) => (
              <li
                key={cat.name}
                className="grid grid-cols-[6.5rem_minmax(0,1fr)_4rem] items-center gap-3"
              >
                <span className="text-muted-foreground">{cat.name}</span>
                <UsageBar
                  pct={(cat.sizeGb / categories[0].sizeGb) * 100}
                  tone={cat.name === "Ballast" ? "bg-green" : "bg-primary"}
                />
                <span className="text-right font-mono text-xs text-foreground">
                  {cat.sizeGb.toFixed(1)} GB
                </span>
              </li>
            ))}
          </ul>
        </div>
      </div>

      {/* Alerts */}
      <div className={PANEL}>
        <h4 className={PANEL_TITLE}>Alert Log</h4>
        <ul className="mt-2 space-y-1 text-sm">
          {scenario.alerts.map((alert) => {
            const { mark, tone } = SEVERITY[alert.severity];
            return (
              <li
                key={alert.time}
                className="grid grid-cols-[2.75rem_1.5rem_minmax(0,1fr)] items-baseline gap-x-2"
              >
                <span className="font-mono text-xs text-muted-foreground">{alert.time}</span>
                <span className={cn("font-mono text-xs font-bold", tone)}>
                  <span aria-hidden="true">{mark}</span>
                  <span className="sr-only">{alert.severity}</span>
                </span>
                <span className="text-foreground">{alert.message}</span>
              </li>
            );
          })}
        </ul>
      </div>

      {/* Terminal */}
      <div className="border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 sm:px-5">
        <p className="mb-1 text-muted-foreground">Terminal</p>
        {scenario.terminalLines.map((line, i) => (
          <p
            key={`${scenario.id}-${i}`}
            className={cn(
              "[overflow-wrap:anywhere] sm:whitespace-pre-wrap",
              line.startsWith("$")
                ? "text-foreground"
                : line.startsWith("!") || line.includes("WARNING")
                  ? "text-amber"
                  : /freed|reclaimed/i.test(line)
                    ? "text-green"
                    : "text-muted-foreground",
            )}
          >
            {line || "\u00A0"}
          </p>
        ))}
      </div>
    </div>
  );
}
