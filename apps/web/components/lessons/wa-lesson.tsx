"use client";

import {
  AlertCircle,
  ChevronLeft,
  ChevronRight,
  Eye,
  Pause,
  Play,
  Search,
  Shield,
  Zap,
} from "lucide-react";
import { useEffect, useState, type ReactNode } from "react";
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

export function WaLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Coordinate multiple AI coding agents with FrankenTerm (ft), the successor to WezTerm
        Automata (wa), using real-time observation and automation.
      </GoalBanner>

      {/* Section 1: What Is FrankenTerm */}
      <Section title="What Is FrankenTerm?">
        <Paragraph>
          <Highlight>FrankenTerm (ft)</Highlight>, the successor to WezTerm Automata (wa), is a
          swarm-native terminal platform that captures pane output in real time, detects agent
          state transitions through pattern matching, and enables event-driven automation.
        </Paragraph>
        <Paragraph>
          When running multiple AI agents, you need to know when they hit rate limits, complete
          tasks, or need approval. ft records those events as they happen, keeps a searchable
          history of every pane, and lets one agent drive another through a policy gate.
        </Paragraph>
        <Paragraph>
          The old <InlineCode>wezterm_automata</InlineCode> repository now redirects to
          FrankenTerm, and there is no <InlineCode>wa</InlineCode> binary anymore. ACFS does not
          install ft; install it separately with FrankenTerm&apos;s own signed installer:
        </Paragraph>

        <CodeBlock
          code={`curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/frankenterm/main/install.sh | bash`}
          filename="Install FrankenTerm (not part of ACFS)"
        />

        <FeatureGrid>
          <FeatureCard
            icon={<Eye className="h-5 w-5" />}
            title="Real-time Observation"
            description="Low-latency pane delta capture"
          />
          <FeatureCard
            icon={<Zap className="h-5 w-5" />}
            title="Pattern Detection"
            description="Recognizes agent state changes"
          />
          <FeatureCard
            icon={<Search className="h-5 w-5" />}
            title="Full-Text Search"
            description="Lexical (FTS5), semantic, or hybrid"
          />
          <FeatureCard
            icon={<Shield className="h-5 w-5" />}
            title="Policy Gate"
            description="Approvals & audit trail on every send"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Section 2: How It Works */}
      <Section title="How It Works">
        <Paragraph>
          ft runs a watcher (<InlineCode>ft watch</InlineCode>) that observes every pane on its own
          terminal engine (a vendored, in-tree fork of WezTerm&apos;s mux), detects patterns, and
          exposes a Robot Mode API for agent integration.
        </Paragraph>

        <InteractiveTerminalObserver />

        <CodeBlock
          code={`# ft watch observes terminal panes
Agent types: "Thinking..."
         ↓
# Pattern detection engine
         ↓
Agent completes: "Done!"
         ↓
# Detection event is recorded
         ↓
A workflow or your orchestrator reacts (policy-gated)`}
          filename="Observation Flow"
        />

        <TipBox variant="tip">
          ft captures bounded pane-output deltas (recording explicit gaps when it can&apos;t keep
          continuity) instead of full buffer snapshots, keeping overhead low.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Quick Start */}
      <Section title="Quick Start">
        <Paragraph>Get started with these essential commands.</Paragraph>

        <CommandList
          commands={[
            { command: "ft watch", description: "Start the background watcher" },
            { command: "ft status --health", description: "Check watcher health (JSON)" },
            { command: "ft robot state", description: "View all panes as JSON" },
            { command: 'ft search "query"', description: "Search captured output" },
          ]}
        />

        <TipBox variant="warning">
          ft runs on its own vendored WezTerm-fork engine and needs a reachable FrankenTerm mux; it
          does not drive tmux. ACFS does not install it (use the installer in the frankenterm repo).
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Robot Mode */}
      <Section title="Robot Mode API">
        <Paragraph>
          Robot Mode provides a JSON (or lower-token TOON) API for machine-to-machine
          communication. Pane IDs are numeric.
        </Paragraph>

        <CommandList
          commands={[
            { command: "ft robot state", description: "Get all pane states as JSON" },
            { command: "ft robot get-text <pane_id> --tail 50", description: "Get pane output" },
            {
              command: 'ft robot send <pane_id> "cmd"',
              description: "Send input to pane (policy-gated)",
            },
            {
              command: 'ft robot wait-for <pane_id> "pattern"',
              description: "Wait for a pattern (no sleep loops)",
            },
            { command: "ft robot events --unhandled", description: "Recent detection events" },
          ]}
        />

        <CodeBlock
          code={`# Example: Wait for agent completion
ft robot wait-for 42 "Task complete"

# Then trigger next action (passes through the policy gate)
ft robot send 43 "Start next task"`}
          filename="Robot Mode Example"
        />
      </Section>

      <Divider />

      {/* Section 5: Pattern Detection */}
      <Section title="Pattern Detection">
        <Paragraph>ft&apos;s built-in rule packs detect state transitions for common AI agents.</Paragraph>

        <Definitions
          rows={[
            ["Claude Code", "Usage and rate limits, approvals, compaction, session end"],
            ["Codex CLI", "Usage warnings and limits, rate limits, auth"],
            ["Gemini CLI", "Usage limits, rate limits, auth prompts"],
            [
              "Custom Patterns",
              <>
                Add TOML rule packs; check them with <InlineCode>ft rules test</InlineCode>
              </>,
            ],
          ]}
        />
      </Section>

      <Divider />

      {/* Section 6: Tool Integration */}
      <Section title="Tool Integration">
        <Paragraph>How ft relates to other flywheel tools.</Paragraph>

        <Definitions
          rows={[
            [
              "ft and NTM",
              "ft and NTM are separate, adjacent tools. ft runs its own terminal engine rather than tmux, so it observes FrankenTerm panes, not the tmux sessions NTM spawns.",
            ],
            [
              "ft + Agent Mail",
              "Agent Mail file reservations are one of ft's built-in coordination primitives, so agents driven through ft can avoid editing the same files.",
            ],
            [
              "ft + Beads",
              <>
                Incident bundles from <InlineCode>ft reproduce export</InlineCode> include a Beads
                coordination snapshot, so a reviewer can see what work was in flight when something
                broke.
              </>,
            ],
          ]}
        />
      </Section>

      <Divider />

      {/* Section 7: Diagnostics */}
      <Section title="Diagnostics">
        <Paragraph>Troubleshoot issues with built-in diagnostics.</Paragraph>

        <CommandList
          commands={[
            { command: "ft doctor", description: "Run diagnostic checks" },
            { command: "ft status --health", description: "Check watcher health" },
            { command: "ft triage", description: "Summarize health, crashes, and events" },
            { command: "ft why deny.alt_screen", description: "Explain a policy denial" },
          ]}
        />

        <TipBox variant="info">
          Run <InlineCode>ft doctor</InlineCode> if pattern detection isn&apos;t working. It checks
          the environment and reports which mux backend ft can reach. There is no{" "}
          <InlineCode>logs</InlineCode> command; use <InlineCode>ft triage</InlineCode> and{" "}
          <InlineCode>ft robot events</InlineCode> instead.
        </TipBox>
      </Section>
    </div>
  );
}

function Definitions({ rows }: { rows: [string, ReactNode][] }) {
  return (
    <dl className="divide-y divide-border border-y border-border">
      {rows.map(([term, detail]) => (
        <div key={term} className="grid gap-x-6 gap-y-1 py-3.5 sm:grid-cols-[10rem_minmax(0,1fr)]">
          <dt className="font-semibold text-foreground">{term}</dt>
          <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{detail}</dd>
        </div>
      ))}
    </dl>
  );
}

/* =============================================================================
 * InteractiveTerminalObserver
 *
 * Multi-pane view showing what agents are doing across FrankenTerm panes, with
 * file activity, per-pane metrics, a timeline, and the ft commands that report it.
 * ========================================================================== */

type Tone = "ok" | "warn" | "bad";

/** Shell prompts ("$ ") and added code ("+ ") are coloured by prefix; tone marks the rest. */
type PaneLine = string | { text: string; tone: Tone };

interface AgentPaneData {
  id: number;
  name: string;
  status: "active" | "idle" | "error" | "complete" | "rate-limited";
  lines: PaneLine[];
  linesChanged: number;
  filesTouched: number;
  commandsRun: number;
  progress: number;
}

interface FileActivity {
  path: string;
  heat: number; // 0-1
  agent: number;
}

interface TimelineEvent {
  time: string;
  agent: number;
  event: string;
  type: "info" | "warning" | "error" | "success";
}

interface Scenario {
  label: string;
  description: string;
  panes: AgentPaneData[];
  files: FileActivity[];
  timeline: TimelineEvent[];
  monitorOutput: string[];
  alertMessage: string | null;
}

function idlePane(id: number): AgentPaneData {
  return {
    id,
    name: "idle",
    status: "idle",
    lines: ["$ _"],
    linesChanged: 0,
    filesTouched: 0,
    commandsRun: 0,
    progress: 0,
  };
}

const SCENARIOS: Scenario[] = [
  {
    label: "Single Agent Working",
    description: "One agent actively coding in pane #42",
    panes: [
      {
        id: 42,
        name: "claude-code",
        status: "active",
        lines: [
          "$ cd api-server && claude",
          "Reading src/routes/users.ts...",
          "Analyzing authentication flow...",
          "Writing src/middleware/auth.ts",
          "+ export function validateToken()",
        ],
        linesChanged: 47,
        filesTouched: 3,
        commandsRun: 12,
        progress: 35,
      },
      idlePane(43),
      idlePane(44),
      idlePane(45),
    ],
    files: [
      { path: "src/routes/users.ts", heat: 0.8, agent: 42 },
      { path: "src/middleware/auth.ts", heat: 1.0, agent: 42 },
      { path: "src/types/auth.d.ts", heat: 0.4, agent: 42 },
    ],
    timeline: [
      { time: "14:32", agent: 42, event: "Started task: auth middleware", type: "info" },
      { time: "14:33", agent: 42, event: "Reading 3 files", type: "info" },
      { time: "14:35", agent: 42, event: "Writing auth.ts (47 lines)", type: "success" },
    ],
    monitorOutput: [
      "$ ft robot state | jq -c '.data[] | {pane_id, title}'",
      '{"pane_id":42,"title":"claude-code"}',
      '{"pane_id":43,"title":"zsh"}',
      '{"pane_id":44,"title":"zsh"}',
      '{"pane_id":45,"title":"zsh"}',
    ],
    alertMessage: null,
  },
  {
    label: "Multi-Agent Swarm",
    description: "Four agents working on different parts of the codebase",
    panes: [
      {
        id: 42,
        name: "claude-code",
        status: "active",
        lines: [
          "$ cd api-server && claude",
          "Writing src/routes/products.ts",
          "+ export async function getProducts()",
          "+ export async function createProduct()",
        ],
        linesChanged: 124,
        filesTouched: 8,
        commandsRun: 34,
        progress: 65,
      },
      {
        id: 43,
        name: "claude-code",
        status: "active",
        lines: [
          "$ cd frontend && claude",
          "Writing components/ProductCard.tsx",
          "+ function ProductCard({ product })",
        ],
        linesChanged: 89,
        filesTouched: 5,
        commandsRun: 22,
        progress: 48,
      },
      {
        id: 44,
        name: "codex",
        status: "active",
        lines: [
          '$ codex "write tests"',
          "Creating tests/products.test.ts",
          '+ describe("Products API", () => {',
        ],
        linesChanged: 67,
        filesTouched: 4,
        commandsRun: 18,
        progress: 72,
      },
      {
        id: 45,
        name: "claude-code",
        status: "active",
        lines: ["$ cd docs && claude", "Writing docs/api-reference.md", "## Products Endpoint"],
        linesChanged: 156,
        filesTouched: 6,
        commandsRun: 41,
        progress: 83,
      },
    ],
    files: [
      { path: "src/routes/products.ts", heat: 1.0, agent: 42 },
      { path: "src/models/product.ts", heat: 0.7, agent: 42 },
      { path: "components/ProductCard.tsx", heat: 0.9, agent: 43 },
      { path: "components/ProductList.tsx", heat: 0.6, agent: 43 },
      { path: "tests/products.test.ts", heat: 0.8, agent: 44 },
      { path: "docs/api-reference.md", heat: 1.0, agent: 45 },
    ],
    timeline: [
      { time: "14:20", agent: 42, event: "Started: API routes", type: "info" },
      { time: "14:21", agent: 43, event: "Started: Frontend components", type: "info" },
      { time: "14:22", agent: 44, event: "Started: Test suite", type: "info" },
      { time: "14:23", agent: 45, event: "Started: Documentation", type: "info" },
      { time: "14:30", agent: 44, event: "12 tests passing", type: "success" },
      { time: "14:35", agent: 42, event: "6 routes created", type: "success" },
    ],
    monitorOutput: [
      "$ ft list",
      "Panes (4 observed, 0 ignored):",
      "  42  observed  claude-code",
      "  43  observed  claude-code",
      "  44  observed  codex",
      "  45  observed  claude-code",
    ],
    alertMessage: null,
  },
  {
    label: "Agent Stuck in Loop",
    description: "Agent #44 is repeating the same fix-lint-fix cycle",
    panes: [
      {
        id: 42,
        name: "claude-code",
        status: "active",
        lines: ["$ cd api-server && claude", "Refactoring database layer..."],
        linesChanged: 201,
        filesTouched: 11,
        commandsRun: 45,
        progress: 70,
      },
      {
        id: 43,
        name: "claude-code",
        status: "active",
        lines: ["$ cd frontend && claude", "Building search component..."],
        linesChanged: 98,
        filesTouched: 6,
        commandsRun: 28,
        progress: 55,
      },
      {
        id: 44,
        name: "codex",
        status: "error",
        lines: [
          '$ codex "fix lint"',
          { text: "Fixing src/utils.ts...", tone: "warn" },
          { text: "ESLint: 3 errors remaining", tone: "bad" },
          { text: "Fixing src/utils.ts... (retry)", tone: "warn" },
          { text: "ESLint: 3 errors remaining", tone: "bad" },
        ],
        linesChanged: 12,
        filesTouched: 1,
        commandsRun: 47,
        progress: 15,
      },
      {
        id: 45,
        name: "claude-code",
        status: "complete",
        lines: [
          "$ cd docs && claude",
          { text: "Task complete. All docs updated.", tone: "ok" },
        ],
        linesChanged: 312,
        filesTouched: 14,
        commandsRun: 52,
        progress: 100,
      },
    ],
    files: [
      { path: "src/utils.ts", heat: 1.0, agent: 44 },
      { path: "src/db/connection.ts", heat: 0.6, agent: 42 },
      { path: "components/Search.tsx", heat: 0.8, agent: 43 },
    ],
    timeline: [
      { time: "14:40", agent: 44, event: "Fix attempt #1: src/utils.ts", type: "warning" },
      { time: "14:41", agent: 44, event: "Fix attempt #2: src/utils.ts", type: "warning" },
      { time: "14:42", agent: 44, event: "Same ESLint error 3x in a row", type: "error" },
      { time: "14:42", agent: 45, event: "Task completed successfully", type: "success" },
    ],
    monitorOutput: [
      '$ ft search "ESLint" --pane 44',
      'Search results for "ESLint" (3 hits):',
      "1. 14:42 pane:44  ESLint: 3 errors remaining",
      "2. 14:41 pane:44  ESLint: 3 errors remaining",
      "3. 14:40 pane:44  ESLint: 3 errors remaining",
    ],
    alertMessage:
      "Same lint error keeps repeating on pane #44: the agent is retrying the same fix. Consider intervention.",
  },
  {
    label: "Agent Making Progress",
    description: "Agent #42 steadily building a feature with green tests",
    panes: [
      {
        id: 42,
        name: "claude-code",
        status: "active",
        lines: [
          "$ cd payments && claude",
          "Created src/payments/stripe.ts",
          "Created src/payments/webhook.ts",
          { text: "Running tests... 14/14 passing", tone: "ok" },
          "Writing integration tests...",
        ],
        linesChanged: 289,
        filesTouched: 9,
        commandsRun: 38,
        progress: 78,
      },
      {
        id: 43,
        name: "claude-code",
        status: "active",
        lines: ["$ cd checkout-ui && claude", "Building PaymentForm component"],
        linesChanged: 145,
        filesTouched: 7,
        commandsRun: 26,
        progress: 52,
      },
      idlePane(44),
      {
        id: 45,
        name: "claude-code",
        status: "active",
        lines: ["$ cd infra && claude", "Configuring Stripe webhooks..."],
        linesChanged: 78,
        filesTouched: 4,
        commandsRun: 19,
        progress: 40,
      },
    ],
    files: [
      { path: "src/payments/stripe.ts", heat: 1.0, agent: 42 },
      { path: "src/payments/webhook.ts", heat: 0.9, agent: 42 },
      { path: "tests/payments.test.ts", heat: 0.8, agent: 42 },
      { path: "components/PaymentForm.tsx", heat: 0.7, agent: 43 },
      { path: "infra/webhook-config.yml", heat: 0.5, agent: 45 },
    ],
    timeline: [
      { time: "14:50", agent: 42, event: "Created stripe.ts (112 lines)", type: "success" },
      { time: "14:52", agent: 42, event: "Created webhook.ts (89 lines)", type: "success" },
      { time: "14:54", agent: 42, event: "14/14 tests passing", type: "success" },
      { time: "14:55", agent: 43, event: "Building PaymentForm", type: "info" },
    ],
    monitorOutput: [
      '$ ft search "tests passing" --pane 42',
      'Search results for "tests passing" (3 hits):',
      "1. 14:54 pane:42  14/14 tests passing",
      "2. 14:52 pane:42  8/8 tests passing",
      "3. 14:50 pane:42  3/3 tests passing",
    ],
    alertMessage: null,
  },
  {
    label: "Agent Rate Limited",
    description: "Agent #42 hit an API rate limit; ft flags it and the work moves to pane #43",
    panes: [
      {
        id: 42,
        name: "claude-code",
        status: "rate-limited",
        lines: [
          "$ cd api-server && claude",
          "Writing src/routes/orders.ts...",
          { text: "ERROR: Rate limit exceeded (429)", tone: "bad" },
          { text: "Retrying in 58 seconds...", tone: "warn" },
        ],
        linesChanged: 167,
        filesTouched: 7,
        commandsRun: 31,
        progress: 45,
      },
      {
        id: 43,
        name: "claude-code",
        status: "active",
        lines: [
          { text: "--- Task handed over from pane #42 ---", tone: "warn" },
          "$ cd api-server && claude",
          "Continuing orders.ts from pane #42",
          "Writing remaining routes...",
        ],
        linesChanged: 34,
        filesTouched: 2,
        commandsRun: 8,
        progress: 12,
      },
      {
        id: 44,
        name: "codex",
        status: "active",
        lines: [
          '$ codex "write tests"',
          { text: "Running test suite... 22/22 pass", tone: "ok" },
        ],
        linesChanged: 88,
        filesTouched: 5,
        commandsRun: 24,
        progress: 68,
      },
      idlePane(45),
    ],
    files: [
      { path: "src/routes/orders.ts", heat: 1.0, agent: 42 },
      { path: "src/routes/orders.ts", heat: 0.8, agent: 43 },
      { path: "tests/orders.test.ts", heat: 0.6, agent: 44 },
    ],
    timeline: [
      { time: "15:01", agent: 42, event: "Rate limit 429 in pane output", type: "error" },
      { time: "15:01", agent: 42, event: "ft event: claude_code.rate_limit.detected", type: "warning" },
      { time: "15:02", agent: 43, event: "Task re-sent via ft robot send", type: "info" },
      { time: "15:03", agent: 43, event: "Continuing orders.ts", type: "success" },
    ],
    monitorOutput: [
      "$ ft robot events --unhandled | jq -c '.data.events[] | {pane_id, rule_id}'",
      '{"pane_id":42,"rule_id":"claude_code.rate_limit.detected"}',
      '$ ft robot send 43 "Continue src/routes/orders.ts from pane 42"',
      '{"ok":true,"data":{"pane_id":43,...}}',
    ],
    alertMessage:
      "Rate limit on pane #42: ft recorded the event; the task was re-sent to pane #43 with ft robot send.",
  },
  {
    label: "Agent Completing Task",
    description: "Agent #42 finishes; an orchestrator waiting on it starts downstream agents",
    panes: [
      {
        id: 42,
        name: "claude-code",
        status: "complete",
        lines: [
          "$ cd api-server && claude",
          { text: "All routes implemented", tone: "ok" },
          { text: "All 38 tests passing", tone: "ok" },
          { text: "Task complete. Notifying swarm.", tone: "ok" },
        ],
        linesChanged: 512,
        filesTouched: 18,
        commandsRun: 67,
        progress: 100,
      },
      {
        id: 43,
        name: "claude-code",
        status: "active",
        lines: [
          { text: "--- Triggered by pane #42 completion ---", tone: "warn" },
          "$ cd integration && claude",
          "Running full integration suite...",
        ],
        linesChanged: 23,
        filesTouched: 2,
        commandsRun: 5,
        progress: 10,
      },
      {
        id: 44,
        name: "codex",
        status: "active",
        lines: [
          { text: "--- Triggered by pane #42 completion ---", tone: "warn" },
          '$ codex "update changelog"',
          "Generating CHANGELOG entry...",
        ],
        linesChanged: 15,
        filesTouched: 1,
        commandsRun: 3,
        progress: 20,
      },
      {
        id: 45,
        name: "claude-code",
        status: "active",
        lines: [
          { text: "--- Triggered by pane #42 completion ---", tone: "warn" },
          "$ cd deploy && claude",
          "Preparing staging deployment...",
        ],
        linesChanged: 8,
        filesTouched: 1,
        commandsRun: 4,
        progress: 15,
      },
    ],
    files: [
      { path: "src/routes/*.ts", heat: 0.3, agent: 42 },
      { path: "tests/integration/*.ts", heat: 0.9, agent: 43 },
      { path: "CHANGELOG.md", heat: 0.7, agent: 44 },
      { path: "deploy/staging.yml", heat: 0.8, agent: 45 },
    ],
    timeline: [
      { time: "15:10", agent: 42, event: "TASK COMPLETE: API server", type: "success" },
      { time: "15:10", agent: 42, event: "ft robot wait-for matched", type: "info" },
      { time: "15:11", agent: 43, event: "Started: Integration tests", type: "info" },
      { time: "15:11", agent: 44, event: "Started: Changelog update", type: "info" },
      { time: "15:11", agent: 45, event: "Started: Staging deploy", type: "info" },
    ],
    monitorOutput: [
      `$ ft robot wait-for 42 "Task complete" | jq -c '.data | {pane_id, matched}'`,
      '{"pane_id":42,"matched":true}',
      '$ ft robot send 43 "Run the integration suite"',
      '$ ft robot send 44 "Update CHANGELOG.md"',
      '$ ft robot send 45 "Prepare the staging deploy"',
    ],
    alertMessage: null,
  },
];

const LAST_SCENARIO = SCENARIOS.length - 1;

const STATUS: Record<AgentPaneData["status"], { label: string; text: string; bar: string }> = {
  active: { label: "Active", text: "text-primary", bar: "bg-primary" },
  idle: { label: "Idle", text: "text-muted-foreground", bar: "bg-muted-foreground" },
  error: { label: "Error", text: "text-destructive", bar: "bg-destructive" },
  complete: { label: "Complete", text: "text-green", bar: "bg-green" },
  "rate-limited": { label: "Rate limited", text: "text-amber", bar: "bg-amber" },
};

const TONE: Record<Tone, string> = {
  ok: "text-green",
  warn: "text-amber",
  bad: "text-destructive",
};

const EVENT_TONE: Record<TimelineEvent["type"], string> = {
  info: "text-foreground",
  warning: "text-amber",
  error: "text-destructive",
  success: "text-green",
};

/** Agents keep one colour across the site: Claude amber, Codex green. */
function agentColor(name: string) {
  return name === "claude-code"
    ? "text-amber"
    : name === "codex"
      ? "text-green"
      : "text-muted-foreground";
}

const CONTROL_BUTTON =
  "inline-flex min-h-11 min-w-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

const PANEL = "border-t border-border px-4 py-4 sm:px-5";
const PANEL_TITLE = "text-sm font-semibold text-foreground";

type ObservatoryTab = "panes" | "metrics" | "timeline";

const TABS: { key: ObservatoryTab; label: string }[] = [
  { key: "panes", label: "Agent Panes" },
  { key: "metrics", label: "Metrics" },
  { key: "timeline", label: "Timeline" },
];

function InteractiveTerminalObserver() {
  const [scenarioIdx, setScenarioIdx] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [activeTab, setActiveTab] = useState<ObservatoryTab>("panes");

  const scenario = SCENARIOS[scenarioIdx];

  // Auto-play steps through the scenarios once, then stops on the last one.
  useEffect(() => {
    if (!playing) return;
    const timer = setTimeout(() => {
      setScenarioIdx(scenarioIdx + 1);
      if (scenarioIdx + 1 >= LAST_SCENARIO) setPlaying(false);
    }, 4000);
    return () => clearTimeout(timer);
  }, [playing, scenarioIdx]);

  const goTo = (idx: number) => {
    setPlaying(false);
    setScenarioIdx(idx);
  };

  const togglePlay = () => {
    if (!playing && scenarioIdx === LAST_SCENARIO) setScenarioIdx(0);
    setPlaying(!playing);
  };

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="flex items-baseline justify-between gap-4 border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">FrankenTerm Observatory</h3>
        <span className="shrink-0 font-mono text-xs text-muted-foreground">
          {scenarioIdx + 1}/{SCENARIOS.length}
        </span>
      </div>

      {/* Scenarios */}
      <div className="grid grid-cols-2 border-b border-border px-2 py-1 sm:grid-cols-3 sm:px-3">
        {SCENARIOS.map((s, i) => (
          <button
            key={s.label}
            type="button"
            onClick={() => goTo(i)}
            aria-label={`Go to scenario ${i + 1}: ${s.label}`}
            aria-current={i === scenarioIdx ? "step" : undefined}
            className={cn(
              "min-h-11 rounded-sm px-2 text-left text-sm leading-snug transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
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
      <div className="flex flex-col gap-4 px-4 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-5">
        <p className="min-w-0 text-[0.9375rem] leading-relaxed text-foreground max-sm:min-h-[4.5rem] sm:flex sm:min-h-12 sm:items-center">
          {scenario.description}
        </p>
        <div className="flex shrink-0 gap-2">
          <button
            type="button"
            onClick={() => goTo(scenarioIdx - 1)}
            disabled={scenarioIdx === 0}
            aria-label="Previous scenario"
            className={CONTROL_BUTTON}
          >
            <ChevronLeft className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={togglePlay}
            className={cn(
              CONTROL_BUTTON,
              "min-w-24 border-primary bg-primary text-primary-foreground hover:bg-primary/90 max-sm:flex-1",
            )}
          >
            {playing ? (
              <Pause className="size-4" aria-hidden="true" />
            ) : (
              <Play className="size-4" aria-hidden="true" />
            )}
            {playing ? "Pause" : "Play"}
          </button>
          <button
            type="button"
            onClick={() => goTo(scenarioIdx + 1)}
            disabled={scenarioIdx === LAST_SCENARIO}
            aria-label="Next scenario"
            className={CONTROL_BUTTON}
          >
            <ChevronRight className="size-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      {scenario.alertMessage && (
        <p className="flex items-start gap-2 border-t border-border px-4 py-3 text-sm leading-relaxed text-destructive sm:px-5">
          <AlertCircle className="mt-1 size-3.5 shrink-0" aria-hidden="true" />
          {scenario.alertMessage}
        </p>
      )}

      {/* Views */}
      <div className="flex gap-5 border-t border-border px-4 sm:px-5">
        {TABS.map((tab) => (
          <button
            key={tab.key}
            type="button"
            aria-pressed={activeTab === tab.key}
            onClick={() => setActiveTab(tab.key)}
            className={cn(
              "-mb-px min-h-11 border-b-2 text-sm font-medium transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
              activeTab === tab.key
                ? "border-primary text-primary"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {activeTab === "panes" && (
        <div className="grid gap-px border-t border-border bg-border sm:grid-cols-2">
          {scenario.panes.map((pane) => (
            <AgentPane key={pane.id} pane={pane} />
          ))}
        </div>
      )}
      {activeTab === "metrics" && <MetricsTable panes={scenario.panes} />}
      {activeTab === "timeline" && (
        <>
          <EventTimeline events={scenario.timeline} />
          <AgentActivity panes={scenario.panes} />
        </>
      )}
      {activeTab !== "timeline" && <FileActivityList files={scenario.files} />}

      {/* What the operator sees */}
      <div className="border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 sm:px-5">
        <p className="mb-1 text-muted-foreground">operator shell (ft)</p>
        {scenario.monitorOutput.map((line) => (
          <p
            key={line}
            className={cn(
              "[overflow-wrap:anywhere] sm:whitespace-pre-wrap",
              line.startsWith("$")
                ? "text-foreground"
                : line.includes("rate_limit") || line.includes("errors remaining")
                  ? "text-destructive"
                  : line.includes('"matched":true') ||
                      line.includes('"ok":true') ||
                      line.endsWith("tests passing")
                    ? "text-green"
                    : "text-muted-foreground",
            )}
          >
            {line}
          </p>
        ))}
      </div>
    </div>
  );
}

function AgentPane({ pane }: { pane: AgentPaneData }) {
  const status = STATUS[pane.status];
  return (
    <div className="flex min-w-0 flex-col bg-background px-4 py-3 font-mono text-xs sm:px-5">
      <p className="flex items-baseline justify-between gap-3">
        <span className="text-muted-foreground">
          pane #{pane.id}{" "}
          {pane.name !== "idle" && <span className={agentColor(pane.name)}>{pane.name}</span>}
        </span>
        <span className={status.text}>{status.label}</span>
      </p>
      <div className="mt-2 flex-1 leading-5 sm:min-h-24">
        {pane.lines.map((line, i) => {
          const text = typeof line === "string" ? line : line.text;
          return (
            <p
              key={i}
              className={cn(
                "[overflow-wrap:anywhere]",
                typeof line !== "string"
                  ? TONE[line.tone]
                  : pane.status !== "idle" && text.startsWith("$")
                    ? "text-foreground"
                    : text.startsWith("+")
                      ? "text-green"
                      : "text-muted-foreground",
              )}
            >
              {text}
            </p>
          );
        })}
      </div>
      {pane.progress > 0 && (
        <div className="mt-3 flex items-center gap-3">
          <span className="block h-1 flex-1 bg-muted" aria-hidden="true">
            <span
              className={cn("block h-full", status.bar)}
              style={{ width: `${pane.progress}%` }}
            />
          </span>
          <span className={status.text}>{pane.progress}%</span>
        </div>
      )}
    </div>
  );
}

function FileActivityList({ files }: { files: FileActivity[] }) {
  return (
    <div className={PANEL}>
      <h4 className={PANEL_TITLE}>File Activity</h4>
      <ul className="mt-2 space-y-1.5 font-mono text-xs">
        {files.map((file) => (
          <li
            key={`${file.path}-${file.agent}`}
            className="grid grid-cols-[minmax(0,1fr)_4rem_1.75rem] items-center gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_1.75rem]"
          >
            <span className="text-foreground [overflow-wrap:anywhere]">{file.path}</span>
            <span className="block h-1.5 bg-muted" aria-hidden="true">
              <span className="block h-full bg-primary" style={{ width: `${file.heat * 100}%` }} />
            </span>
            <span className="text-right text-muted-foreground">#{file.agent}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

function MetricsTable({ panes }: { panes: AgentPaneData[] }) {
  const sum = (key: "linesChanged" | "filesTouched" | "commandsRun") =>
    panes.reduce((total, pane) => total + pane[key], 0);

  return (
    <div className={PANEL}>
      <h4 className={PANEL_TITLE}>Per-Agent Breakdown</h4>
      <table className="mt-2 w-full text-right font-mono text-xs text-foreground">
        <thead>
          <tr className="border-b border-border text-muted-foreground *:py-1.5 *:font-normal">
            <th className="text-left">Pane</th>
            <th>Lines</th>
            <th>Files</th>
            <th>Cmds</th>
            <th>Done</th>
          </tr>
        </thead>
        <tbody>
          {panes.map((pane) => (
            <tr key={pane.id} className="border-b border-border/50 *:py-2">
              <td className="text-left">
                #{pane.id}{" "}
                <span className={cn("max-sm:block", agentColor(pane.name))}>{pane.name}</span>
              </td>
              <td>{pane.linesChanged}</td>
              <td>{pane.filesTouched}</td>
              <td>{pane.commandsRun}</td>
              <td className={STATUS[pane.status].text}>{pane.progress}%</td>
            </tr>
          ))}
        </tbody>
        <tfoot>
          <tr className="font-bold *:pt-2">
            <td className="text-left">Total</td>
            <td>{sum("linesChanged")}</td>
            <td>{sum("filesTouched")}</td>
            <td>{sum("commandsRun")}</td>
            <td>{panes.filter((p) => p.status === "active").length} active</td>
          </tr>
        </tfoot>
      </table>
    </div>
  );
}

function EventTimeline({ events }: { events: TimelineEvent[] }) {
  return (
    <div className={PANEL}>
      <h4 className="sr-only">Timeline</h4>
      <ol className="space-y-1.5 text-sm">
        {events.map((evt) => (
          <li
            key={evt.time + evt.event}
            className="grid grid-cols-[2.75rem_2rem_minmax(0,1fr)] items-baseline gap-x-2"
          >
            <span className="font-mono text-xs text-muted-foreground">{evt.time}</span>
            <span className="font-mono text-xs text-muted-foreground">#{evt.agent}</span>
            <span className={cn("[overflow-wrap:anywhere]", EVENT_TONE[evt.type])}>
              {evt.event}
            </span>
          </li>
        ))}
      </ol>
    </div>
  );
}

function AgentActivity({ panes }: { panes: AgentPaneData[] }) {
  return (
    <div className={PANEL}>
      <h4 className={PANEL_TITLE}>Agent Activity (last hour)</h4>
      <ul className="mt-3 space-y-2">
        {panes.map((pane, row) => {
          const status = STATUS[pane.status];
          return (
            <li key={pane.id} className="flex items-center gap-3 font-mono text-xs">
              <span className="w-7 text-muted-foreground">#{pane.id}</span>
              <span className="flex h-5 flex-1 items-end gap-0.5" aria-hidden="true">
                {Array.from({ length: 20 }, (_, bar) => {
                  // Same bars every time: derived from the pane id and bar position.
                  const seed = (pane.id * 7 + bar * 13 + row * 3) % 17;
                  const height = pane.status === "idle" ? 1 : Math.max(2, (seed / 17) * 20);
                  return <span key={bar} className={cn("flex-1", status.bar)} style={{ height }} />;
                })}
              </span>
              <span className={cn("w-24 text-right", status.text)}>{status.label}</span>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
