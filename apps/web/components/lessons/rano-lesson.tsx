"use client";

import {
  BarChart3,
  Bug,
  ChevronLeft,
  ChevronRight,
  Eye,
  Filter,
  Network,
  Play,
  RotateCcw,
  Settings,
  Shield,
  Square,
  Terminal,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useInView, useReducedMotion } from "@/components/motion";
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
  InlineCode,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

const INTEGRATIONS = [
  ["RANO + CAUT", "RANO shows which endpoints were hit; CAUT shows the usage and cost"],
  ["RANO + CAAM", "Reconnect storms are a hint to check limits or switch accounts"],
  ["RANO + NTM", "Watch the sockets of every agent NTM spawns, children included"],
  ["RANO + Beads", "Track network issues as beads for follow-up"],
] as const;

export function RanoLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        See which endpoints your AI CLIs and their child processes connect to, without a proxy or
        code changes.
      </GoalBanner>

      {/* Section 1: What Is RANO */}
      <Section title="What Is RANO?" icon={<Network className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>RANO</Highlight> is a network observer purpose-built for AI coding CLIs. It
          polls <InlineCode>/proc</InlineCode> (or macOS libproc) to map the sockets held by Claude
          Code, Codex CLI, Gemini CLI and their child processes to a PID and a provider. It is not a
          proxy and never sees request or response bodies.
        </Paragraph>
        <Paragraph>
          When agents behave unexpectedly, RANO shows which endpoints they connect to, how often
          they reconnect, and which process or subprocess holds each socket.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Eye className="h-5 w-5" />}
            title="No Proxy"
            description="Polls /proc or libproc"
          />
          <FeatureCard
            icon={<BarChart3 className="h-5 w-5" />}
            title="Live Stats"
            description="Top providers, domains and IPs"
          />
          <FeatureCard
            icon={<Filter className="h-5 w-5" />}
            title="Smart Filtering"
            description="Provider tagging per socket"
          />
          <FeatureCard
            icon={<Bug className="h-5 w-5" />}
            title="SQLite History"
            description="report, diff and CSV/JSONL export"
          />
        </FeatureGrid>
      </Section>

      <InteractiveTrafficMonitor />

      <Divider />

      {/* Section 2: Quick Start */}
      <Section title="Quick Start" icon={<Terminal className="h-5 w-5" />} delay={0.15}>
        <Paragraph>Run it in a spare terminal while your agents work.</Paragraph>

        <CommandList
          commands={[
            {
              command: "rano",
              description: "Observe claude/codex/gemini and their children (Ctrl+C stops)",
            },
            { command: "rano --pattern codex --json", description: "Narrow to one CLI, emit JSON lines" },
            { command: "rano report --latest", description: "Summarize the latest session from SQLite" },
            { command: "rano status", description: "One-line activity summary for your prompt" },
          ]}
        />

        <TipBox variant="tip">
          With no flags RANO watches processes matching claude, codex and gemini (plus their
          descendants). Use <InlineCode>--pattern</InlineCode>, <InlineCode>--pid</InlineCode> or{" "}
          <InlineCode>--exclude-pattern</InlineCode> to change targets.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Session History */}
      <Section title="Session History" icon={<BarChart3 className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          Each run is logged to SQLite (<InlineCode>observer.sqlite</InlineCode> by default), so you
          can summarize, export, and compare sessions afterward.
        </Paragraph>

        <CodeBlock
          code={`# Summarize the latest session (providers, top domains/IPs)
rano report --latest

# Last 24 hours as JSON
rano report --since 24h --json

# Export one provider's events
rano export --format csv --provider anthropic > anthropic.csv

# Compare two sessions
rano diff --old <run-id> --new <run-id>`}
          filename="Session History"
        />

        <TipBox variant="info">
          RANO records connections, not tokens or payloads. Use CAUT for usage and cost.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Alerts and Retry Detection */}
      <Section title="Alerts and Retry Detection" icon={<Bug className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          When an agent behaves unexpectedly, turn on the live checks that match the symptom.
        </Paragraph>

        <CodeBlock
          code={`# Live stats including UDP and listening sockets
rano --preset verbose

# Warn on reconnect storms
rano --pattern claude --retry-threshold 5 --retry-window-ms 30000

# Alert on long-lived connections
rano --alert-duration-ms 30000

# Single poll, then exit
rano --once --json`}
          filename="Live Checks"
        />

        <TipBox variant="warning">
          RANO records process command lines in SQLite, log files and exports. Use{" "}
          <InlineCode>--redact-cmdline</InlineCode> (or <InlineCode>--preset audit</InlineCode>) to
          mask recognizable secrets in argv before they&apos;re stored, or{" "}
          <InlineCode>--redact-cmdline all</InlineCode> to hide command lines entirely.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 5: Integration */}
      <Section title="Integration" icon={<Settings className="h-5 w-5" />} delay={0.3}>
        <dl className="divide-y divide-border border-y border-border">
          {INTEGRATIONS.map(([pair, use]) => (
            <div
              key={pair}
              className="grid gap-x-6 gap-y-0.5 py-3.5 sm:grid-cols-[9rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{pair}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{use}</dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Section 6: Best Practices */}
      <Section title="Best Practices" icon={<Shield className="h-5 w-5" />} delay={0.35}>
        <TipBox variant="tip">
          Run RANO during development to see which endpoints your agents and their subprocesses
          actually reach. You&apos;ll often spot redundant reconnects or hosts you didn&apos;t
          expect.
        </TipBox>

        <TipBox variant="warning">
          RANO samples by polling, so connections that open and close between polls can be missed.
          Hostnames come from reverse DNS by default (pcap mode adds DNS and TLS SNI), so a
          CDN-hosted API can appear under a CDN name or as a bare IP. Treat it as an observer, not a
          packet log; use tcpdump or Wireshark when you need every packet or the payloads.
        </TipBox>
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Interactive Socket Observer
// ---------------------------------------------------------------------------
// A simplified simulation of what RANO observes: sockets owned by monitored
// processes (and their children), tagged with a provider and the remote
// endpoint. RANO never sees request/response bodies, HTTP status codes, or
// tokens, and it never blocks or reroutes traffic. Log outputs below are real
// rano output formats (documentation-range IPs; multi-line outputs excerpted).

// --- Types ---

/** RANO tags each socket by the provider of the owning process (or its ancestor). */
type ProviderTag = "anthropic" | "openai" | "google" | "unknown";
type PacketType = ProviderTag | "flagged";

interface ObservedProcess {
  id: string;
  name: string;
  shortName: string;
  /** Parent in the monitored process tree. */
  parentId?: string;
  pid: number;
  provider: ProviderTag;
}

interface ObservedEndpoint {
  id: string;
  name: string;
  shortName: string;
}

interface SocketPacket {
  id: number;
  fromNode: string;
  toNode: string;
  type: PacketType;
  progress: number;
}

interface SocketFlow {
  from: string;
  to: string;
  type: PacketType;
}

interface AlertEvent {
  id: number;
  severity: "info" | "warning" | "critical";
  message: string;
  timestamp: string;
}

interface LogLine {
  id: number;
  command: string;
  output: string;
  type: "info" | "warning" | "error" | "success";
}

interface EndpointMetrics {
  nodeId: string;
  /** Endpoint episodes observed this session. */
  connects: number;
  /** Sockets open in the latest poll. */
  active: number;
  status: "ok" | "flagged" | "idle";
}

interface Scenario {
  id: string;
  title: string;
  description: string;
  metrics: EndpointMetrics[];
  alerts: AlertEvent[];
  logs: LogLine[];
  flows: SocketFlow[];
}

// --- Constants ---

const PROCESSES: ObservedProcess[] = [
  {
    id: "claude",
    name: "claude (Claude Code)",
    shortName: "claude",
    pid: 2000,
    provider: "anthropic",
  },
  {
    id: "claude-node",
    name: "node (child process of claude)",
    shortName: "node",
    parentId: "claude",
    pid: 2047,
    provider: "anthropic",
  },
  {
    id: "codex",
    name: "codex (Codex CLI)",
    shortName: "codex",
    pid: 3100,
    provider: "openai",
  },
  {
    id: "codex-curl",
    name: "curl (codex → bash → curl)",
    shortName: "curl",
    parentId: "codex",
    pid: 3188,
    provider: "openai",
  },
  {
    id: "gemini",
    name: "gemini (Gemini CLI)",
    shortName: "gemini",
    pid: 4200,
    provider: "google",
  },
];

const ENDPOINTS: ObservedEndpoint[] = [
  { id: "api-anthropic", name: "api.anthropic.com", shortName: "api.anthropic.com" },
  { id: "api-openai", name: "api.openai.com", shortName: "api.openai.com" },
  {
    id: "googleapis",
    name: "generativelanguage.googleapis.com",
    shortName: "…googleapis.com",
  },
  { id: "github", name: "github.com", shortName: "github.com" },
  { id: "unresolved", name: "203.0.113.42 (no hostname)", shortName: "203.0.113.42" },
];

const PACKET_TONES: Record<PacketType, { text: string; dot: string; line: string }> = {
  anthropic: { text: "text-amber", dot: "bg-amber", line: "stroke-amber" },
  openai: { text: "text-green", dot: "bg-green", line: "stroke-green" },
  google: { text: "text-primary", dot: "bg-primary", line: "stroke-primary" },
  unknown: {
    text: "text-muted-foreground",
    dot: "bg-muted-foreground",
    line: "stroke-muted-foreground",
  },
  flagged: { text: "text-destructive", dot: "bg-destructive", line: "stroke-destructive" },
};

const SEVERITY_TONE: Record<AlertEvent["severity"], string> = {
  info: "text-muted-foreground",
  warning: "text-amber",
  critical: "text-destructive",
};

const LOG_TONE: Record<LogLine["type"], string> = {
  info: "text-muted-foreground",
  warning: "text-amber",
  error: "text-destructive",
  success: "text-green",
};

function makeScenarios(): Scenario[] {
  return [
    {
      id: "baseline",
      title: "Default Observation",
      description:
        "With no flags, RANO polls for processes matching claude, codex and gemini, follows their children, and tags every socket with a provider and remote endpoint.",
      metrics: [
        { nodeId: "api-anthropic", connects: 24, active: 3, status: "ok" },
        { nodeId: "api-openai", connects: 11, active: 1, status: "ok" },
        { nodeId: "googleapis", connects: 6, active: 1, status: "ok" },
        { nodeId: "github", connects: 0, active: 0, status: "idle" },
        { nodeId: "unresolved", connects: 0, active: 0, status: "idle" },
      ],
      alerts: [],
      logs: [
        {
          id: 1,
          command: "rano",
          output:
            "2026-11-25T14:24:02Z | + connect | anthropic | pid=2000 | claude | tcp | 10.0.0.5:51022 <-> 198.51.100.7:443 | domain=api.anthropic.com",
          type: "success",
        },
        {
          id: 2,
          command: "rano --pattern codex",
          output:
            "2026-11-25T14:24:05Z | + connect | openai | pid=3100 | codex | tcp | 10.0.0.5:51040 <-> 198.51.100.20:443 | domain=api.openai.com",
          type: "info",
        },
        {
          id: 3,
          command: "rano status",
          output: "5 active | anthropic:24 openai:11",
          type: "info",
        },
      ],
      flows: [
        { from: "claude", to: "api-anthropic", type: "anthropic" },
        { from: "claude-node", to: "api-anthropic", type: "anthropic" },
        { from: "codex", to: "api-openai", type: "openai" },
        { from: "gemini", to: "googleapis", type: "google" },
      ],
    },
    {
      id: "retry-storm",
      title: "Retry Storm",
      description:
        "Claude Code reconnects to the same endpoint again and again, a common sign of rate limiting or a flaky network. RANO sees the reconnects, not the HTTP status codes behind them.",
      metrics: [
        { nodeId: "api-anthropic", connects: 52, active: 2, status: "flagged" },
        { nodeId: "api-openai", connects: 11, active: 1, status: "ok" },
        { nodeId: "googleapis", connects: 6, active: 1, status: "ok" },
        { nodeId: "github", connects: 0, active: 0, status: "idle" },
        { nodeId: "unresolved", connects: 0, active: 0, status: "idle" },
      ],
      alerts: [
        {
          id: 1,
          severity: "warning",
          message: "Retry pattern: 5 connections to api.anthropic.com:443 in 30s",
          timestamp: "14:25:03",
        },
        {
          id: 2,
          severity: "warning",
          message: "Retry pattern: 7 connections to api.anthropic.com:443 in 30s",
          timestamp: "14:25:41",
        },
      ],
      logs: [
        {
          id: 1,
          command: "rano --pattern claude --retry-threshold 5 --retry-window-ms 30000",
          output: "⚠ Retry pattern: 5 connections to api.anthropic.com:443 in 30s",
          type: "warning",
        },
        {
          id: 2,
          command: "rano --pattern claude --json --retry-threshold 5 --retry-window-ms 30000",
          output: '{"type":"retry_warning","count":5,"endpoint":"198.51.100.7:443","window_seconds":30}',
          type: "warning",
        },
        {
          id: 3,
          command:
            "rano export --format jsonl --since 1h | jq -c 'select(.retry_count) | {ts, domain, retry_count}'",
          output:
            '{"ts":"2026-11-25T14:25:03Z","domain":"api.anthropic.com","retry_count":5}\n{"ts":"2026-11-25T14:25:41Z","domain":"api.anthropic.com","retry_count":7}',
          type: "info",
        },
      ],
      flows: [
        { from: "claude", to: "api-anthropic", type: "flagged" },
        { from: "claude", to: "api-anthropic", type: "flagged" },
        { from: "claude", to: "api-anthropic", type: "anthropic" },
        { from: "codex", to: "api-openai", type: "openai" },
        { from: "gemini", to: "googleapis", type: "google" },
      ],
    },
    {
      id: "unexpected-endpoint",
      title: "Unexpected Endpoint",
      description:
        "A shell spawned by Codex runs curl against an address with no hostname. RANO attributes the socket to curl, tags it openai (inherited from its codex ancestor), and can show the full process chain.",
      metrics: [
        { nodeId: "api-anthropic", connects: 24, active: 3, status: "ok" },
        { nodeId: "api-openai", connects: 12, active: 1, status: "ok" },
        { nodeId: "googleapis", connects: 6, active: 1, status: "ok" },
        { nodeId: "github", connects: 0, active: 0, status: "idle" },
        { nodeId: "unresolved", connects: 2, active: 1, status: "flagged" },
      ],
      alerts: [
        {
          id: 1,
          severity: "warning",
          message: "unknown_domain | unresolved: 203.0.113.42 | pid=3188 | curl",
          timestamp: "14:26:12",
        },
      ],
      logs: [
        {
          id: 1,
          command: "rano --pattern codex --alert-unknown-domain",
          output:
            "[ALERT] 2026-11-25T14:26:12Z | WARNING | unknown_domain | unresolved: 203.0.113.42 | pid=3188 | curl | tcp | 10.0.0.5:40112 -> 203.0.113.42:443",
          type: "warning",
        },
        {
          id: 2,
          command: "rano --pattern codex --show-ancestry",
          output:
            "2026-11-25T14:26:12Z | + connect | openai | ... → bash(3150) → curl(3188) | tcp | 10.0.0.5:40112 <-> 203.0.113.42:443 | domain=unknown",
          type: "info",
        },
        {
          id: 3,
          command:
            "rano export --format jsonl --since 1h | jq -r 'select(.comm == \"curl\") | .ancestry_path'",
          output: "systemd:1,tmux:1600,bash:1700,codex:3100,bash:3150,curl:3188",
          type: "info",
        },
      ],
      flows: [
        { from: "codex-curl", to: "unresolved", type: "flagged" },
        { from: "codex", to: "api-openai", type: "openai" },
        { from: "claude", to: "api-anthropic", type: "anthropic" },
        { from: "gemini", to: "googleapis", type: "google" },
      ],
    },
    {
      id: "long-lived",
      title: "Long-Lived Connection",
      description:
        "A streaming response keeps a Codex socket open for 45 seconds. With --alert-duration-ms, RANO flags endpoint episodes that close after more than the threshold.",
      metrics: [
        { nodeId: "api-anthropic", connects: 26, active: 2, status: "ok" },
        { nodeId: "api-openai", connects: 14, active: 1, status: "flagged" },
        { nodeId: "googleapis", connects: 7, active: 1, status: "ok" },
        { nodeId: "github", connects: 0, active: 0, status: "idle" },
        { nodeId: "unresolved", connects: 0, active: 0, status: "idle" },
      ],
      alerts: [
        {
          id: 1,
          severity: "warning",
          message: "long_duration | 45120ms > 30000ms | pid=3100 | codex",
          timestamp: "14:27:30",
        },
      ],
      logs: [
        {
          id: 1,
          command: "rano --alert-duration-ms 30000",
          output:
            "[ALERT] 2026-11-25T14:27:30Z | WARNING | long_duration | 45120ms > 30000ms | pid=3100 | codex | tcp | 10.0.0.5:52144 -> 198.51.100.20:443",
          type: "warning",
        },
        {
          id: 2,
          command: "rano --pattern codex",
          output:
            "2026-11-25T14:27:30Z | - close | openai | pid=3100 | codex | tcp | 10.0.0.5:52144 <-> 198.51.100.20:443 | domain=api.openai.com dur=45120ms",
          type: "info",
        },
        {
          id: 3,
          command: "rano report --latest",
          output: "Close durations: avg=2139.535ms max=45120ms samples=43",
          type: "info",
        },
      ],
      flows: [
        { from: "codex", to: "api-openai", type: "flagged" },
        { from: "claude", to: "api-anthropic", type: "anthropic" },
        { from: "claude-node", to: "api-anthropic", type: "anthropic" },
        { from: "gemini", to: "googleapis", type: "google" },
      ],
    },
    {
      id: "live-stats",
      title: "Live Stats Views",
      description:
        "While the monitor runs, RANO prints bar charts of observations by provider, domain, port or process. Here a curl child of Codex also reaches github.com.",
      metrics: [
        { nodeId: "api-anthropic", connects: 42, active: 3, status: "ok" },
        { nodeId: "api-openai", connects: 18, active: 1, status: "ok" },
        { nodeId: "googleapis", connects: 6, active: 1, status: "ok" },
        { nodeId: "github", connects: 2, active: 1, status: "ok" },
        { nodeId: "unresolved", connects: 0, active: 0, status: "idle" },
      ],
      alerts: [],
      logs: [
        {
          id: 1,
          command: "rano --preset live",
          output: "Live Stats [provider]\n  anthropic  | ████████████████████ 42 (domains=1, ips=2)",
          type: "info",
        },
        {
          id: 2,
          command: "rano --stats-view process --stats-top 3",
          output:
            "Live Stats [process]\n      30 ████████████████████ claude\n      18 ████████████         codex\n      12 ████████             node",
          type: "info",
        },
        {
          id: 3,
          command: "rano status --format '{active}/{total}'",
          output: "6/68",
          type: "success",
        },
      ],
      flows: [
        { from: "claude", to: "api-anthropic", type: "anthropic" },
        { from: "claude-node", to: "api-anthropic", type: "anthropic" },
        { from: "codex", to: "api-openai", type: "openai" },
        { from: "codex-curl", to: "github", type: "openai" },
        { from: "gemini", to: "googleapis", type: "google" },
      ],
    },
    {
      id: "history",
      title: "Report, Export & Diff",
      description:
        "The session has ended, so nothing is live. Its history is in SQLite (observer.sqlite by default): summarize it, export CSV or JSONL, or diff it against an earlier session.",
      metrics: [
        { nodeId: "api-anthropic", connects: 42, active: 0, status: "idle" },
        { nodeId: "api-openai", connects: 18, active: 0, status: "idle" },
        { nodeId: "googleapis", connects: 6, active: 0, status: "idle" },
        { nodeId: "github", connects: 2, active: 0, status: "idle" },
        { nodeId: "unresolved", connects: 0, active: 0, status: "idle" },
      ],
      alerts: [],
      logs: [
        {
          id: 1,
          command: "rano report --latest",
          output: "Events:  136 total (68 connects, 68 closes)",
          type: "info",
        },
        {
          id: 2,
          command:
            "rano export --format jsonl --run-id afternoon-audit | jq -r '.domain // \"unknown\"' | sort | uniq -c",
          output:
            "     84 api.anthropic.com\n     36 api.openai.com\n     12 generativelanguage.googleapis.com\n      4 github.com",
          type: "info",
        },
        {
          id: 3,
          command: "rano diff --old morning-audit --new afternoon-audit",
          output: "New Domains: (1 added)\n  + github.com\n\nNew Processes: (1 appeared)\n  + curl",
          type: "success",
        },
      ],
      flows: [],
    },
  ];
}

// ---------------------------------------------------------------------------
// Process → endpoint socket map
// ---------------------------------------------------------------------------

/** Both columns have five equal rows; a row's centre as a share of the height. */
const rowCentre = (nodes: { id: string }[], id: string) =>
  ((nodes.findIndex((n) => n.id === id) + 0.5) / nodes.length) * 100;

function SocketMap({
  scenario,
  packets,
  isPlaying,
}: {
  scenario: Scenario;
  packets: SocketPacket[];
  isPlaying: boolean;
}) {
  // One line per process and endpoint, flagged if any of its sockets are.
  const links = useMemo(() => {
    const byPath = new Map<string, SocketFlow>();
    for (const flow of scenario.flows) {
      const key = `${flow.from}->${flow.to}`;
      if (!byPath.has(key) || flow.type === "flagged") byPath.set(key, flow);
    }
    return [...byPath.values()];
  }, [scenario.flows]);

  return (
    <div className="grid grid-cols-[auto_minmax(0,1fr)_auto] gap-x-2 sm:gap-x-3">
      <ul aria-label="Monitored processes" className="grid grid-rows-5">
        {PROCESSES.map((process) => (
          <li
            key={process.id}
            title={process.name}
            className={cn(
              "flex h-14 flex-col justify-center font-mono text-xs leading-5",
              process.parentId && "pl-3",
            )}
          >
            <span className={PACKET_TONES[process.provider].text}>
              {process.parentId && <span className="text-muted-foreground">{"\u2514 "}</span>}
              {process.shortName}
            </span>
            <span className="text-muted-foreground">pid {process.pid}</span>
          </li>
        ))}
      </ul>

      <div aria-hidden="true" className="relative">
        <svg
          viewBox="0 0 100 100"
          preserveAspectRatio="none"
          className="absolute inset-0 h-full w-full"
        >
          {links.map((link) => (
            <line
              key={`${link.from}-${link.to}`}
              x1={0}
              y1={rowCentre(PROCESSES, link.from)}
              x2={100}
              y2={rowCentre(ENDPOINTS, link.to)}
              strokeWidth={1.5}
              strokeDasharray={isPlaying ? undefined : "4 4"}
              vectorEffect="non-scaling-stroke"
              className={PACKET_TONES[link.type].line}
            />
          ))}
        </svg>
        {packets.map((packet) => {
          const from = rowCentre(PROCESSES, packet.fromNode);
          const to = rowCentre(ENDPOINTS, packet.toNode);
          return (
            <span
              key={packet.id}
              className={cn(
                "absolute size-2 -translate-x-1/2 -translate-y-1/2 rounded-full",
                PACKET_TONES[packet.type].dot,
              )}
              style={{
                left: `${packet.progress * 100}%`,
                top: `${from + (to - from) * packet.progress}%`,
              }}
            />
          );
        })}
      </div>

      <ul aria-label="Remote endpoints" className="grid grid-rows-5">
        {ENDPOINTS.map((endpoint) => {
          const metric = scenario.metrics.find((m) => m.nodeId === endpoint.id);
          const status = metric?.status ?? "idle";
          return (
            <li
              key={endpoint.id}
              title={endpoint.name}
              className="flex h-14 flex-col justify-center text-xs leading-5 text-muted-foreground"
            >
              <span className="flex items-baseline justify-between gap-x-3">
                <span className={cn("font-mono", status !== "idle" && "text-foreground")}>
                  {endpoint.shortName}
                </span>
                <span
                  className={cn(
                    "max-sm:hidden",
                    status === "ok" && "text-green",
                    status === "flagged" && "text-destructive",
                  )}
                >
                  {status}
                </span>
              </span>
              <span className={cn(status === "flagged" && "max-sm:text-destructive")}>
                {metric?.connects ?? 0} connects, {metric?.active ?? 0} active
              </span>
            </li>
          );
        })}
      </ul>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Main Interactive Component
// ---------------------------------------------------------------------------

const PAGER_BUTTON =
  "flex h-11 flex-1 items-center justify-center gap-1.5 border-b-2 border-transparent text-sm text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-40 sm:flex-none sm:px-4";

function InteractiveTrafficMonitor() {
  const scenarios = useMemo(() => makeScenarios(), []);
  const [stepIndex, setStepIndex] = useState(0);
  const [isPlaying, setIsPlaying] = useState(false);
  const [packets, setPackets] = useState<SocketPacket[]>([]);
  const packetIdRef = useRef(0);
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { amount: 0.15 });
  const reduceMotion = useReducedMotion();
  // With reduced motion, Simulate lights the socket lines but sends no packets.
  const isMoving = isPlaying && inView && !reduceMotion;

  const activeScenario = scenarios[stepIndex];

  // Aggregate stats
  const aggStats = useMemo(() => {
    const metrics = activeScenario.metrics;
    const totalConnects = metrics.reduce((sum, m) => sum + m.connects, 0);
    const totalActive = metrics.reduce((sum, m) => sum + m.active, 0);
    const processCount = new Set(activeScenario.flows.map((f) => f.from)).size;
    const alertCount = activeScenario.alerts.length;
    return { totalConnects, totalActive, processCount, alertCount };
  }, [activeScenario]);

  // Spawn packets on a schedule
  const spawnPacket = useCallback(() => {
    const flows = activeScenario.flows;
    if (flows.length === 0) return;
    const flow = flows[Math.floor(Math.random() * flows.length)];
    packetIdRef.current += 1;
    const newPacket: SocketPacket = {
      id: packetIdRef.current,
      fromNode: flow.from,
      toNode: flow.to,
      type: flow.type,
      progress: 0,
    };
    setPackets((prev) => [...prev.slice(-20), newPacket]);
  }, [activeScenario.flows]);

  // Animation loop for packet progress
  useEffect(() => {
    if (!isMoving) return;

    let lastTick = 0;
    let frame = requestAnimationFrame(function animate(time: number) {
      const dt = lastTick === 0 ? 0 : (time - lastTick) / 1000;
      lastTick = time;
      setPackets((prev) =>
        prev.map((p) => ({ ...p, progress: p.progress + dt * 0.5 })).filter((p) => p.progress < 1),
      );
      frame = requestAnimationFrame(animate);
    });
    return () => cancelAnimationFrame(frame);
  }, [isMoving]);

  // Spawn packets periodically when playing
  useEffect(() => {
    if (!isMoving) return;

    // Spawn one immediately
    const id = setTimeout(() => spawnPacket(), 0);
    const interval = setInterval(() => {
      spawnPacket();
    }, 600);
    return () => {
      clearTimeout(id);
      clearInterval(interval);
    };
  }, [isMoving, spawnPacket]);

  const goToStep = useCallback((index: number) => {
    setStepIndex(index);
    setPackets([]);
  }, []);

  const handleReset = useCallback(() => {
    setIsPlaying(false);
    goToStep(0);
  }, [goToStep]);

  const handleTogglePlay = useCallback(() => {
    setIsPlaying((p) => !p);
    setPackets([]);
  }, []);

  return (
    <div ref={ref} className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="flex items-baseline justify-between gap-4 font-mono text-sm font-bold text-foreground">
          Socket Observer
          {isPlaying && <span className="text-xs text-destructive">LIVE</span>}
        </h3>
        <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
          Step through scenarios to see which sockets RANO attributes to which process, and the
          commands that surface them (simulated; RANO observes and reports, it never blocks)
        </p>
      </div>

      {/* Scenario stepper */}
      <div className="flex border-b border-border sm:px-1">
        <button
          type="button"
          onClick={() => goToStep(stepIndex - 1)}
          disabled={stepIndex === 0}
          className={PAGER_BUTTON}
        >
          <ChevronLeft className="size-4" aria-hidden="true" />
          <span className="max-sm:sr-only">Prev</span>
        </button>
        {scenarios.map((s, i) => (
          <button
            key={s.id}
            type="button"
            aria-label={`Scenario ${i + 1}: ${s.title}`}
            aria-current={i === stepIndex ? "step" : undefined}
            onClick={() => goToStep(i)}
            className={cn(
              PAGER_BUTTON,
              i === stepIndex && "border-primary font-semibold text-foreground",
            )}
          >
            {i + 1}
          </button>
        ))}
        <button
          type="button"
          onClick={() => goToStep(stepIndex + 1)}
          disabled={stepIndex === scenarios.length - 1}
          className={PAGER_BUTTON}
        >
          <span className="max-sm:sr-only">Next</span>
          <ChevronRight className="size-4" aria-hidden="true" />
        </button>
      </div>

      <div className="space-y-5 px-4 py-4 sm:px-5">
        <div className="flex flex-wrap items-start justify-between gap-x-6 gap-y-4">
          <div className="min-w-0 flex-1 basis-80 text-sm leading-relaxed">
            <p className="font-semibold text-foreground">
              Step {stepIndex + 1}: {activeScenario.title}
            </p>
            <p className="mt-1 text-muted-foreground">{activeScenario.description}</p>
          </div>
          <div className="flex gap-2 max-sm:w-full">
            <Button
              variant={isPlaying ? "outline" : "default"}
              disableMotion
              className="max-sm:flex-1"
              onClick={handleTogglePlay}
            >
              {isPlaying ? <Square aria-hidden="true" /> : <Play aria-hidden="true" />}
              {isPlaying ? "Stop" : "Simulate"}
            </Button>
            <Button
              variant="outline"
              disableMotion
              className="max-sm:flex-1"
              onClick={handleReset}
            >
              <RotateCcw aria-hidden="true" />
              Reset
            </Button>
          </div>
        </div>

        <dl className="grid grid-cols-2 gap-x-6 gap-y-3 border-t border-border pt-4 text-sm sm:grid-cols-4">
          {(
            [
              ["Connects", aggStats.totalConnects.toLocaleString()],
              ["Active", `${aggStats.totalActive} sockets`],
              ["Processes", `${aggStats.processCount}`],
              ["Alerts", `${aggStats.alertCount}`],
            ] as const
          ).map(([label, value]) => (
            <div key={label}>
              <dt className="text-muted-foreground">{label}</dt>
              <dd
                className={cn(
                  "font-mono font-bold",
                  label === "Alerts" && aggStats.alertCount > 0 ? "text-amber" : "text-foreground",
                )}
              >
                {value}
              </dd>
            </div>
          ))}
        </dl>

        <div className="border-t border-border pt-4">
          <div className="mb-2 flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1">
            <p className="text-sm font-semibold text-foreground">Process → Endpoint Sockets</p>
            <p className="flex flex-wrap gap-x-3 gap-y-1 text-xs text-muted-foreground">
              {Object.entries(PACKET_TONES).map(([type, tone]) => (
                <span key={type} className="flex items-center gap-1.5">
                  <span aria-hidden="true" className={cn("size-2 rounded-full", tone.dot)} />
                  {type}
                </span>
              ))}
            </p>
          </div>
          <SocketMap scenario={activeScenario} packets={packets} isPlaying={isPlaying} />
        </div>

        <div className="border-t border-border pt-4 text-sm">
          <p className="font-semibold text-foreground">Alerts &amp; Warnings</p>
          {activeScenario.alerts.length === 0 ? (
            <p className="mt-1 text-green">No alerts or warnings</p>
          ) : (
            <ul className="mt-2 space-y-1.5 text-xs leading-5">
              {activeScenario.alerts.map((alert) => (
                <li key={alert.id} className="font-mono [overflow-wrap:anywhere]">
                  <span className="text-muted-foreground">{alert.timestamp}</span>{" "}
                  <span className={SEVERITY_TONE[alert.severity]}>{alert.severity}</span>{" "}
                  <span className="text-foreground">{alert.message}</span>
                </li>
              ))}
            </ul>
          )}
        </div>

        <div className="border-t border-border pt-4">
          <p className="text-sm font-semibold text-foreground">RANO Command Log</p>
          <div className="mt-2 space-y-3 rounded-md bg-background p-3 font-mono text-xs leading-relaxed [overflow-wrap:anywhere]">
            {activeScenario.logs.map((log) => (
              <div key={log.id}>
                <p className="text-foreground">
                  <span className="text-green">$</span> {log.command}
                </p>
                <p className={cn("whitespace-pre-wrap", LOG_TONE[log.type])}>{log.output}</p>
              </div>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
}
