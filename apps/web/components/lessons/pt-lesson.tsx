"use client";

import {
  Activity,
  AlertTriangle,
  ChevronLeft,
  ChevronRight,
  Crosshair,
  Play,
  RotateCcw,
  Search,
  Shield,
  Skull,
  Terminal,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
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

export function PtLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Find and stop abandoned or runaway processes with Process Triage.</GoalBanner>

      {/* Section 1: What Is PT */}
      <Section title="What Is Process Triage?" icon={<Activity className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>PT (Process Triage)</Highlight> identifies and terminates abandoned or zombie
          processes using a Bayesian-inspired scoring algorithm. It evaluates process type, age,
          orphan status, and resource usage to calculate abandonment probability.
        </Paragraph>
        <Paragraph>
          PT remembers your kill/spare decisions for similar processes, improving recommendations
          over time. It requires explicit confirmation and attempts graceful SIGTERM first.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Search className="h-5 w-5" />}
            title="Smart Search"
            description="Find processes by name, PID, or resource usage"
          />
          <FeatureCard
            icon={<Activity className="h-5 w-5" />}
            title="Resource Analysis"
            description="See CPU, memory, and I/O at a glance"
          />
          <FeatureCard
            icon={<AlertTriangle className="h-5 w-5" />}
            title="Problem Detection"
            description="Identify runaway and zombie processes"
          />
          <FeatureCard
            icon={<Shield className="h-5 w-5" />}
            title="Safe Actions"
            description="Signal processes with confirmation"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Interactive Process Triage Dashboard */}
      <Section
        title="Try It: Process Triage Dashboard"
        icon={<Crosshair className="h-5 w-5" />}
        delay={0.15}
      >
        <InteractiveProcessTriageDashboard />
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "pt", description: "Interactive triage TUI: scan, review, confirm, kill" },
            {
              command: "pt scan",
              description: "Raw multi-sample process snapshot (JSON, no scoring)",
            },
            {
              command: "pt agent plan --format json",
              description: "Scored, ranked candidates with evidence (never acts)",
            },
            {
              command: "pt run",
              description: "Interactive triage: scan, infer, plan, approve, apply",
            },
            { command: "pt --help", description: "Show all options" },
          ]}
        />

        <TipBox>
          PT is useful when agents need to diagnose why builds are slow or what&apos;s consuming
          resources.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Common Scenarios */}
      <Section title="Common Scenarios" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <CodeBlock
          code={`# Quick raw snapshot of CPU, memory, and I/O (JSON, no scoring)
pt scan

# Ranked kill/keep candidates with evidence (read-only)
pt agent plan --format md

# Full deep scan with every available probe
pt deep-scan

# Interactive triage with a recovery goal
pt run --goal 'free 4GB RAM'`}
        />
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Types & Data
// ---------------------------------------------------------------------------

interface SimProcess {
  pid: number;
  ppid: number;
  name: string;
  cpu: number;
  memory: number;
  ioRead: number;
  ioWrite: number;
  state: "running" | "sleeping" | "zombie" | "disk-wait";
  uptime: string;
  dangerScore: number;
  verdict: "safe" | "suspicious" | "kill";
  reason: string;
}

interface SystemResources {
  cpuCores: number;
  cpuUsage: number;
  ramTotal: number;
  ramUsed: number;
  swapTotal: number;
  swapUsed: number;
  loadAvg: [number, number, number];
  diskRead: number;
  diskWrite: number;
}

interface Scenario {
  id: string;
  label: string;
  description: string;
  terminalLines: string[];
  processes: SimProcess[];
  resources: SystemResources;
}

const SCENARIOS: Scenario[] = [
  {
    id: "normal",
    label: "Normal System",
    description:
      "Healthy system with typical development workloads. All processes within expected ranges.",
    terminalLines: [
      "$ pt agent plan --format md",
      "Process Triage v2.4 -- scanning 147 processes",
      "System load: 1.24 (healthy)",
      "",
      "All processes nominal. No action needed.",
    ],
    processes: [
      {
        pid: 1,
        ppid: 0,
        name: "systemd",
        cpu: 0.1,
        memory: 12,
        ioRead: 0,
        ioWrite: 0.5,
        state: "sleeping",
        uptime: "14d 3h",
        dangerScore: 0.01,
        verdict: "safe",
        reason: "System init process. Protected.",
      },
      {
        pid: 1842,
        ppid: 1,
        name: "node (next-dev)",
        cpu: 8.3,
        memory: 284,
        ioRead: 2.1,
        ioWrite: 0.8,
        state: "running",
        uptime: "2h 15m",
        dangerScore: 0.1,
        verdict: "safe",
        reason: "Active dev server with recent file watch activity.",
      },
      {
        pid: 2201,
        ppid: 1,
        name: "postgres",
        cpu: 2.1,
        memory: 156,
        ioRead: 5.2,
        ioWrite: 3.1,
        state: "sleeping",
        uptime: "14d 3h",
        dangerScore: 0.05,
        verdict: "safe",
        reason: "Database service. Active connections detected.",
      },
      {
        pid: 3384,
        ppid: 1842,
        name: "claude-agent",
        cpu: 14.7,
        memory: 512,
        ioRead: 1.8,
        ioWrite: 4.2,
        state: "running",
        uptime: "45m",
        dangerScore: 0.08,
        verdict: "safe",
        reason: "AI agent actively processing. IPC heartbeat OK.",
      },
      {
        pid: 4100,
        ppid: 1,
        name: "sshd",
        cpu: 0.0,
        memory: 8,
        ioRead: 0,
        ioWrite: 0,
        state: "sleeping",
        uptime: "14d 3h",
        dangerScore: 0.02,
        verdict: "safe",
        reason: "SSH daemon. System service.",
      },
      {
        pid: 5500,
        ppid: 1842,
        name: "typescript-lsp",
        cpu: 3.2,
        memory: 220,
        ioRead: 0.4,
        ioWrite: 0.1,
        state: "running",
        uptime: "2h 14m",
        dangerScore: 0.06,
        verdict: "safe",
        reason: "Language server supporting IDE. Child of dev server.",
      },
    ],
    resources: {
      cpuCores: 8,
      cpuUsage: 28,
      ramTotal: 16384,
      ramUsed: 5200,
      swapTotal: 4096,
      swapUsed: 128,
      loadAvg: [1.24, 1.1, 0.98],
      diskRead: 9.5,
      diskWrite: 8.7,
    },
  },
  {
    id: "runaway-cargo",
    label: "Runaway Build",
    description: "A cargo build process is consuming all CPU cores and thrashing swap.",
    terminalLines: [
      "$ pt agent plan --format md",
      "Process Triage v2.4 -- scanning 203 processes",
      "\x1b[31m!! WARNING: CPU saturation detected (98.7%)\x1b[0m",
      "\x1b[33m!! SWAP pressure: 87% utilized\x1b[0m",
      "",
      "Top offender: PID 6601 cargo (94.2% CPU, 6.8G RAM)",
      "Recommendation: KILL -- build running 3h47m (expected <20m)",
    ],
    processes: [
      {
        pid: 1,
        ppid: 0,
        name: "systemd",
        cpu: 0.1,
        memory: 12,
        ioRead: 0,
        ioWrite: 0.2,
        state: "sleeping",
        uptime: "14d 3h",
        dangerScore: 0.01,
        verdict: "safe",
        reason: "System init. Protected.",
      },
      {
        pid: 6601,
        ppid: 6600,
        name: "cargo build",
        cpu: 94.2,
        memory: 6800,
        ioRead: 45.0,
        ioWrite: 120.0,
        state: "running",
        uptime: "3h 47m",
        dangerScore: 0.92,
        verdict: "kill",
        reason:
          "Runaway build. 3h47m runtime (expected <20min). All cores saturated. System unresponsive.",
      },
      {
        pid: 6605,
        ppid: 6601,
        name: "rustc (proc-macro)",
        cpu: 47.1,
        memory: 2400,
        ioRead: 12.0,
        ioWrite: 55.0,
        state: "running",
        uptime: "3h 46m",
        dangerScore: 0.88,
        verdict: "kill",
        reason: "Child of runaway cargo. Proc-macro expansion stuck in loop.",
      },
      {
        pid: 6608,
        ppid: 6601,
        name: "cc1plus (linker)",
        cpu: 38.5,
        memory: 1800,
        ioRead: 8.0,
        ioWrite: 40.0,
        state: "disk-wait",
        uptime: "2h 10m",
        dangerScore: 0.85,
        verdict: "kill",
        reason: "Linker thrashing. Writing heavily to swap.",
      },
      {
        pid: 1842,
        ppid: 1,
        name: "node (next-dev)",
        cpu: 0.3,
        memory: 284,
        ioRead: 0,
        ioWrite: 0,
        state: "sleeping",
        uptime: "6h 15m",
        dangerScore: 0.12,
        verdict: "safe",
        reason: "Dev server starved but alive. Will recover after kill.",
      },
      {
        pid: 3384,
        ppid: 1842,
        name: "claude-agent",
        cpu: 0.1,
        memory: 512,
        ioRead: 0,
        ioWrite: 0,
        state: "sleeping",
        uptime: "45m",
        dangerScore: 0.15,
        verdict: "safe",
        reason: "Agent waiting on I/O. Will resume after load drops.",
      },
    ],
    resources: {
      cpuCores: 8,
      cpuUsage: 98.7,
      ramTotal: 16384,
      ramUsed: 14800,
      swapTotal: 4096,
      swapUsed: 3565,
      loadAvg: [12.4, 10.8, 8.2],
      diskRead: 65.0,
      diskWrite: 215.0,
    },
  },
  {
    id: "memory-leak",
    label: "Memory Leak",
    description: "A Node.js process has a memory leak, slowly consuming all available RAM.",
    terminalLines: [
      "$ pt agent plan --format md",
      "Process Triage v2.4 -- scanning 171 processes, 3 node workers flagged",
      "",
      "\x1b[33m!! PID 2900: Memory growing 120MB/hour\x1b[0m",
      "Current: 4.2G (started at 280M, 18h ago)",
      "Recommendation: SUSPICIOUS -- likely memory leak",
    ],
    processes: [
      {
        pid: 1,
        ppid: 0,
        name: "systemd",
        cpu: 0.1,
        memory: 12,
        ioRead: 0,
        ioWrite: 0.2,
        state: "sleeping",
        uptime: "14d 3h",
        dangerScore: 0.01,
        verdict: "safe",
        reason: "System init. Protected.",
      },
      {
        pid: 2900,
        ppid: 1,
        name: "node (api-server)",
        cpu: 22.5,
        memory: 4300,
        ioRead: 0.8,
        ioWrite: 0.3,
        state: "running",
        uptime: "18h 22m",
        dangerScore: 0.78,
        verdict: "suspicious",
        reason:
          "Memory grew from 280M to 4.3G over 18h. Growth rate: ~120MB/hr. Classic leak pattern.",
      },
      {
        pid: 2950,
        ppid: 2900,
        name: "node (worker-1)",
        cpu: 8.0,
        memory: 1200,
        ioRead: 0.3,
        ioWrite: 0.1,
        state: "running",
        uptime: "18h 22m",
        dangerScore: 0.65,
        verdict: "suspicious",
        reason: "Worker thread inheriting leak. Shared heap.",
      },
      {
        pid: 2951,
        ppid: 2900,
        name: "node (worker-2)",
        cpu: 7.8,
        memory: 1180,
        ioRead: 0.3,
        ioWrite: 0.1,
        state: "running",
        uptime: "18h 22m",
        dangerScore: 0.64,
        verdict: "suspicious",
        reason: "Worker thread inheriting leak. Shared heap.",
      },
      {
        pid: 1842,
        ppid: 1,
        name: "node (next-dev)",
        cpu: 5.1,
        memory: 310,
        ioRead: 1.2,
        ioWrite: 0.5,
        state: "running",
        uptime: "6h",
        dangerScore: 0.08,
        verdict: "safe",
        reason: "Stable memory footprint. Normal dev server.",
      },
      {
        pid: 2201,
        ppid: 1,
        name: "postgres",
        cpu: 4.5,
        memory: 280,
        ioRead: 8.0,
        ioWrite: 5.0,
        state: "running",
        uptime: "14d 3h",
        dangerScore: 0.05,
        verdict: "safe",
        reason: "Database under higher load from leaky app queries.",
      },
    ],
    resources: {
      cpuCores: 8,
      cpuUsage: 48,
      ramTotal: 16384,
      ramUsed: 12800,
      swapTotal: 4096,
      swapUsed: 1200,
      loadAvg: [3.2, 3.8, 3.5],
      diskRead: 10.6,
      diskWrite: 6.1,
    },
  },
  {
    id: "zombies",
    label: "Zombie Horde",
    description: "Multiple zombie processes left behind by crashed parent scripts.",
    terminalLines: [
      "$ pt",
      "Process Triage v2.4 -- scanning 189 processes",
      "\x1b[31m!! 4 zombie processes detected\x1b[0m",
      "\x1b[33m!! 2 orphaned processes found\x1b[0m",
      "",
      "Zombies cannot be killed directly.",
      "Killing parent PID 7000 (bash) will reap them.",
    ],
    processes: [
      {
        pid: 7000,
        ppid: 1,
        name: "bash (deploy.sh)",
        cpu: 0.0,
        memory: 8,
        ioRead: 0,
        ioWrite: 0,
        state: "sleeping",
        uptime: "2d 4h",
        dangerScore: 0.82,
        verdict: "kill",
        reason: "Crashed deploy script still holding zombie children. Kill to reap.",
      },
      {
        pid: 7001,
        ppid: 7000,
        name: "curl <defunct>",
        cpu: 0.0,
        memory: 0,
        ioRead: 0,
        ioWrite: 0,
        state: "zombie",
        uptime: "2d 4h",
        dangerScore: 0.95,
        verdict: "kill",
        reason: "Zombie. Parent 7000 not calling wait(). Kill parent to reap.",
      },
      {
        pid: 7002,
        ppid: 7000,
        name: "python3 <defunct>",
        cpu: 0.0,
        memory: 0,
        ioRead: 0,
        ioWrite: 0,
        state: "zombie",
        uptime: "2d 4h",
        dangerScore: 0.95,
        verdict: "kill",
        reason: "Zombie. Cannot be killed directly, must reap via parent.",
      },
      {
        pid: 7003,
        ppid: 7000,
        name: "grep <defunct>",
        cpu: 0.0,
        memory: 0,
        ioRead: 0,
        ioWrite: 0,
        state: "zombie",
        uptime: "2d 4h",
        dangerScore: 0.95,
        verdict: "kill",
        reason: "Zombie. Slot wasted in process table.",
      },
      {
        pid: 5519,
        ppid: 1,
        name: "sleep 99999",
        cpu: 0.0,
        memory: 2,
        ioRead: 0,
        ioWrite: 0,
        state: "sleeping",
        uptime: "5d 11h",
        dangerScore: 0.88,
        verdict: "kill",
        reason: "Orphaned sleep. No session. Leftover from terminated script.",
      },
      {
        pid: 5520,
        ppid: 1,
        name: "tail -f /dev/null",
        cpu: 0.0,
        memory: 1,
        ioRead: 0,
        ioWrite: 0,
        state: "sleeping",
        uptime: "5d 11h",
        dangerScore: 0.86,
        verdict: "kill",
        reason: "Orphaned tail. Reparented to init. No useful work.",
      },
    ],
    resources: {
      cpuCores: 8,
      cpuUsage: 15,
      ramTotal: 16384,
      ramUsed: 4100,
      swapTotal: 4096,
      swapUsed: 64,
      loadAvg: [0.8, 0.9, 0.7],
      diskRead: 2.1,
      diskWrite: 1.5,
    },
  },
  {
    id: "disk-io",
    label: "Disk I/O Bottleneck",
    description: "Saturated disk I/O from concurrent heavy writes blocking all processes.",
    terminalLines: [
      "$ pt agent plan --format md",
      "Process Triage v2.4 -- scanning 156 processes",
      "\x1b[31m!! Disk I/O saturated: 450MB/s write\x1b[0m",
      "\x1b[33m!! 8 processes in D (disk-wait) state\x1b[0m",
      "",
      "Top I/O: PID 8100 rsync (220MB/s write)",
      "Recommendation: Throttle or reschedule large transfers",
    ],
    processes: [
      {
        pid: 8100,
        ppid: 1,
        name: "rsync (backup)",
        cpu: 15.0,
        memory: 340,
        ioRead: 180.0,
        ioWrite: 220.0,
        state: "disk-wait",
        uptime: "1h 30m",
        dangerScore: 0.7,
        verdict: "suspicious",
        reason: "Massive I/O transfer saturating disk. Consider ionice or rescheduling.",
      },
      {
        pid: 8200,
        ppid: 1,
        name: "docker (pull)",
        cpu: 5.0,
        memory: 450,
        ioRead: 90.0,
        ioWrite: 150.0,
        state: "disk-wait",
        uptime: "25m",
        dangerScore: 0.6,
        verdict: "suspicious",
        reason: "Docker pull competing for I/O. Multiple layers extracting concurrently.",
      },
      {
        pid: 1842,
        ppid: 1,
        name: "node (next-dev)",
        cpu: 1.2,
        memory: 290,
        ioRead: 0.5,
        ioWrite: 0.1,
        state: "disk-wait",
        uptime: "6h",
        dangerScore: 0.15,
        verdict: "safe",
        reason: "Blocked on I/O. Will resume when disk pressure drops.",
      },
      {
        pid: 2201,
        ppid: 1,
        name: "postgres",
        cpu: 8.5,
        memory: 600,
        ioRead: 40.0,
        ioWrite: 65.0,
        state: "disk-wait",
        uptime: "14d",
        dangerScore: 0.35,
        verdict: "safe",
        reason: "WAL writes delayed. May cause query timeouts but is self-recovering.",
      },
      {
        pid: 8300,
        ppid: 8200,
        name: "unpigz",
        cpu: 25.0,
        memory: 80,
        ioRead: 60.0,
        ioWrite: 0,
        state: "running",
        uptime: "20m",
        dangerScore: 0.5,
        verdict: "suspicious",
        reason: "Decompression using all cores, feeding disk write pipeline.",
      },
      {
        pid: 3384,
        ppid: 1842,
        name: "claude-agent",
        cpu: 0.5,
        memory: 512,
        ioRead: 0.2,
        ioWrite: 0.1,
        state: "sleeping",
        uptime: "45m",
        dangerScore: 0.1,
        verdict: "safe",
        reason: "Agent idle, waiting for dev server response.",
      },
    ],
    resources: {
      cpuCores: 8,
      cpuUsage: 55,
      ramTotal: 16384,
      ramUsed: 8900,
      swapTotal: 4096,
      swapUsed: 200,
      loadAvg: [6.8, 5.2, 3.1],
      diskRead: 370.0,
      diskWrite: 450.0,
    },
  },
  {
    id: "triage-kill",
    label: "Triage & Kill",
    description:
      "Practice the full triage workflow: identify, score, confirm, and kill problematic processes.",
    terminalLines: [
      "$ pt",
      "Process Triage v2.4 -- scanning 167 processes",
      "\x1b[31m!! 2 processes recommended for termination\x1b[0m",
      "\x1b[33m!! 1 suspicious process flagged\x1b[0m",
      "",
      "$ pt run",
      "Plan: SIGTERM PID 7720 (npm install). Approve? [y/N] y",
      "SIGTERM sent. Waiting 5s for graceful exit...",
      "Process 7720 terminated.",
    ],
    processes: [
      {
        pid: 1842,
        ppid: 1,
        name: "node (next-dev)",
        cpu: 12.3,
        memory: 284,
        ioRead: 2.0,
        ioWrite: 0.8,
        state: "running",
        uptime: "2h",
        dangerScore: 0.1,
        verdict: "safe",
        reason: "Active dev server. Recently accessed filesystem.",
      },
      {
        pid: 7720,
        ppid: 1,
        name: "npm install",
        cpu: 88.2,
        memory: 1740,
        ioRead: 25.0,
        ioWrite: 45.0,
        state: "running",
        uptime: "47m",
        dangerScore: 0.82,
        verdict: "kill",
        reason: "Running 47 minutes (expected <5min). Likely hung on network or lock.",
      },
      {
        pid: 9471,
        ppid: 1,
        name: "python3 <defunct>",
        cpu: 0.0,
        memory: 0,
        ioRead: 0,
        ioWrite: 0,
        state: "zombie",
        uptime: "3d 8h",
        dangerScore: 0.95,
        verdict: "kill",
        reason: "Zombie process. Parent exited without wait(). Wasting PID slot.",
      },
      {
        pid: 3384,
        ppid: 1842,
        name: "claude-agent",
        cpu: 34.7,
        memory: 512,
        ioRead: 1.5,
        ioWrite: 3.8,
        state: "running",
        uptime: "45m",
        dangerScore: 0.08,
        verdict: "safe",
        reason: "Actively processing. IPC heartbeat every 2s. High CPU expected.",
      },
      {
        pid: 5519,
        ppid: 1,
        name: "sleep 99999",
        cpu: 0.0,
        memory: 2,
        ioRead: 0,
        ioWrite: 0,
        state: "sleeping",
        uptime: "5d",
        dangerScore: 0.88,
        verdict: "kill",
        reason: "Orphaned sleep. No parent, no session. Leftover garbage.",
      },
      {
        pid: 2201,
        ppid: 1,
        name: "postgres",
        cpu: 2.1,
        memory: 156,
        ioRead: 5.0,
        ioWrite: 3.0,
        state: "sleeping",
        uptime: "14d",
        dangerScore: 0.05,
        verdict: "safe",
        reason: "Protected system service. Active connections.",
      },
    ],
    resources: {
      cpuCores: 8,
      cpuUsage: 62,
      ramTotal: 16384,
      ramUsed: 8200,
      swapTotal: 4096,
      swapUsed: 512,
      loadAvg: [4.2, 3.5, 2.8],
      diskRead: 33.5,
      diskWrite: 52.6,
    },
  },
];

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const VERDICT: Record<SimProcess["verdict"], { label: string; tone: string }> = {
  safe: { label: "Safe", tone: "text-green" },
  suspicious: { label: "Suspicious", tone: "text-amber" },
  kill: { label: "Kill Recommended", tone: "text-destructive" },
};

const STATE: Record<SimProcess["state"], { letter: string; tone: string }> = {
  running: { letter: "R", tone: "text-green" },
  sleeping: { letter: "S", tone: "text-muted-foreground" },
  zombie: { letter: "Z", tone: "text-destructive" },
  "disk-wait": { letter: "D", tone: "text-amber" },
};

function dangerTone(score: number): { bar: string; text: string } {
  if (score >= 0.7) return { bar: "bg-destructive", text: "text-destructive" };
  if (score >= 0.4) return { bar: "bg-amber", text: "text-amber" };
  return { bar: "bg-green", text: "text-green" };
}

function meterTone(pct: number): string {
  if (pct >= 90) return "bg-destructive";
  if (pct >= 70) return "bg-amber";
  return "bg-green";
}

function formatMem(mb: number): string {
  if (mb >= 1024) return `${(mb / 1024).toFixed(1)}G`;
  return `${mb}M`;
}

function formatIO(mbps: number): string {
  if (mbps >= 100) return `${mbps.toFixed(0)}`;
  if (mbps >= 1) return `${mbps.toFixed(1)}`;
  return `${mbps.toFixed(2)}`;
}

/** pt colours its warnings with ANSI codes; show the colour, not the code. */
function terminalLine(line: string): { text: string; tone: string } {
  if (line.startsWith("\x1b[31m")) return { text: line.slice(5, -4), tone: "text-destructive" };
  if (line.startsWith("\x1b[33m")) return { text: line.slice(5, -4), tone: "text-amber" };
  if (line.startsWith("$")) return { text: line, tone: "text-foreground" };
  if (line.includes("Recommendation")) return { text: line, tone: "text-amber" };
  if (/terminated|nominal/.test(line)) return { text: line, tone: "text-green" };
  return { text: line || "\u00A0", tone: "text-muted-foreground" };
}

/** Parents first, each followed by its children one level deeper. */
function processTree(processes: SimProcess[]): { proc: SimProcess; depth: number }[] {
  const branch = (proc: SimProcess, depth: number): { proc: SimProcess; depth: number }[] => [
    { proc, depth },
    ...processes
      .filter((p) => p.ppid === proc.pid && p.pid !== proc.pid)
      .flatMap((child) => branch(child, depth + 1)),
  ];
  return processes
    .filter((p) => !processes.some((parent) => parent.pid === p.ppid))
    .flatMap((root) => branch(root, 0));
}

function ResourceMeter({ label, pct, detail }: { label: string; pct: number; detail: string }) {
  return (
    <div className="col-span-2 sm:col-span-1">
      <dt className="text-muted-foreground">{label}</dt>
      <dd>
        <span className="font-mono font-bold text-foreground">{pct.toFixed(0)}%</span>
        <span className="my-1.5 block h-1 bg-border">
          <span className={cn("block h-full", meterTone(pct))} style={{ width: `${pct}%` }} />
        </span>
        <span className="block font-mono text-xs text-muted-foreground">{detail}</span>
      </dd>
    </div>
  );
}

const STEP_BUTTON =
  "flex size-11 items-center justify-center rounded-md text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-40";

/** On a phone the process name takes its own line above the numbers. */
const PROCESS_ROW =
  "grid grid-cols-[2.75rem_1rem_repeat(3,minmax(0,1fr))_3.5rem] items-center gap-x-2 px-4 text-xs sm:grid-cols-[2.75rem_1rem_minmax(0,1fr)_3.5rem_3.5rem_3.5rem_7rem] sm:gap-x-3 sm:px-5";

// ---------------------------------------------------------------------------
// Main Interactive Dashboard
// ---------------------------------------------------------------------------

function InteractiveProcessTriageDashboard() {
  const [step, setStep] = useState(0);
  const [selectedPid, setSelectedPid] = useState<number | null>(null);
  const [killedPids, setKilledPids] = useState<Set<number>>(() => new Set());
  const [killDialogPid, setKillDialogPid] = useState<number | null>(null);
  const [triageRunning, setTriageRunning] = useState(false);
  const [scoredCount, setScoredCount] = useState(0);
  const [triageDone, setTriageDone] = useState(false);
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const scenario = SCENARIOS[step];
  const totalSteps = SCENARIOS.length;

  const clearTimers = useCallback(() => {
    timersRef.current.forEach(clearTimeout);
    timersRef.current = [];
  }, []);

  // Cleanup timers on unmount
  useEffect(() => clearTimers, [clearTimers]);

  const resetScenarioState = useCallback(() => {
    clearTimers();
    setSelectedPid(null);
    setKilledPids(new Set());
    setKillDialogPid(null);
    setTriageRunning(false);
    setScoredCount(0);
    setTriageDone(false);
  }, [clearTimers]);

  const goToStep = useCallback(
    (newStep: number) => {
      resetScenarioState();
      setStep(newStep);
    },
    [resetScenarioState],
  );

  const runTriage = useCallback(() => {
    if (triageRunning || triageDone) return;
    resetScenarioState();
    setTriageRunning(true);

    const procs = SCENARIOS[step].processes;
    procs.forEach((_, i) => {
      timersRef.current.push(setTimeout(() => setScoredCount(i + 1), (i + 1) * 400));
    });
    timersRef.current.push(
      setTimeout(
        () => {
          setTriageRunning(false);
          setTriageDone(true);
        },
        procs.length * 400 + 350,
      ),
    );
  }, [step, triageRunning, triageDone, resetScenarioState]);

  const handleKillConfirm = useCallback(() => {
    if (killDialogPid === null) return;
    setKilledPids((prev) => {
      const next = new Set(prev);
      next.add(killDialogPid);
      return next;
    });
    setKillDialogPid(null);
    setSelectedPid(null);
  }, [killDialogPid]);

  const sortedProcesses = [...scenario.processes].sort((a, b) => b.dangerScore - a.dangerScore);
  const countOf = (verdict: SimProcess["verdict"]) =>
    scenario.processes.filter((p) => p.verdict === verdict).length;
  const res = scenario.resources;

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">Process Triage Dashboard</h3>
        <p className="mt-1 text-sm text-muted-foreground">
          Navigate scenarios to see how PT diagnoses different system states
        </p>
      </div>

      {/* Scenarios */}
      <div className="flex overflow-x-auto border-b border-border px-1 sm:px-2">
        {SCENARIOS.map((s, i) => (
          <button
            key={s.id}
            type="button"
            onClick={() => goToStep(i)}
            aria-label={`Scenario ${i + 1}: ${s.label}`}
            aria-pressed={i === step}
            className={cn(
              "min-h-11 shrink-0 border-b-2 px-3 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              i === step
                ? "border-primary font-semibold text-foreground"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            {s.label}
          </button>
        ))}
      </div>

      <div className="flex items-start justify-between gap-4 border-b border-border py-2 pl-4 pr-2 sm:pl-5">
        <div className="py-2 text-sm leading-relaxed">
          <p className="font-semibold text-foreground">
            {scenario.label}{" "}
            <span className="ml-1 text-xs font-normal text-muted-foreground">
              Step {step + 1}/{totalSteps}
            </span>
          </p>
          <p className="text-muted-foreground">{scenario.description}</p>
        </div>
        <div className="flex shrink-0">
          <button
            type="button"
            onClick={() => goToStep(Math.max(0, step - 1))}
            aria-label="Previous scenario"
            disabled={step === 0}
            className={STEP_BUTTON}
          >
            <ChevronLeft className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={() => goToStep(Math.min(totalSteps - 1, step + 1))}
            aria-label="Next scenario"
            disabled={step === totalSteps - 1}
            className={STEP_BUTTON}
          >
            <ChevronRight className="size-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      {/* System resources */}
      <div className="px-4 py-4 sm:px-5">
        <p className="text-sm font-semibold text-foreground">System Resources</p>
        <dl className="mt-3 grid grid-cols-6 gap-x-5 gap-y-4 text-sm sm:grid-cols-5 sm:gap-x-6">
          <ResourceMeter label="CPU" pct={res.cpuUsage} detail={`${res.cpuCores} cores`} />
          <ResourceMeter
            label="RAM"
            pct={(res.ramUsed / res.ramTotal) * 100}
            detail={`${formatMem(res.ramUsed)}/${formatMem(res.ramTotal)}`}
          />
          <ResourceMeter
            label="Swap"
            pct={(res.swapUsed / res.swapTotal) * 100}
            detail={`${formatMem(res.swapUsed)}/${formatMem(res.swapTotal)}`}
          />
          <div className="col-span-3 sm:col-span-1">
            <dt className="text-muted-foreground">Load Avg</dt>
            <dd className="mt-0.5 font-mono text-xs leading-5 text-foreground">
              {res.loadAvg.map((v) => v.toFixed(2)).join(" ")}
            </dd>
          </div>
          <div className="col-span-3 sm:col-span-1">
            <dt className="text-muted-foreground">Disk I/O</dt>
            <dd className="mt-0.5 font-mono text-xs leading-5 text-foreground">
              {formatIO(res.diskRead)} MB/s read
              <br />
              {formatIO(res.diskWrite)} MB/s write
            </dd>
          </div>
        </dl>
      </div>

      {/* Triage */}
      <div className="flex min-h-[4.75rem] flex-wrap items-center gap-x-5 gap-y-3 border-t border-border px-4 py-4 sm:px-5">
        {triageDone ? (
          <>
            <Button variant="outline" disableMotion onClick={resetScenarioState}>
              <RotateCcw aria-hidden="true" />
              Re-run
            </Button>
            <p className="flex flex-wrap gap-x-4 gap-y-1 text-sm">
              <span className="text-green">Safe: {countOf("safe")}</span>
              <span className="text-amber">Suspicious: {countOf("suspicious")}</span>
              <span className="text-destructive">Kill: {countOf("kill")}</span>
              {killedPids.size > 0 && (
                <span className="text-foreground">Killed: {killedPids.size}</span>
              )}
            </p>
          </>
        ) : triageRunning ? (
          <p className="text-sm text-muted-foreground">
            Scoring processes{" "}
            <span className="font-mono text-foreground">
              {scoredCount}/{scenario.processes.length}
            </span>
          </p>
        ) : (
          <Button disableMotion className="max-sm:w-full" onClick={runTriage}>
            <Crosshair aria-hidden="true" />
            Run Triage
          </Button>
        )}
      </div>

      {/* Process table */}
      <div className="border-t border-border">
        <div className={cn(PROCESS_ROW, "py-2 text-muted-foreground")}>
          <span>PID</span>
          <span>S</span>
          <span className="max-sm:hidden">Process</span>
          <span className="text-right">CPU%</span>
          <span className="text-right">MEM</span>
          <span className="text-right">I/O</span>
          <span className="text-right">Danger</span>
        </div>

        <ul className="divide-y divide-border border-t border-border">
          {sortedProcesses.map((proc, i) => {
            const isScored = triageDone || i < scoredCount;
            const isKilled = killedPids.has(proc.pid);
            const isSelected = selectedPid === proc.pid && isScored && !isKilled;
            const danger = dangerTone(proc.dangerScore);
            const io = proc.ioRead + proc.ioWrite;

            return (
              <li key={proc.pid}>
                <button
                  type="button"
                  aria-expanded={isSelected}
                  disabled={!isScored || isKilled}
                  onClick={() => {
                    setKillDialogPid(null);
                    setSelectedPid(isSelected ? null : proc.pid);
                  }}
                  className={cn(
                    PROCESS_ROW,
                    "min-h-11 w-full py-2 text-left font-mono text-muted-foreground transition-colors enabled:hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                    isSelected && "bg-muted",
                  )}
                >
                  <span>{proc.pid}</span>
                  <span className={cn("font-bold", STATE[proc.state].tone)}>
                    {STATE[proc.state].letter}
                  </span>
                  <span className="flex min-w-0 items-center gap-2 max-sm:order-first max-sm:col-span-full max-sm:mb-0.5">
                    <span className={cn("truncate", isKilled ? "line-through" : "text-foreground")}>
                      {proc.name}
                    </span>
                    {isKilled && <span className="font-bold text-destructive">KILLED</span>}
                  </span>
                  <span className={cn("text-right", proc.cpu > 50 && "text-destructive")}>
                    {proc.cpu.toFixed(1)}
                  </span>
                  <span className={cn("text-right", proc.memory > 2000 && "text-amber")}>
                    {formatMem(proc.memory)}
                  </span>
                  <span className="text-right">{io > 0 ? formatIO(io) : "-"}</span>
                  <span className="flex items-center justify-end gap-2">
                    <span className="h-1.5 flex-1 bg-border max-sm:hidden">
                      <span
                        className={cn("block h-full transition-[width]", danger.bar)}
                        style={{ width: isScored ? `${proc.dangerScore * 100}%` : "0%" }}
                      />
                    </span>
                    <span className={cn("w-5 text-right", isScored && danger.text)}>
                      {isScored ? (proc.dangerScore * 100).toFixed(0) : "--"}
                    </span>
                  </span>
                </button>

                {isSelected && (
                  <ProcessDetail
                    proc={proc}
                    isConfirming={killDialogPid === proc.pid}
                    onKill={() => setKillDialogPid(proc.pid)}
                    onConfirm={handleKillConfirm}
                    onCancel={() => setKillDialogPid(null)}
                  />
                )}
              </li>
            );
          })}
        </ul>
        <p className="border-t border-border px-4 py-2.5 text-xs text-muted-foreground sm:px-5">
          S is the process state: R running, S sleeping, D disk wait, Z zombie. I/O is in MB/s.
        </p>
      </div>

      {/* Process tree and terminal */}
      <div className="grid gap-x-8 gap-y-5 border-t border-border px-4 py-4 sm:px-5 md:grid-cols-2">
        <div className="min-w-0">
          <p className="text-sm font-semibold text-foreground">Process Tree</p>
          <ul className="mt-2 space-y-1 font-mono text-xs">
            {processTree(scenario.processes).map(({ proc, depth }) => (
              <li
                key={proc.pid}
                className="flex gap-2"
                style={{ paddingLeft: `${Math.max(depth - 1, 0) * 1.5}rem` }}
              >
                {depth > 0 && (
                  <span aria-hidden="true" className="text-muted-foreground">
                    {"\u2514\u2500"}
                  </span>
                )}
                <span className={cn("font-bold", STATE[proc.state].tone)}>
                  {STATE[proc.state].letter}
                </span>
                <span className="text-muted-foreground">{proc.pid}</span>
                <span className="min-w-0 truncate text-foreground">{proc.name}</span>
              </li>
            ))}
          </ul>
        </div>

        <div className="min-w-0">
          <p className="text-sm font-semibold text-foreground">Terminal</p>
          <div className="mt-2 rounded-md bg-background p-3 font-mono text-xs leading-relaxed [overflow-wrap:anywhere]">
            {scenario.terminalLines.map((line, i) => {
              const { text, tone } = terminalLine(line);
              return (
                <p key={i} className={tone}>
                  {text}
                </p>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Selected process: evidence, then the kill confirmation in the same place
// ---------------------------------------------------------------------------

function ProcessDetail({
  proc,
  isConfirming,
  onKill,
  onConfirm,
  onCancel,
}: {
  proc: SimProcess;
  isConfirming: boolean;
  onKill: () => void;
  onConfirm: () => void;
  onCancel: () => void;
}) {
  const verdict = VERDICT[proc.verdict];

  return (
    <div className="space-y-3 border-t border-border px-4 py-4 text-sm sm:px-5">
      <p className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <span className={cn("font-semibold", verdict.tone)}>{verdict.label}</span>
        <span className="font-mono text-xs text-muted-foreground">
          Score: {(proc.dangerScore * 100).toFixed(0)} | Uptime: {proc.uptime} | PPID: {proc.ppid}
        </span>
      </p>
      <p className="leading-relaxed text-foreground">{proc.reason}</p>
      <DetailList
        items={[
          ["CPU", `${proc.cpu.toFixed(1)}%`],
          ["Memory", formatMem(proc.memory)],
          ["I/O Read", `${formatIO(proc.ioRead)} MB/s`],
          ["I/O Write", `${formatIO(proc.ioWrite)} MB/s`],
        ]}
      />

      {proc.verdict !== "safe" && !isConfirming && (
        <Button
          variant="outline"
          disableMotion
          className="border-destructive text-destructive"
          onClick={onKill}
        >
          <Skull aria-hidden="true" />
          Kill Process
        </Button>
      )}

      {isConfirming && (
        <div className="space-y-3 border-t border-border pt-3">
          <p>
            <span className="font-semibold text-destructive">Kill Process?</span>{" "}
            <span className="text-muted-foreground">This action cannot be undone</span>
          </p>
          <DetailList
            items={[
              ["PID", String(proc.pid)],
              ["Process", proc.name],
              ["Signal", "SIGTERM (15)"],
              ["Fallback", "SIGKILL (9) after 5s"],
            ]}
          />
          {proc.state === "zombie" && (
            <p className="leading-relaxed text-amber">
              Zombie processes cannot be killed directly. PT will signal the parent process (PID{" "}
              {proc.ppid}) instead.
            </p>
          )}
          <div className="flex gap-2">
            <Button variant="outline" disableMotion className="max-sm:flex-1" onClick={onCancel}>
              Cancel
            </Button>
            <Button
              variant="outline"
              disableMotion
              className="border-destructive text-destructive max-sm:flex-1"
              onClick={onConfirm}
            >
              <Skull aria-hidden="true" />
              Confirm Kill
            </Button>
          </div>
        </div>
      )}
    </div>
  );
}

function DetailList({ items }: { items: [string, string][] }) {
  return (
    <dl className="grid grid-cols-2 gap-x-6 gap-y-2 text-xs sm:grid-cols-4">
      {items.map(([label, value]) => (
        <div key={label}>
          <dt className="text-muted-foreground">{label}</dt>
          <dd className="font-mono text-foreground">{value}</dd>
        </div>
      ))}
    </dl>
  );
}
