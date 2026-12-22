"use client";

import {
  BarChart3,
  Bot,
  Cpu,
  Eye,
  Layers,
  Loader2,
  Network,
  Play,
  RotateCcw,
  Star,
  TrendingUp,
} from "lucide-react";
import {
  type ReactNode,
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import { useInView } from "@/components/motion";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  DiagramScroller,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function BvLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Use BV to triage issues with graph-aware intelligence and coordinate multi-agent work
        through robot mode.
      </GoalBanner>

      {/* Section 1: What Is BV */}
      <Section title="What Is BV?" icon={<Eye className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>BV (Beads Viewer)</Highlight> is a high-performance Terminal UI for browsing,
          triaging, and analyzing issues tracked by the Beads system. While <code>br</code> manages
          the issue data, BV is your intelligence layer — computing dependency graphs, identifying
          bottlenecks, and giving AI agents structured triage recommendations.
        </Paragraph>
        <Paragraph>
          BV computes 9+ graph metrics over your issue dependency graph, including PageRank,
          betweenness centrality, HITS scores, eigenvector centrality, and k-core decomposition. It
          uses these to surface the highest-impact work items automatically.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Network className="h-5 w-5" />}
              title="Graph Metrics"
              description="PageRank, betweenness, HITS, eigenvector, k-core"
              gradient="from-violet-500/20 to-purple-500/20"
            />
            <FeatureCard
              icon={<Bot className="h-5 w-5" />}
              title="Robot Mode"
              description="40+ flags for AI agent automation"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<Layers className="h-5 w-5" />}
              title="TUI Dashboard"
              description="Split-view Kanban with live reload"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<TrendingUp className="h-5 w-5" />}
              title="Drift Detection"
              description="Baseline snapshots with threshold alerts"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <div className="mt-8">
        <InteractiveGraphTriage />
      </div>

      <Divider />

      {/* Section 2: Robot Triage — The Mega-Command */}
      <Section title="Robot Triage" icon={<Bot className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          The <Highlight>--robot-triage</Highlight> flag is BV&apos;s mega-command. It runs a
          two-phase analysis — first computing graph metrics, then combining them with status, age,
          and blocking relationships to produce a prioritized list of what to work on next.
        </Paragraph>

        <CodeBlock
          code={`# Full triage with all metrics (the main entry point)
bv --robot-triage

# Just get the single top recommendation
bv --robot-next

# Triage grouped by label (for multi-agent workload splitting)
bv --robot-triage-by-label

# Triage grouped by track
bv --robot-triage-by-track

# Scope triage to a specific label
bv --robot-triage --label "backend"`}
          filename="Robot Triage"
        />

        <TipBox variant="tip">
          Always use <code>bv --robot-triage</code> as your starting point — never run bare{" "}
          <code>bv</code> from an agent. The robot flags produce structured JSON that agents can
          parse directly.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Graph Analysis Commands */}
      <Section title="Graph Analysis" icon={<Network className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          BV builds a full dependency graph from your issues and computes metrics used by real-world
          network analysis. These reveal which issues are true bottlenecks versus just noisy.
        </Paragraph>

        <CommandList
          commands={[
            {
              command: "bv --robot-insights",
              description: "Full graph analysis with all metrics as JSON",
            },
            {
              command: "bv --robot-priority",
              description: "Priority recommendations based on graph centrality",
            },
            { command: "bv --robot-plan", description: "Dependency-respecting execution plan" },
            {
              command: "bv --robot-blocker-chain <bead-id>",
              description: "Full blocker chain for one issue",
            },
            {
              command: "bv --robot-orphans",
              description: "Find commits that should be linked to beads but aren't",
            },
            {
              command: "bv --robot-related <bead-id>",
              description: "Find issues related to a specific bead",
            },
            {
              command: "bv --robot-graph --graph-format mermaid",
              description: "Export dependency graph as Mermaid diagram",
            },
          ]}
        />

        <TipBox variant="info">
          Graph metrics include confidence scores. High PageRank + high betweenness means an issue
          sits on many critical paths — fix it first.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: File Impact & Sprint Planning */}
      <Section title="Impact & Planning" icon={<Cpu className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          BV connects issues to source files, letting you assess the blast radius of changes and
          plan sprints with realistic capacity.
        </Paragraph>

        <CodeBlock
          code={`# Which beads touch this file?
bv --robot-file-beads src/auth/login.ts

# What's the blast radius of changing these files?
bv --robot-impact src/api/routes.ts,src/db/schema.ts

# Full impact network analysis
bv --robot-impact-network

# Code hotspots (files with the most linked issues)
bv --robot-file-hotspots

# Sprint capacity planning
bv --robot-capacity --agents=3

# Forecast completion ETAs
bv --robot-forecast all`}
          filename="Impact Analysis"
        />
      </Section>

      <Divider />

      {/* Section 5: Diagnostics & Drift */}
      <Section title="Diagnostics & Drift" icon={<BarChart3 className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          BV can snapshot your project&apos;s health metrics and detect when things drift outside
          thresholds — useful for CI alerts or periodic health checks.
        </Paragraph>

        <CodeBlock
          code={`# Proactive alerts (drift + anomalies)
bv --robot-alerts

# Detect drift from a saved baseline (create one first: bv --save-baseline "v1")
bv --check-drift --robot-drift

# Performance and cache metrics
bv --robot-metrics

# Diff since a git ref (time-travel)
bv --robot-diff --diff-since HEAD~5

# View historical state
bv --robot-insights --as-of v1.0.0

# Label health (velocity, staleness, cascade effects)
bv --robot-label-health`}
          filename="Diagnostics"
        />

        <TipBox variant="tip">
          Use <code>bv --check-drift</code> in a cron job or CI step. Exit code 0 means OK, 1
          means critical drift, 2 means warning — perfect for automated monitoring.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 6: Flywheel Integration */}
      <Section title="Flywheel Integration" icon={<TrendingUp className="h-5 w-5" />} delay={0.35}>
        <dl className="divide-y divide-border border-y border-border">
          {[
            ["BV + BR", "BR manages issue data, BV analyzes it with graph intelligence"],
            ["BV + NTM", "Use triage-by-label to assign work across spawned agents"],
            ["BV + CASS", "Search past sessions for context on high-priority beads"],
            ["BV + Agent Mail", "Coordinate triage decisions across concurrent agents"],
          ].map(([term, detail]) => (
            <div
              key={term}
              className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[11rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{term}</dt>
              <dd className="text-muted-foreground">{detail}</dd>
            </div>
          ))}
        </dl>
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Interactive Graph Triage Engine — Types & Data
// ---------------------------------------------------------------------------

type IssueStatus = "open" | "in-progress" | "blocked" | "done";

type AnalysisMode =
  | "overview"
  | "pagerank"
  | "critical-path"
  | "cycles"
  | "quick-wins"
  | "bottlenecks";

interface GraphNodeMetrics {
  pageRank: number;
  betweenness: number;
  hits_authority: number;
  hits_hub: number;
  eigenvector: number;
  kCore: number;
  inDegree: number;
  outDegree: number;
}

interface GraphNode {
  id: string;
  label: string;
  status: IssueStatus;
  x: number;
  y: number;
  metrics: GraphNodeMetrics;
  isQuickWin: boolean;
  why: string;
  blockedBy: string[];
  age: number; // days open
  track: string;
}

interface GraphEdge {
  from: string;
  to: string;
  isBlocker: boolean;
}

interface TriageRecommendation {
  id: string;
  action: string;
  reason: string;
  impact: "critical" | "high" | "medium" | "low";
  metric: string;
}

const GRAPH_NODES: GraphNode[] = [
  {
    id: "DB",
    label: "DB migration",
    status: "in-progress",
    x: 320,
    y: 55,
    metrics: {
      pageRank: 0.31,
      betweenness: 0.82,
      hits_authority: 0.15,
      hits_hub: 0.91,
      eigenvector: 0.88,
      kCore: 3,
      inDegree: 0,
      outDegree: 4,
    },
    isQuickWin: false,
    why: "Highest PageRank and betweenness -- sits on every critical path. Completing this unblocks 4 downstream issues.",
    blockedBy: [],
    age: 12,
    track: "backend",
  },
  {
    id: "AUTH",
    label: "Auth refactor",
    status: "blocked",
    x: 130,
    y: 140,
    metrics: {
      pageRank: 0.24,
      betweenness: 0.65,
      hits_authority: 0.4,
      hits_hub: 0.55,
      eigenvector: 0.72,
      kCore: 3,
      inDegree: 2,
      outDegree: 2,
    },
    isQuickWin: false,
    why: "Blocks 2 downstream issues. High betweenness centrality makes it a critical relay node.",
    blockedBy: ["DB", "CACHE"],
    age: 18,
    track: "backend",
  },
  {
    id: "API",
    label: "API v2 endpoints",
    status: "open",
    x: 510,
    y: 140,
    metrics: {
      pageRank: 0.18,
      betweenness: 0.48,
      hits_authority: 0.7,
      hits_hub: 0.2,
      eigenvector: 0.6,
      kCore: 3,
      inDegree: 3,
      outDegree: 2,
    },
    isQuickWin: false,
    why: "High authority score -- many issues depend on it. Blocked by DB and AUTH.",
    blockedBy: ["DB", "AUTH"],
    age: 10,
    track: "backend",
  },
  {
    id: "UI",
    label: "Dashboard UI",
    status: "open",
    x: 560,
    y: 270,
    metrics: {
      pageRank: 0.12,
      betweenness: 0.1,
      hits_authority: 0.85,
      hits_hub: 0.05,
      eigenvector: 0.35,
      kCore: 2,
      inDegree: 1,
      outDegree: 0,
    },
    isQuickWin: false,
    why: "Leaf node with high authority -- user-visible but low graph impact.",
    blockedBy: ["API"],
    age: 5,
    track: "frontend",
  },
  {
    id: "TESTS",
    label: "Integration tests",
    status: "open",
    x: 320,
    y: 320,
    metrics: {
      pageRank: 0.09,
      betweenness: 0.05,
      hits_authority: 0.1,
      hits_hub: 0.08,
      eigenvector: 0.15,
      kCore: 1,
      inDegree: 1,
      outDegree: 0,
    },
    isQuickWin: true,
    why: "No blockers, no dependents -- quick win for velocity stats.",
    blockedBy: [],
    age: 3,
    track: "testing",
  },
  {
    id: "CACHE",
    label: "Cache layer",
    status: "done",
    x: 100,
    y: 270,
    metrics: {
      pageRank: 0.05,
      betweenness: 0.22,
      hits_authority: 0.05,
      hits_hub: 0.4,
      eigenvector: 0.3,
      kCore: 2,
      inDegree: 0,
      outDegree: 2,
    },
    isQuickWin: false,
    why: "Already completed -- contributed to unblocking AUTH.",
    blockedBy: [],
    age: 0,
    track: "backend",
  },
  {
    id: "DOCS",
    label: "API documentation",
    status: "open",
    x: 130,
    y: 380,
    metrics: {
      pageRank: 0.07,
      betweenness: 0.02,
      hits_authority: 0.05,
      hits_hub: 0.12,
      eigenvector: 0.08,
      kCore: 1,
      inDegree: 0,
      outDegree: 1,
    },
    isQuickWin: true,
    why: "Isolated subgraph -- safe quick win with no risk of conflicts.",
    blockedBy: [],
    age: 7,
    track: "docs",
  },
  {
    id: "PERF",
    label: "Perf optimization",
    status: "blocked",
    x: 510,
    y: 380,
    metrics: {
      pageRank: 0.14,
      betweenness: 0.12,
      hits_authority: 0.75,
      hits_hub: 0.1,
      eigenvector: 0.42,
      kCore: 2,
      inDegree: 1,
      outDegree: 1,
    },
    isQuickWin: false,
    why: "Blocked by API v2. High HITS authority -- final optimization pass.",
    blockedBy: ["API"],
    age: 14,
    track: "backend",
  },
  {
    id: "NOTIFY",
    label: "Notification svc",
    status: "open",
    x: 320,
    y: 190,
    metrics: {
      pageRank: 0.11,
      betweenness: 0.3,
      hits_authority: 0.5,
      hits_hub: 0.35,
      eigenvector: 0.45,
      kCore: 2,
      inDegree: 1,
      outDegree: 2,
    },
    isQuickWin: false,
    why: "Medium betweenness -- bridges backend to frontend concerns.",
    blockedBy: ["DB"],
    age: 8,
    track: "backend",
  },
  {
    id: "BILLING",
    label: "Billing module",
    status: "open",
    x: 370,
    y: 420,
    metrics: {
      pageRank: 0.1,
      betweenness: 0.08,
      hits_authority: 0.6,
      hits_hub: 0.15,
      eigenvector: 0.28,
      kCore: 1,
      inDegree: 2,
      outDegree: 0,
    },
    isQuickWin: false,
    why: "Depends on PERF and NOTIFY. Last node in critical chain.",
    blockedBy: ["PERF", "NOTIFY"],
    age: 2,
    track: "backend",
  },
];

const GRAPH_EDGES: GraphEdge[] = [
  { from: "DB", to: "AUTH", isBlocker: true },
  { from: "DB", to: "API", isBlocker: true },
  { from: "DB", to: "NOTIFY", isBlocker: true },
  { from: "AUTH", to: "API", isBlocker: false },
  { from: "API", to: "UI", isBlocker: false },
  { from: "API", to: "PERF", isBlocker: true },
  { from: "CACHE", to: "AUTH", isBlocker: false },
  { from: "CACHE", to: "TESTS", isBlocker: false },
  { from: "DOCS", to: "API", isBlocker: false },
  { from: "NOTIFY", to: "BILLING", isBlocker: false },
  { from: "PERF", to: "BILLING", isBlocker: false },
  { from: "NOTIFY", to: "UI", isBlocker: false },
];

// Simulated cycle for cycle detection mode
const CYCLE_EDGES: Array<{ from: string; to: string }> = [
  { from: "API", to: "NOTIFY" },
  { from: "NOTIFY", to: "PERF" },
  { from: "PERF", to: "API" },
];

// Critical path: DB -> API -> PERF -> BILLING (longest chain)
const CRITICAL_PATH_IDS = ["DB", "API", "PERF", "BILLING"];
const CRITICAL_PATH_EDGES = [
  { from: "DB", to: "API" },
  { from: "API", to: "PERF" },
  { from: "PERF", to: "BILLING" },
];

const TRIAGE_RECOMMENDATIONS: TriageRecommendation[] = [
  {
    id: "DB",
    action: "Complete DB migration ASAP",
    reason: "Highest PageRank (0.31) + betweenness (0.82). Unblocks 4 issues.",
    impact: "critical",
    metric: "pageRank + betweenness",
  },
  {
    id: "AUTH",
    action: "Unblock AUTH after DB completes",
    reason: "Second-highest betweenness (0.65). Critical relay node.",
    impact: "high",
    metric: "betweenness",
  },
  {
    id: "TESTS",
    action: "Assign to idle agent now",
    reason: "Zero dependencies, zero blockers. Free velocity.",
    impact: "medium",
    metric: "quick-win",
  },
  {
    id: "DOCS",
    action: "Parallel quick-win task",
    reason: "Isolated subgraph. No conflict risk.",
    impact: "medium",
    metric: "quick-win",
  },
  {
    id: "API",
    action: "Queue after DB + AUTH",
    reason: "High authority (0.70). Enables PERF and UI.",
    impact: "high",
    metric: "hits_authority",
  },
  {
    id: "NOTIFY",
    action: "Start after DB unblocks",
    reason: "Bridges backend to frontend. Medium betweenness.",
    impact: "medium",
    metric: "betweenness",
  },
];

const STATUS_COLORS: Record<IssueStatus, { color: string; text: string; label: string }> = {
  open: { color: "var(--muted-foreground)", text: "text-muted-foreground", label: "Open" },
  "in-progress": { color: "var(--amber)", text: "text-amber", label: "In Progress" },
  blocked: { color: "var(--destructive)", text: "text-destructive", label: "Blocked" },
  done: { color: "var(--green)", text: "text-green", label: "Done" },
};

const IMPACT_COLORS: Record<TriageRecommendation["impact"], string> = {
  critical: "text-destructive",
  high: "text-amber",
  medium: "text-muted-foreground",
  low: "text-muted-foreground",
};

const MODE_CONFIG: Record<AnalysisMode, { label: string; description: string }> = {
  overview: { label: "Overview", description: "Full dependency graph with status coloring" },
  pagerank: { label: "PageRank", description: "Node size scaled by PageRank score" },
  "critical-path": {
    label: "Critical Path",
    description: "Longest dependency chain highlighted",
  },
  cycles: { label: "Cycles", description: "Circular dependency detection" },
  "quick-wins": { label: "Quick Wins", description: "Zero-dependency tasks for free velocity" },
  bottlenecks: { label: "Bottlenecks", description: "High betweenness centrality nodes" },
};

const TERMINAL_COMMANDS: Record<AnalysisMode, string[]> = {
  overview: [
    "$ bv --robot-triage",
    '{"phase":"graph_metrics","nodes":10,"edges":12}',
    '{"phase":"priority_rank","top":"DB","score":0.31}',
    '{"status":"complete","recommendations":6}',
  ],
  pagerank: [
    "$ bv --robot-insights | jq '.full_stats.pagerank'",
    '{"DB":0.31,"AUTH":0.24,"API":0.18,"PERF":0.14}',
    '{"UI":0.12,"NOTIFY":0.11,"BILLING":0.10}',
    '{"TESTS":0.09,"DOCS":0.07,"CACHE":0.05}',
  ],
  "critical-path": [
    "$ bv --robot-blocker-chain BILLING",
    '{"chain":["DB","API","PERF","BILLING"]}',
    '{"length":4,"estimated_days":28}',
    '{"bottleneck":"DB","blocks_remaining":3}',
  ],
  cycles: [
    "$ bv --robot-insights | jq '.Cycles'",
    '{"warning":"cycle_detected","nodes":3}',
    '{"cycle":["API","NOTIFY","PERF","API"]}',
    '{"recommendation":"break_edge PERF->API"}',
  ],
  "quick-wins": [
    "$ bv --robot-triage | jq '.triage.quick_wins'",
    '{"quick_wins":["TESTS","DOCS"]}',
    '{"TESTS":{"blockers":0,"dependents":0}}',
    '{"DOCS":{"blockers":0,"dependents":1}}',
  ],
  bottlenecks: [
    "$ bv --robot-insights | jq '.full_stats.betweenness'",
    '{"DB":{"betweenness":0.82,"blocking":4}}',
    '{"AUTH":{"betweenness":0.65,"blocking":2}}',
    '{"API":{"betweenness":0.48,"blocking":2}}',
  ],
};

// ---------------------------------------------------------------------------
// InteractiveGraphTriage — The Main Visualization
// ---------------------------------------------------------------------------

// Server-rendered controls must wait for their client event handlers. The client
// snapshot changes only when React hydrates this component, with no timer delay.
const subscribeToClientReadiness = () => () => undefined;
const getClientReadiness = () => true;
const getServerReadiness = () => false;

function InteractiveGraphTriage() {
  const clientReady = useSyncExternalStore(
    subscribeToClientReadiness, getClientReadiness, getServerReadiness,
  );
  const [triageRun, setTriageRun] = useState(false);
  const [animatingPhase, setAnimatingPhase] = useState<"idle" | "computing" | "done">("idle");
  const [selectedNode, setSelectedNode] = useState<string | null>(null);
  const [analysisMode, setAnalysisMode] = useState<AnalysisMode>("overview");
  const [criticalPathStep, setCriticalPathStep] = useState(0);
  const [terminalLines, setTerminalLines] = useState<string[]>([]);
  const [showMetricsDetail, setShowMetricsDetail] = useState(false);
  const terminalRef = useRef<HTMLDivElement>(null);
  const criticalPathTimerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });

  // Clean up timers on unmount
  useEffect(() => {
    return () => {
      if (criticalPathTimerRef.current) {
        clearInterval(criticalPathTimerRef.current);
      }
    };
  }, []);

  // Animate terminal output when mode changes
  useEffect(() => {
    if (!triageRun) return;
    const timers: ReturnType<typeof setTimeout>[] = [];
    const commands = TERMINAL_COMMANDS[analysisMode];
    commands.forEach((line, i) => {
      const t = setTimeout(
        () => {
          setTerminalLines((prev) => [...prev, line]);
        },
        (i + 1) * 350,
      );
      timers.push(t);
    });
    return () => {
      timers.forEach(clearTimeout);
    };
  }, [analysisMode, triageRun]);

  // Auto-scroll terminal
  useEffect(() => {
    if (terminalRef.current) {
      const el = terminalRef.current;
      setTimeout(() => {
        el.scrollTop = el.scrollHeight;
      }, 0);
    }
  }, [terminalLines]);

  // Animate critical path tracing
  useEffect(() => {
    if (analysisMode !== "critical-path" || !triageRun || !inView) {
      if (criticalPathTimerRef.current) {
        clearInterval(criticalPathTimerRef.current);
        criticalPathTimerRef.current = null;
      }
      return;
    }
    criticalPathTimerRef.current = setInterval(() => {
      setCriticalPathStep((prev) => {
        // Trace the chain once, then hold it.
        return Math.min(prev + 1, CRITICAL_PATH_IDS.length);
      });
    }, 900);
    return () => {
      if (criticalPathTimerRef.current) {
        clearInterval(criticalPathTimerRef.current);
        criticalPathTimerRef.current = null;
      }
    };
  }, [analysisMode, triageRun, inView]);

  const topNode = useMemo(() => {
    return GRAPH_NODES.reduce(
      (best, n) => (n.status !== "done" && n.metrics.pageRank > best.metrics.pageRank ? n : best),
      GRAPH_NODES[0],
    );
  }, []);

  const handleRunTriage = useCallback(() => {
    if (animatingPhase === "computing") return;
    setTriageRun(false);
    setAnimatingPhase("computing");
    setSelectedNode(null);
    setTerminalLines([]);
    setCriticalPathStep(0);
    setTimeout(() => {
      setTriageRun(true);
      setAnimatingPhase("done");
      setSelectedNode(topNode.id);
    }, 1800);
  }, [animatingPhase, topNode.id]);

  const handleAnalysisModeChange = useCallback((mode: AnalysisMode) => {
    if (criticalPathTimerRef.current) {
      clearInterval(criticalPathTimerRef.current);
      criticalPathTimerRef.current = null;
    }
    setCriticalPathStep(0);
    setTerminalLines([]);
    setAnalysisMode(mode);
  }, []);

  const handleReset = useCallback(() => {
    setTriageRun(false);
    setAnimatingPhase("idle");
    setSelectedNode(null);
    setAnalysisMode("overview");
    setTerminalLines([]);
    setCriticalPathStep(0);
    setShowMetricsDetail(false);
  }, []);

  const toggleNode = (id: string) => setSelectedNode(id === selectedNode ? null : id);

  const getNodeRadius = useCallback(
    (node: GraphNode): number => {
      if (!triageRun) return 20;
      switch (analysisMode) {
        case "pagerank":
          return 14 + node.metrics.pageRank * 60;
        case "bottlenecks":
          return 14 + node.metrics.betweenness * 30;
        case "quick-wins":
          return node.isQuickWin ? 28 : 16;
        default:
          return 14 + node.metrics.pageRank * 50;
      }
    },
    [triageRun, analysisMode],
  );

  const getNodeOpacity = useCallback(
    (node: GraphNode): number => {
      if (!triageRun) return 1;
      switch (analysisMode) {
        case "quick-wins":
          return node.isQuickWin && node.status !== "done" ? 1 : 0.3;
        case "critical-path":
          return CRITICAL_PATH_IDS.includes(node.id) ? 1 : 0.25;
        case "bottlenecks":
          return node.metrics.betweenness > 0.3 ? 1 : 0.3;
        case "cycles": {
          const cycleNodeIds = new Set(CYCLE_EDGES.flatMap((e) => [e.from, e.to]));
          return cycleNodeIds.has(node.id) ? 1 : 0.25;
        }
        default:
          return 1;
      }
    },
    [triageRun, analysisMode],
  );

  const selectedData = useMemo(() => {
    if (!selectedNode) return null;
    return GRAPH_NODES.find((n) => n.id === selectedNode) ?? null;
  }, [selectedNode]);

  const sortedNodes = useMemo(() => {
    return [...GRAPH_NODES]
      .filter((n) => n.status !== "done")
      .sort((a, b) => b.metrics.pageRank - a.metrics.pageRank);
  }, []);

  const quickWinNodes = useMemo(() => {
    return GRAPH_NODES.filter((n) => n.isQuickWin && n.status !== "done");
  }, []);

  const bottleneckNodes = useMemo(() => {
    return [...GRAPH_NODES]
      .filter((n) => n.metrics.betweenness > 0.3 && n.status !== "done")
      .sort((a, b) => b.metrics.betweenness - a.metrics.betweenness);
  }, []);

  return (
    <div ref={rootRef} className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="p-4 sm:p-5">
        <h3 className="font-semibold text-foreground">Graph Triage Engine</h3>
        <p className="mt-1 text-sm text-muted-foreground">
          {triageRun
            ? "Explore 6 analysis modes to understand your dependency graph"
            : 'Click "Run Triage" to compute graph metrics and see recommendations'}
        </p>

        {/* Keep the starting action beside the choices it reveals, above the graph. */}
        <div className="mt-4 flex flex-wrap gap-2">
          <button
            type="button"
            onClick={handleRunTriage}
            disabled={!clientReady || animatingPhase === "computing"}
            className="flex min-h-11 items-center gap-2 rounded-md bg-primary px-4 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 disabled:cursor-not-allowed disabled:opacity-50"
          >
            {animatingPhase === "computing" ? (
              <>
                <Loader2 className="h-4 w-4 motion-safe:animate-spin" />
                Computing...
              </>
            ) : (
              <>
                <Play className="h-4 w-4" />
                Run Triage
              </>
            )}
          </button>
          {triageRun && (
            <button
              type="button"
              onClick={handleReset}
              className="flex min-h-11 items-center gap-2 rounded-md border border-border px-4 text-sm font-semibold text-foreground transition-colors hover:bg-muted"
            >
              <RotateCcw className="h-4 w-4" />
              Reset
            </button>
          )}
        </div>
      </div>

      {/* Keep mode controls readable and stationary as soon as they appear. */}
      {triageRun && (
        <div className="grid grid-cols-2 border-t border-border px-4 sm:flex sm:gap-6 sm:px-5">
          {(
            Object.entries(MODE_CONFIG) as [AnalysisMode, (typeof MODE_CONFIG)[AnalysisMode]][]
          ).map(([mode, config]) => (
            <button
              key={mode}
              type="button"
              onClick={() => handleAnalysisModeChange(mode)}
              aria-label={config.label}
              aria-pressed={analysisMode === mode}
              className={cn(
                "min-h-11 text-left text-sm font-medium transition-colors focus-visible:-outline-offset-2 sm:-mb-px sm:border-b-2",
                analysisMode === mode
                  ? "text-primary sm:border-primary"
                  : "text-muted-foreground hover:text-foreground sm:border-transparent",
              )}
            >
              {config.label}
            </button>
          ))}
        </div>
      )}

      <div className="border-t border-border p-4 sm:p-5">
        <div className="mb-3 flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-muted-foreground">
          {triageRun && (
            <p className="w-full text-sm">{MODE_CONFIG[analysisMode].description}</p>
          )}
          {Object.values(STATUS_COLORS).map((meta) => (
            <span key={meta.label} className="flex items-center gap-1.5">
              <span
                className="h-2.5 w-2.5 rounded-full border-2"
                style={{ borderColor: meta.color }}
              />
              {meta.label}
            </span>
          ))}
          <span className="flex items-center gap-1.5">
            <Star className="h-3 w-3 fill-current text-foreground" />
            Quick Win
          </span>
          {triageRun && analysisMode === "critical-path" && (
            <span className="flex items-center gap-1.5">
              <span className="h-0.5 w-5 bg-primary" />
              Critical Path
            </span>
          )}
          {triageRun && analysisMode === "cycles" && (
            <span className="flex items-center gap-1.5">
              <span className="h-0.5 w-5 bg-destructive" />
              Cycle
            </span>
          )}
        </div>

            {/* SVG Dependency Graph */}
            <div className="relative">
              {animatingPhase === "computing" && (
                <div className="absolute inset-0 z-10 flex flex-col items-center justify-center bg-card text-sm">
                  <Loader2 className="h-6 w-6 text-primary motion-safe:animate-spin" />
                  <p className="mt-3 text-foreground">Computing graph metrics...</p>
                  <p className="mt-1 text-muted-foreground">
                    PageRank, Betweenness, HITS, Eigenvector
                  </p>
                </div>
              )}

              <DiagramScroller label="Beads dependency graph" minWidth={660}>
              <svg viewBox="0 -10 660 480" className="h-auto w-full font-mono">
                <defs>
                  {[
                    ["bv-arrow", "var(--muted-foreground)"],
                    ["bv-arrow-blocker", "var(--destructive)"],
                    ["bv-arrow-critical", "var(--primary)"],
                  ].map(([id, fill]) => (
                    <marker
                      key={id}
                      id={id}
                      markerUnits="userSpaceOnUse"
                      markerWidth="10"
                      markerHeight="8"
                      refX="10"
                      refY="4"
                      orient="auto"
                    >
                      <polygon points="0 0, 10 4, 0 8" fill={fill} />
                    </marker>
                  ))}
                </defs>

                {/* Regular Edges */}
                {GRAPH_EDGES.map((edge) => {
                  const fromNode = GRAPH_NODES.find((n) => n.id === edge.from);
                  const toNode = GRAPH_NODES.find((n) => n.id === edge.to);
                  if (!fromNode || !toNode) return null;

                  // Check if edge is on critical path
                  const isCriticalEdge =
                    triageRun &&
                    analysisMode === "critical-path" &&
                    CRITICAL_PATH_EDGES.some((cp) => cp.from === edge.from && cp.to === edge.to);

                  // Determine edge opacity based on mode
                  let edgeOpacity = 1;
                  if (triageRun) {
                    if (analysisMode === "critical-path" && !isCriticalEdge) edgeOpacity = 0.15;
                    if (analysisMode === "quick-wins") edgeOpacity = 0.1;
                    if (analysisMode === "cycles") edgeOpacity = 0.1;
                    if (analysisMode === "bottlenecks") {
                      const isBetweenBottlenecks =
                        fromNode.metrics.betweenness > 0.3 || toNode.metrics.betweenness > 0.3;
                      edgeOpacity = isBetweenBottlenecks ? 0.6 : 0.1;
                    }
                  }

                  // The chain lights up edge by edge as the trace reaches it.
                  const isTraced =
                    isCriticalEdge && CRITICAL_PATH_IDS.indexOf(edge.to) < criticalPathStep;

                  // Stop the line at the target's rim so its arrowhead stays visible.
                  const dx = toNode.x - fromNode.x;
                  const dy = toNode.y - fromNode.y;
                  const trim = 1 - (getNodeRadius(toNode) + 3) / Math.hypot(dx, dy);

                  return (
                    <line
                      key={`${edge.from}-${edge.to}`}
                      x1={fromNode.x}
                      y1={fromNode.y}
                      x2={fromNode.x + dx * trim}
                      y2={fromNode.y + dy * trim}
                      stroke={
                        isTraced
                          ? "var(--primary)"
                          : edge.isBlocker
                            ? "var(--destructive)"
                            : "var(--muted-foreground)"
                      }
                      strokeWidth={isTraced ? 3 : 1.5}
                      strokeDasharray={edge.isBlocker && !isTraced ? "6 4" : "none"}
                      markerEnd={
                        isTraced
                          ? "url(#bv-arrow-critical)"
                          : edge.isBlocker
                            ? "url(#bv-arrow-blocker)"
                            : "url(#bv-arrow)"
                      }
                      opacity={isTraced ? 1 : edgeOpacity * 0.6}
                    />
                  );
                })}

                {/* Cycle edges (shown only in cycle detection mode) */}
                {triageRun &&
                  analysisMode === "cycles" &&
                  CYCLE_EDGES.map((edge) => {
                    const fromNode = GRAPH_NODES.find((n) => n.id === edge.from);
                    const toNode = GRAPH_NODES.find((n) => n.id === edge.to);
                    if (!fromNode || !toNode) return null;

                    // Offset cycle edges slightly for visibility
                    const dx = toNode.x - fromNode.x;
                    const dy = toNode.y - fromNode.y;
                    const len = Math.sqrt(dx * dx + dy * dy) || 1;
                    const offsetX = (-dy / len) * 12;
                    const offsetY = (dx / len) * 12;

                    const midX = (fromNode.x + toNode.x) / 2 + offsetX * 2;
                    const midY = (fromNode.y + toNode.y) / 2 + offsetY * 2;

                    return (
                      <path
                        key={`cycle-${edge.from}-${edge.to}`}
                        d={`M ${fromNode.x + offsetX} ${fromNode.y + offsetY} Q ${midX} ${midY} ${toNode.x + offsetX} ${toNode.y + offsetY}`}
                        stroke="var(--destructive)"
                        strokeWidth={2.5}
                        fill="none"
                        markerEnd="url(#bv-arrow-blocker)"
                      />
                    );
                  })}

                {/* Nodes */}
                {GRAPH_NODES.map((node) => {
                  const radius = getNodeRadius(node);
                  const nodeOpacity = getNodeOpacity(node);
                  const color = STATUS_COLORS[node.status];
                  const isSelected = node.id === selectedNode;
                  const isOnCriticalPath =
                    triageRun &&
                    analysisMode === "critical-path" &&
                    CRITICAL_PATH_IDS.includes(node.id);
                  const isCriticalPathActive =
                    isOnCriticalPath && CRITICAL_PATH_IDS.indexOf(node.id) < criticalPathStep;
                  const cycleNodeIds = new Set(CYCLE_EDGES.flatMap((e) => [e.from, e.to]));
                  const isInCycle =
                    triageRun && analysisMode === "cycles" && cycleNodeIds.has(node.id);
                  const isBottleneck =
                    triageRun && analysisMode === "bottlenecks" && node.metrics.betweenness > 0.3;
                  const emphasis = isInCycle
                    ? "var(--destructive)"
                    : isCriticalPathActive
                      ? "var(--primary)"
                      : color.color;

                  return (
                    <g
                      key={node.id}
                      className="group/graph-node focus-visible:outline-hidden"
                      role="button"
                      tabIndex={clientReady ? 0 : -1}
                      aria-disabled={!clientReady}
                      aria-label={`${node.id}: ${node.label} (${color.label})`}
                      aria-pressed={isSelected}
                      style={{ cursor: clientReady ? "pointer" : "wait" }}
                      onClick={() => {
                        if (clientReady) setSelectedNode(node.id === selectedNode ? null : node.id);
                      }}
                      onKeyDown={(event) => {
                        if (event.key !== "Enter" && event.key !== " ") return;
                        event.preventDefault();
                        event.stopPropagation();
                        if (clientReady) setSelectedNode(node.id === selectedNode ? null : node.id);
                      }}
                    >
                      <circle
                        data-node-focus-ring={node.id}
                        cx={node.x}
                        cy={node.y}
                        r={radius + 4}
                        fill="none"
                        stroke="var(--foreground)"
                        strokeWidth={2}
                        className="pointer-events-none opacity-0 group-focus-visible/graph-node:opacity-100"
                      />
                      {/* Dim non-matching shapes while keeping their labels readable. */}
                      <g opacity={nodeOpacity}>
                      {/* Emphasis ring: selected, on the traced chain, in the cycle, bottleneck */}
                      {(isSelected || isCriticalPathActive || isInCycle || isBottleneck) && (
                        <circle
                          cx={node.x}
                          cy={node.y}
                          r={radius + 5}
                          fill="none"
                          stroke={isSelected ? "var(--foreground)" : emphasis}
                          strokeWidth={1.5}
                        />
                      )}

                      {/* Main circle */}
                      <circle
                        cx={node.x}
                        cy={node.y}
                        r={radius}
                        fill="var(--background)"
                        stroke={emphasis}
                        strokeWidth={2}
                      />

                      {/* Center status dot */}
                      <circle cx={node.x} cy={node.y} r={4} fill={color.color} />
                      </g>

                      {/* Node label above */}
                      <text
                        x={node.x}
                        y={node.y - radius - 9}
                        textAnchor="middle"
                        fontSize="12"
                        className="fill-foreground"
                        {...LABEL_HALO}
                      >
                        {node.id}
                      </text>

                      {/* Metric score below (shown after triage) */}
                      {triageRun && (
                        <text
                          x={node.x}
                          y={node.y + radius + 18}
                          textAnchor="middle"
                          fontSize="12"
                          className="fill-muted-foreground"
                          {...LABEL_HALO}
                        >
                          {analysisMode === "bottlenecks"
                            ? `B:${node.metrics.betweenness.toFixed(2)}`
                            : `PR:${node.metrics.pageRank.toFixed(2)}`}
                        </text>
                      )}

                      {triageRun && node.isQuickWin && node.status !== "done" && (
                        <NodeBadge
                          x={node.x + radius}
                          y={node.y - radius + 2}
                          color="var(--foreground)"
                        >
                          {"\u2605"}
                        </NodeBadge>
                      )}
                      {isBottleneck && (
                        <NodeBadge x={node.x - radius} y={node.y - radius + 2} color="var(--amber)">
                          !
                        </NodeBadge>
                      )}
                      {isInCycle && (
                        <NodeBadge
                          x={node.x - radius}
                          y={node.y - radius + 2}
                          color="var(--destructive)"
                        >
                          C
                        </NodeBadge>
                      )}
                    </g>
                  );
                })}
              </svg>
              </DiagramScroller>
            </div>
      </div>

      {triageRun && (
        <>
          <div className="grid border-t border-border max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
            <Panel title="Top Recommendation">
              <p className="font-medium text-foreground">{topNode.label}</p>
              <p className="mt-1 font-mono text-xs text-muted-foreground">
                PR: {topNode.metrics.pageRank.toFixed(2)} BW:{" "}
                {topNode.metrics.betweenness.toFixed(2)} EV:{" "}
                {topNode.metrics.eigenvector.toFixed(2)}
              </p>
              <p className="mt-2 text-muted-foreground">{topNode.why}</p>
            </Panel>

            {selectedData && selectedData.id !== topNode.id ? (
              <div
                role="region"
                aria-label={`Details for ${selectedData.id}`}
                className="min-w-0 p-4 text-sm sm:p-5"
              >
                <div className="flex items-start justify-between gap-3">
                  <div>
                    <p className="font-semibold text-foreground">
                      {selectedData.id}: {selectedData.label}
                    </p>
                    <p className="mt-1 text-muted-foreground">
                      <span className={STATUS_COLORS[selectedData.status].text}>
                        {STATUS_COLORS[selectedData.status].label}
                      </span>
                      , {selectedData.age}d old, {selectedData.track}
                    </p>
                  </div>
                  <button
                    type="button"
                    aria-expanded={showMetricsDetail}
                    onClick={() => setShowMetricsDetail(!showMetricsDetail)}
                    className="-my-2.5 min-h-11 shrink-0 font-medium text-primary hover:underline"
                  >
                    {showMetricsDetail ? "Hide metrics" : "Metrics"}
                  </button>
                </div>

                {showMetricsDetail && (
                  <dl className="mt-3 grid grid-cols-2 gap-x-6 gap-y-2.5">
                    <MetricRow
                      label="PageRank"
                      value={selectedData.metrics.pageRank}
                      maxVal={0.31}
                    />
                    <MetricRow
                      label="Betweenness"
                      value={selectedData.metrics.betweenness}
                      maxVal={0.82}
                    />
                    <MetricRow
                      label="HITS Auth"
                      value={selectedData.metrics.hits_authority}
                      maxVal={0.85}
                    />
                    <MetricRow
                      label="HITS Hub"
                      value={selectedData.metrics.hits_hub}
                      maxVal={0.91}
                    />
                    <MetricRow
                      label="Eigenvector"
                      value={selectedData.metrics.eigenvector}
                      maxVal={0.88}
                    />
                    <MetricRow
                      label="k-Core"
                      value={selectedData.metrics.kCore}
                      maxVal={3}
                      isInteger
                    />
                    <MetricRow
                      label="In-Degree"
                      value={selectedData.metrics.inDegree}
                      maxVal={3}
                      isInteger
                    />
                    <MetricRow
                      label="Out-Degree"
                      value={selectedData.metrics.outDegree}
                      maxVal={4}
                      isInteger
                    />
                  </dl>
                )}

                <p className="mt-2 text-muted-foreground">{selectedData.why}</p>
                {selectedData.blockedBy.length > 0 && (
                  <p className="mt-2 text-destructive">
                    Blocked by: {selectedData.blockedBy.join(", ")}
                  </p>
                )}
                {selectedData.isQuickWin && (
                  <p className="mt-2 text-foreground">Quick win candidate</p>
                )}
              </div>
            ) : (
              <p className="p-4 text-sm text-muted-foreground sm:p-5">
                Select another node to see its details.
              </p>
            )}
          </div>

          <div className="grid border-t border-border max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
            {analysisMode === "overview" && (
              <Panel title="Triage Ranking">
                <NodeList nodes={sortedNodes} selectedNode={selectedNode} onSelect={toggleNode}>
                  {(node, i) => (
                    <span className="flex items-center gap-2">
                      <span className="w-5 font-mono text-xs text-muted-foreground">{i + 1}.</span>
                      <span className="truncate">{node.label}</span>
                      {node.isQuickWin && (
                        <Star aria-label="Quick win" className="h-3 w-3 shrink-0 fill-current" />
                      )}
                      <span className={cn("ml-auto text-xs", STATUS_COLORS[node.status].text)}>
                        {STATUS_COLORS[node.status].label}
                      </span>
                      <span className="font-mono text-xs">{node.metrics.pageRank.toFixed(2)}</span>
                    </span>
                  )}
                </NodeList>
              </Panel>
            )}

            {analysisMode === "pagerank" && (
              <Panel title="PageRank Scores">
                <NodeList nodes={sortedNodes} selectedNode={selectedNode} onSelect={toggleNode}>
                  {(node) => (
                    <>
                      <span className="flex justify-between gap-3">
                        {node.label}
                        <span className="font-mono text-xs leading-5">
                          {node.metrics.pageRank.toFixed(3)}
                        </span>
                      </span>
                      <Meter pct={(node.metrics.pageRank / 0.31) * 100} />
                    </>
                  )}
                </NodeList>
              </Panel>
            )}

            {analysisMode === "critical-path" && (
              <Panel title="Critical Path">
                <p className="text-muted-foreground">
                  Longest dependency chain: {CRITICAL_PATH_IDS.length} nodes, ~28 estimated days
                </p>
                <ol className="mt-2 divide-y divide-border border-y border-border">
                  {CRITICAL_PATH_IDS.map((id, i) => {
                    const node = GRAPH_NODES.find((n) => n.id === id);
                    if (!node) return null;
                    const isReached = i < criticalPathStep;
                    return (
                      <li key={id} className="flex gap-2 py-2">
                        <span
                          className={cn(
                            "w-5 font-mono text-xs leading-5",
                            isReached ? "text-primary" : "text-muted-foreground",
                          )}
                        >
                          {i + 1}
                        </span>
                        <span className={isReached ? "text-foreground" : "text-muted-foreground"}>
                          {node.label}
                        </span>
                        <span className={cn("ml-auto", STATUS_COLORS[node.status].text)}>
                          {STATUS_COLORS[node.status].label}
                        </span>
                      </li>
                    );
                  })}
                </ol>
                <p className="mt-2 text-muted-foreground">
                  Bottleneck: DB migration (blocks 3 downstream)
                </p>
              </Panel>
            )}

            {analysisMode === "cycles" && (
              <Panel title="Cycle Detected">
                <p className="text-muted-foreground">
                  Circular dependency found between 3 nodes. This creates a deadlock where no node
                  can be completed first.
                </p>
                <p className="mt-3 font-mono text-xs text-destructive">
                  API → NOTIFY → PERF → API
                </p>
                <p className="mt-3 text-foreground">
                  Recommendation: Break edge PERF → API to resolve cycle
                </p>
                <p className="mt-3 text-muted-foreground">
                  Note: This is a simulated cycle for demonstration
                </p>
              </Panel>
            )}

            {analysisMode === "quick-wins" && (
              <Panel title="Quick Wins">
                <p className="mb-2 text-muted-foreground">
                  Tasks with zero blockers that can be started immediately for free velocity.
                </p>
                <NodeList nodes={quickWinNodes} selectedNode={selectedNode} onSelect={toggleNode}>
                  {(node) => (
                    <span className="flex justify-between gap-3">
                      {node.label}
                      <span className="font-mono text-xs leading-5 text-muted-foreground">
                        0 blockers, {node.age}d old
                      </span>
                    </span>
                  )}
                </NodeList>
                <p className="mt-2 text-muted-foreground">
                  Assign to idle agents for parallel execution
                </p>
              </Panel>
            )}

            {analysisMode === "bottlenecks" && (
              <Panel title="Bottleneck Analysis">
                <p className="mb-2 text-muted-foreground">
                  High betweenness centrality nodes that sit on many shortest paths between other
                  issues.
                </p>
                <NodeList nodes={bottleneckNodes} selectedNode={selectedNode} onSelect={toggleNode}>
                  {(node) => (
                    <>
                      <span className="flex justify-between gap-3">
                        {node.label}
                        <span className="font-mono text-xs leading-5">
                          {node.metrics.betweenness.toFixed(2)}
                        </span>
                      </span>
                      <Meter pct={(node.metrics.betweenness / 0.82) * 100} />
                      <span className="mt-1.5 flex justify-between gap-3 text-xs text-muted-foreground">
                        <span>Blocks {node.metrics.outDegree} issues</span>
                        <span>k-core: {node.metrics.kCore}</span>
                      </span>
                    </>
                  )}
                </NodeList>
              </Panel>
            )}

            <Panel title="Actionable Recommendations">
              <ul className="divide-y divide-border border-y border-border">
                {TRIAGE_RECOMMENDATIONS.map((rec) => (
                  <li key={rec.id} className="py-2">
                    <p className="flex justify-between gap-3 text-foreground">
                      {rec.action}
                      <span className={cn("shrink-0", IMPACT_COLORS[rec.impact])}>
                        {rec.impact}
                      </span>
                    </p>
                    <p className="text-muted-foreground">{rec.reason}</p>
                  </li>
                ))}
              </ul>
            </Panel>
          </div>

          <div
            ref={terminalRef}
            tabIndex={0}
            role="region"
            aria-label="bv --robot output"
            className="h-36 space-y-0.5 overflow-y-auto border-t border-border bg-background px-4 py-3 font-mono text-xs focus-visible:-outline-offset-2 sm:px-5"
          >
            {terminalLines.map((line, i) => (
              <p
                key={`${analysisMode}-${i}`}
                className={cn(
                  "break-words",
                  line.startsWith("$")
                    ? "text-foreground"
                    : line.includes("warning") || line.includes("cycle")
                      ? "text-destructive"
                      : "text-muted-foreground",
                )}
              >
                {line}
              </p>
            ))}
          </div>
        </>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Sub-Components
// ---------------------------------------------------------------------------

/** Keeps SVG labels legible where an edge runs behind them. */
const LABEL_HALO = {
  stroke: "var(--card)",
  strokeWidth: 4,
  strokeLinejoin: "round",
  paintOrder: "stroke",
} as const;

function NodeBadge({
  x,
  y,
  color,
  children,
}: {
  x: number;
  y: number;
  color: string;
  children: string;
}) {
  return (
    <g transform={`translate(${x}, ${y})`}>
      <circle r={8} fill="var(--background)" stroke={color} strokeWidth={1} />
      <text y={4} textAnchor="middle" fill={color} fontSize="12">
        {children}
      </text>
    </g>
  );
}

function Panel({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="min-w-0 p-4 text-sm sm:p-5">
      <h4 className="mb-2 font-semibold text-foreground">{title}</h4>
      {children}
    </div>
  );
}

function Meter({ pct }: { pct: number }) {
  return (
    <span className="mt-1.5 block h-1.5 overflow-hidden rounded-full bg-muted">
      <span className="block h-full bg-primary" style={{ width: `${pct}%` }} />
    </span>
  );
}

function MetricRow({
  label,
  value,
  maxVal,
  isInteger,
}: {
  label: string;
  value: number;
  maxVal: number;
  isInteger?: boolean;
}) {
  return (
    <div>
      <div className="flex items-baseline justify-between gap-2 text-xs">
        <dt className="text-muted-foreground">{label}</dt>
        <dd className="font-mono text-foreground">{isInteger ? value : value.toFixed(2)}</dd>
      </div>
      <Meter pct={Math.min((value / maxVal) * 100, 100)} />
    </div>
  );
}

function NodeList({
  nodes,
  selectedNode,
  onSelect,
  children,
}: {
  nodes: GraphNode[];
  selectedNode: string | null;
  onSelect: (id: string) => void;
  children: (node: GraphNode, index: number) => ReactNode;
}) {
  return (
    <ul className="divide-y divide-border border-y border-border">
      {nodes.map((node, i) => (
        <li key={node.id}>
          <button
            type="button"
            aria-pressed={node.id === selectedNode}
            onClick={() => onSelect(node.id)}
            className={cn(
              "min-h-11 w-full py-2 text-left transition-colors",
              node.id === selectedNode ? "text-primary" : "text-foreground hover:text-primary",
            )}
          >
            {children(node, i)}
          </button>
        </li>
      ))}
    </ul>
  );
}
