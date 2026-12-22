"use client";

import { BarChart, GitBranch, Network, Pause, Play, RotateCcw, Target } from "lucide-react";
import { Fragment, type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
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

const ROBOT_COMMANDS = [
  {
    command: "bv --robot-triage",
    description: "Start here: recommendations, quick wins, blockers to clear",
    output: ["quick_ref", "recommendations", "quick_wins", "blockers_to_clear", "project_health"],
  },
  {
    command: "bv --robot-next",
    description: "Just the single top pick + claim command",
    output: ["next_item", "claim_command"],
  },
  {
    command: "bv --robot-plan",
    description: "Parallel execution tracks with unblocks lists",
    output: ["tracks", "dependencies", "critical_path"],
  },
  {
    command: "bv --robot-insights",
    description: "Full graph metrics",
    output: [
      "PageRank",
      "betweenness",
      "HITS",
      "eigenvector",
      "critical_path",
      "cycles",
      "k-core",
    ],
  },
];

const ISSUE_TYPES = [
  { type: "bug", description: "Something broken" },
  { type: "feature", description: "New functionality" },
  { type: "task", description: "Work to do" },
  { type: "epic", description: "Large initiative" },
  { type: "chore", description: "Maintenance" },
];

const PRIORITIES = [
  { priority: 0, label: "Critical", description: "Security, data loss, broken builds" },
  { priority: 1, label: "High", description: "Important work" },
  { priority: 2, label: "Medium", description: "Default priority" },
  { priority: 3, label: "Low", description: "Nice to have" },
  { priority: 4, label: "Backlog", description: "Future consideration" },
];

const METRICS = [
  {
    name: "PageRank",
    description: "How central is this issue? High PageRank = many things depend on it",
    usage: "Focus on high PageRank blockers first",
  },
  {
    name: "Betweenness",
    description: "How often does this issue sit on critical paths?",
    usage: "Clearing high betweenness issues unblocks the most work",
  },
  {
    name: "Critical Path",
    description: "The longest chain of dependencies",
    usage: "Prioritize work on the critical path to reduce total time",
  },
  {
    name: "Cycles",
    description: "Circular dependencies (A blocks B, B blocks A)",
    usage: "Must be resolved, because they create deadlocks",
  },
];

const BEST_PRACTICES = [
  {
    title: "Start with br ready",
    description: "Find work that has no blockers, so you can start immediately",
  },
  {
    title: "Use br dep add for dependencies",
    description: "Explicit dependencies enable smart prioritization",
  },
  {
    title: "Claim work with --status=in_progress",
    description: "Prevents duplicate work by other agents",
  },
  {
    title: "Close issues promptly",
    description: "Unblocks dependent work faster",
  },
  {
    title: "Run br sync --flush-only before committing",
    description:
      "Confirms .beads/issues.jsonl matches the DB; then commit .beads/ with your code",
  },
];

export function BeadsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Track issues with dependencies and let graph analysis guide your work.
      </GoalBanner>

      {/* What Is Beads */}
      <Section title="What Is beads_rust (br)?">
        <Paragraph>
          <Highlight>beads_rust</Highlight> (<InlineCode>br</InlineCode>) is a graph-aware issue
          tracking system designed for agent workflows. It tracks dependencies between tasks and
          uses graph algorithms to tell you what to work on next.
        </Paragraph>
        <Paragraph>
          <Highlight>BV (Beads Viewer)</Highlight> is the TUI and CLI for working with beads. It
          provides both interactive views and machine-readable outputs for agents.
        </Paragraph>
        <TipBox variant="info">
          <InlineCode>br</InlineCode> is the CLI for the beads_rust issue tracker. Use{" "}
          <InlineCode>br --help</InlineCode> for all available commands.
        </TipBox>

        <FeatureGrid>
          <FeatureCard
            icon={<GitBranch className="h-5 w-5" />}
            title="Dependency Tracking"
            description="Issues can block other issues"
          />
          <FeatureCard
            icon={<BarChart className="h-5 w-5" />}
            title="Graph Metrics"
            description="PageRank, betweenness, critical path"
          />
          <FeatureCard
            icon={<Target className="h-5 w-5" />}
            title="Smart Triage"
            description="Know what to work on next"
          />
          <FeatureCard
            icon={<Network className="h-5 w-5" />}
            title="Git Integration"
            description="All data lives in .beads/"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Core Commands */}
      <Section title="Core br Commands">
        <Paragraph>
          <InlineCode>br</InlineCode> is the CLI for managing beads issues:
        </Paragraph>

        <CommandList
          commands={[
            {
              command: "br ready",
              description: "Show issues ready to work (no blockers)",
            },
            {
              command: "br list --status=open",
              description: "All open issues",
            },
            {
              command: "br show <id>",
              description: "Detailed view with dependencies",
            },
            {
              command: 'br create "..." -t task -p 2',
              description: "Create a new issue",
            },
            {
              command: "br update <id> --status=in_progress",
              description: "Claim work",
            },
            {
              command: "br close <id>",
              description: "Mark complete",
            },
            {
              command: "br dep add <issue> <depends-on>",
              description: "Add a dependency",
            },
            {
              command: "br sync --flush-only",
              description: "Export DB to .beads/issues.jsonl (never runs git)",
            },
          ]}
        />

        <TipBox variant="warning">
          <strong>Important:</strong> Never run bare <InlineCode>bv</InlineCode>. It launches a TUI.
          Use <InlineCode>bv --robot-*</InlineCode> flags for agent output.
        </TipBox>
      </Section>

      <Divider />

      {/* BV Robot Commands */}
      <Section title="BV Robot Commands">
        <Paragraph>BV provides machine-readable outputs with precomputed graph metrics:</Paragraph>

        <ul className="divide-y divide-border border-y border-border">
          {ROBOT_COMMANDS.map((robot) => (
            <li key={robot.command} className="grid gap-x-6 gap-y-1 py-4 sm:grid-cols-2">
              <code className="font-mono text-sm font-bold leading-relaxed text-primary">
                {robot.command}
              </code>
              <div>
                <p className="text-[0.9375rem] leading-relaxed text-foreground">
                  {robot.description}
                </p>
                <p className="mt-1 font-mono text-xs leading-relaxed text-muted-foreground">
                  {robot.output.join(", ")}
                </p>
              </div>
            </li>
          ))}
        </ul>
      </Section>

      <Divider />

      {/* Issue Types & Priorities */}
      <Section title="Issue Types & Priorities">
        <div className="grid gap-x-10 gap-y-8 md:grid-cols-2">
          <div>
            <h3 className="mb-3 font-semibold text-foreground">Types</h3>
            <dl className="divide-y divide-border border-y border-border text-[0.9375rem]">
              {ISSUE_TYPES.map((issue) => (
                <div key={issue.type} className="grid grid-cols-[6rem_minmax(0,1fr)] gap-x-4 py-2.5">
                  <dt className="font-mono text-sm leading-6 text-foreground">{issue.type}</dt>
                  <dd className="text-muted-foreground">{issue.description}</dd>
                </div>
              ))}
            </dl>
          </div>

          <div>
            <h3 className="mb-3 font-semibold text-foreground">Priorities (0-4)</h3>
            <dl className="divide-y divide-border border-y border-border text-[0.9375rem]">
              {PRIORITIES.map((level) => (
                <div
                  key={level.priority}
                  className="grid grid-cols-[6rem_minmax(0,1fr)] gap-x-4 py-2.5"
                >
                  <dt className="text-foreground">
                    <span className="mr-3 font-mono text-sm text-muted-foreground">
                      {level.priority}
                    </span>
                    {level.label}
                  </dt>
                  <dd className="text-muted-foreground">{level.description}</dd>
                </div>
              ))}
            </dl>
          </div>
        </div>
      </Section>

      <Divider />

      {/* The Agent Workflow */}
      <Section title="The Agent Workflow">
        <InteractiveDependencyGraph />
      </Section>

      <Divider />

      {/* Understanding Graph Metrics */}
      <Section title="Understanding Graph Metrics">
        <Paragraph>BV calculates graph metrics to help prioritize work:</Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          {METRICS.map((metric) => (
            <div
              key={metric.name}
              className="grid gap-x-6 gap-y-1 py-4 sm:grid-cols-[9rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{metric.name}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">
                {metric.description}
              </dd>
              <dd className="text-[0.9375rem] leading-relaxed text-foreground sm:col-start-2">
                {metric.usage}
              </dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Best Practices */}
      <Section title="Best Practices">
        <dl className="divide-y divide-border border-y border-border">
          {BEST_PRACTICES.map((practice) => (
            <div key={practice.title} className="grid gap-x-6 gap-y-1 py-3.5 sm:grid-cols-2">
              <dt className="font-semibold leading-snug text-foreground">{practice.title}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">
                {practice.description}
              </dd>
            </div>
          ))}
        </dl>

        <TipBox variant="info">
          Always commit <InlineCode>.beads/</InlineCode> with your code changes. It&apos;s the
          authoritative source of truth for issue state.
        </TipBox>
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now">
        <CodeBlock
          code={`# See what's ready to work on
$ br ready

# Get smart triage recommendations
$ bv --robot-triage | jq '.triage.quick_ref'

# Create a task
$ br create "Add login page" -t feature -p 2

# Start working on it
$ br update bd-1 --status=in_progress

# Final export check before committing (br never runs git)
$ br sync --flush-only`}
          showLineNumbers
        />
      </Section>
    </div>
  );
}

// =============================================================================
// DEPENDENCY GRAPH DATA
// =============================================================================

type BeadStatus = "open" | "in_progress" | "closed";
type BeadType = "bug" | "feature" | "task" | "epic" | "chore";
type BeadPriority = 0 | 1 | 2 | 3 | 4;

/** What the reader sees: "open" splits into ready and blocked. */
type BeadState = "closed" | "in_progress" | "ready" | "blocked";

interface BeadNode {
  id: string;
  title: string;
  status: BeadStatus;
  type: BeadType;
  priority: BeadPriority;
  deps: string[];
  description: string;
}

const WORKFLOW_STEPS = [
  {
    id: "create",
    title: "Create Bead",
    description: "Create a new issue with type and priority",
    command: 'br create "Setup DB schema" -t task -p 1',
  },
  {
    id: "deps",
    title: "Add Dependencies",
    description: "Link issues that block each other",
    command: "br dep add bd-5 bd-3",
  },
  {
    id: "ready",
    title: "Check Ready Work",
    description: "Find unblocked issues to work on",
    command: "br ready",
  },
  {
    id: "claim",
    title: "Claim & Start",
    description: "Mark an issue as in-progress",
    command: "br update bd-3 --status=in_progress",
  },
  {
    id: "complete",
    title: "Complete & Close",
    description: "Mark done, unblocking dependents",
    command: "br close bd-3",
  },
  {
    id: "sync",
    title: "Sync to JSONL",
    description: "Persist state to .beads/issues.jsonl",
    command: "br sync --flush-only",
  },
] as const;

const INITIAL_BEADS: BeadNode[] = [
  {
    id: "bd-1",
    title: "Setup DB schema",
    status: "closed",
    type: "task",
    priority: 1,
    deps: [],
    description: "Create PostgreSQL schema with migrations",
  },
  {
    id: "bd-2",
    title: "Create API routes",
    status: "closed",
    type: "task",
    priority: 1,
    deps: [],
    description: "REST endpoints for core resources",
  },
  {
    id: "bd-3",
    title: "Auth middleware",
    status: "open",
    type: "feature",
    priority: 0,
    deps: ["bd-1"],
    description: "JWT validation and session management",
  },
  {
    id: "bd-4",
    title: "User endpoints",
    status: "open",
    type: "feature",
    priority: 2,
    deps: ["bd-1", "bd-2"],
    description: "CRUD for user profiles and settings",
  },
  {
    id: "bd-5",
    title: "Admin dashboard",
    status: "open",
    type: "epic",
    priority: 2,
    deps: ["bd-3", "bd-4"],
    description: "Admin panel with role-based access",
  },
  {
    id: "bd-6",
    title: "Email service",
    status: "open",
    type: "task",
    priority: 3,
    deps: ["bd-4"],
    description: "Transactional email via SendGrid",
  },
  {
    id: "bd-7",
    title: "Fix login bug",
    status: "open",
    type: "bug",
    priority: 0,
    deps: ["bd-3"],
    description: "Login fails when session cookie expires",
  },
  {
    id: "bd-8",
    title: "Integration tests",
    status: "open",
    type: "chore",
    priority: 2,
    deps: ["bd-5", "bd-6"],
    description: "E2E test suite for all endpoints",
  },
  {
    id: "bd-9",
    title: "Deploy pipeline",
    status: "open",
    type: "task",
    priority: 1,
    deps: ["bd-8", "bd-7"],
    description: "CI/CD pipeline with staging and prod",
  },
];

const CRITICAL_PATH_IDS = ["bd-1", "bd-3", "bd-5", "bd-8", "bd-9"];

const INITIAL_TERMINAL = [
  "$ br ready",
  "  bd-3  P0  Auth middleware        (feature)",
  "  bd-4  P2  User endpoints         (feature)",
  "",
  "2 issues ready to work on.",
];

const STATE_LABELS: Record<BeadState, string> = {
  closed: "Closed",
  ready: "Ready",
  in_progress: "In Progress",
  blocked: "Blocked",
};

const STATE_TEXT: Record<BeadState, string> = {
  closed: "text-green",
  ready: "text-primary",
  in_progress: "text-amber",
  blocked: "text-muted-foreground",
};

const PRIORITY_LABELS = ["Critical", "High", "Medium", "Low", "Backlog"];

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

const PANEL_TITLE = "text-sm font-semibold text-foreground";

/** Determine if a bead is "ready" -- all deps are closed */
function isBeadReady(bead: BeadNode, beadMap: Map<string, BeadNode>): boolean {
  if (bead.status === "closed" || bead.status === "in_progress") return false;
  return bead.deps.every((d) => beadMap.get(d)?.status === "closed");
}

function beadState(bead: BeadNode, beadMap: Map<string, BeadNode>): BeadState {
  if (bead.status !== "open") return bead.status;
  return isBeadReady(bead, beadMap) ? "ready" : "blocked";
}

/** Compute transitive dependents count for importance scoring */
function computeImportanceScores(beads: BeadNode[]): Record<string, number> {
  const dependents: Record<string, Set<string>> = {};
  for (const b of beads) dependents[b.id] = new Set();
  for (const b of beads) {
    for (const dep of b.deps) {
      dependents[dep]?.add(b.id);
    }
  }
  const scores: Record<string, number> = {};
  for (const b of beads) {
    const visited = new Set<string>();
    const queue = [b.id];
    while (queue.length) {
      const cur = queue.shift()!;
      for (const d of dependents[cur] ?? []) {
        if (!visited.has(d)) {
          visited.add(d);
          queue.push(d);
        }
      }
    }
    scores[b.id] = visited.size;
  }
  return scores;
}

// =============================================================================
// GRAPH LAYOUTS: left to right with room, top to bottom on a phone
// =============================================================================

interface GraphLayout {
  id: string;
  width: number;
  height: number;
  nodeW: number;
  nodeH: number;
  fontSize: number;
  positions: Record<string, [number, number]>;
  edge: (from: [number, number], to: [number, number]) => string;
}

const WIDE_LAYOUT: GraphLayout = {
  id: "wide",
  width: 706,
  height: 304,
  nodeW: 150,
  nodeH: 58,
  fontSize: 12,
  positions: {
    "bd-1": [2, 12],
    "bd-2": [2, 126],
    "bd-3": [186, 12],
    "bd-4": [186, 126],
    "bd-5": [370, 12],
    "bd-6": [370, 126],
    "bd-7": [370, 240],
    "bd-8": [554, 69],
    "bd-9": [554, 200],
  },
  edge: ([fromX, fromY], [toX, toY]) => {
    // bd-8 and bd-9 share a column, so their edge runs straight down.
    if (fromX === toX) return `M ${fromX + 75} ${fromY + 58} V ${toY - 2}`;
    const x1 = fromX + 150;
    const y1 = fromY + 29;
    const y2 = toY + 29;
    const mid = (x1 + toX) / 2;
    return `M ${x1} ${y1} C ${mid} ${y1}, ${mid} ${y2}, ${toX - 2} ${y2}`;
  },
};

const TALL_LAYOUT: GraphLayout = {
  id: "tall",
  width: 318,
  height: 484,
  nodeW: 148,
  nodeH: 66,
  fontSize: 14.5,
  positions: {
    "bd-1": [2, 4],
    "bd-2": [168, 4],
    "bd-3": [2, 107],
    "bd-4": [168, 107],
    "bd-5": [2, 210],
    "bd-6": [168, 210],
    "bd-7": [2, 313],
    "bd-8": [168, 313],
    "bd-9": [85, 416],
  },
  edge: ([fromX, fromY], [toX, toY]) => {
    const y1 = fromY + 66;
    // bd-3 to bd-7 skips a row: go around bd-5 through the gutter.
    if (toY - fromY > 110) {
      const x = fromX + 136;
      return `M ${x} ${y1} C ${x + 28} ${y1 + 36}, ${x + 28} ${toY - 36}, ${x} ${toY - 2}`;
    }
    const x1 = fromX + 74;
    const x2 = toX + 74;
    const mid = (y1 + toY) / 2;
    return `M ${x1} ${y1} C ${x1} ${mid}, ${x2} ${mid}, ${x2} ${toY - 2}`;
  },
};

type EdgeKind = BeadStatus | "ready" | "critical";

const EDGE_STROKE: Record<EdgeKind, string> = {
  closed: "stroke-green",
  in_progress: "stroke-amber",
  ready: "stroke-primary",
  open: "stroke-muted-foreground",
  critical: "stroke-foreground",
};

const EDGE_FILL: Record<EdgeKind, string> = {
  closed: "fill-green",
  in_progress: "fill-amber",
  ready: "fill-primary",
  open: "fill-muted-foreground",
  critical: "fill-foreground",
};

const NODE_STROKE: Record<BeadState, string> = {
  closed: "stroke-green",
  in_progress: "stroke-amber",
  ready: "stroke-primary",
  blocked: "stroke-border",
};

const STATUS_ICON: Record<BeadState, ReactNode> = {
  closed: <path d="M -4 0 L -1 3 L 4 -3" className="fill-none stroke-green" strokeWidth="1.8" />,
  ready: <path d="M -3 -4.5 L 4 0 L -3 4.5 Z" className="fill-primary" />,
  in_progress: (
    <circle r="4" className="fill-none stroke-amber" strokeWidth="1.8" strokeDasharray="6 3" />
  ),
  blocked: (
    <g>
      <rect x="-4" y="-1" width="8" height="6" rx="1" className="fill-muted-foreground" />
      <path
        d="M -2.2 -1 V -2.6 A 2.2 2.2 0 0 1 2.2 -2.6 V -1"
        className="fill-none stroke-muted-foreground"
        strokeWidth="1.4"
      />
    </g>
  ),
};

function BeadGraph({
  layout,
  beads,
  beadMap,
  importance,
  activeId,
  showCriticalPath,
  onActivate,
  onHover,
  className,
}: {
  layout: GraphLayout;
  beads: BeadNode[];
  beadMap: Map<string, BeadNode>;
  importance: Record<string, number>;
  activeId: string | null;
  showCriticalPath: boolean;
  onActivate: (id: string) => void;
  onHover: (id: string | null) => void;
  className: string;
}) {
  const { nodeW, nodeH, fontSize, positions } = layout;
  const maxImportance = Math.max(1, ...Object.values(importance));

  return (
    <svg
      viewBox={`0 0 ${layout.width} ${layout.height}`}
      className={className}
      role="group"
      aria-label="Bead dependency graph. Each bead is a button: press Enter to claim a ready bead or close one in progress."
    >
      <defs>
        {(Object.keys(EDGE_FILL) as EdgeKind[]).map((kind) => (
          <marker
            key={kind}
            id={`bead-arrow-${layout.id}-${kind}`}
            viewBox="0 0 10 10"
            refX="9"
            refY="5"
            markerWidth="8"
            markerHeight="8"
            markerUnits="userSpaceOnUse"
            orient="auto-start-reverse"
          >
            <path d="M 0 0 L 10 5 L 0 10 z" className={EDGE_FILL[kind]} />
          </marker>
        ))}
      </defs>

      {/* Dependency edges */}
      {beads.map((bead) =>
        bead.deps.map((depId) => {
          const src = beadMap.get(depId);
          if (!src) return null;
          const isCritical =
            showCriticalPath &&
            CRITICAL_PATH_IDS.includes(depId) &&
            CRITICAL_PATH_IDS.includes(bead.id);
          const kind: EdgeKind = isCritical
            ? "critical"
            : src.status === "closed" && isBeadReady(bead, beadMap)
              ? "ready"
              : src.status;
          const isConnected = activeId === bead.id || activeId === depId;

          return (
            <path
              key={`${depId}->${bead.id}`}
              d={layout.edge(positions[depId], positions[bead.id])}
              strokeWidth={isCritical || isConnected ? 2.25 : 1.5}
              strokeOpacity={isCritical || isConnected ? 1 : 0.6}
              markerEnd={`url(#bead-arrow-${layout.id}-${kind})`}
              className={cn(
                "fill-none transition-[stroke,stroke-width,stroke-opacity] duration-300",
                EDGE_STROKE[kind],
              )}
            />
          );
        }),
      )}

      {/* Bead nodes */}
      {beads.map((bead) => {
        const [x, y] = positions[bead.id];
        const state = beadState(bead, beadMap);
        const isActive = activeId === bead.id;
        const isCritical = showCriticalPath && CRITICAL_PATH_IDS.includes(bead.id);
        const imp = importance[bead.id] ?? 0;
        const isClickable = state === "ready" || state === "in_progress";
        const nodeId = `bead-node-${layout.id}-${bead.id}`;
        const actionHint =
          state === "ready"
            ? ". Press Enter to claim"
            : state === "in_progress"
              ? ". Press Enter to close"
              : "";

        return (
          <Fragment key={bead.id}>
            {/* Outside the button: text inside it would count as visible
                content missing from the name (label-in-name). */}
            <desc id={`${nodeId}-d`}>
              {`${bead.title}, ${STATE_LABELS[state].toLowerCase()}${actionHint}`}
            </desc>
            <g
              role="button"
              tabIndex={0}
              // Named by the node's own visible texts (priority, id, shown
              // title, type, importance) so speech input can target what
              // is on screen; full title + status/action go in the <desc>.
              aria-labelledby={[
                `${nodeId}-p`,
                `${nodeId}-i`,
                `${nodeId}-t`,
                `${nodeId}-y`,
                imp > 0 ? `${nodeId}-m` : null,
              ]
                .filter(Boolean)
                .join(" ")}
              aria-describedby={`${nodeId}-d`}
              aria-disabled={!isClickable}
              transform={`translate(${x} ${y})`}
              onClick={() => onActivate(bead.id)}
              onKeyDown={(event) => {
                if (event.key === "Enter" || event.key === " ") {
                  event.preventDefault();
                  onActivate(bead.id);
                }
              }}
              onFocus={() => onHover(bead.id)}
              onBlur={() => onHover(null)}
              onMouseEnter={() => onHover(bead.id)}
              onMouseLeave={() => onHover(null)}
              className={cn(
                "group focus-visible:outline-hidden",
                isClickable ? "cursor-pointer" : "cursor-default",
              )}
              fontSize={fontSize}
            >
              <rect
                width={nodeW}
                height={nodeH}
                rx={6}
                strokeWidth={isActive ? 2.25 : 1.25}
                className={cn(
                  "group-focus-visible:stroke-ring",
                  isActive ? "fill-muted" : "fill-background",
                  isCritical ? "stroke-foreground" : NODE_STROKE[state],
                )}
              />
              <g transform={`translate(11 ${nodeH / 2})`}>{STATUS_ICON[state]}</g>
              <text
                id={`${nodeId}-p`}
                x={nodeW - 8}
                y={nodeH * 0.31}
                textAnchor="end"
                className={cn(
                  "font-mono font-bold",
                  bead.priority === 0
                    ? "fill-destructive"
                    : bead.priority === 1
                      ? "fill-amber"
                      : "fill-muted-foreground",
                )}
              >
                P{bead.priority}
              </text>
              <text
                id={`${nodeId}-i`}
                x={22}
                y={nodeH * 0.31}
                className="fill-muted-foreground font-mono"
              >
                {bead.id}
              </text>
              <text
                id={`${nodeId}-t`}
                x={22}
                y={nodeH * 0.59}
                className={cn(
                  "font-semibold",
                  state === "blocked" ? "fill-muted-foreground" : "fill-foreground",
                )}
              >
                {bead.title.length > 15 ? bead.title.slice(0, 14) + "\u2026" : bead.title}
              </text>
              <text id={`${nodeId}-y`} x={22} y={nodeH * 0.84} className="fill-muted-foreground">
                {bead.type}
              </text>
              {imp > 0 && (
                <>
                  <text
                    id={`${nodeId}-m`}
                    x={nodeW - 8}
                    y={nodeH * 0.84}
                    textAnchor="end"
                    className="fill-muted-foreground font-mono"
                  >
                    {imp}
                  </text>
                  <rect
                    x={nodeW - 24 - (imp / maxImportance) * 36}
                    y={nodeH * 0.84 - fontSize * 0.5}
                    width={(imp / maxImportance) * 36}
                    height={4}
                    rx={1}
                    className="fill-muted-foreground"
                  />
                </>
              )}
            </g>
          </Fragment>
        );
      })}
    </svg>
  );
}

// =============================================================================
// INTERACTIVE DEPENDENCY GRAPH
// =============================================================================

function InteractiveDependencyGraph() {
  const [beads, setBeads] = useState<BeadNode[]>(INITIAL_BEADS);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [hoveredId, setHoveredId] = useState<string | null>(null);
  const [showCriticalPath, setShowCriticalPath] = useState(false);
  const [activeStep, setActiveStep] = useState(0);
  const [terminalLines, setTerminalLines] = useState<string[]>(INITIAL_TERMINAL);
  const [isAutoPlaying, setIsAutoPlaying] = useState(false);
  const autoPlayTimersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const beadMap = useMemo(() => new Map(beads.map((b) => [b.id, b])), [beads]);

  const importance = useMemo(() => computeImportanceScores(beads), [beads]);

  // Reverse deps: what does each bead unblock?
  const unblocksMap = useMemo(() => {
    const m: Record<string, string[]> = {};
    for (const b of beads) m[b.id] = [];
    for (const b of beads) {
      for (const dep of b.deps) {
        m[dep]?.push(b.id);
      }
    }
    return m;
  }, [beads]);

  // Ready beads: open + all deps closed
  const readyBeads = useMemo(() => beads.filter((b) => isBeadReady(b, beadMap)), [beads, beadMap]);

  // Blocked beads: open + at least one dep not closed
  const blockedBeads = useMemo(
    () => beads.filter((b) => b.status === "open" && !isBeadReady(b, beadMap)),
    [beads, beadMap],
  );

  const closedCount = beads.filter((b) => b.status === "closed").length;
  const progress = Math.round((closedCount / beads.length) * 100);
  const stats: { state: BeadState; value: number }[] = [
    { state: "closed", value: closedCount },
    { state: "in_progress", value: beads.filter((b) => b.status === "in_progress").length },
    { state: "ready", value: readyBeads.length },
    { state: "blocked", value: blockedBeads.length },
  ];

  const addTerminalLine = useCallback((line: string) => {
    setTerminalLines((prev) => [...prev.slice(-8), line]);
  }, []);

  const setBeadStatus = useCallback((id: string, status: BeadStatus) => {
    setBeads((prev) => prev.map((b) => (b.id === id ? { ...b, status } : b)));
  }, []);

  const handleNodeClick = useCallback(
    (id: string) => {
      setSelectedId(id);
      const bead = beadMap.get(id);
      if (!bead) return;

      const state = beadState(bead, beadMap);

      if (state === "ready") {
        // Start working on it
        setBeadStatus(id, "in_progress");
        addTerminalLine(`$ br update ${id} --status=in_progress`);
        addTerminalLine(`  Updated ${id}: open -> in_progress`);
        setActiveStep(3); // claim step
      } else if (state === "in_progress") {
        // Complete it
        setBeadStatus(id, "closed");
        addTerminalLine(`$ br close ${id}`);
        addTerminalLine(`  Closed ${id}: ${bead.title}`);

        // Check what gets unblocked
        const unblocked = unblocksMap[id] ?? [];
        if (unblocked.length > 0) {
          addTerminalLine(`  Unblocked: ${unblocked.join(", ")}`);
        }
        setActiveStep(4); // complete step
      }
    },
    [beadMap, setBeadStatus, addTerminalLine, unblocksMap],
  );

  const clearAutoPlayTimers = useCallback(() => {
    for (const t of autoPlayTimersRef.current) clearTimeout(t);
    autoPlayTimersRef.current = [];
  }, []);

  const handleReset = useCallback(() => {
    clearAutoPlayTimers();
    setBeads(INITIAL_BEADS);
    setSelectedId(null);
    setHoveredId(null);
    setShowCriticalPath(false);
    setActiveStep(0);
    setIsAutoPlaying(false);
    setTerminalLines(INITIAL_TERMINAL);
  }, [clearAutoPlayTimers]);

  // Auto-play demo: walk through workflow steps
  const handleAutoPlay = useCallback(() => {
    if (isAutoPlaying) {
      setIsAutoPlaying(false);
      clearAutoPlayTimers();
      return;
    }
    handleReset();
    setIsAutoPlaying(true);

    // Step 0: create (already done, just show)
    setTerminalLines([
      '$ br create "Setup DB schema" -t task -p 1',
      "  Created bd-1: Setup DB schema",
      '$ br create "Auth middleware" -t feature -p 0',
      "  Created bd-3: Auth middleware",
    ]);

    autoPlayTimersRef.current = [
      // Step 1: deps
      setTimeout(() => {
        setActiveStep(1);
        addTerminalLine("$ br dep add bd-3 bd-1");
        addTerminalLine("  bd-3 now depends on bd-1");
        addTerminalLine("$ br dep add bd-5 bd-3");
        addTerminalLine("  bd-5 now depends on bd-3");
      }, 2500),

      // Step 2: ready
      setTimeout(() => {
        setActiveStep(2);
        addTerminalLine("$ br ready");
        addTerminalLine("  bd-3  P0  Auth middleware");
        addTerminalLine("  bd-4  P2  User endpoints");
      }, 5000),

      // Step 3: claim bd-3
      setTimeout(() => {
        setActiveStep(3);
        setSelectedId("bd-3");
        setBeadStatus("bd-3", "in_progress");
        addTerminalLine("$ br update bd-3 --status=in_progress");
        addTerminalLine("  Updated bd-3: open -> in_progress");
      }, 7500),

      // Step 4: close bd-3
      setTimeout(() => {
        setActiveStep(4);
        setBeadStatus("bd-3", "closed");
        addTerminalLine("$ br close bd-3");
        addTerminalLine("  Closed bd-3: Auth middleware");
        addTerminalLine("  Unblocked: bd-7");
      }, 10000),

      // Step 5: sync
      setTimeout(() => {
        setActiveStep(5);
        addTerminalLine("$ br sync --flush-only");
        addTerminalLine("  Synced 9 issues to .beads/issues.jsonl");
        addTerminalLine("  (br never runs git: git add .beads/ && git commit)");
        setIsAutoPlaying(false);
      }, 12500),
    ];
  }, [isAutoPlaying, handleReset, addTerminalLine, setBeadStatus, clearAutoPlayTimers]);

  // Cleanup on unmount
  useEffect(() => clearAutoPlayTimers, [clearAutoPlayTimers]);

  const activeId = selectedId ?? hoveredId;
  const activeBead = activeId ? beadMap.get(activeId) : null;
  const step = WORKFLOW_STEPS[activeStep];

  const graphProps = {
    beads,
    beadMap,
    importance,
    activeId,
    showCriticalPath,
    onActivate: handleNodeClick,
    onHover: setHoveredId,
  };

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Workflow steps */}
      <div className="flex items-center justify-between gap-3 border-b border-border px-4 py-2.5 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">Workflow Steps</h3>
        <button
          type="button"
          onClick={handleAutoPlay}
          className={cn(
            CONTROL_BUTTON,
            !isAutoPlaying &&
              "border-primary bg-primary text-primary-foreground hover:bg-primary/90",
          )}
        >
          {isAutoPlaying ? (
            <Pause className="size-4" aria-hidden="true" />
          ) : (
            <Play className="size-4" aria-hidden="true" />
          )}
          {isAutoPlaying ? "Stop Demo" : "Auto Demo"}
        </button>
      </div>

      <ol className="grid grid-cols-2 px-2 py-1 sm:grid-cols-3 sm:px-3">
        {WORKFLOW_STEPS.map((s, i) => (
          <li key={s.id}>
            <button
              type="button"
              onClick={() => {
                if (!isAutoPlaying) {
                  setActiveStep(i);
                }
              }}
              aria-current={activeStep === i ? "step" : undefined}
              className={cn(
                "flex min-h-11 w-full items-center gap-2 rounded-sm px-2 text-left text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                activeStep === i
                  ? "font-semibold text-primary"
                  : activeStep > i
                    ? "text-foreground"
                    : "text-muted-foreground hover:text-foreground",
              )}
            >
              <span className="font-mono">{i + 1}</span>
              {s.title}
            </button>
          </li>
        ))}
      </ol>

      <div className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1 border-y border-border bg-background px-4 py-3 sm:px-5">
        <p className="text-sm text-muted-foreground">{step.description}</p>
        <code className="font-mono text-xs text-foreground [overflow-wrap:anywhere]">
          <span className="text-green">$ </span>
          {step.command}
        </code>
      </div>

      {/* Progress */}
      <div className="grid items-center gap-x-8 gap-y-3 border-b border-border px-4 py-3.5 sm:px-5 md:grid-cols-[minmax(0,1fr)_auto]">
        <div>
          <p className="flex justify-between text-sm">
            <span className="text-muted-foreground">Project Progress</span>
            <span className="font-mono text-foreground">{progress}%</span>
          </p>
          <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-muted" aria-hidden="true">
            <div
              className="h-full bg-green transition-[width] duration-500 motion-reduce:transition-none"
              style={{ width: `${progress}%` }}
            />
          </div>
        </div>
        <dl className="flex flex-wrap gap-x-5 gap-y-1 text-sm">
          {stats.map((stat) => (
            <div key={stat.state} className="flex gap-1.5">
              <dt className={STATE_TEXT[stat.state]}>{STATE_LABELS[stat.state]}</dt>
              <dd className="font-mono text-foreground">{stat.value}</dd>
            </div>
          ))}
        </dl>
      </div>

      {/* Graph toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-3 px-4 pt-3 sm:px-5">
        <p className="text-sm text-muted-foreground">
          Click a <span className="font-medium text-primary">ready</span> node to start, click{" "}
          <span className="font-medium text-amber">in-progress</span> to close.
        </p>
        <div className="flex gap-2">
          <button
            type="button"
            onClick={() => setShowCriticalPath((v) => !v)}
            aria-pressed={showCriticalPath}
            className={CONTROL_BUTTON}
          >
            {showCriticalPath ? "Hide" : "Show"} Critical Path
          </button>
          <button type="button" onClick={handleReset} className={CONTROL_BUTTON}>
            <RotateCcw className="size-4" aria-hidden="true" />
            Reset
          </button>
        </div>
      </div>

      {/* Graph */}
      <div
        className="overflow-x-auto px-1.5 py-4 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-5"
        tabIndex={0}
        role="region"
        aria-label="Bead dependency graph (scrolls sideways on small screens)"
      >
        <BeadGraph
          layout={TALL_LAYOUT}
          className="mx-auto h-auto w-full max-w-md md:hidden"
          {...graphProps}
        />
        <BeadGraph
          layout={WIDE_LAYOUT}
          className="h-auto w-full min-w-[706px] max-md:hidden"
          {...graphProps}
        />
      </div>

      {/* Legend */}
      <ul className="flex flex-wrap gap-x-5 gap-y-1 px-4 pb-4 text-xs text-muted-foreground sm:px-5">
        {(["closed", "ready", "in_progress", "blocked"] as const).map((state) => (
          <li key={state} className="flex items-center gap-1.5">
            <svg viewBox="-6 -6 12 12" className="size-3.5" aria-hidden="true">
              {STATUS_ICON[state]}
            </svg>
            {STATE_LABELS[state]}
          </li>
        ))}
        <li className="flex items-center gap-1.5">
          <span className="h-0.5 w-3.5 bg-foreground" aria-hidden="true" />
          Critical Path
        </li>
        <li className="flex items-center gap-1.5">
          <span className="h-1 w-3.5 rounded-[1px] bg-muted-foreground" aria-hidden="true" />
          Importance: how many beads wait on this one
        </li>
      </ul>

      {/* Selected bead */}
      <div className="border-t border-border px-4 py-4 sm:min-h-[12.75rem] sm:px-5">
        {activeBead ? (
          <BeadDetail
            bead={activeBead}
            beadMap={beadMap}
            importance={importance[activeBead.id] ?? 0}
            unblocks={unblocksMap[activeBead.id] ?? []}
            onActivate={handleNodeClick}
          />
        ) : (
          <p className="text-sm text-muted-foreground">
            Select a bead to see what it depends on and what it unblocks.
          </p>
        )}
      </div>

      {/* Queues */}
      <div className="grid divide-y divide-border border-t border-border md:min-h-[13rem] md:grid-cols-2 md:divide-x md:divide-y-0">
        <div className="min-w-0 px-2 py-4 sm:px-3">
          <h4 className={cn(PANEL_TITLE, "flex justify-between px-2")}>
            Ready Queue
            <span className="font-mono font-normal text-primary">{readyBeads.length}</span>
          </h4>
          {readyBeads.length === 0 ? (
            <p className="mt-2 px-2 text-sm text-muted-foreground">
              No beads ready. Close blockers first.
            </p>
          ) : (
            <ul className="mt-1">
              {[...readyBeads]
                .sort((a, b) => a.priority - b.priority)
                .map((bead) => (
                  <li key={bead.id}>
                    <button
                      type="button"
                      onClick={() => handleNodeClick(bead.id)}
                      onMouseEnter={() => setHoveredId(bead.id)}
                      onMouseLeave={() => setHoveredId(null)}
                      className="flex min-h-11 w-full items-center gap-2.5 rounded-md px-2 text-left text-sm transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                    >
                      <span
                        className={cn(
                          "font-mono text-xs font-bold",
                          bead.priority === 0
                            ? "text-destructive"
                            : bead.priority === 1
                              ? "text-amber"
                              : "text-muted-foreground",
                        )}
                      >
                        P{bead.priority}
                      </span>
                      <span className="font-mono text-xs text-muted-foreground">{bead.id}</span>
                      <span className="min-w-0 flex-1 truncate text-foreground">{bead.title}</span>
                      <span className="text-xs text-muted-foreground">{bead.type}</span>
                    </button>
                  </li>
                ))}
            </ul>
          )}
        </div>

        <div className="min-w-0 px-4 py-4 sm:px-5">
          <h4 className={cn(PANEL_TITLE, "flex justify-between")}>
            Blocked
            <span className="font-mono font-normal text-muted-foreground">
              {blockedBeads.length}
            </span>
          </h4>
          <ul className="mt-2 text-sm">
            {blockedBeads.slice(0, 4).map((bead) => {
              const blockerIds = bead.deps.filter((d) => beadMap.get(d)?.status !== "closed");
              return (
                <li
                  key={bead.id}
                  className="flex items-center gap-2.5 py-1.5"
                  onMouseEnter={() => setHoveredId(bead.id)}
                  onMouseLeave={() => setHoveredId(null)}
                >
                  <span className="font-mono text-xs text-muted-foreground">{bead.id}</span>
                  <span className="min-w-0 flex-1 truncate text-muted-foreground">
                    {bead.title}
                  </span>
                  <span className="whitespace-nowrap font-mono text-xs text-muted-foreground">
                    {"\u2190"} {blockerIds.join(", ")}
                  </span>
                </li>
              );
            })}
          </ul>
        </div>
      </div>

      {/* Terminal */}
      <div className="min-h-[14rem] border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 sm:px-5">
        <p className="mb-1 text-muted-foreground">br terminal</p>
        {terminalLines.map((line, i) => (
          <p
            key={`${i}-${line}`}
            className={cn(
              "sm:whitespace-pre-wrap",
              line.startsWith("$")
                ? "text-foreground"
                : line.startsWith("  Unblocked")
                  ? "text-primary"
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

// =============================================================================
// SELECTED BEAD
// =============================================================================
function BeadDetail({
  bead,
  beadMap,
  importance,
  unblocks,
  onActivate,
}: {
  bead: BeadNode;
  beadMap: Map<string, BeadNode>;
  importance: number;
  unblocks: string[];
  onActivate: (id: string) => void;
}) {
  const state = beadState(bead, beadMap);

  const linked = (ids: string[]) =>
    ids.map((id) => {
      const other = beadMap.get(id);
      const otherState = other ? beadState(other, beadMap) : "blocked";
      return (
        <span key={id} className="mr-4 inline-block">
          <span className="font-mono text-foreground">{id}</span>{" "}
          <span className={STATE_TEXT[otherState]}>{STATE_LABELS[otherState].toLowerCase()}</span>
        </span>
      );
    });

  return (
    <div>
      <p className="flex flex-wrap items-baseline gap-x-3 gap-y-0.5 text-sm">
        <span className="font-mono text-muted-foreground">{bead.id}</span>
        <span className="font-semibold text-foreground">{bead.title}</span>
        <span className={STATE_TEXT[state]}>{STATE_LABELS[state]}</span>
      </p>
      <p className="mt-0.5 text-sm text-muted-foreground">{bead.description}</p>

      <dl className="mt-3 grid grid-cols-[auto_minmax(0,1fr)] gap-x-5 gap-y-1 text-sm">
        <dt className="text-muted-foreground">Priority</dt>
        <dd className="text-foreground">
          P{bead.priority} {PRIORITY_LABELS[bead.priority]}, {bead.type}, importance {importance}
        </dd>
        <dt className="text-muted-foreground">Depends on</dt>
        <dd>
          {bead.deps.length === 0 ? (
            <span className="text-muted-foreground">None (root bead)</span>
          ) : (
            linked(bead.deps)
          )}
        </dd>
        <dt className="text-muted-foreground">Unblocks</dt>
        <dd>
          {unblocks.length === 0 ? (
            <span className="text-muted-foreground">None (leaf bead)</span>
          ) : (
            linked(unblocks)
          )}
        </dd>
      </dl>

      {(state === "ready" || state === "in_progress") && (
        <p className="mt-2 flex flex-wrap items-center gap-x-4 text-sm">
          <button
            type="button"
            onClick={() => onActivate(bead.id)}
            className="min-h-11 rounded-sm text-left font-medium text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
          >
            {state === "ready"
              ? "Click to claim and start working on this bead"
              : "Click to mark complete and unblock downstream beads"}
          </button>
          <code className="font-mono text-xs text-muted-foreground">
            {state === "ready"
              ? `br update ${bead.id} --status=in_progress`
              : `br close ${bead.id}`}
          </code>
        </p>
      )}
      {state === "blocked" && (
        <p className="mt-2 text-sm text-muted-foreground">Blocked by unfinished dependencies</p>
      )}
    </div>
  );
}
