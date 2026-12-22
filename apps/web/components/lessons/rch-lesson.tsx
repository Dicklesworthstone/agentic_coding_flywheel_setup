"use client";

import {
  Activity,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Loader2,
  Server,
  Shield,
  WifiOff,
  Zap,
} from "lucide-react";
import { Fragment, type ReactNode, useCallback, useState } from "react";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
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

export function RchLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Offload Rust builds to remote workers for faster compilation in multi-agent workflows.
      </GoalBanner>

      {/* Section 1: What Is RCH */}
      <Section title="What Is RCH?">
        <Paragraph>
          <Highlight>RCH (Remote Compilation Helper)</Highlight> transparently intercepts build
          commands (cargo, go, gcc/clang, make/cmake/ninja, bun/tsc, nix) and routes them to
          powerful remote build servers. Your local machine stays responsive while heavy
          compilations run elsewhere.
        </Paragraph>
        <Paragraph>
          When running multiple AI agents that all trigger builds, your local CPU becomes a
          bottleneck. RCH solves this by syncing source to remote workers, building there, and
          streaming artifacts back.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Server className="h-5 w-5" />}
            title="Remote Workers"
            description="Build on powerful remote servers"
          />
          <FeatureCard
            icon={<Zap className="h-5 w-5" />}
            title="Transparent"
            description="Claude Code hook plus a cargo shim for other agents"
          />
          <FeatureCard
            icon={<Activity className="h-5 w-5" />}
            title="Fast Sync"
            description="rsync + zstd compression"
          />
          <FeatureCard
            icon={<Shield className="h-5 w-5" />}
            title="Worker Pool"
            description="Priority-based scheduling"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Section 2: How It Works */}
      <Section title="How It Works">
        <Paragraph>
          RCH intercepts build commands via a Claude Code hook (or its cargo shim) and offloads
          them to remote workers.
        </Paragraph>

        <InteractiveFleetDashboard />

        <CodeBlock
          code={`# Local: You run cargo build
cargo build --release
         ↓
# RCH Hook intercepts the command
         ↓
# Source synced to worker via rsync
         ↓
# Remote: Build runs on powerful server
         ↓
# Artifacts synced back to local machine`}
          filename="Build Flow"
        />

        <TipBox variant="tip">
          The hook is transparent. You run normal cargo commands and RCH handles the rest.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Quick Start */}
      <Section title="Quick Start">
        <Paragraph>Get started with these essential commands.</Paragraph>

        <CommandList
          commands={[
            { command: "rch hook install", description: "Install the Claude Code hook" },
            { command: "rch daemon start", description: "Start the local daemon" },
            {
              command: "rch workers init",
              description: "Add a remote worker (interactive wizard)",
            },
            { command: "rch status", description: "Check system status" },
          ]}
        />

        <TipBox variant="warning">
          Make sure SSH keys are set up for passwordless access to workers before adding them.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Worker Management */}
      <Section title="Worker Management">
        <Paragraph>RCH supports multiple remote workers with priority-based scheduling.</Paragraph>

        <CommandList
          commands={[
            {
              command: "rch workers init",
              description: "Add a new worker (wizard: host, SSH, cores, toolchain)",
            },
            {
              command: "rch workers discover --add",
              description: "Add hosts found in your SSH config and aliases",
            },
            { command: "rch workers list", description: "List configured workers" },
            { command: "rch workers probe --all", description: "Verify all workers are reachable" },
          ]}
        />

        <CodeBlock
          code={`# Workers are stored in ~/.config/rch/workers.toml
[[workers]]
id = "build-server-1"
host = "192.168.1.100"
user = "ubuntu"
identity_file = "~/.ssh/id_ed25519"
total_slots = 48
priority = 100
tags = ["fast", "baremetal"]

[[workers]]
id = "build-server-2"
host = "192.168.1.101"
user = "ubuntu"
identity_file = "~/.ssh/id_ed25519"
total_slots = 16
priority = 80
tags = ["secondary"]`}
          filename="~/.config/rch/workers.toml"
        />
      </Section>

      <Divider />

      {/* Section 5: Diagnostics */}
      <Section title="Diagnostics">
        <Paragraph>RCH includes diagnostics to troubleshoot issues.</Paragraph>

        <CommandList
          commands={[
            { command: "rch doctor", description: "Run full diagnostic check" },
            { command: "rch doctor --fix", description: "Auto-fix common issues" },
            { command: "rch daemon status", description: "Check if daemon is running" },
            { command: "rch config show", description: "View current configuration" },
          ]}
        />

        <TipBox variant="tip">
          Run <InlineCode>rch doctor</InlineCode> if builds aren&apos;t being offloaded. It checks
          prerequisites, configuration, and worker connectivity.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 6: Configuration */}
      <Section title="Configuration">
        <Paragraph>
          RCH configuration lives in <InlineCode>~/.config/rch/</InlineCode>.
        </Paragraph>

        <CodeBlock
          code={`# View current config
rch config show

# Change a setting (key and value are separate arguments)
rch config set general.log_level debug

# Update RCH binaries locally and on all workers
rch update --fleet`}
          filename="Configuration Commands"
        />

        <TipBox variant="info">
          Keep workers in sync with <InlineCode>rch update --fleet</InlineCode>, which updates the
          local RCH binary and every configured worker.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 7: Integration */}
      <Section title="Tool Integration">
        <Paragraph>RCH works with the other flywheel tools.</Paragraph>

        <DefinitionRows
          rows={[
            {
              term: "RCH + NTM",
              detail:
                "Agents spawned by NTM automatically use RCH for their builds. Multiple agents can compile in parallel without overwhelming local CPU.",
            },
            {
              term: "RCH + RU",
              detail: (
                <>
                  RU syncs repos that RCH then builds remotely. Use{" "}
                  <InlineCode>ru sync</InlineCode> to update sources, then build with
                  RCH-accelerated cargo.
                </>
              ),
            },
            {
              term: "RCH + Beads",
              detail:
                "Track build-related tasks via beads. Create issues for build failures or optimization opportunities.",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* Section 8: Best Practices */}
      <Section title="Best Practices">
        <Paragraph>Get the most out of RCH with these recommendations.</Paragraph>

        <DefinitionRows
          rows={[
            { term: "SSH Keys", detail: "Set up passwordless SSH access" },
            { term: "Fast Workers", detail: "Use servers with many CPU cores" },
            {
              term: "Keep Synced",
              detail: (
                <>
                  Update workers with <InlineCode>rch update --fleet</InlineCode>
                </>
              ),
            },
            {
              term: "Monitor Status",
              detail: (
                <>
                  Check <InlineCode>rch status</InlineCode> regularly
                </>
              ),
            },
          ]}
        />
      </Section>
    </div>
  );
}

function DefinitionRows({ rows }: { rows: { term: string; detail: ReactNode }[] }) {
  return (
    <dl className="divide-y divide-border border-y border-border">
      {rows.map((row) => (
        <div
          key={row.term}
          className="grid gap-x-6 gap-y-1 py-3.5 sm:grid-cols-[9rem_minmax(0,1fr)]"
        >
          <dt className="font-semibold text-foreground">{row.term}</dt>
          <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{row.detail}</dd>
        </div>
      ))}
    </dl>
  );
}

// =============================================================================
// INTERACTIVE COMPILATION FLEET DASHBOARD: DATA
// =============================================================================

type WorkerHealth = "online" | "building" | "done" | "offline" | "syncing";

interface WorkerNode {
  id: number;
  name: string;
  host: string;
  cpuCores: number;
  cpuPct: number;
  ramPct: number;
  buildProgress: number;
  health: WorkerHealth;
  job: string;
  latencyMs: number;
}

interface BuildJob {
  id: string;
  crate: string;
  assignedTo: number | null;
  status: "queued" | "building" | "done";
}

interface FleetScenario {
  id: string;
  label: string;
  description: string;
  /** What moves between the local machine, the dispatcher and the workers. */
  flow: { label: string; direction: "out" | "back" } | null;
  workers: WorkerNode[];
  buildQueue: BuildJob[];
  terminalLines: string[];
  localTimeSec: number;
  remoteTimeSec: number;
  artifactsMb: number;
}

function makeWorker(id: number, name: string, host: string, cpuCores: number): WorkerNode {
  return {
    id,
    name,
    host,
    cpuCores,
    cpuPct: 0,
    ramPct: 0,
    buildProgress: 0,
    health: "online",
    job: "",
    latencyMs: 12 + id * 3,
  };
}

const BASE_WORKERS: WorkerNode[] = [
  makeWorker(0, "vps-alpha-01", "10.0.1.10", 48),
  makeWorker(1, "vps-alpha-02", "10.0.1.11", 48),
  makeWorker(2, "vps-bravo-01", "10.0.2.10", 32),
  makeWorker(3, "vps-bravo-02", "10.0.2.11", 32),
  makeWorker(4, "vps-charlie-01", "10.0.3.10", 16),
  makeWorker(5, "vps-charlie-02", "10.0.3.11", 16),
  makeWorker(6, "vps-delta-01", "10.0.4.10", 64),
  makeWorker(7, "vps-delta-02", "10.0.4.11", 64),
];

const SCENARIOS: FleetScenario[] = [
  {
    id: "idle",
    label: "Idle Fleet",
    description:
      "All 8 worker nodes online and idle. Fleet is healthy and ready to accept build jobs.",
    flow: null,
    workers: BASE_WORKERS.map((w) => ({
      ...w,
      health: "online" as const,
      cpuPct: 2 + w.id,
      ramPct: 8 + w.id * 2,
    })),
    buildQueue: [],
    terminalLines: [
      "$ rch status",
      "RCH Remote Compilation Helper v3.2.0",
      "",
      "Fleet: 8/8 workers online",
      "Queue: 0 jobs pending",
      "Daemon: running (pid 4821)",
      "",
      "All systems nominal.",
    ],
    localTimeSec: 0,
    remoteTimeSec: 0,
    artifactsMb: 0,
  },
  {
    id: "dispatched",
    label: "Build Dispatched",
    description:
      "cargo build --release intercepted. Source tree syncing to workers via rsync + zstd.",
    flow: { label: "source", direction: "out" },
    workers: BASE_WORKERS.map((w) => ({
      ...w,
      health: "syncing" as const,
      cpuPct: 15 + w.id * 2,
      ramPct: 12 + w.id * 3,
      job: "syncing...",
    })),
    buildQueue: [
      { id: "J-001", crate: "my-service", assignedTo: null, status: "queued" },
      { id: "J-002", crate: "my-lib-core", assignedTo: null, status: "queued" },
      { id: "J-003", crate: "my-lib-utils", assignedTo: null, status: "queued" },
      { id: "J-004", crate: "my-lib-db", assignedTo: null, status: "queued" },
      { id: "J-005", crate: "my-lib-api", assignedTo: null, status: "queued" },
      { id: "J-006", crate: "my-lib-auth", assignedTo: null, status: "queued" },
    ],
    terminalLines: [
      "$ cargo build --release",
      "[rch] Hook intercepted: cargo build --release",
      "[rch] Syncing workspace (142 MB) to 8 workers...",
      "[rch] rsync --zstd -a src/ -> vps-alpha-01",
      "[rch] rsync --zstd -a src/ -> vps-alpha-02",
      "[rch] rsync --zstd -a src/ -> vps-bravo-01",
      "[rch] ... (6 more workers)",
      "[rch] Sync complete in 3.2s",
    ],
    localTimeSec: 0,
    remoteTimeSec: 0,
    artifactsMb: 0,
  },
  {
    id: "compiling",
    label: "Parallel Compilation",
    description:
      "All workers compiling crates in parallel. CPU utilization near max across the fleet.",
    flow: { label: "jobs", direction: "out" },
    workers: BASE_WORKERS.map((w) => ({
      ...w,
      health: "building" as const,
      cpuPct: 78 + (w.id % 4) * 5,
      ramPct: 55 + (w.id % 3) * 10,
      buildProgress: 30 + w.id * 8,
      job: [
        "my-service",
        "my-lib-core",
        "my-lib-utils",
        "my-lib-db",
        "my-lib-api",
        "my-lib-auth",
        "my-service",
        "my-lib-core",
      ][w.id],
    })),
    buildQueue: [
      { id: "J-001", crate: "my-service", assignedTo: 0, status: "building" },
      { id: "J-002", crate: "my-lib-core", assignedTo: 1, status: "building" },
      { id: "J-003", crate: "my-lib-utils", assignedTo: 2, status: "building" },
      { id: "J-004", crate: "my-lib-db", assignedTo: 3, status: "building" },
      { id: "J-005", crate: "my-lib-api", assignedTo: 4, status: "building" },
      { id: "J-006", crate: "my-lib-auth", assignedTo: 5, status: "building" },
    ],
    terminalLines: [
      "[rch] Dispatching 6 crates across 8 workers",
      "[vps-alpha-01] Compiling my-service v0.9.3",
      "[vps-alpha-02] Compiling my-lib-core v1.2.0",
      "[vps-bravo-01] Compiling my-lib-utils v0.4.1",
      "[vps-bravo-02] Compiling my-lib-db v2.0.0",
      "[vps-charlie-01] Compiling my-lib-api v1.1.0",
      "[vps-charlie-02] Compiling my-lib-auth v0.8.2",
      "[rch] Fleet CPU avg: 87% | 304/320 cores active",
    ],
    localTimeSec: 240,
    remoteTimeSec: 45,
    artifactsMb: 0,
  },
  {
    id: "failure",
    label: "Worker Failure",
    description:
      "vps-bravo-02 went offline mid-build. RCH automatically reroutes job J-004 to vps-delta-01.",
    flow: { label: "jobs", direction: "out" },
    workers: BASE_WORKERS.map((w) => {
      if (w.id === 3)
        return {
          ...w,
          health: "offline" as const,
          cpuPct: 0,
          ramPct: 0,
          buildProgress: 42,
          job: "FAILED",
        };
      if (w.id === 6)
        return {
          ...w,
          health: "building" as const,
          cpuPct: 91,
          ramPct: 68,
          buildProgress: 15,
          job: "my-lib-db (rerouted)",
        };
      if (w.id < 3)
        return {
          ...w,
          health: "building" as const,
          cpuPct: 82 + w.id * 3,
          ramPct: 60 + w.id * 5,
          buildProgress: 60 + w.id * 8,
          job: ["my-service", "my-lib-core", "my-lib-utils"][w.id],
        };
      return {
        ...w,
        health: "building" as const,
        cpuPct: 75 + w.id * 2,
        ramPct: 50 + w.id * 4,
        buildProgress: 55 + w.id * 5,
        job: ["", "", "", "", "my-lib-api", "my-lib-auth", "", ""][w.id],
      };
    }),
    buildQueue: [
      { id: "J-001", crate: "my-service", assignedTo: 0, status: "building" },
      { id: "J-002", crate: "my-lib-core", assignedTo: 1, status: "building" },
      { id: "J-003", crate: "my-lib-utils", assignedTo: 2, status: "building" },
      { id: "J-004", crate: "my-lib-db", assignedTo: 6, status: "building" },
      { id: "J-005", crate: "my-lib-api", assignedTo: 4, status: "building" },
      { id: "J-006", crate: "my-lib-auth", assignedTo: 5, status: "building" },
    ],
    terminalLines: [
      "[rch] WARNING: vps-bravo-02 connection lost",
      "[rch] Job J-004 (my-lib-db) failed on vps-bravo-02",
      "[rch] Failover: rerouting J-004 -> vps-delta-01",
      "[vps-delta-01] Compiling my-lib-db v2.0.0 (retry)",
      "[rch] Fleet: 7/8 workers active",
      "[rch] Estimated completion: +8s due to failover",
      "[rch] Other jobs unaffected, continuing...",
    ],
    localTimeSec: 240,
    remoteTimeSec: 53,
    artifactsMb: 0,
  },
  {
    id: "complete",
    label: "Build Complete",
    description:
      "All crates compiled successfully. Artifacts syncing back to local machine via zstd-compressed transfer.",
    flow: { label: "artifacts", direction: "back" },
    workers: BASE_WORKERS.map((w) => {
      if (w.id === 3)
        return {
          ...w,
          health: "offline" as const,
          cpuPct: 0,
          ramPct: 0,
          buildProgress: 0,
          job: "offline",
        };
      return {
        ...w,
        health: "done" as const,
        cpuPct: 5 + w.id,
        ramPct: 10 + w.id * 2,
        buildProgress: 100,
        job: "done",
      };
    }),
    buildQueue: [
      { id: "J-001", crate: "my-service", assignedTo: 0, status: "done" },
      { id: "J-002", crate: "my-lib-core", assignedTo: 1, status: "done" },
      { id: "J-003", crate: "my-lib-utils", assignedTo: 2, status: "done" },
      { id: "J-004", crate: "my-lib-db", assignedTo: 6, status: "done" },
      { id: "J-005", crate: "my-lib-api", assignedTo: 4, status: "done" },
      { id: "J-006", crate: "my-lib-auth", assignedTo: 5, status: "done" },
    ],
    terminalLines: [
      "[rch] All 6 crates compiled successfully",
      "[rch] Syncing artifacts (87 MB) back to local...",
      "[rch] zstd compress: 87 MB -> 24 MB",
      "[rch] Transfer: 24 MB in 1.8s (13.3 MB/s)",
      "[rch] Artifacts placed in target/release/",
      "",
      "Finished `release` profile in 48.3s",
      "  (vs ~240s local estimate: 5.0x speedup)",
    ],
    localTimeSec: 240,
    remoteTimeSec: 48,
    artifactsMb: 87,
  },
  {
    id: "healthcheck",
    label: "Fleet Health",
    description:
      "Running rch doctor across the fleet. All nodes checked for SSH, disk, toolchain, and daemon status.",
    flow: { label: "checks", direction: "out" },
    workers: BASE_WORKERS.map((w) => {
      if (w.id === 3)
        return {
          ...w,
          health: "offline" as const,
          cpuPct: 0,
          ramPct: 0,
          buildProgress: 0,
          job: "unreachable",
          latencyMs: 9999,
        };
      return {
        ...w,
        health: "online" as const,
        cpuPct: 3 + w.id,
        ramPct: 6 + w.id * 2,
        buildProgress: 0,
        job: "healthy",
      };
    }),
    buildQueue: [],
    terminalLines: [
      "$ rch doctor",
      "RCH Doctor - Fleet Health Check",
      "",
      "  vps-alpha-01   OK  ssh OK  rustc 1.77  48 cores  ping 12ms",
      "  vps-alpha-02   OK  ssh OK  rustc 1.77  48 cores  ping 15ms",
      "  vps-bravo-01   OK  ssh OK  rustc 1.77  32 cores  ping 18ms",
      "  vps-bravo-02   FAIL  ssh timeout after 5s",
      "  vps-charlie-01 OK  ssh OK  rustc 1.77  16 cores  ping 24ms",
      "  vps-charlie-02 OK  ssh OK  rustc 1.77  16 cores  ping 27ms",
      "  vps-delta-01   OK  ssh OK  rustc 1.77  64 cores  ping 30ms",
      "  vps-delta-02   OK  ssh OK  rustc 1.77  64 cores  ping 33ms",
      "",
      "Fleet: 7/8 healthy | 1 unreachable",
      "Recommendation: remove or repair vps-bravo-02",
    ],
    localTimeSec: 0,
    remoteTimeSec: 0,
    artifactsMb: 0,
  },
];

// =============================================================================
// INTERACTIVE COMPILATION FLEET DASHBOARD
// =============================================================================

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

const PANEL_TITLE = "text-sm font-semibold text-foreground";

const HEALTH_TEXT: Record<WorkerHealth, string> = {
  online: "text-green",
  building: "text-amber",
  done: "text-green",
  offline: "text-destructive",
  syncing: "text-amber",
};

function HealthIcon({ health }: { health: WorkerHealth }) {
  if (health === "offline") return <WifiOff className="size-3.5 shrink-0" aria-hidden="true" />;
  if (health === "building" || health === "syncing") {
    return (
      <Loader2
        className="size-3.5 shrink-0 animate-spin motion-reduce:animate-none"
        aria-hidden="true"
      />
    );
  }
  return <CheckCircle2 className="size-3.5 shrink-0" aria-hidden="true" />;
}

function Meter({ value, fill }: { value: number; fill: string }) {
  return (
    <span
      className="mt-1.5 block h-1 overflow-hidden rounded-full bg-muted max-sm:hidden"
      aria-hidden="true"
    >
      <span
        className={cn(
          "block h-full transition-[width] duration-500 motion-reduce:transition-none",
          fill,
        )}
        style={{ width: `${value}%` }}
      />
    </span>
  );
}

function InteractiveFleetDashboard() {
  const [scenarioIdx, setScenarioIdx] = useState(0);
  const scenario = SCENARIOS[scenarioIdx];

  const handleStepBack = useCallback(() => {
    setScenarioIdx((prev) => (prev > 0 ? prev - 1 : SCENARIOS.length - 1));
  }, []);

  const handleStepForward = useCallback(() => {
    setScenarioIdx((prev) => (prev < SCENARIOS.length - 1 ? prev + 1 : 0));
  }, []);

  // Fleet summary stats
  const { workers } = scenario;
  const online = workers.filter((w) => w.health !== "offline");
  const stats = [
    { label: "Fleet", value: `${online.length}/8` },
    { label: "Cores", value: online.reduce((sum, w) => sum + w.cpuCores, 0) },
    {
      label: "Active",
      value: workers.filter((w) => w.health === "building" || w.health === "syncing").length,
    },
    {
      label: "Avg CPU",
      value: `${Math.round(workers.reduce((sum, w) => sum + w.cpuPct, 0) / workers.length)}%`,
    },
  ];

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">
          Compilation Fleet Dashboard
        </h3>
        <p className="mt-0.5 text-sm text-muted-foreground">
          Step through scenarios to see how RCH manages remote compilation across a worker fleet
        </p>
      </div>

      {/* Scenarios */}
      <div className="grid grid-cols-2 border-b border-border px-2 py-1 sm:grid-cols-3 sm:px-3">
        {SCENARIOS.map((s, i) => (
          <button
            key={s.id}
            type="button"
            onClick={() => setScenarioIdx(i)}
            aria-pressed={scenarioIdx === i}
            className={cn(
              "min-h-11 rounded-sm px-2 text-left text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              scenarioIdx === i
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
        <p className="min-w-0 text-[0.9375rem] leading-relaxed text-muted-foreground max-sm:min-h-[6rem]">
          {scenario.description}
        </p>
        <div className="grid shrink-0 grid-cols-2 gap-2">
          <button
            type="button"
            onClick={handleStepBack}
            aria-label="Previous scenario"
            className={CONTROL_BUTTON}
          >
            <ChevronLeft className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={handleStepForward}
            aria-label="Next scenario"
            className={cn(
              CONTROL_BUTTON,
              "border-primary bg-primary text-primary-foreground hover:bg-primary/90",
            )}
          >
            <ChevronRight className="size-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      {/* Route: local machine, dispatcher, workers */}
      <div className="border-t border-border px-4 py-4 sm:px-5">
        <h4 className="sr-only">Network Topology</h4>
        <div className="flex items-center text-sm font-semibold leading-tight text-foreground">
          {["Local Machine", "RCH Dispatcher", "8 workers"].map((stop, i) => (
            <Fragment key={stop}>
              {i > 0 && <FlowArrow flow={scenario.flow} showLabel={i === 2} />}
              <span className="max-sm:w-min">{stop}</span>
            </Fragment>
          ))}
        </div>
      </div>

      {/* Fleet summary */}
      <dl className="flex flex-wrap gap-x-8 gap-y-1 border-t border-border px-4 py-3 text-sm sm:px-5">
        {stats.map((stat) => (
          <div key={stat.label} className="flex gap-2">
            <dt className="text-muted-foreground">{stat.label}</dt>
            <dd className="font-mono text-foreground">{stat.value}</dd>
          </div>
        ))}
      </dl>

      {/* Workers */}
      <table className="w-full border-t border-border text-left font-mono text-xs text-muted-foreground">
        <thead>
          <tr className="border-b border-border *:py-2 *:font-normal *:max-sm:px-1.5 *:sm:px-3">
            <th className="max-sm:pl-4! sm:pl-5!">Worker</th>
            <th className="text-right max-sm:hidden">Cores</th>
            <th className="max-sm:text-right">CPU</th>
            <th className="max-sm:text-right">RAM</th>
            <th className="max-sm:pr-4! max-sm:text-right">Build</th>
            <th className="max-sm:hidden sm:pr-5!">Status</th>
          </tr>
        </thead>
        <tbody>
          {workers.map((worker) => {
            const isOffline = worker.health === "offline";
            const status = (
              <span
                className={cn(
                  "flex items-center gap-1.5 sm:whitespace-nowrap",
                  HEALTH_TEXT[worker.health],
                )}
              >
                <HealthIcon health={worker.health} />
                {worker.job || worker.health}
              </span>
            );
            return (
              <tr
                key={worker.id}
                className="border-b border-border/50 align-top *:py-2.5 *:max-sm:px-1.5 *:sm:px-3"
              >
                <td className="max-sm:pl-4! sm:pl-5!">
                  <span className="mr-2">W-{worker.id + 1}</span>
                  <span className="text-foreground">{worker.name.replace("vps-", "")}</span>
                  <span className="mt-1 block whitespace-nowrap max-sm:hidden">
                    {worker.host}{" "}
                    <span className={cn("ml-1", isOffline && "text-destructive")}>
                      {isOffline ? "timeout" : `${worker.latencyMs}ms`}
                    </span>
                  </span>
                  <span className="mt-1 block sm:hidden">{status}</span>
                </td>
                <td className="text-right max-sm:hidden">{worker.cpuCores}</td>
                <td className="max-sm:text-right sm:w-[13%]">
                  <span className={worker.cpuPct > 80 ? "text-amber" : undefined}>
                    {worker.cpuPct}%
                  </span>
                  <Meter
                    value={worker.cpuPct}
                    fill={worker.cpuPct > 80 ? "bg-amber" : "bg-muted-foreground"}
                  />
                </td>
                <td className="max-sm:text-right sm:w-[13%]">
                  {worker.ramPct}%
                  <Meter value={worker.ramPct} fill="bg-muted-foreground" />
                </td>
                <td className="max-sm:pr-4! max-sm:text-right sm:w-[13%]">
                  {worker.buildProgress > 0 ? (
                    <>
                      <span className={isOffline ? "text-destructive" : "text-foreground"}>
                        {worker.buildProgress}%
                      </span>
                      <Meter
                        value={worker.buildProgress}
                        fill={
                          isOffline
                            ? "bg-destructive"
                            : worker.health === "done"
                              ? "bg-green"
                              : "bg-primary"
                        }
                      />
                    </>
                  ) : (
                    "-"
                  )}
                </td>
                <td className="max-sm:hidden sm:w-[27%] sm:pr-5!">{status}</td>
              </tr>
            );
          })}
        </tbody>
      </table>

      {/* Build queue */}
      <div className="px-4 py-4 sm:min-h-[8.5rem] sm:px-5">
        <h4 className={PANEL_TITLE}>
          Build Queue
          {scenario.buildQueue.length > 0 && (
            <span className="ml-2 font-normal text-muted-foreground">
              {scenario.buildQueue.length} jobs
            </span>
          )}
        </h4>
        {scenario.buildQueue.length === 0 ? (
          <p className="mt-2 text-sm text-muted-foreground">No jobs in queue</p>
        ) : (
          <ul className="mt-2 grid gap-x-10 gap-y-1.5 font-mono text-xs text-muted-foreground sm:grid-flow-col sm:grid-cols-2 sm:grid-rows-3">
            {scenario.buildQueue.map((job) => (
              <li key={job.id} className="flex gap-3">
                <span>{job.id}</span>
                <span className="min-w-0 flex-1 truncate text-foreground">{job.crate}</span>
                {job.assignedTo !== null && <span>W-{job.assignedTo + 1}</span>}
                <span
                  className={cn(
                    "w-[8ch] text-right",
                    job.status === "building" && "text-amber",
                    job.status === "done" && "text-green",
                  )}
                >
                  {job.status}
                </span>
              </li>
            ))}
          </ul>
        )}
      </div>

      {/* Terminal */}
      <div className="border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 sm:min-h-[13rem] sm:px-5">
        <p className="mb-1 text-muted-foreground">rch terminal</p>
        {scenario.terminalLines.map((line, i) => (
          <p
            key={`${i}-${line}`}
            className={cn(
              "[overflow-wrap:anywhere] sm:whitespace-pre-wrap",
              line.startsWith("$")
                ? "text-foreground"
                : line.includes("WARNING") || line.includes("FAIL")
                  ? "text-destructive"
                  : line.includes("success") || line.includes("Finished")
                    ? "text-green"
                    : "text-muted-foreground",
            )}
          >
            {line || "\u00A0"}
          </p>
        ))}
      </div>

      {scenario.localTimeSec > 0 && (
        <BuildTimeComparison
          localSec={scenario.localTimeSec}
          remoteSec={scenario.remoteTimeSec}
        />
      )}

      {scenario.artifactsMb > 0 && (
        <div className="border-t border-border px-4 py-4 sm:px-5">
          <h4 className={PANEL_TITLE}>
            Artifact Sync
            <span className="ml-2 font-normal text-muted-foreground">
              {scenario.artifactsMb} MB
            </span>
          </h4>
          <p className="mt-1 flex flex-wrap gap-x-5 font-mono text-xs leading-5 text-muted-foreground">
            <span>
              zstd: {scenario.artifactsMb} MB -&gt; {Math.round(scenario.artifactsMb * 0.28)} MB
            </span>
            <span>1.8s transfer</span>
            <span>13.3 MB/s</span>
          </p>
        </div>
      )}
    </div>
  );
}

/** A line between two stops, labelled with what is moving and which way. */
function FlowArrow({ flow, showLabel }: { flow: FleetScenario["flow"]; showLabel: boolean }) {
  const tone = flow ? "text-primary" : "text-border";
  return (
    <span className={cn("relative mx-2 flex min-w-8 flex-1 items-center sm:mx-4", tone)}>
      {flow?.direction === "back" && (
        <ChevronLeft className="-mr-2.5 size-4 shrink-0" aria-hidden="true" />
      )}
      <span className="h-px flex-1 bg-current" aria-hidden="true" />
      {flow?.direction === "out" && (
        <ChevronRight className="-ml-2.5 size-4 shrink-0" aria-hidden="true" />
      )}
      {flow && showLabel && (
        <span className="absolute inset-x-0 bottom-full text-center text-xs font-normal">
          {flow.label}
        </span>
      )}
    </span>
  );
}

function BuildTimeComparison({ localSec, remoteSec }: { localSec: number; remoteSec: number }) {
  const rows = [
    {
      label: "Local",
      time: `${Math.floor(localSec / 60)}m ${localSec % 60}s`,
      width: 100,
      fill: "bg-muted-foreground",
    },
    {
      label: "RCH",
      time: `${remoteSec}s`,
      width: (remoteSec / localSec) * 100,
      fill: "bg-green",
    },
  ];

  return (
    <div className="border-t border-border px-4 py-4 sm:px-5">
      <h4 className={cn(PANEL_TITLE, "flex justify-between gap-3")}>
        Build Time Comparison
        <span className="text-green">{(localSec / remoteSec).toFixed(1)}x faster</span>
      </h4>
      <dl className="mt-3 space-y-2 font-mono text-xs">
        {rows.map((row) => (
          <div
            key={row.label}
            className="grid grid-cols-[3rem_minmax(0,1fr)_3.5rem] items-center gap-2"
          >
            <dt className="text-muted-foreground">{row.label}</dt>
            <dd className="col-start-3 text-right text-foreground">{row.time}</dd>
            <dd className="col-start-2 row-start-1" aria-hidden="true">
              <span
                className={cn("block h-2 rounded-[2px]", row.fill)}
                style={{ width: `${row.width}%` }}
              />
            </dd>
          </div>
        ))}
      </dl>
      <p className="mt-2.5 text-sm text-muted-foreground">
        8 workers, 320 total CPU cores vs 8-core local machine
      </p>
    </div>
  );
}
