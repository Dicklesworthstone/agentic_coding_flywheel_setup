"use client";

import {
  Activity,
  AlertTriangle,
  ArrowDown,
  ArrowUp,
  Cpu,
  Gauge,
  Settings,
  ShieldCheck,
} from "lucide-react";
import { type ReactNode, useEffect, useMemo, useRef, useState } from "react";
import { useInView, useReducedMotion } from "@/components/motion";
import { cn } from "@/lib/utils";
import {
  BulletList,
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

export function SrpsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Keep your workstation responsive under heavy AI agent load.</GoalBanner>

      <Section title="What Is SRPS?">
        <Paragraph>
          <Highlight>SRPS (System Resource Protection Script)</Highlight> installs ananicy-cpp with
          1700+ rules to automatically deprioritize background processes, plus sysmoni TUI for
          real-time monitoring. When AI agents run heavy builds, SRPS keeps your terminal
          responsive.
        </Paragraph>
        <Paragraph>
          Think of it as automatic resource management: compilers, bundlers, and test runners get
          deprioritized so your interactive sessions stay snappy.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Cpu className="h-5 w-5" />}
            title="1700+ Rules"
            description="Pre-configured for compilers, bundlers, browsers, IDEs"
          />
          <FeatureCard
            icon={<Activity className="h-5 w-5" />}
            title="sysmoni TUI"
            description="Real-time CPU/memory/IO monitoring with per-process nice values"
          />
          <FeatureCard
            icon={<Gauge className="h-5 w-5" />}
            title="Sysctl Tweaks"
            description="Kernel optimizations for responsiveness under memory pressure"
          />
          <FeatureCard
            icon={<Settings className="h-5 w-5" />}
            title="Zero Config"
            description="Install it once, with no tuning needed"
          />
        </FeatureGrid>

        <InteractiveResourceMonitor />
      </Section>

      <Divider />

      <Section title="Installation">
        <Paragraph>
          SRPS installs the ananicy-cpp daemon and sysmoni monitoring tool in one command.
        </Paragraph>

        <CodeBlock
          code={`# Install SRPS with all components
$ curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/system_resource_protection_script/main/install.sh | bash -s -- --install

# Verify daemon is running
$ systemctl status ananicy-cpp
> Active: active (running)`}
          language="bash"
        />

        <TipBox variant="info">
          Installation requires sudo for systemd service setup and sysctl changes. The script will
          prompt for confirmation before making system changes.
        </TipBox>
      </Section>

      <Divider />

      <Section title="Real-Time Monitoring with sysmoni">
        <Paragraph>
          The <Highlight>sysmoni</Highlight> TUI shows real-time CPU and memory usage per process,
          along with each process&apos;s nice value, so you can see what SRPS has throttled.
        </Paragraph>

        <CodeBlock
          code={`# Launch the monitoring TUI
$ sysmoni

# See per-process CPU/memory/IO/FD with nice values (throttled highlighted)
# q to quit, arrows to navigate, s to cycle sort, / to filter, f to freeze`}
          language="bash"
        />

        <BulletList
          items={[
            "Per-process CPU and memory usage",
            "Nice value per process, throttled processes highlighted",
            "Disk read/write rates and open file descriptors",
            "Real-time updates (configurable interval)",
          ]}
        />
      </Section>

      <Divider />

      <Section title="Essential Commands">
        <CommandList
          commands={[
            {
              command: "sysmoni",
              description: "Launch real-time process monitoring TUI",
            },
            {
              command: "systemctl status ananicy-cpp",
              description: "Check daemon status",
            },
            {
              command: "ls /etc/ananicy.d/",
              description: "List active rule directories",
            },
            {
              command: "journalctl -u ananicy-cpp",
              description: "View daemon logs",
            },
            {
              command: "srps-reload-rules",
              description: "Reload rules after adding custom ones",
            },
          ]}
        />
      </Section>

      <Divider />

      <Section title="What Gets Managed">
        <Paragraph>
          SRPS automatically deprioritizes resource-intensive processes while keeping interactive
          sessions responsive:
        </Paragraph>

        <BulletList
          items={[
            <>
              <Highlight>Compilers:</Highlight> rustc, gcc, clang, tsc, swc
            </>,
            <>
              <Highlight>Bundlers:</Highlight> webpack, esbuild, vite, rollup
            </>,
            <>
              <Highlight>Test runners:</Highlight> cargo test, jest, pytest
            </>,
            <>
              <Highlight>Browsers:</Highlight> Chrome, Firefox, Electron apps
            </>,
            <>
              <Highlight>IDEs:</Highlight> VS Code, JetBrains, language servers
            </>,
          ]}
        />

        <TipBox variant="tip">
          Your terminal emulator, tmux sessions, and input handling stay at normal priority. Heavy
          builds run in the background without freezing your interactive work.
        </TipBox>
      </Section>

      <Divider />

      <Section title="Adding Custom Rules">
        <Paragraph>You can add rules for any process that SRPS does not know about.</Paragraph>

        <CodeBlock
          code={`# Example: add rule for a custom heavy process
$ echo '{"name": "my-heavy-process", "nice": 19, "sched": "idle", "ioclass": "idle"}' | \\
    sudo tee /etc/ananicy.d/10-local/my-heavy-process.rules

# Reload rules (handles a stale ananicy mutex)
$ srps-reload-rules`}
          language="bash"
        />

        <TipBox variant="warning">
          Be careful with nice values below 0 (higher priority). Only root can set negative nice
          values, and overusing them can make your system less responsive, not more.
        </TipBox>
      </Section>

      <Divider />

      <Section title="Synergies with Other Tools">
        <BulletList
          items={[
            <>
              <Highlight>ntm:</Highlight> Keeps tmux sessions responsive when agents spawn heavy
              builds
            </>,
            <>
              <Highlight>slb:</Highlight> Prevents multiple agents from starving each other for
              CPU/memory
            </>,
            <>
              <Highlight>dcg:</Highlight> Combined safety: DCG prevents destructive commands, SRPS
              prevents resource exhaustion
            </>,
          ]}
        />

        <TipBox variant="info">
          When running multi-agent sessions with SLB, SRPS is especially valuable. Each agent may
          spawn compilers, test runners, and other heavy processes. SRPS ensures they do not
          overwhelm your system.
        </TipBox>
      </Section>

      <Divider />

      <Section title="Troubleshooting">
        <Paragraph>If SRPS is not working as expected, check these common issues:</Paragraph>

        <CodeBlock
          code={`# Check if daemon is running
$ systemctl status ananicy-cpp

# View recent logs
$ journalctl -u ananicy-cpp -n 50

# Show the rules that actually apply
$ sudo ananicy-cpp dump rules

# Uninstall if needed
$ curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/system_resource_protection_script/main/install.sh | bash -s -- --uninstall`}
          language="bash"
        />

        <TipBox variant="info">
          If you need to temporarily disable SRPS, use{" "}
          <InlineCode>sudo systemctl stop ananicy-cpp</InlineCode>. Re-enable with{" "}
          <InlineCode>sudo systemctl start ananicy-cpp</InlineCode>.
        </TipBox>
      </Section>
    </div>
  );
}

export default SrpsLesson;

// ---------------------------------------------------------------------------
// Interactive Resource Monitor: data
// ---------------------------------------------------------------------------

interface ScenarioConfig {
  id: string;
  label: string;
  description: string;
  cpuProfile: number[];
  memProfile: number[];
  swapPressure: number;
  diskReadProfile: number[];
  diskWriteProfile: number[];
  netUpload: number;
  netDownload: number;
  oomRisk: boolean;
  governorKicks: boolean;
}

const SCENARIOS: ScenarioConfig[] = [
  {
    id: "normal",
    label: "Normal Operation",
    description: "Agents idle or doing light work",
    cpuProfile: [8, 5, 12, 3, 6, 2, 9, 4],
    memProfile: [22, 18, 15, 10],
    swapPressure: 2,
    diskReadProfile: [5, 12, 3, 8],
    diskWriteProfile: [2, 6, 1, 4],
    netUpload: 8,
    netDownload: 15,
    oomRisk: false,
    governorKicks: false,
  },
  {
    id: "cargo-build",
    label: "cargo build",
    description: "Agent-1 compiles a large Rust project",
    cpuProfile: [95, 92, 88, 94, 90, 87, 93, 91],
    memProfile: [55, 18, 15, 10],
    swapPressure: 5,
    diskReadProfile: [65, 12, 3, 8],
    diskWriteProfile: [45, 6, 1, 4],
    netUpload: 12,
    netDownload: 35,
    oomRisk: false,
    governorKicks: true,
  },
  {
    id: "memory-pressure",
    label: "Memory Pressure",
    description: "Multiple agents allocating large buffers",
    cpuProfile: [35, 28, 40, 32, 22, 18, 25, 20],
    memProfile: [72, 58, 45, 38],
    swapPressure: 65,
    diskReadProfile: [20, 15, 10, 12],
    diskWriteProfile: [55, 40, 30, 25],
    netUpload: 5,
    netDownload: 10,
    oomRisk: true,
    governorKicks: true,
  },
  {
    id: "disk-filling",
    label: "Disk Filling",
    description: "Agent writing large build artifacts",
    cpuProfile: [25, 20, 15, 18, 12, 10, 14, 8],
    memProfile: [30, 22, 18, 15],
    swapPressure: 8,
    diskReadProfile: [15, 10, 8, 12],
    diskWriteProfile: [92, 78, 65, 55],
    netUpload: 3,
    netDownload: 8,
    oomRisk: false,
    governorKicks: true,
  },
  {
    id: "network-saturation",
    label: "Network Saturation",
    description: "Agents pulling deps and pushing artifacts",
    cpuProfile: [18, 15, 22, 12, 20, 10, 16, 8],
    memProfile: [25, 20, 18, 12],
    swapPressure: 4,
    diskReadProfile: [30, 25, 20, 15],
    diskWriteProfile: [35, 28, 22, 18],
    netUpload: 85,
    netDownload: 92,
    oomRisk: false,
    governorKicks: true,
  },
  {
    id: "governor-intervention",
    label: "Governor Saves Day",
    description: "All agents spike, governor throttles them",
    cpuProfile: [88, 85, 92, 78, 82, 75, 90, 80],
    memProfile: [68, 55, 48, 42],
    swapPressure: 45,
    diskReadProfile: [55, 40, 35, 30],
    diskWriteProfile: [65, 50, 42, 38],
    netUpload: 55,
    netDownload: 70,
    oomRisk: true,
    governorKicks: true,
  },
];

const PROCESSES = [
  { pid: 14823, name: "rustc", agent: "agent-1", rule: "compile.rules" },
  { pid: 14901, name: "webpack", agent: "agent-2", rule: "bundle.rules" },
  { pid: 15042, name: "jest", agent: "agent-3", rule: "test.rules" },
  { pid: 15108, name: "tsc", agent: "agent-4", rule: "check.rules" },
];

const THROTTLE_ACTIONS = [
  { process: "rustc", action: "nice +19, sched idle", savings: "~60% CPU" },
  { process: "webpack", action: "nice +15, ioclass idle", savings: "~45% CPU" },
  { process: "jest", action: "nice +19, sched batch", savings: "~50% CPU" },
  { process: "tsc", action: "nice +10, ioclass idle", savings: "~40% CPU" },
];

const TERMINAL_LINES = [
  "$ sysmoni",
  "  Monitoring 47 processes with ananicy-cpp rules",
  "$ systemctl status ananicy-cpp",
  "  Active: active (running) since Mon 2026-03-09 14:32:01 UTC",
  "$ grep rustc /etc/ananicy.d/zz-srps/*.rules",
  '  {"name": "rustc", "nice": 19, "sched": "idle", "ioclass": "idle"}',
  "$ check-throttled",
  "  Currently Throttled (nice>0): rustc, cargo, node, tsc",
];

// ---------------------------------------------------------------------------
// Simulation
// ---------------------------------------------------------------------------

interface Metrics {
  cores: number[];
  mem: number[]; // per process; 200 is a full machine
  swap: number;
  reads: number[];
  writes: number[];
  up: number;
  down: number;
  history: { up: number; down: number }[];
}

const TICK_MS = 200;

const INITIAL_METRICS: Metrics = {
  cores: [12, 10, 8, 6, 9, 5, 7, 4],
  mem: [22, 18, 15, 10],
  swap: 2,
  reads: [5, 12, 3, 8],
  writes: [2, 6, 1, 4],
  up: 8,
  down: 15,
  history: Array.from({ length: 30 }, () => ({ up: 8, down: 15 })),
};

function clamp(v: number, min: number, max: number) {
  return Math.max(min, Math.min(max, v));
}

/**
 * Where every reading is heading at time `now`. SRPS holds each one to a
 * fraction of what the scenario asks for and calms the jitter.
 */
function targets(scenario: ScenarioConfig, srpsActive: boolean, now: number, jitter: number) {
  const wave = (period: number, size: number) =>
    Math.sin(now / period) * size * jitter * (srpsActive ? 0.3 : 1);
  const share = (value: number, throttled: number) => value * (srpsActive ? throttled : 1);

  return {
    cores: scenario.cpuProfile.map((v, i) =>
      clamp(share(v, 0.3) + wave(400 + i * 97, 7), 2, srpsActive ? 35 : 99),
    ),
    mem: scenario.memProfile.map((v, i) =>
      clamp(share(v, 0.45) + wave(500 + i * 131, 3), 3, srpsActive ? 35 : 80),
    ),
    swap: clamp(share(scenario.swapPressure, 0.2) + wave(800, 3), 0, srpsActive ? 15 : 90),
    reads: scenario.diskReadProfile.map((v, i) =>
      clamp(share(v, 0.3) + wave(350 + i * 113, 8), 1, srpsActive ? 30 : 98),
    ),
    writes: scenario.diskWriteProfile.map((v, i) =>
      clamp(share(v, 0.25) + wave(420 + i * 89, 6), 1, srpsActive ? 25 : 98),
    ),
    up: clamp(share(scenario.netUpload, 0.35) + wave(600, 5), 1, srpsActive ? 30 : 98),
    down: clamp(share(scenario.netDownload, 0.3) + wave(550, 6), 1, srpsActive ? 35 : 98),
  };
}

function advance(prev: Metrics, next: ReturnType<typeof targets>): Metrics {
  const ease = (from: number, to: number) => from + (to - from) * 0.45;
  const up = ease(prev.up, next.up);
  const down = ease(prev.down, next.down);
  return {
    cores: prev.cores.map((v, i) => ease(v, next.cores[i])),
    mem: prev.mem.map((v, i) => ease(v, next.mem[i])),
    swap: ease(prev.swap, next.swap),
    reads: prev.reads.map((v, i) => ease(v, next.reads[i])),
    writes: prev.writes.map((v, i) => ease(v, next.writes[i])),
    up,
    down,
    history: [...prev.history.slice(-29), { up, down }],
  };
}

/** Live readings while on screen; the settled values when motion is reduced. */
function useMetrics(scenario: ScenarioConfig, srpsActive: boolean, inView: boolean): Metrics {
  const reducedMotion = useReducedMotion();
  const [live, setLive] = useState(INITIAL_METRICS);

  useEffect(() => {
    if (!inView || reducedMotion) return;
    const id = setInterval(() => {
      setLive((prev) => advance(prev, targets(scenario, srpsActive, Date.now(), 1)));
    }, TICK_MS);
    return () => clearInterval(id);
  }, [inView, reducedMotion, scenario, srpsActive]);

  const settled = useMemo(() => {
    const at = targets(scenario, srpsActive, 0, 0);
    return { ...at, history: Array.from({ length: 30 }, () => ({ up: at.up, down: at.down })) };
  }, [scenario, srpsActive]);

  return reducedMotion ? settled : live;
}

// ---------------------------------------------------------------------------
// Interactive Resource Monitor
// ---------------------------------------------------------------------------

const PANEL_TITLE = "text-sm font-semibold text-foreground";

function InteractiveResourceMonitor() {
  const [srpsActive, setSrpsActive] = useState(false);
  const [scenarioIdx, setScenarioIdx] = useState(0);
  const [sortColumn, setSortColumn] = useState<"cpu" | "mem">("cpu");
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });

  const scenario = SCENARIOS[scenarioIdx];
  const metrics = useMetrics(scenario, srpsActive, inView);

  const totalCpu = metrics.cores.reduce((a, b) => a + b, 0) / metrics.cores.length;
  const totalMem = metrics.mem.reduce((a, b) => a + b, 0);
  const totalRead = metrics.reads.reduce((a, b) => a + b, 0) / metrics.reads.length;
  const totalWrite = metrics.writes.reduce((a, b) => a + b, 0) / metrics.writes.length;

  const systemOverloaded = !srpsActive && totalCpu > 80;
  const oomWarning = !srpsActive && scenario.oomRisk && totalMem > 150;

  const status = systemOverloaded
    ? {
        text: `System Unresponsive: CPU Exhausted (${scenario.label})`,
        tone: "text-destructive",
        Icon: AlertTriangle,
      }
    : oomWarning
      ? {
          text: "OOM Risk: Memory Pressure Critical",
          tone: "text-destructive",
          Icon: AlertTriangle,
        }
      : srpsActive
        ? {
            text: "System Responsive: SRPS Governor Active",
            tone: "text-green",
            Icon: ShieldCheck,
          }
        : { text: "No Protection: Resources Climbing", tone: "text-amber", Icon: Activity };

  const processes = PROCESSES.map((process, i) => ({
    ...process,
    cpu: metrics.cores[i * 2] + metrics.cores[i * 2 + 1],
    mem: metrics.mem[i],
  })).sort((a, b) => b[sortColumn] - a[sortColumn]);

  return (
    <div ref={rootRef} className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">
          System Resource Monitoring Center
        </h3>
        <p className="mt-0.5 text-sm text-muted-foreground">
          Select a scenario and toggle SRPS to see real-time resource protection in action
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

      {/* Status + switch */}
      <div className="flex items-center justify-between gap-4 px-4 py-4 sm:px-5">
        <div className="min-w-0 max-sm:min-h-[4.25rem]">
          <p className="text-[0.9375rem] text-muted-foreground">{scenario.description}</p>
          <p className={cn("mt-1 flex items-start gap-2 text-sm font-semibold", status.tone)}>
            <status.Icon className="mt-0.5 size-4 shrink-0" aria-hidden="true" />
            {status.text}
          </p>
        </div>
        <button
          type="button"
          role="switch"
          aria-checked={srpsActive}
          onClick={() => setSrpsActive((v) => !v)}
          className={cn(
            "inline-flex min-h-11 shrink-0 items-center gap-3 rounded-md border px-3 text-sm font-semibold text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4",
            srpsActive ? "border-primary" : "border-border",
          )}
        >
          SRPS
          <span
            className={cn(
              "flex h-5 w-9 items-center rounded-full p-0.5 transition-colors",
              srpsActive ? "bg-primary" : "bg-muted-foreground/40",
            )}
            aria-hidden="true"
          >
            <span
              className={cn(
                "size-4 rounded-full bg-background transition-transform",
                srpsActive && "translate-x-4",
              )}
            />
          </span>
        </button>
      </div>

      {/* Readings */}
      <div className="grid gap-px border-y border-border bg-border md:grid-cols-2">
        <CpuPanel cores={metrics.cores} total={totalCpu} srpsActive={srpsActive} />
        <MemoryPanel
          mem={metrics.mem}
          swap={metrics.swap}
          oomWarning={oomWarning}
          srpsActive={srpsActive}
        />
        <DiskPanel
          reads={metrics.reads}
          writes={metrics.writes}
          totalRead={totalRead}
          totalWrite={totalWrite}
        />
        <NetworkPanel up={metrics.up} down={metrics.down} history={metrics.history} />
      </div>

      {/* Process table */}
      <div className="px-4 py-3 sm:px-5">
        <div className="flex items-center justify-between gap-3">
          <h4 className={PANEL_TITLE}>Process Table</h4>
          <div className="flex items-center text-sm text-muted-foreground">
            Sort by:
            {(["cpu", "mem"] as const).map((column) => (
              <button
                key={column}
                type="button"
                onClick={() => setSortColumn(column)}
                aria-pressed={sortColumn === column}
                className={cn(
                  "min-h-11 min-w-11 rounded-sm px-2 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
                  sortColumn === column ? "font-semibold text-primary" : "hover:text-foreground",
                )}
              >
                {column.toUpperCase()}
              </button>
            ))}
          </div>
        </div>
        <table className="w-full text-left font-mono text-xs">
          <thead className="text-muted-foreground">
            <tr className="border-b border-border *:py-2 *:font-normal">
              <th className="max-sm:hidden">PID</th>
              <th>Process</th>
              <th className="max-sm:hidden">Agent</th>
              <th className="text-right">CPU%</th>
              <th className="text-right">MEM%</th>
              <th className="text-right">Nice</th>
              <th className="text-right max-sm:hidden">Rule</th>
            </tr>
          </thead>
          <tbody>
            {processes.map((process) => {
              const rule = srpsActive ? process.rule : "none";
              return (
                <tr
                  key={process.pid}
                  className="border-b border-border/50 align-top text-muted-foreground *:py-2"
                >
                  <td className="max-sm:hidden">{process.pid}</td>
                  <td>
                    <span className="text-foreground">{process.name}</span>
                    <span className="block sm:hidden">
                      {process.agent}, {srpsActive ? process.rule : "no rule"}
                    </span>
                  </td>
                  <td className="max-sm:hidden">{process.agent}</td>
                  <td className={cn("text-right", loadText(process.cpu / 2))}>
                    {Math.round(process.cpu)}%
                  </td>
                  <td className={cn("text-right", loadText(process.mem * 1.4))}>
                    {Math.round(process.mem)}%
                  </td>
                  <td className={cn("text-right", srpsActive && "text-green")}>
                    {srpsActive ? 19 : 0}
                  </td>
                  <td className={cn("text-right max-sm:hidden", srpsActive && "text-green")}>
                    {rule}
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
        <p className="mt-2.5 flex flex-wrap justify-between gap-x-6 gap-y-0.5 text-sm text-muted-foreground">
          <span>4 agent processes tracked by ananicy-cpp</span>
          {srpsActive && (
            <span className="text-green">All throttled to nice +19, idle sched</span>
          )}
        </p>
      </div>

      {/* Governor */}
      {srpsActive && scenario.governorKicks && (
        <div className="border-t border-border px-4 py-4 sm:px-5">
          <h4 className={PANEL_TITLE}>SRPS Governor Throttling</h4>
          <p className="mt-0.5 text-sm text-muted-foreground">
            Scenario: {scenario.label}, CPU reduced from {Math.round(totalCpu * 2.8)}% to{" "}
            {Math.round(totalCpu)}%
          </p>
          <ul className="mt-2 divide-y divide-border/50 text-sm">
            {THROTTLE_ACTIONS.map((action) => (
              <li
                key={action.process}
                className="grid grid-cols-[4.5rem_minmax(0,1fr)_auto] items-baseline gap-x-3 py-1.5"
              >
                <span className="font-mono text-xs text-foreground">{action.process}</span>
                <span className="text-muted-foreground">{action.action}</span>
                <span className="font-mono text-xs text-green">{action.savings}</span>
              </li>
            ))}
          </ul>
          <p className="mt-2 flex flex-wrap gap-x-5 gap-y-0.5 text-sm text-muted-foreground">
            <span>Governor: active</span>
            <span>Rules matched: 4</span>
            <span className="text-green">System responsiveness: optimal</span>
          </p>
        </div>
      )}

      {/* Terminal */}
      <div className="border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 sm:px-5">
        <p className="mb-1 text-muted-foreground">srps-terminal</p>
        {TERMINAL_LINES.map((line) => (
          <p
            key={line}
            className={cn(
              "whitespace-pre-wrap [overflow-wrap:anywhere]",
              line.startsWith("$") ? "text-foreground" : "text-muted-foreground",
            )}
          >
            {line}
          </p>
        ))}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Readings
// ---------------------------------------------------------------------------

function loadText(value: number): string {
  if (value > 80) return "text-destructive";
  if (value > 50) return "text-amber";
  return "text-foreground";
}

function loadFill(value: number): string {
  if (value > 80) return "bg-destructive";
  if (value > 50) return "bg-amber";
  return "bg-primary";
}

const BAR_MOTION =
  "transition-[width,height,background-color] duration-200 ease-linear motion-reduce:transition-none";

function Bar({ value, className }: { value: number; className?: string }) {
  return (
    <span className="block h-1.5 overflow-hidden rounded-full bg-muted" aria-hidden="true">
      <span
        className={cn("block h-full", BAR_MOTION, className ?? loadFill(value))}
        style={{ width: `${clamp(value, 0, 100)}%` }}
      />
    </span>
  );
}

function Panel({
  title,
  aside,
  children,
}: {
  title: string;
  aside: ReactNode;
  children: ReactNode;
}) {
  return (
    <section className="min-w-0 bg-card px-4 py-4 sm:px-5">
      <div className="mb-3 flex items-baseline justify-between gap-3">
        <h4 className={PANEL_TITLE}>{title}</h4>
        <span className="flex gap-3 font-mono text-xs text-muted-foreground">{aside}</span>
      </div>
      {children}
    </section>
  );
}

function CpuPanel({
  cores,
  total,
  srpsActive,
}: {
  cores: number[];
  total: number;
  srpsActive: boolean;
}) {
  const throttled = srpsActive ? cores.filter((load) => load < 35).length : 0;
  return (
    <Panel
      title="CPU Cores"
      aside={throttled > 0 && <span className="text-green">{throttled} cores throttled</span>}
    >
      <ul className="grid grid-cols-8 gap-1.5 text-center font-mono text-xs">
        {cores.map((load, i) => (
          <li key={i}>
            <span className="flex h-20 items-end overflow-hidden rounded-sm bg-muted">
              <span
                className={cn("w-full", BAR_MOTION, loadFill(load))}
                style={{ height: `${clamp(load, 0, 100)}%` }}
              />
            </span>
            <span className={cn("mt-1 block", loadText(load))}>{Math.round(load)}</span>
            <span className="block text-muted-foreground">C{i}</span>
          </li>
        ))}
      </ul>
      <p className="mb-1.5 mt-3 flex justify-between text-sm text-muted-foreground">
        Total System CPU
        <span className={cn("font-mono", loadText(total))}>{Math.round(total)}%</span>
      </p>
      <Bar value={total} />
    </Panel>
  );
}

function MemoryPanel({
  mem,
  swap,
  oomWarning,
  srpsActive,
}: {
  mem: number[];
  swap: number;
  oomWarning: boolean;
  srpsActive: boolean;
}) {
  const used = clamp(mem.reduce((a, b) => a + b, 0) / 2, 0, 100);
  return (
    <Panel
      title="Memory"
      aside={
        <>
          {oomWarning && <span className="font-bold text-destructive">OOM risk</span>}
          <span className={oomWarning ? "text-destructive" : "text-foreground"}>
            {Math.round(used)}% used
          </span>
        </>
      }
    >
      <ul className="space-y-2 font-mono text-xs">
        {PROCESSES.map((process, i) => (
          <li
            key={process.pid}
            className="grid grid-cols-[4rem_minmax(0,1fr)_2.25rem] items-center gap-2"
          >
            <span className="text-secondary-foreground">{process.name}</span>
            <Bar value={mem[i]} />
            <span className="text-right text-muted-foreground">{Math.round(mem[i])}%</span>
          </li>
        ))}
      </ul>
      <p className="mb-1.5 mt-4 flex justify-between text-sm text-muted-foreground">
        Swap Usage
        <span className={cn("font-mono", loadText(swap))}>{Math.round(swap)}%</span>
      </p>
      <Bar value={swap} />
      <p className="mt-1.5 min-h-5 text-sm text-green">
        {srpsActive && "Swap pressure managed by sysctl tweaks"}
      </p>
    </Panel>
  );
}

function DiskPanel({
  reads,
  writes,
  totalRead,
  totalWrite,
}: {
  reads: number[];
  writes: number[];
  totalRead: number;
  totalWrite: number;
}) {
  return (
    <Panel
      title="Disk I/O"
      aside={
        <>
          <span>R {Math.round(totalRead)} MB/s</span>
          <span>W {Math.round(totalWrite)} MB/s</span>
        </>
      }
    >
      <table className="w-full table-fixed font-mono text-xs">
        <thead className="text-left text-muted-foreground">
          <tr className="*:pb-1.5 *:font-normal">
            <th className="w-16">
              <span className="sr-only">Process</span>
            </th>
            <th className="pr-4">Read</th>
            <th>Write</th>
          </tr>
        </thead>
        <tbody>
          {PROCESSES.map((process, i) => (
            <tr key={process.pid} className="*:py-1">
              <td className="text-secondary-foreground">{process.name}</td>
              {[reads[i], writes[i]].map((value, column) => (
                <td key={column} className={column === 0 ? "pr-4" : undefined}>
                  <span className="grid grid-cols-[minmax(0,1fr)_1.25rem] items-center gap-2">
                    <Bar value={value} />
                    <span className="text-right text-muted-foreground">{Math.round(value)}</span>
                  </span>
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </Panel>
  );
}

function NetworkPanel({
  up,
  down,
  history,
}: {
  up: number;
  down: number;
  history: { up: number; down: number }[];
}) {
  const width = 280;
  const height = 64;
  const line = (key: "up" | "down") =>
    history
      .map((entry, i) => {
        const x = (i / (history.length - 1)) * width;
        const y = height - 2 - (entry[key] / 100) * (height - 4);
        return `${i === 0 ? "M" : "L"} ${x.toFixed(1)} ${y.toFixed(1)}`;
      })
      .join(" ");

  return (
    <Panel title="Network" aside={null}>
      <svg
        viewBox={`0 0 ${width} ${height}`}
        className="block h-20 w-full border-b border-border"
        preserveAspectRatio="none"
        aria-hidden="true"
      >
        {[0.25, 0.5, 0.75].map((pct) => (
          <line
            key={pct}
            x1="0"
            y1={height * pct}
            x2={width}
            y2={height * pct}
            className="stroke-border"
            vectorEffect="non-scaling-stroke"
          />
        ))}
        <path
          d={line("down")}
          className="fill-none stroke-primary"
          strokeWidth="2"
          vectorEffect="non-scaling-stroke"
        />
        <path
          d={line("up")}
          className="fill-none stroke-secondary-foreground"
          strokeWidth="1.5"
          vectorEffect="non-scaling-stroke"
        />
      </svg>
      <dl className="mt-3 flex flex-wrap gap-x-6 gap-y-1 text-sm">
        <div className="flex items-center gap-1.5">
          <ArrowUp className="size-3.5 text-secondary-foreground" aria-hidden="true" />
          <dt className="text-muted-foreground">Upload</dt>
          <dd className="font-mono text-xs text-foreground">{Math.round(up)} Mbps</dd>
        </div>
        <div className="flex items-center gap-1.5">
          <ArrowDown className="size-3.5 text-primary" aria-hidden="true" />
          <dt className="text-muted-foreground">Download</dt>
          <dd className="font-mono text-xs text-foreground">{Math.round(down)} Mbps</dd>
        </div>
      </dl>
    </Panel>
  );
}
