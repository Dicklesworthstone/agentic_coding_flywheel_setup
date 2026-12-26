"use client";

import {
  Activity,
  AlertTriangle,
  ArrowDown,
  ArrowUp,
  ChevronRight,
  Cpu,
  Gauge,
  HardDrive,
  Monitor,
  Play,
  Settings,
  Shield,
  ShieldAlert,
  ShieldCheck,
  Terminal,
  Wifi,
  Zap,
} from "lucide-react";
import {
  type CSSProperties,
  memo,
  type ReactNode,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import { useIsPresent } from "framer-motion";
import { AnimatePresence, motion, useInView, useReducedMotion } from "@/components/motion";
import { Glide } from "@/components/motion/glide";
import {
  BulletList,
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

export function SrpsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Keep your workstation responsive under heavy AI agent load.</GoalBanner>

      <Section title="What Is SRPS?" icon={<Shield className="h-5 w-5" />} delay={0.1}>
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

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Cpu className="h-5 w-5" />}
              title="1700+ Rules"
              description="Pre-configured for compilers, bundlers, browsers, IDEs"
              gradient="from-yellow-500/20 to-orange-500/20"
            />
            <FeatureCard
              icon={<Activity className="h-5 w-5" />}
              title="sysmoni TUI"
              description="Real-time CPU/memory/IO monitoring with per-process nice values"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Gauge className="h-5 w-5" />}
              title="Sysctl Tweaks"
              description="Kernel optimizations for responsiveness under memory pressure"
              gradient="from-primary/20 to-violet-500/20"
            />
            <FeatureCard
              icon={<Settings className="h-5 w-5" />}
              title="Zero Config"
              description="Install once, benefits forever - no tuning needed"
              gradient="from-sky-500/20 to-blue-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <div className="mt-8">
        <InteractiveResourceMonitor />
      </div>

      <Divider />

      <Section title="Installation" icon={<Terminal className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          SRPS installs the ananicy-cpp daemon and sysmoni monitoring tool in one command.
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Install SRPS with all components
$ curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/system_resource_protection_script/main/install.sh | bash -s -- --install

# Verify daemon is running
$ systemctl status ananicy-cpp
> Active: active (running)`}
            language="bash"
          />
        </div>

        <TipBox variant="info">
          Installation requires sudo for systemd service setup and sysctl changes. The script will
          prompt for confirmation before making system changes.
        </TipBox>
      </Section>

      <Divider />

      <Section
        title="Real-Time Monitoring with sysmoni"
        icon={<Monitor className="h-5 w-5" />}
        delay={0.2}
      >
        <Paragraph>
          The <Highlight>sysmoni</Highlight> TUI shows real-time CPU and memory usage per process,
          along with each process&apos;s nice value, so you can see what SRPS has throttled.
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Launch the monitoring TUI
$ sysmoni

# See per-process CPU/memory/IO/FD with nice values (throttled highlighted)
# q to quit, arrows to navigate, s to cycle sort, / to filter, f to freeze`}
            language="bash"
          />
        </div>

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

      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.25}>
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

      <Section title="What Gets Managed" icon={<Gauge className="h-5 w-5" />} delay={0.3}>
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

      <Section title="Adding Custom Rules" icon={<Settings className="h-5 w-5" />} delay={0.35}>
        <Paragraph>You can add rules for any process that SRPS does not know about.</Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Example: add rule for a custom heavy process
$ echo '{"name": "my-heavy-process", "nice": 19, "sched": "idle", "ioclass": "idle"}' | \\
    sudo tee /etc/ananicy.d/10-local/my-heavy-process.rules

# Reload rules (handles a stale ananicy mutex)
$ srps-reload-rules`}
            language="bash"
          />
        </div>

        <TipBox variant="warning">
          Be careful with nice values below 0 (higher priority). Only root can set negative nice
          values, and overusing them can make your system less responsive, not more.
        </TipBox>
      </Section>

      <Divider />

      <Section title="Synergies with Other Tools" icon={<Zap className="h-5 w-5" />} delay={0.4}>
        <motion.div
          initial={{ opacity: 0, y: 10 }}
          animate={{ opacity: 1, y: 0 }}
          className="rounded-2xl border border-white/[0.08] bg-white/[0.02] p-6"
        >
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
                <Highlight>dcg:</Highlight> Combined safety - DCG prevents destructive commands,
                SRPS prevents resource exhaustion
              </>,
            ]}
          />
        </motion.div>

        <TipBox variant="info">
          When running multi-agent sessions with SLB, SRPS is especially valuable. Each agent may
          spawn compilers, test runners, and other heavy processes. SRPS ensures they do not
          overwhelm your system.
        </TipBox>
      </Section>

      <Divider />

      <Section title="Troubleshooting" icon={<Terminal className="h-5 w-5" />} delay={0.45}>
        <Paragraph>If SRPS is not working as expected, check these common issues:</Paragraph>

        <div className="mt-6 space-y-4">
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
        </div>

        <TipBox variant="info">
          If you need to temporarily disable SRPS, use{" "}
          <Highlight>sudo systemctl stop ananicy-cpp</Highlight>. Re-enable with{" "}
          <Highlight>sudo systemctl start ananicy-cpp</Highlight>.
        </TipBox>
      </Section>
    </div>
  );
}

export default SrpsLesson;

// ---------------------------------------------------------------------------
// Interactive Resource Monitor -- System Resource Monitoring Center
// ---------------------------------------------------------------------------

interface ScenarioConfig {
  id: string;
  label: string;
  description: string;
  icon: React.ReactNode;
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
    icon: <Activity className="h-4 w-4" />,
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
    icon: <Cpu className="h-4 w-4" />,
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
    icon: <Monitor className="h-4 w-4" />,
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
    icon: <HardDrive className="h-4 w-4" />,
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
    icon: <Wifi className="h-4 w-4" />,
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
    icon: <Shield className="h-4 w-4" />,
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

const AGENT_COLORS = [
  "text-orange-400",
  "text-sky-400",
  "text-violet-400",
  "text-amber-400",
] as const;

const AGENT_BG_COLORS = ["bg-orange-400", "bg-sky-400", "bg-violet-400", "bg-amber-400"] as const;

const TERMINAL_LINES = [
  { cmd: "$ sysmoni", delay: 0 },
  { cmd: "  Monitoring 47 processes with ananicy-cpp rules", delay: 1.2 },
  { cmd: "$ systemctl status ananicy-cpp", delay: 2.8 },
  { cmd: "  Active: active (running) since Mon 2026-03-09 14:32:01 UTC", delay: 3.6 },
  { cmd: "$ grep rustc /etc/ananicy.d/zz-srps/*.rules", delay: 5.0 },
  { cmd: '  {"name": "rustc", "nice": 19, "sched": "idle", "ioclass": "idle"}', delay: 5.8 },
  { cmd: "$ check-throttled", delay: 7.2 },
  { cmd: "  Currently Throttled (nice>0): rustc, cargo, node, tsc", delay: 8.0 },
];

function clamp(v: number, min: number, max: number) {
  return Math.max(min, Math.min(max, v));
}

/** What the machine is doing: eight cores, four agents. */
interface Load {
  cores: number[];
  mem: number[];
  swap: number;
  reads: number[];
  writes: number[];
  up: number;
  down: number;
  history: Array<{ up: number; down: number }>;
}

type Read = (load: Load) => number;

const START: Load = {
  cores: [12, 10, 8, 6, 9, 5, 7, 4],
  mem: [22, 18, 15, 10],
  swap: 2,
  reads: [5, 12, 3, 8],
  writes: [2, 6, 1, 4],
  up: 8,
  down: 15,
  history: Array.from({ length: 30 }, () => ({ up: 8, down: 15 })),
};

const AGENTS = [
  { pid: 14823, name: "rustc", agent: "agent-1", rule: "compile.rules" },
  { pid: 14901, name: "webpack", agent: "agent-2", rule: "bundle.rules" },
  { pid: 15042, name: "jest", agent: "agent-3", rule: "test.rules" },
  { pid: 15108, name: "tsc", agent: "agent-4", rule: "check.rules" },
];

const sum = (values: number[]) => values.reduce((a, b) => a + b, 0);
const each = (length: number, read: (load: Load, i: number) => number) =>
  Array.from({ length }, (_, i): Read => (load) => read(load, i));

const CORES = each(8, (load, i) => load.cores[i]);
const MEM = each(4, (load, i) => load.mem[i]);
const READS = each(4, (load, i) => load.reads[i]);
const WRITES = each(4, (load, i) => load.writes[i]);
/** The two cores each agent runs on. */
const AGENT_CPU = each(4, (load, i) => load.cores[i * 2] + load.cores[i * 2 + 1]);
const totalCpu: Read = (load) => sum(load.cores) / 8;
const totalMem: Read = (load) => sum(load.mem);
/** Assuming a 200% scale for 4 agents. */
const memPercent: Read = (load) => clamp(totalMem(load) / 2, 0, 100);
const swap: Read = (load) => load.swap;
const netUp: Read = (load) => load.up;
const netDown: Read = (load) => load.down;

function nextLoad(
  load: Load,
  scenario: ScenarioConfig,
  srpsActive: boolean,
  seeds: number[],
  dt: number,
): Load {
  const now = Date.now();

  return {
    cores: load.cores.map((val, i) => {
      const target = scenario.cpuProfile[i];
      const seed = seeds[i];
      const noise = Math.sin(now / (400 + seed)) * 5 + Math.cos(now / (600 + seed * 0.7)) * 3;

      if (srpsActive) {
        const throttled = target * 0.3 + noise * 0.3;
        return clamp(val + (throttled - val) * dt * 3, 2, 35);
      }
      const full = target + noise * 1.5;
      return clamp(val + (full - val) * dt * 2.5, 5, 99);
    }),

    mem: load.mem.map((val, i) => {
      const target = scenario.memProfile[i];
      const seed = seeds[i + 8];
      const noise = Math.cos(now / (500 + seed)) * 3 + Math.sin(now / (700 + seed * 0.5)) * 2;

      if (srpsActive) {
        const throttled = target * 0.45 + noise * 0.2;
        return clamp(val + (throttled - val) * dt * 2.5, 3, 35);
      }
      const full = target + noise;
      return clamp(val + (full - val) * dt * 1.8, 5, 80);
    }),

    swap: srpsActive
      ? clamp(
          load.swap +
            (scenario.swapPressure * 0.2 + Math.sin(now / 800) * 3 * 0.2 - load.swap) * dt * 2,
          0,
          15,
        )
      : clamp(
          load.swap + (scenario.swapPressure + Math.sin(now / 800) * 3 - load.swap) * dt * 1.5,
          0,
          90,
        ),

    reads: load.reads.map((val, i) => {
      const target = scenario.diskReadProfile[i];
      const noise = Math.sin(now / (350 + seeds[i + 4])) * 8;
      if (srpsActive) {
        const throttled = target * 0.3 + noise * 0.3;
        return clamp(val + (throttled - val) * dt * 3, 1, 30);
      }
      return clamp(val + (target + noise - val) * dt * 2, 2, 98);
    }),

    writes: load.writes.map((val, i) => {
      const target = scenario.diskWriteProfile[i];
      const noise = Math.cos(now / (420 + seeds[i + 12])) * 6;
      if (srpsActive) {
        const throttled = target * 0.25 + noise * 0.2;
        return clamp(val + (throttled - val) * dt * 3, 1, 25);
      }
      return clamp(val + (target + noise - val) * dt * 2, 1, 98);
    }),

    up: srpsActive
      ? clamp(
          load.up +
            (scenario.netUpload * 0.35 + Math.sin(now / 600) * 5 * 0.3 - load.up) * dt * 2.5,
          1,
          30,
        )
      : clamp(
          load.up + (scenario.netUpload + Math.sin(now / 600) * 5 - load.up) * dt * 2,
          1,
          98,
        ),

    down: srpsActive
      ? clamp(
          load.down +
            (scenario.netDownload * 0.3 + Math.cos(now / 550) * 6 * 0.3 - load.down) * dt * 2.5,
          1,
          35,
        )
      : clamp(
          load.down + (scenario.netDownload + Math.cos(now / 550) * 6 - load.down) * dt * 2,
          1,
          98,
        ),

    history: [
      ...load.history.slice(-29),
      {
        up: clamp(
          srpsActive
            ? scenario.netUpload * 0.35 + Math.sin(now / 600) * 3
            : scenario.netUpload + Math.sin(now / 600) * 5,
          1,
          98,
        ),
        down: clamp(
          srpsActive
            ? scenario.netDownload * 0.3 + Math.cos(now / 550) * 4
            : scenario.netDownload + Math.cos(now / 550) * 6,
          1,
          98,
        ),
      },
    ],
  };
}

/**
 * The load changes on every frame, so it lives outside React. Figures, bars and curves are written to their elements; a
 * colour, a label or the order of the rows renders the small part that shows it, and only when it changes.
 */
function createMonitor() {
  const seeds = Array.from({ length: 16 }, () => Math.random() * 1000);
  const listeners = new Set<() => void>();
  const glides = new Map<Glide, Read>();
  let load = START;

  return {
    load: () => load,
    subscribe(listener: () => void) {
      listeners.add(listener);
      return () => void listeners.delete(listener);
    },
    /** Lets a bar follow a number of the load. */
    follow(glide: Glide, read: Read) {
      glides.set(glide, read);
      glide.aim(read(load), performance.now());
      return () => void glides.delete(glide);
    },
    /** Moves the bars; false once they've all arrived. */
    move(now: number) {
      let moving = false;
      for (const glide of glides.keys()) moving = glide.move(now) || moving;
      return moving;
    },
    step(scenario: ScenarioConfig, srpsActive: boolean, dt: number, now: number) {
      load = nextLoad(load, scenario, srpsActive, seeds, dt);
      for (const [glide, read] of glides) glide.aim(read(load), now);
      for (const listener of listeners) listener();
    },
  };
}

type Monitor = ReturnType<typeof createMonitor>;

/** Something read off the load; renders again only when it's a different value. */
function useLoad<T extends string | number | boolean>(
  monitor: Monitor,
  read: (load: Load) => T,
): T {
  return useSyncExternalStore(
    monitor.subscribe,
    () => read(monitor.load()),
    () => read(START),
  );
}

/**
 * Keeps the last bit of text in an element at what `text` makes of the load. A figure or two changes in nearly every frame,
 * and a render of its own would cost far more than the figure does. Render `text(START)` there.
 */
function useReading<T extends Element>(
  monitor: Monitor,
  text: (load: Load) => string,
  live = true,
) {
  const ref = useRef<T>(null);
  // After every render, for the `text` of that render; there are few.
  useLayoutEffect(() => {
    const words = ref.current?.lastChild;
    if (!words || !live) return;
    let shown = words.nodeValue;
    const write = () => {
      const now = text(monitor.load());
      if (now !== shown) words.nodeValue = shown = now;
    };
    write();
    return monitor.subscribe(write);
  });
  return ref;
}

const rounded = (value: number, unit = "%") => `${Math.round(value)}${unit}`;

/** A figure read off the load. */
function Reading({
  monitor,
  text,
  className,
  children,
}: {
  monitor: Monitor;
  text: (load: Load) => string;
  className?: string;
  children?: ReactNode;
}) {
  const ref = useReading<HTMLSpanElement>(monitor, text);
  return (
    <span ref={ref} className={className}>
      {children}
      {text(START)}
    </span>
  );
}

function InteractiveResourceMonitor() {
  const [srpsActive, setSrpsActive] = useState(false);
  const [scenarioIdx, setScenarioIdx] = useState(0);
  const scenario = SCENARIOS[scenarioIdx];
  const [monitor] = useState(createMonitor);

  // Terminal output
  const [terminalVisibleLines, setTerminalVisibleLines] = useState(0);
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });

  // Process table
  const [sortColumn, setSortColumn] = useState<"cpu" | "mem">("cpu");

  const systemOverloaded = useLoad(monitor, (load) => !srpsActive && totalCpu(load) > 80);
  const oomWarning = useLoad(
    monitor,
    (load) => !srpsActive && scenario.oomRisk && totalMem(load) > 150,
  );
  const governorVisible = srpsActive && scenario.governorKicks;

  const stepRef = useRef<(dt: number, now: number) => void>(() => {});
  useEffect(() => {
    stepRef.current = (dt, now) => monitor.step(scenario, srpsActive, dt, now);
  });

  useEffect(() => {
    let prev = performance.now();
    let id: number;
    const loop = (now: number) => {
      const moving = monitor.move(now);
      if (inView) {
        stepRef.current((now - prev) / 1000, now);
        prev = now;
      }
      // Out of view the load stands still, and the bars finish their way.
      if (inView || moving) id = requestAnimationFrame(loop);
    };
    id = requestAnimationFrame(loop);
    return () => cancelAnimationFrame(id);
  }, [inView, monitor]);

  // Terminal line advancement via setTimeout in useEffect
  useEffect(() => {
    if (terminalVisibleLines >= TERMINAL_LINES.length) return;
    const nextLine = TERMINAL_LINES[terminalVisibleLines];
    const delay = terminalVisibleLines === 0 ? 500 : nextLine.delay * 300;
    const timeout = setTimeout(() => {
      setTerminalVisibleLines((v) => v + 1);
    }, delay);
    return () => clearTimeout(timeout);
  }, [terminalVisibleLines]);

  // Cycle terminal lines
  useEffect(() => {
    if (!inView) return;
    const interval = setInterval(() => setTerminalVisibleLines(0), 12000);
    return () => clearInterval(interval);
  }, [inView]);

  return (
    <div
      ref={rootRef}
      className="relative rounded-3xl border border-white/[0.08] bg-gradient-to-br from-white/[0.02] to-transparent backdrop-blur-xl overflow-hidden"
    >
      {/* Background glows */}
      <div className="absolute top-0 left-1/4 w-64 h-64 bg-primary/[0.04] rounded-full blur-3xl pointer-events-none" />
      <div className="absolute bottom-0 right-1/4 w-48 h-48 bg-emerald-500/[0.04] rounded-full blur-3xl pointer-events-none" />
      <div className="absolute top-1/2 right-0 w-56 h-56 bg-sky-500/[0.03] rounded-full blur-3xl pointer-events-none" />

      <div className="relative p-4 sm:p-6 lg:p-8 space-y-5">
        {/* Header */}
        <div className="text-center space-y-1">
          <p className="text-sm font-semibold text-white/80">System Resource Monitoring Center</p>
          <p className="text-xs text-muted-foreground">
            Select a scenario and toggle SRPS to see real-time resource protection in action
          </p>
        </div>

        {/* Scenario selector */}
        <ScenarioSelector scenarios={SCENARIOS} activeIdx={scenarioIdx} onSelect={setScenarioIdx} />

        {/* Mode toggle */}
        <div className="flex justify-center">
          <motion.button
            type="button"
            onClick={() => setSrpsActive((v) => !v)}
            whileHover={{ scale: 1.04 }}
            whileTap={{ scale: 0.96 }}
            transition={{ type: "spring", stiffness: 200, damping: 25 }}
            className={`relative flex items-center gap-3 rounded-2xl border px-6 py-3 font-medium text-sm transition-colors ${
              srpsActive
                ? "border-emerald-500/40 bg-emerald-500/10 text-emerald-300"
                : "border-red-500/30 bg-red-500/[0.06] text-red-300"
            }`}
          >
            <AnimatePresence mode="wait">
              {srpsActive ? (
                <motion.div
                  key="active"
                  initial={{ rotate: -30, scale: 0.5, opacity: 0 }}
                  animate={{ rotate: 0, scale: 1, opacity: 1 }}
                  exit={{ rotate: 30, scale: 0.5, opacity: 0 }}
                  transition={{ type: "spring", stiffness: 200, damping: 25 }}
                >
                  <ShieldCheck className="h-5 w-5" />
                </motion.div>
              ) : (
                <motion.div
                  key="inactive"
                  initial={{ rotate: 30, scale: 0.5, opacity: 0 }}
                  animate={{ rotate: 0, scale: 1, opacity: 1 }}
                  exit={{ rotate: -30, scale: 0.5, opacity: 0 }}
                  transition={{ type: "spring", stiffness: 200, damping: 25 }}
                >
                  <ShieldAlert className="h-5 w-5" />
                </motion.div>
              )}
            </AnimatePresence>

            <span>{srpsActive ? "SRPS Active" : "Unprotected"}</span>

            <div
              className={`relative h-6 w-11 rounded-full transition-colors ${
                srpsActive ? "bg-emerald-500/30" : "bg-red-500/20"
              }`}
            >
              <motion.div
                animate={{ x: srpsActive ? 20 : 2 }}
                transition={{ type: "spring", stiffness: 200, damping: 25 }}
                className={`absolute top-1 h-4 w-4 rounded-full ${
                  srpsActive ? "bg-emerald-400" : "bg-red-400"
                }`}
              />
            </div>
          </motion.button>
        </div>

        {/* System status indicator */}
        <SystemStatusBanner
          systemOverloaded={systemOverloaded}
          oomWarning={oomWarning}
          srpsActive={srpsActive}
          scenarioLabel={scenario.label}
        />

        {/* Main dashboard grid */}
        <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
          {/* Left column */}
          <div className="space-y-4">
            {/* CPU Cores */}
            <CpuCorePanel monitor={monitor} srpsActive={srpsActive} />

            {/* Memory + Swap */}
            <MemoryPanel
              monitor={monitor}
              oomWarning={oomWarning}
              srpsActive={srpsActive}
              active={inView}
            />
          </div>

          {/* Right column */}
          <div className="space-y-4">
            {/* Disk I/O */}
            <DiskIoPanel monitor={monitor} />

            {/* Network */}
            <NetworkPanel monitor={monitor} />
          </div>
        </div>

        {/* Process Table */}
        <ProcessTable
          monitor={monitor}
          sortColumn={sortColumn}
          onSortChange={setSortColumn}
          srpsActive={srpsActive}
        />

        {/* Governor Panel */}
        <AnimatePresence>
          {governorVisible && srpsActive && (
            <GovernorPanel scenario={scenario} monitor={monitor} active={inView} />
          )}
        </AnimatePresence>

        {/* Mini Terminal */}
        <MiniTerminal visibleLines={terminalVisibleLines} active={inView} />
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Scenario Selector
// ---------------------------------------------------------------------------

function ScenarioSelector({
  scenarios,
  activeIdx,
  onSelect,
}: {
  scenarios: ScenarioConfig[];
  activeIdx: number;
  onSelect: (idx: number) => void;
}) {
  return (
    <div className="flex flex-wrap justify-center gap-2">
      {scenarios.map((s, i) => (
        <motion.button
          key={s.id}
          type="button"
          onClick={() => onSelect(i)}
          whileHover={{ scale: 1.05 }}
          whileTap={{ scale: 0.95 }}
          transition={{ type: "spring", stiffness: 200, damping: 25 }}
          className={`flex items-center gap-1.5 rounded-xl border px-3 py-1.5 text-xs font-medium transition-colors ${
            activeIdx === i
              ? "border-primary/40 bg-primary/10 text-primary"
              : "border-white/[0.08] bg-white/[0.02] text-muted-foreground hover:text-white/70 hover:border-white/[0.15]"
          }`}
        >
          {s.icon}
          <span className="hidden sm:inline">{s.label}</span>
          <span className="sm:hidden">{s.label.length > 10 ? s.label.slice(0, 10) : s.label}</span>
        </motion.button>
      ))}
    </div>
  );
}

// ---------------------------------------------------------------------------
// System Status Banner
// ---------------------------------------------------------------------------

/** Not a spring, like the rest of the banner: a spring only takes two steps. */
const SHAKE = { duration: 0.4, ease: "easeInOut" } as const;

function SystemStatusBanner({
  systemOverloaded,
  oomWarning,
  srpsActive,
  scenarioLabel,
}: {
  systemOverloaded: boolean;
  oomWarning: boolean;
  srpsActive: boolean;
  scenarioLabel: string;
}) {
  return (
    <AnimatePresence mode="wait">
      {systemOverloaded ? (
        <motion.div
          key="overloaded"
          initial={{ opacity: 0, y: 8 }}
          animate={{
            opacity: 1,
            y: 0,
            x: [0, -2, 2, -1, 1, 0],
          }}
          exit={{ opacity: 0, y: -8 }}
          transition={{ type: "spring", stiffness: 200, damping: 25, x: SHAKE }}
          className="flex items-center justify-center gap-2 rounded-xl border border-red-500/30 bg-red-500/[0.08] px-4 py-2"
        >
          <AlertTriangle className="h-4 w-4 text-red-400 animate-pulse" />
          <span className="text-xs font-medium text-red-400">
            System Unresponsive &mdash; CPU Exhausted ({scenarioLabel})
          </span>
        </motion.div>
      ) : oomWarning ? (
        <motion.div
          key="oom"
          initial={{ opacity: 0, y: 8 }}
          animate={{
            opacity: 1,
            y: 0,
            x: [0, -1, 1, 0],
          }}
          exit={{ opacity: 0, y: -8 }}
          transition={{ type: "spring", stiffness: 200, damping: 25, x: SHAKE }}
          className="flex items-center justify-center gap-2 rounded-xl border border-orange-500/30 bg-orange-500/[0.08] px-4 py-2"
        >
          <AlertTriangle className="h-4 w-4 text-orange-400 animate-pulse" />
          <span className="text-xs font-medium text-orange-400">
            OOM Risk &mdash; Memory Pressure Critical
          </span>
        </motion.div>
      ) : srpsActive ? (
        <motion.div
          key="protected"
          initial={{ opacity: 0, y: 8 }}
          animate={{ opacity: 1, y: 0 }}
          exit={{ opacity: 0, y: -8 }}
          transition={{ type: "spring", stiffness: 200, damping: 25 }}
          className="flex items-center justify-center gap-2 rounded-xl border border-emerald-500/30 bg-emerald-500/[0.06] px-4 py-2"
        >
          <ShieldCheck className="h-4 w-4 text-emerald-400" />
          <span className="text-xs font-medium text-emerald-400">
            System Responsive &mdash; SRPS Governor Active
          </span>
        </motion.div>
      ) : (
        <motion.div
          key="warning"
          initial={{ opacity: 0, y: 8 }}
          animate={{ opacity: 1, y: 0 }}
          exit={{ opacity: 0, y: -8 }}
          transition={{ type: "spring", stiffness: 200, damping: 25 }}
          className="flex items-center justify-center gap-2 rounded-xl border border-amber-500/30 bg-amber-500/[0.06] px-4 py-2"
        >
          <Activity className="h-4 w-4 text-amber-400" />
          <span className="text-xs font-medium text-amber-400">
            No Protection &mdash; Resources Climbing
          </span>
        </motion.div>
      )}
    </AnimatePresence>
  );
}

// ---------------------------------------------------------------------------
// CPU Core Panel -- 8 animated cores
// ---------------------------------------------------------------------------

const CpuCorePanel = memo(function CpuCorePanel({
  monitor,
  srpsActive,
}: {
  monitor: Monitor;
  srpsActive: boolean;
}) {
  const tone = useLoad(monitor, (load) =>
    totalCpu(load) > 80
      ? "text-red-400"
      : totalCpu(load) > 50
        ? "text-amber-400"
        : "text-emerald-400",
  );

  return (
    <div className="rounded-2xl border border-white/[0.08] bg-white/[0.02] p-4 space-y-3">
      <div className="flex items-center justify-between">
        <div className="flex items-center gap-2">
          <Cpu className="h-4 w-4 text-primary" />
          <span className="text-xs font-semibold text-white/70 uppercase tracking-wider">
            CPU Cores
          </span>
        </div>
        <Reading
          monitor={monitor}
          text={(load) => `Avg ${rounded(totalCpu(load))}`}
          className={`font-mono text-xs ${tone}`}
        />
      </div>

      <div className="grid grid-cols-4 gap-2">
        {CORES.map((core, i) => (
          <CoreBar key={i} coreIndex={i} monitor={monitor} core={core} srpsActive={srpsActive} />
        ))}
      </div>

      {/* Aggregate bar */}
      <div className="space-y-1">
        <div className="flex items-center justify-between text-xs text-muted-foreground">
          <span>Total System CPU</span>
          <Reading
            monitor={monitor}
            text={(load) => rounded(totalCpu(load))}
            className="font-mono"
          />
        </div>
        <div className="h-2 w-full rounded-full bg-white/[0.06] overflow-hidden">
          <Bar monitor={monitor} read={totalCpu} className="h-full rounded-full" colored />
        </div>
      </div>
    </div>
  );
});

/** A bar as wide (or as high) as a number of the load, in percent. `colored` gives it the colour of its load. */
function Bar({
  monitor,
  read,
  side = "width",
  className,
  colored,
  style,
}: {
  monitor: Monitor;
  read: Read;
  side?: "width" | "height";
  className: string;
  colored?: boolean;
  style?: CSSProperties;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const reducedMotion = useReducedMotion();
  const color = useLoad(monitor, (load) => (colored ? getBarColorClass(read(load), 100) : ""));

  useEffect(() => {
    const bar = ref.current;
    if (!bar) return;
    // Without a size of its own the bar fills the row, or lies flat on the ground.
    const glide = new Glide(side === "width" ? 100 : 0, {
      percent: true,
      jump: reducedMotion ?? false,
      write: (value) => (bar.style[side] = `${value}%`),
    });
    return monitor.follow(glide, (load) => clamp(read(load), 0, 100));
  }, [monitor, read, side, reducedMotion]);

  return <div ref={ref} className={color ? `${className} ${color}` : className} style={style} />;
}

function CoreBar({
  coreIndex,
  monitor,
  core,
  srpsActive,
}: {
  coreIndex: number;
  monitor: Monitor;
  core: Read;
  srpsActive: boolean;
}) {
  const tone = useLoad(monitor, (load) =>
    core(load) > 80
      ? "text-red-400"
      : core(load) > 50
        ? "text-amber-400"
        : "text-muted-foreground",
  );
  const barClass = useLoad(
    monitor,
    (load) => `${getBarColorClass(core(load), 100)} ${getBarGlowClass(core(load), 100)}`,
  );
  const throttled = useLoad(monitor, (load) => srpsActive && core(load) < 35);

  return (
    <div className="space-y-1">
      <div className="flex items-center justify-between">
        <span className="text-xs text-muted-foreground font-mono">C{coreIndex}</span>
        <Reading
          monitor={monitor}
          text={(load) => rounded(core(load))}
          className={`text-xs font-mono ${tone}`}
        />
      </div>
      <div className="h-16 w-full rounded-lg bg-white/[0.04] overflow-hidden flex flex-col-reverse">
        <Bar
          monitor={monitor}
          read={core}
          side="height"
          className={`w-full rounded-lg ${barClass}`}
        />
      </div>
      {throttled && (
        <div className="text-center">
          <span className="text-xs text-emerald-400">throttled</span>
        </div>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Memory Panel
// ---------------------------------------------------------------------------

const MemoryPanel = memo(function MemoryPanel({
  monitor,
  oomWarning,
  srpsActive,
  active,
}: {
  monitor: Monitor;
  oomWarning: boolean;
  srpsActive: boolean;
  active: boolean;
}) {
  const swapTone = useLoad(monitor, (load) =>
    swap(load) > 50
      ? "text-red-400"
      : swap(load) > 25
        ? "text-amber-400"
        : "text-muted-foreground",
  );

  return (
    <div className="rounded-2xl border border-white/[0.08] bg-white/[0.02] p-4 space-y-3">
      <div className="flex items-center justify-between">
        <div className="flex items-center gap-2">
          <Monitor className="h-4 w-4 text-violet-400" />
          <span className="text-xs font-semibold text-white/70 uppercase tracking-wider">
            Memory
          </span>
        </div>
        <div className="flex items-center gap-2">
          {oomWarning && (
            <motion.span
              animate={active ? { opacity: [0.5, 1, 0.5] } : { opacity: 0.5 }}
              transition={active ? { duration: 1.2, repeat: Infinity } : { duration: 0.2 }}
              className="text-xs font-bold text-red-400 uppercase"
            >
              OOM RISK
            </motion.span>
          )}
          <Reading
            monitor={monitor}
            text={(load) => rounded(totalMem(load), "% used")}
            className="font-mono text-xs text-muted-foreground"
          />
        </div>
      </div>

      {/* Circular gauge */}
      <div className="flex items-center gap-4">
        <MemoryGauge monitor={monitor} oomRisk={oomWarning} active={active} />

        <div className="flex-1 space-y-2">
          {AGENTS.map(({ name }, i) => (
            <div key={name} className="space-y-0.5">
              <div className="flex items-center justify-between">
                <span className={`text-xs font-mono ${AGENT_COLORS[i]}`}>{name}</span>
                <Reading
                  monitor={monitor}
                  text={(load) => rounded(load.mem[i])}
                  className="text-xs font-mono text-muted-foreground"
                />
              </div>
              <div className="h-1.5 w-full rounded-full bg-white/[0.06] overflow-hidden">
                <Bar
                  monitor={monitor}
                  read={MEM[i]}
                  className={`h-full rounded-full ${AGENT_BG_COLORS[i]}`}
                  style={{ opacity: 0.7 }}
                />
              </div>
            </div>
          ))}
        </div>
      </div>

      {/* Swap bar */}
      <div className="space-y-1 pt-1 border-t border-white/[0.06]">
        <div className="flex items-center justify-between text-xs">
          <span className="text-muted-foreground">Swap Usage</span>
          <Reading
            monitor={monitor}
            text={(load) => rounded(load.swap)}
            className={`font-mono ${swapTone}`}
          />
        </div>
        <div className="h-1.5 w-full rounded-full bg-white/[0.06] overflow-hidden">
          <Bar monitor={monitor} read={swap} className="h-full rounded-full" colored />
        </div>
        {srpsActive && (
          <span className="text-xs text-emerald-400">
            Swap pressure managed by sysctl tweaks
          </span>
        )}
      </div>
    </div>
  );
});

const GAUGE_RADIUS = 32;
const GAUGE_LENGTH = 2 * Math.PI * GAUGE_RADIUS;

function MemoryGauge({
  monitor,
  oomRisk,
  active,
}: {
  monitor: Monitor;
  oomRisk: boolean;
  active: boolean;
}) {
  const arcRef = useRef<SVGCircleElement>(null);
  const gaugeColor = useLoad(monitor, (load) =>
    memPercent(load) > 80
      ? "stroke-red-500"
      : memPercent(load) > 55
        ? "stroke-amber-500"
        : memPercent(load) > 35
          ? "stroke-yellow-500"
          : "stroke-emerald-500",
  );

  useEffect(() => {
    const arc = arcRef.current;
    if (!arc) return;
    const glide = new Glide(0, {
      standstill: true,
      write: (value) => arc.setAttribute("stroke-dashoffset", `${value}`),
    });
    return monitor.follow(
      glide,
      (load) => GAUGE_LENGTH - (memPercent(load) / 100) * GAUGE_LENGTH,
    );
  }, [monitor]);

  return (
    <div className="relative flex-shrink-0">
      <svg width="80" height="80" className="-rotate-90">
        <circle
          cx="40"
          cy="40"
          r={GAUGE_RADIUS}
          fill="none"
          stroke="rgba(255,255,255,0.06)"
          strokeWidth="6"
        />
        <circle
          ref={arcRef}
          cx="40"
          cy="40"
          r={GAUGE_RADIUS}
          fill="none"
          className={gaugeColor}
          strokeWidth="6"
          strokeLinecap="round"
          strokeDasharray={GAUGE_LENGTH}
        />
      </svg>
      <div className="absolute inset-0 flex flex-col items-center justify-center">
        <Reading
          monitor={monitor}
          text={(load) => rounded(memPercent(load))}
          className={`text-sm font-bold font-mono ${oomRisk ? "text-red-400" : "text-white/70"}`}
        />
        <span className="text-xs text-muted-foreground">MEM</span>
      </div>
      {oomRisk && (
        <motion.div
          className="absolute -top-1 -right-1"
          animate={active ? { scale: [1, 1.2, 1] } : { scale: 1 }}
          transition={active ? { duration: 0.8, repeat: Infinity } : { duration: 0.2 }}
        >
          <AlertTriangle className="h-3.5 w-3.5 text-red-400" />
        </motion.div>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Disk I/O Panel
// ---------------------------------------------------------------------------

const DiskIoPanel = memo(function DiskIoPanel({ monitor }: { monitor: Monitor }) {
  return (
    <div className="rounded-2xl border border-white/[0.08] bg-white/[0.02] p-4 space-y-3">
      <div className="flex items-center justify-between">
        <div className="flex items-center gap-2">
          <HardDrive className="h-4 w-4 text-amber-400" />
          <span className="text-xs font-semibold text-white/70 uppercase tracking-wider">
            Disk I/O
          </span>
        </div>
        <div className="flex items-center gap-3 text-xs font-mono">
          <Reading
            monitor={monitor}
            text={(load) => `R ${rounded(sum(load.reads) / 4, " MB/s")}`}
            className="text-sky-400"
          />
          <Reading
            monitor={monitor}
            text={(load) => `W ${rounded(sum(load.writes) / 4, " MB/s")}`}
            className="text-orange-400"
          />
        </div>
      </div>

      {/* Waterfall bars */}
      <div className="space-y-2">
        {AGENTS.map(({ name }, i) => (
          <div key={name} className="space-y-1">
            <div className="flex items-center justify-between">
              <span className={`text-xs font-mono ${AGENT_COLORS[i]}`}>{name}</span>
              {/* In pieces, because this font draws "R:2" differently as one word. */}
              <span className="text-xs font-mono text-muted-foreground">
                {"R:"}
                <Reading monitor={monitor} text={(load) => rounded(load.reads[i], "")} />
                {" W:"}
                <Reading monitor={monitor} text={(load) => rounded(load.writes[i], "")} />
              </span>
            </div>
            <div className="flex gap-1">
              {/* Read bar */}
              <div className="flex-1 h-2 rounded-full bg-white/[0.04] overflow-hidden">
                <Bar
                  monitor={monitor}
                  read={READS[i]}
                  className="h-full rounded-full bg-sky-500/70"
                />
              </div>
              {/* Write bar */}
              <div className="flex-1 h-2 rounded-full bg-white/[0.04] overflow-hidden">
                <Bar
                  monitor={monitor}
                  read={WRITES[i]}
                  className="h-full rounded-full bg-orange-500/70"
                />
              </div>
            </div>
          </div>
        ))}
      </div>

      {/* Legend */}
      <div className="flex items-center gap-4 pt-1 border-t border-white/[0.06]">
        <div className="flex items-center gap-1">
          <div className="h-2 w-2 rounded-full bg-sky-500/70" />
          <span className="text-xs text-muted-foreground">Read</span>
        </div>
        <div className="flex items-center gap-1">
          <div className="h-2 w-2 rounded-full bg-orange-500/70" />
          <span className="text-xs text-muted-foreground">Write</span>
        </div>
      </div>
    </div>
  );
});

// ---------------------------------------------------------------------------
// Network Panel
// ---------------------------------------------------------------------------

const NetworkPanel = memo(function NetworkPanel({ monitor }: { monitor: Monitor }) {
  return (
    <div className="rounded-2xl border border-white/[0.08] bg-white/[0.02] p-4 space-y-3">
      <div className="flex items-center justify-between">
        <div className="flex items-center gap-2">
          <Wifi className="h-4 w-4 text-sky-400" />
          <span className="text-xs font-semibold text-white/70 uppercase tracking-wider">
            Network
          </span>
        </div>
        <div className="flex items-center gap-3 text-xs font-mono">
          <Reading
            monitor={monitor}
            text={(load) => rounded(load.up, " Mbps")}
            className="flex items-center gap-0.5 text-emerald-400"
          >
            <ArrowUp className="h-3 w-3" />
          </Reading>
          <Reading
            monitor={monitor}
            text={(load) => rounded(load.down, " Mbps")}
            className="flex items-center gap-0.5 text-sky-400"
          >
            <ArrowDown className="h-3 w-3" />
          </Reading>
        </div>
      </div>

      {/* Mini bandwidth chart */}
      <NetworkChart monitor={monitor} />

      {/* Upload / Download gauges */}
      <div className="grid grid-cols-2 gap-3">
        <div className="space-y-1">
          <div className="flex items-center justify-between text-xs">
            <span className="text-muted-foreground flex items-center gap-1">
              <ArrowUp className="h-2.5 w-2.5 text-emerald-400" />
              Upload
            </span>
            <Reading
              monitor={monitor}
              text={(load) => rounded(load.up)}
              className="font-mono text-emerald-400"
            />
          </div>
          <div className="h-2 w-full rounded-full bg-white/[0.06] overflow-hidden">
            <Bar
              monitor={monitor}
              read={netUp}
              className="h-full rounded-full bg-emerald-500/70"
            />
          </div>
        </div>
        <div className="space-y-1">
          <div className="flex items-center justify-between text-xs">
            <span className="text-muted-foreground flex items-center gap-1">
              <ArrowDown className="h-2.5 w-2.5 text-sky-400" />
              Download
            </span>
            <Reading
              monitor={monitor}
              text={(load) => rounded(load.down)}
              className="font-mono text-sky-400"
            />
          </div>
          <div className="h-2 w-full rounded-full bg-white/[0.06] overflow-hidden">
            <Bar monitor={monitor} read={netDown} className="h-full rounded-full bg-sky-500/70" />
          </div>
        </div>
      </div>
    </div>
  );
});

const CHART_WIDTH = 280;
const CHART_HEIGHT = 50;

function buildPath(history: Load["history"], key: "up" | "down") {
  const step = CHART_WIDTH / (history.length - 1);
  let d = "";
  history.forEach((entry, i) => {
    const x = i * step;
    const y = CHART_HEIGHT - (entry[key] / 100) * CHART_HEIGHT;
    if (i === 0) {
      d += `M ${x} ${y}`;
    } else {
      const prevX = (i - 1) * step;
      const prevY = CHART_HEIGHT - (history[i - 1][key] / 100) * CHART_HEIGHT;
      const cpx = (prevX + x) / 2;
      d += ` C ${cpx} ${prevY}, ${cpx} ${y}, ${x} ${y}`;
    }
  });
  return d;
}

/** The ground under a curve. */
const buildArea = (path: string) => `${path} L ${CHART_WIDTH} ${CHART_HEIGHT} L 0 ${CHART_HEIGHT} Z`;

const START_PATHS = {
  up: buildPath(START.history, "up"),
  down: buildPath(START.history, "down"),
};

function NetworkChart({ monitor }: { monitor: Monitor }) {
  const width = CHART_WIDTH;
  const height = CHART_HEIGHT;
  const chartRef = useRef<SVGSVGElement>(null);

  useEffect(() => {
    const paths = chartRef.current?.querySelectorAll("path");
    if (!paths) return;
    const [downArea, downLine, upArea, upLine] = paths;
    return monitor.subscribe(() => {
      const { history } = monitor.load();
      const down = buildPath(history, "down");
      const up = buildPath(history, "up");
      downArea.setAttribute("d", buildArea(down));
      downLine.setAttribute("d", down);
      upArea.setAttribute("d", buildArea(up));
      upLine.setAttribute("d", up);
    });
  }, [monitor]);

  return (
    <div className="rounded-lg bg-white/[0.02] border border-white/[0.05] p-2 overflow-hidden">
      <svg
        ref={chartRef}
        viewBox={`0 0 ${width} ${height}`}
        className="w-full h-12"
        preserveAspectRatio="none"
      >
        {/* Grid lines */}
        {[0.25, 0.5, 0.75].map((pct) => (
          <line
            key={pct}
            x1="0"
            y1={height * (1 - pct)}
            x2={width}
            y2={height * (1 - pct)}
            stroke="rgba(255,255,255,0.04)"
            strokeDasharray="4 4"
          />
        ))}

        {/* Download area + line */}
        <path d={buildArea(START_PATHS.down)} fill="rgba(56,189,248,0.08)" />
        <path d={START_PATHS.down} fill="none" stroke="rgba(56,189,248,0.5)" strokeWidth="1.5" />

        {/* Upload area + line */}
        <path d={buildArea(START_PATHS.up)} fill="rgba(52,211,153,0.08)" />
        <path d={START_PATHS.up} fill="none" stroke="rgba(52,211,153,0.5)" strokeWidth="1.5" />
      </svg>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Process Table
// ---------------------------------------------------------------------------

/** A phone has no room for the PID and the rule. */
const PROCESS_COLUMNS =
  "grid gap-1 grid-cols-[1.4fr_1.3fr_1fr_1fr_0.9fr] sm:grid-cols-[1.3fr_2fr_2fr_1.6fr_1.6fr_1.2fr_2fr]";

const ProcessTable = memo(function ProcessTable({
  monitor,
  sortColumn,
  onSortChange,
  srpsActive,
}: {
  monitor: Monitor;
  sortColumn: "cpu" | "mem";
  onSortChange: (col: "cpu" | "mem") => void;
  srpsActive: boolean;
}) {
  const order = useLoad(monitor, (load) => {
    const by = sortColumn === "cpu" ? AGENT_CPU : MEM;
    return [0, 1, 2, 3].sort((a, b) => by[b](load) - by[a](load)).join();
  });

  return (
    <div className="rounded-2xl border border-white/[0.08] bg-white/[0.02] p-4 space-y-3">
      <div className="flex items-center justify-between">
        <div className="flex items-center gap-2">
          <Activity className="h-4 w-4 text-sky-400" />
          <span className="text-xs font-semibold text-white/70 uppercase tracking-wider">
            Process Table
          </span>
        </div>
        <div className="flex items-center gap-1 text-xs text-muted-foreground">
          Sort by:
          <button
            type="button"
            onClick={() => onSortChange("cpu")}
            className={`px-1.5 py-0.5 rounded ${sortColumn === "cpu" ? "bg-white/10 text-white/80" : "hover:text-foreground"}`}
          >
            CPU
          </button>
          <button
            type="button"
            onClick={() => onSortChange("mem")}
            className={`px-1.5 py-0.5 rounded ${sortColumn === "mem" ? "bg-white/10 text-white/80" : "hover:text-foreground"}`}
          >
            MEM
          </button>
        </div>
      </div>

      {/* Table header */}
      <div
        className={`${PROCESS_COLUMNS} text-xs font-semibold text-muted-foreground uppercase sm:tracking-wider border-b border-white/[0.06] px-1 pb-1.5`}
      >
        <span className="hidden sm:block">PID</span>
        <span>Process</span>
        <span>Agent</span>
        <span className="text-right">CPU%</span>
        <span className="text-right">MEM%</span>
        <span className="text-right">Nice</span>
        <span className="hidden text-right sm:block">Rule</span>
      </div>

      {/* Rows */}
      <div className="space-y-1">
        {order.split(",").map((agent, idx) => (
          <ProcessRow
            key={AGENTS[Number(agent)].pid}
            monitor={monitor}
            agent={Number(agent)}
            first={idx === 0}
            srpsActive={srpsActive}
          />
        ))}
      </div>

      {/* Footer */}
      <div className="flex items-center justify-between text-xs text-muted-foreground pt-1 border-t border-white/[0.06]">
        <span>4 agent processes tracked by ananicy-cpp</span>
        {srpsActive && (
          <motion.span
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            className="text-emerald-400 flex items-center gap-1"
          >
            <ShieldCheck className="h-2.5 w-2.5" />
            All throttled to nice +19, idle sched
          </motion.span>
        )}
      </div>
    </div>
  );
});

const ProcessRow = memo(function ProcessRow({
  monitor,
  agent,
  first,
  srpsActive,
}: {
  monitor: Monitor;
  agent: number;
  first: boolean;
  srpsActive: boolean;
}) {
  const process = AGENTS[agent];
  const cpu = AGENT_CPU[agent];
  const mem = MEM[agent];
  const cpuTone = useLoad(monitor, (load) =>
    cpu(load) > 100 ? "text-red-400" : cpu(load) > 60 ? "text-amber-400" : "text-white/60",
  );
  const memTone = useLoad(monitor, (load) =>
    mem(load) > 60 ? "text-red-400" : mem(load) > 35 ? "text-amber-400" : "text-white/60",
  );

  return (
    <div
      className={`${PROCESS_COLUMNS} text-xs font-mono py-1.5 px-1 rounded-lg ${
        first ? "bg-white/[0.04] border border-white/[0.06]" : "hover:bg-white/[0.02]"
      }`}
    >
      <span className="hidden text-muted-foreground sm:block">{process.pid}</span>
      <span className="text-white/70">{process.name}</span>
      <span className={AGENT_COLORS[agent]}>{process.agent}</span>
      <Reading
        monitor={monitor}
        text={(load) => rounded(cpu(load))}
        className={`text-right ${cpuTone}`}
      />
      <Reading
        monitor={monitor}
        text={(load) => rounded(mem(load))}
        className={`text-right ${memTone}`}
      />
      <span className={`text-right ${srpsActive ? "text-emerald-400" : "text-muted-foreground"}`}>
        {srpsActive ? 19 : 0}
      </span>
      <span
        className={`hidden text-right truncate sm:block ${srpsActive ? "text-emerald-400/70" : "text-muted-foreground"}`}
      >
        {srpsActive ? process.rule : "none"}
      </span>
    </div>
  );
});

// ---------------------------------------------------------------------------
// Governor Panel
// ---------------------------------------------------------------------------

/** How far the CPU came down. */
const cpuDrop = (load: Load) => `${rounded(totalCpu(load) * 2.8)} to ${rounded(totalCpu(load))}`;

function GovernorPanel({
  scenario,
  monitor,
  active,
}: {
  scenario: ScenarioConfig;
  monitor: Monitor;
  active: boolean;
}) {
  // On its way out the panel keeps the figures it had.
  const dropRef = useReading<HTMLParagraphElement>(monitor, cpuDrop, useIsPresent());
  const throttleActions = [
    { process: "rustc", action: "nice +19, sched idle", savings: "~60% CPU" },
    {
      process: "webpack",
      action: "nice +15, ioclass idle",
      savings: "~45% CPU",
    },
    { process: "jest", action: "nice +19, sched batch", savings: "~50% CPU" },
    { process: "tsc", action: "nice +10, ioclass idle", savings: "~40% CPU" },
  ];

  return (
    <motion.div
      initial={{ opacity: 0, scale: 0.9, y: 20 }}
      animate={{ opacity: 1, scale: 1, y: 0 }}
      exit={{ opacity: 0, scale: 0.9, y: 20 }}
      transition={{ type: "spring", stiffness: 200, damping: 25 }}
      className="rounded-2xl border border-emerald-500/20 bg-emerald-500/[0.04] p-4 space-y-3"
    >
      <div className="flex items-center gap-3">
        <motion.div
          animate={
            active ? { rotate: [0, -5, 5, -3, 3, 0], scale: [1, 1.05, 1] } : { rotate: 0, scale: 1 }
          }
          transition={
            active ? { duration: 2, repeat: Infinity, repeatType: "reverse" } : { duration: 0.2 }
          }
        >
          <Shield className="h-8 w-8 text-emerald-400" />
        </motion.div>
        <div>
          <p className="text-sm font-semibold text-emerald-400">SRPS Governor Throttling</p>
          <p ref={dropRef} className="text-xs text-muted-foreground mt-0.5">
            Scenario: {scenario.label} &mdash; CPU reduced from {cpuDrop(START)}
          </p>
        </div>
      </div>

      {/* Throttle action list */}
      <div className="space-y-1.5">
        {throttleActions.map((action) => (
          <motion.div
            key={action.process}
            initial={{ opacity: 0, x: -10 }}
            animate={{ opacity: 1, x: 0 }}
            transition={{ type: "spring", stiffness: 200, damping: 25 }}
            className="flex items-center gap-2 text-xs"
          >
            <ChevronRight className="h-3 w-3 text-emerald-500/50" />
            <span className="font-mono text-emerald-300 w-16">{action.process}</span>
            <span className="text-muted-foreground">{action.action}</span>
            <span className="ml-auto text-emerald-400/70 font-mono">{action.savings}</span>
          </motion.div>
        ))}
      </div>

      {/* Governor stats */}
      <div className="flex items-center gap-4 pt-2 border-t border-emerald-500/10 text-xs">
        <div className="flex items-center gap-1.5">
          <div className="h-2 w-2 rounded-full bg-emerald-400 animate-pulse" />
          <span className="text-muted-foreground">Governor: active</span>
        </div>
        <span className="text-muted-foreground">|</span>
        <span className="text-muted-foreground">Rules matched: {scenario.governorKicks ? 4 : 0}</span>
        <span className="text-muted-foreground">|</span>
        <span className="text-emerald-400">System responsiveness: optimal</span>
      </div>
    </motion.div>
  );
}

// ---------------------------------------------------------------------------
// Mini Terminal
// ---------------------------------------------------------------------------

function MiniTerminal({ visibleLines, active }: { visibleLines: number; active: boolean }) {
  return (
    <div className="rounded-2xl border border-white/[0.08] bg-black/40 p-4 space-y-2 overflow-hidden">
      <div className="flex items-center gap-2 pb-2 border-b border-white/[0.06]">
        <div className="flex gap-1.5">
          <div className="h-2.5 w-2.5 rounded-full bg-red-500/60" />
          <div className="h-2.5 w-2.5 rounded-full bg-amber-500/60" />
          <div className="h-2.5 w-2.5 rounded-full bg-emerald-500/60" />
        </div>
        <span className="text-xs text-muted-foreground font-mono">srps-terminal</span>
        <Play className="h-3 w-3 text-muted-foreground ml-auto" />
      </div>

      <div className="grid grid-cols-1 noscript:min-h-[120px] font-mono text-xs leading-relaxed">
        {/* The room for all lines: growing with each and emptied again, it moved the page below it up and down. */}
        <div aria-hidden="true" className="invisible noscript:hidden col-start-1 row-start-1 space-y-0.5">
          {TERMINAL_LINES.map(({ cmd }) => (
            <div key={cmd}>{cmd}</div>
          ))}
        </div>
        <div className="col-start-1 row-start-1 space-y-0.5">
          <AnimatePresence>
            {TERMINAL_LINES.slice(0, visibleLines).map((line, i) => (
              <motion.div
                key={`${line.cmd}-${i}`}
                initial={{ opacity: 0, x: -8 }}
                animate={{ opacity: 1, x: 0 }}
                transition={{ type: "spring", stiffness: 200, damping: 25 }}
                className={
                  line.cmd.startsWith("$")
                    ? "text-emerald-400"
                    : line.cmd.startsWith("  Active:")
                      ? "text-sky-400/70"
                      : line.cmd.startsWith("  Currently Throttled")
                        ? "text-amber-400/70"
                        : "text-muted-foreground"
                }
              >
                {line.cmd}
                {i === visibleLines - 1 && line.cmd.startsWith("$") && (
                  <motion.span
                    animate={active ? { opacity: [1, 0] } : { opacity: 1 }}
                    transition={
                      active
                        ? { duration: 0.6, repeat: Infinity, repeatType: "reverse" }
                        : { duration: 0.2 }
                    }
                    className="inline-block w-2 h-3.5 bg-emerald-400/70 ml-0.5 align-middle"
                  />
                )}
              </motion.div>
            ))}
          </AnimatePresence>

          {visibleLines === 0 && (
            <div className="text-emerald-400">
              <span>$ </span>
              <motion.span
                animate={active ? { opacity: [1, 0] } : { opacity: 1 }}
                transition={
                  active
                    ? { duration: 0.6, repeat: Infinity, repeatType: "reverse" }
                    : { duration: 0.2 }
                }
                className="inline-block w-2 h-3.5 bg-emerald-400/70 align-middle"
              />
            </div>
          )}
        </div>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Shared utility functions
// ---------------------------------------------------------------------------

function getBarColorClass(value: number, max: number): string {
  const pct = value / max;
  if (pct > 0.8) return "bg-red-500";
  if (pct > 0.6) return "bg-amber-500";
  if (pct > 0.4) return "bg-yellow-500";
  return "bg-emerald-500";
}

function getBarGlowClass(value: number, max: number): string {
  const pct = value / max;
  if (pct > 0.8) return "shadow-red-500/40 shadow-[0_0_12px]";
  if (pct > 0.6) return "shadow-amber-500/30 shadow-[0_0_8px]";
  return "";
}
