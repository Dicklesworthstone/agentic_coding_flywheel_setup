"use client";

import {
  BarChart3,
  ChevronLeft,
  ChevronRight,
  Eye,
  Mail,
  Pause,
  Play,
  RefreshCw,
  Terminal,
  Workflow,
} from "lucide-react";
import { type ReactNode, useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  Divider,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

const PIPELINE: [string, ReactNode][] = [
  [
    "Pick",
    <>
      Use <InlineCode>bv --robot-next</InlineCode> and <InlineCode>br ready --json</InlineCode>
    </>,
  ],
  ["Claim", "Register with Agent Mail and mark the Bead in progress"],
  ["Reserve", "Lock the exact files before edits start"],
  ["Execute", "Keep the slice narrow and coordinate dependencies in-thread"],
  [
    "Verify",
    <>
      Use <InlineCode>rch exec --</InlineCode> for heavy Rust gates and scan with UBS
    </>,
  ],
  ["Land", "Close/sync Beads, release reservations, and post the handoff"],
];

const LANDED: [string, ReactNode][] = [
  [
    "Beads Closed",
    <>
      Finished work is closed and exported with <InlineCode>br sync --flush-only</InlineCode>
    </>,
  ],
  ["Focused Commit", "Only owned files and Beads export changes are staged"],
  ["Reservations Released", "Other agents can safely pick nearby work"],
  ["Thread Handoff", "The final note lists changes, gates, and residual risk"],
];

export function SwarmCoordinationLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Run a complete multi-agent task loop with Beads robot triage, Agent Mail reservations,
        RCH-backed builds, UBS scanning, and a clean handoff.
      </GoalBanner>

      {/* Section 1: The Swarm Pipeline */}
      <Section title="The Swarm Pipeline" icon={<Workflow className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          Running a single AI agent is simple. Running{" "}
          <Highlight>3-6 agents simultaneously</Highlight> across multiple providers requires
          coordination. The flywheel provides a complete pipeline:
        </Paragraph>

        <ol className="divide-y divide-border border-y border-border">
          {PIPELINE.map(([name, detail], i) => (
            <li
              key={name}
              className="grid grid-cols-[1.5rem_minmax(0,1fr)] gap-x-2 py-3 leading-6 sm:grid-cols-[1.5rem_6rem_minmax(0,1fr)]"
            >
              <span aria-hidden="true" className="font-mono text-sm leading-6 text-primary">
                {i + 1}
              </span>
              <span className="font-semibold text-foreground">{name}</span>
              <span className="text-[0.9375rem] text-muted-foreground max-sm:col-start-2">
                {detail}
              </span>
            </li>
          ))}
        </ol>

        <InteractiveSwarmOrchestrator />
      </Section>

      <Divider />

      {/* Section 2: Coordination Preflight */}
      <Section title="Coordination Preflight" icon={<Terminal className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          Start with machine-readable task state, then pull only the prior context that can change
          the plan. Memory is a preflight hint; current repo files and Beads state remain the source
          of truth.
        </Paragraph>

        <CodeBlock
          code={`# Pick ready work without launching an interactive TUI
bv --robot-next
bv --robot-triage
br ready --json

# Inspect and claim exactly one Bead
br show bd-1234 --json
br update bd-1234 --status in_progress

# Pull bounded memory and session history
cm context "bd-1234 checkout validation in /data/projects/my-app" \\
  --workspace /data/projects/my-app --limit 5 --history 3 --json
cass search "checkout validation command shape" \\
  --workspace /data/projects/my-app --limit 5 --fields summary --json --max-tokens 1200

# Register Agent Mail identity through MCP tools
ensure_project(human_key="/data/projects/my-app")
register_agent(
  project_key="/data/projects/my-app",
  program="codex-cli",
  model="gpt-6.3-astra",
  task_description="bd-1234 checkout validation"
)`}
          filename="Preflight"
        />

        <TipBox variant="tip">
          Keep the memory preflight small: extract command shapes, prior traps, and drift-prone
          facts to recheck. Verify anything stale against <InlineCode>AGENTS.md</InlineCode>, README
          files, Beads output, and the live code.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Claim and Reserve */}
      <Section title="Claim and Reserve" icon={<BarChart3 className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          A swarm stays calm when each agent owns a tight surface. Reserve only the files you expect
          to touch, then announce the claim in the Bead thread.
        </Paragraph>

        <CodeBlock
          code={`# Optional: split a larger queue by coherent labels
bv --robot-triage-by-label

# Reserve via Agent Mail MCP before editing
file_reservation_paths(
  project_key="/data/projects/my-app",
  agent_name="BlueLake",
  paths=["src/checkout/session.ts", "tests/checkout/session.test.ts"],
  ttl_seconds=3600,
  exclusive=true,
  reason="bd-1234: checkout validation"
)

# Announce the start in-thread
send_message(
  project_key="/data/projects/my-app",
  sender_name="BlueLake",
  to=["GreenCastle"],
  thread_id="bd-1234",
  subject="[bd-1234] Start: checkout validation",
  body_md="Reserved checkout session files. Plan: validation plus focused tests."
)`}
          filename="Claim and Reservation"
        />

        <TipBox variant="warning">
          If the reservation conflicts, pick a different ready Bead or narrow the paths. Do not edit
          files another active agent has reserved.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Execute and Verify */}
      <Section title="Execute and Verify" icon={<Eye className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          Keep implementation narrow, then run the smallest meaningful gate first. Rust-heavy gates
          should go through RCH so parallel agents do not overwhelm the local host.
        </Paragraph>

        <CodeBlock
          code={`# Rust checks use remote compilation
rch exec -- cargo test
rch exec -- cargo clippy

# Web checks use Bun
cd apps/web
bun run type-check
bun run lint
bun run build

# Scan only the changed files before commit
ubs src/checkout/session.ts tests/checkout/session.test.ts`}
          filename="Verification Commands"
        />

        <TipBox variant="info">
          For documentation-only changes, use focused static checks and UBS on the changed files.
          For shared code paths, widen to the repo&apos;s full gate before commit.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 5: Agent Communication */}
      <Section title="Agent Communication" icon={<Mail className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          Agent Mail provides structured messaging between agents. When one agent completes a
          dependency, it posts in the same Bead thread so dependents know what changed.
        </Paragraph>

        <CommandList
          commands={[
            {
              command: 'send_message(..., thread_id="bd-1234")',
              description: "Notify a dependent agent in the Bead thread",
            },
            {
              command: "fetch_inbox(project_key=..., agent_name=..., include_bodies=true)",
              description: "Check for incoming messages",
            },
            {
              command: "acknowledge_message(project_key=..., agent_name=..., message_id=...)",
              description: "Acknowledge important coordination mail",
            },
            {
              command: 'file_reservation_paths(..., exclusive=true, reason="bd-1234")',
              description: "Reserve files before editing",
            },
            {
              command: "release_file_reservations(project_key=..., agent_name=...)",
              description: "Release reservations after commit",
            },
          ]}
        />

        <CodeBlock
          code={`send_message(
  project_key="/data/projects/my-app",
  sender_name="BlueLake",
  to=["GreenCastle"],
  thread_id="bd-1234",
  subject="[bd-1234] API endpoints ready",
  body_md="GET /users and POST /users are implemented and covered by tests."
)

fetch_inbox(
  project_key="/data/projects/my-app",
  agent_name="GreenCastle",
  include_bodies=true
)`}
          filename="Message Flow"
        />
      </Section>

      <Divider />

      {/* Section 6: Landing the Plane */}
      <Section title="Landing the Plane" icon={<RefreshCw className="h-5 w-5" />} delay={0.35}>
        <Paragraph>
          A swarm task is not done when the patch works locally. Close the Bead, sync the issue
          export, commit the exact changed files, release reservations, and leave a final handoff in
          the thread.
        </Paragraph>

        <CodeBlock
          code={`br close bd-1234 --reason "Implemented checkout validation"
br sync --flush-only

git status
git add src/checkout/session.ts tests/checkout/session.test.ts .beads/
git commit -m "fix(checkout): validate checkout sessions"
git push origin main
git push origin main:master

release_file_reservations(
  project_key="/data/projects/my-app",
  agent_name="BlueLake"
)

send_message(
  project_key="/data/projects/my-app",
  sender_name="BlueLake",
  to=["GreenCastle"],
  thread_id="bd-1234",
  subject="[bd-1234] Completed: checkout validation",
  body_md="Landed commit abc123. Gates: type-check, lint, build, UBS. Reservations released."
)`}
          filename="Closeout Flow"
        />

        <dl className="divide-y divide-border border-y border-border">
          {LANDED.map(([name, detail]) => (
            <div
              key={name}
              className="grid gap-x-6 gap-y-0.5 py-3.5 sm:grid-cols-[13rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{name}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{detail}</dd>
            </div>
          ))}
        </dl>
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE SWARM COMMAND CENTER - 7-step coordination simulation
// =============================================================================

interface SwarmAgent {
  id: string;
  name: string;
  provider: string;
  task: string;
}

const AGENTS: SwarmAgent[] = [
  { id: "claude-1", name: "Claude-1", provider: "Anthropic", task: "Backend API" },
  { id: "claude-2", name: "Claude-2", provider: "Anthropic", task: "Auth System" },
  { id: "codex-1", name: "Codex-1", provider: "OpenAI", task: "Frontend UI" },
  { id: "gemini-1", name: "Gemini-1", provider: "Google", task: "Database Layer" },
  { id: "claude-3", name: "Claude-3", provider: "Anthropic", task: "Tests & CI" },
  { id: "codex-2", name: "Codex-2", provider: "OpenAI", task: "Docs & Types" },
];

const PROVIDER_TONE: Record<string, string> = {
  Anthropic: "text-amber",
  OpenAI: "text-green",
  Google: "text-primary",
};

function AgentName({ id }: { id: string }) {
  const agent = AGENTS.find((a) => a.id === id);
  if (!agent) return null;
  return (
    <span className={cn("font-semibold", PROVIDER_TONE[agent.provider])}>{agent.name}</span>
  );
}

type AgentStatus =
  | "idle"
  | "spawning"
  | "working"
  | "sending"
  | "conflict"
  | "merging"
  | "done"
  | "rate-limited";

const STATUS: Record<AgentStatus, { label: string; tone: string }> = {
  idle: { label: "Idle", tone: "text-muted-foreground" },
  spawning: { label: "Spawning", tone: "text-muted-foreground" },
  working: { label: "Working", tone: "text-foreground" },
  sending: { label: "Sending Mail", tone: "text-foreground" },
  conflict: { label: "Conflict", tone: "text-destructive" },
  merging: { label: "Merging", tone: "text-foreground" },
  done: { label: "Done", tone: "text-green" },
  "rate-limited": { label: "Rate Limited", tone: "text-destructive" },
};

// -- Mail messages shown during agent-communication step ----------------------

interface MailMessage {
  from: string;
  to: string;
  subject: string;
}

// -- Step definitions ---------------------------------------------------------

interface SwarmScenario {
  title: string;
  subtitle: string;
  command: string;
  agentStatuses: Record<string, AgentStatus>;
  /** Which agent pairs are dealing with each other */
  connections: [string, string][];
  /** Messages flowing between agents */
  messages: MailMessage[];
  /** Files that are reserved (agent -> files) */
  reservations: Record<string, string[]>;
  /** Which files have conflicts */
  conflictFiles: string[];
  /** Overall swarm progress 0-100 */
  progress: number;
  /** Beads in the task queue (remaining) */
  queueBeads: { id: string; label: string; assignedTo: string | null }[];
}

const SCENARIOS: SwarmScenario[] = [
  {
    title: "1. Ready Work and Context",
    subtitle: "Robot triage selects work, then CASS and CM recover bounded prior context",
    command: 'cm context "bd-001 API routes" --workspace . --json',
    agentStatuses: {
      "claude-1": "spawning",
      "claude-2": "spawning",
      "codex-1": "spawning",
      "gemini-1": "spawning",
      "claude-3": "spawning",
      "codex-2": "spawning",
    },
    connections: [],
    messages: [],
    reservations: {},
    conflictFiles: [],
    progress: 0,
    queueBeads: [
      { id: "bd-001", label: "API routes", assignedTo: null },
      { id: "bd-002", label: "Auth flow", assignedTo: null },
      { id: "bd-003", label: "UI components", assignedTo: null },
      { id: "bd-004", label: "DB schema", assignedTo: null },
      { id: "bd-005", label: "Test suite", assignedTo: null },
      { id: "bd-006", label: "Type defs", assignedTo: null },
    ],
  },
  {
    title: "2. Agent Mail Registered",
    subtitle: "Each agent registers identity, claims one Bead, and reserves its files",
    command: "ensure_project(...) && register_agent(...)",
    agentStatuses: {
      "claude-1": "working",
      "claude-2": "working",
      "codex-1": "working",
      "gemini-1": "working",
      "claude-3": "working",
      "codex-2": "working",
    },
    connections: [],
    messages: [],
    reservations: {
      "claude-1": ["src/api/routes.ts", "src/api/middleware.ts"],
      "claude-2": ["src/auth/oauth.ts", "src/auth/session.ts"],
      "codex-1": ["src/components/App.tsx", "src/components/Nav.tsx"],
      "gemini-1": ["src/db/schema.ts", "src/db/migrations.ts"],
      "claude-3": ["tests/api.test.ts", "tests/auth.test.ts"],
      "codex-2": ["docs/api.md", "src/types/index.ts"],
    },
    conflictFiles: [],
    progress: 8,
    queueBeads: [
      { id: "bd-001", label: "API routes", assignedTo: "claude-1" },
      { id: "bd-002", label: "Auth flow", assignedTo: "claude-2" },
      { id: "bd-003", label: "UI components", assignedTo: "codex-1" },
      { id: "bd-004", label: "DB schema", assignedTo: "gemini-1" },
      { id: "bd-005", label: "Test suite", assignedTo: "claude-3" },
      { id: "bd-006", label: "Type defs", assignedTo: "codex-2" },
    ],
  },
  {
    title: "3. Reservation Conflict Detected",
    subtitle: "Claude-3 requests src/api/routes.ts while Claude-1 owns it exclusively",
    command: 'file_reservation_paths(... paths=["src/api/routes.ts"])',
    agentStatuses: {
      "claude-1": "working",
      "claude-2": "working",
      "codex-1": "working",
      "gemini-1": "working",
      "claude-3": "conflict",
      "codex-2": "working",
    },
    connections: [["claude-3", "claude-1"]],
    messages: [],
    reservations: {
      "claude-1": ["src/api/routes.ts", "src/api/middleware.ts"],
      "claude-2": ["src/auth/oauth.ts", "src/auth/session.ts"],
      "codex-1": ["src/components/App.tsx", "src/components/Nav.tsx"],
      "gemini-1": ["src/db/schema.ts", "src/db/migrations.ts"],
      "claude-3": ["tests/api.test.ts", "tests/auth.test.ts"],
      "codex-2": ["docs/api.md", "src/types/index.ts"],
    },
    conflictFiles: ["src/api/routes.ts"],
    progress: 25,
    queueBeads: [
      { id: "bd-001", label: "API routes", assignedTo: "claude-1" },
      { id: "bd-002", label: "Auth flow", assignedTo: "claude-2" },
      { id: "bd-003", label: "UI components", assignedTo: "codex-1" },
      { id: "bd-004", label: "DB schema", assignedTo: "gemini-1" },
      { id: "bd-005", label: "Test suite", assignedTo: "claude-3" },
      { id: "bd-006", label: "Type defs", assignedTo: "codex-2" },
    ],
  },
  {
    title: "4. Agent Communication",
    subtitle: "Agents use Agent Mail to coordinate dependencies and hand off work",
    command: 'send_message(... thread_id="bd-001")',
    agentStatuses: {
      "claude-1": "sending",
      "claude-2": "working",
      "codex-1": "working",
      "gemini-1": "sending",
      "claude-3": "working",
      "codex-2": "working",
    },
    connections: [
      ["claude-1", "codex-1"],
      ["gemini-1", "claude-3"],
      ["claude-2", "claude-1"],
    ],
    messages: [
      { from: "claude-1", to: "codex-1", subject: "API endpoints ready" },
      { from: "gemini-1", to: "claude-3", subject: "DB schema finalized" },
      { from: "claude-2", to: "claude-1", subject: "Auth middleware done" },
    ],
    reservations: {
      "claude-1": ["src/api/routes.ts", "src/api/middleware.ts"],
      "claude-2": ["src/auth/oauth.ts", "src/auth/session.ts"],
      "codex-1": ["src/components/App.tsx", "src/components/Nav.tsx"],
      "gemini-1": ["src/db/schema.ts", "src/db/migrations.ts"],
      "claude-3": ["tests/api.test.ts", "tests/auth.test.ts"],
      "codex-2": ["docs/api.md", "src/types/index.ts"],
    },
    conflictFiles: [],
    progress: 50,
    queueBeads: [
      { id: "bd-001", label: "API routes", assignedTo: "claude-1" },
      { id: "bd-002", label: "Auth flow", assignedTo: "claude-2" },
      { id: "bd-003", label: "UI components", assignedTo: "codex-1" },
      { id: "bd-004", label: "DB schema", assignedTo: "gemini-1" },
      { id: "bd-005", label: "Test suite", assignedTo: "claude-3" },
      { id: "bd-006", label: "Type defs", assignedTo: "codex-2" },
    ],
  },
  {
    title: "5. Verification Gates",
    subtitle: "Heavy Rust checks use RCH and changed files are scanned with UBS",
    command: "rch exec -- cargo test && ubs <changed-files>",
    agentStatuses: {
      "claude-1": "working",
      "claude-2": "done",
      "codex-1": "working",
      "gemini-1": "done",
      "claude-3": "working",
      "codex-2": "working",
    },
    connections: [],
    messages: [],
    reservations: {
      "claude-1": ["src/api/routes.ts", "src/api/middleware.ts"],
      "codex-1": ["src/components/App.tsx", "src/components/Nav.tsx"],
      "claude-3": ["tests/api.test.ts", "tests/auth.test.ts"],
      "codex-2": ["docs/api.md", "src/types/index.ts"],
    },
    conflictFiles: [],
    progress: 65,
    queueBeads: [
      { id: "bd-001", label: "API routes", assignedTo: "claude-1" },
      { id: "bd-002", label: "Auth flow", assignedTo: null },
      { id: "bd-003", label: "UI components", assignedTo: "codex-1" },
      { id: "bd-004", label: "DB schema", assignedTo: null },
      { id: "bd-005", label: "Test suite", assignedTo: "claude-3" },
      { id: "bd-006", label: "Type defs", assignedTo: "codex-2" },
    ],
  },
  {
    title: "6. Beads Closed and Synced",
    subtitle: "Finished Beads are closed, exported, and committed with the code",
    command: 'br close bd-001 --reason "Done" && br sync --flush-only',
    agentStatuses: {
      "claude-1": "merging",
      "claude-2": "done",
      "codex-1": "merging",
      "gemini-1": "done",
      "claude-3": "merging",
      "codex-2": "merging",
    },
    connections: [
      ["claude-1", "codex-1"],
      ["claude-3", "codex-2"],
      ["claude-1", "claude-3"],
    ],
    messages: [],
    reservations: {},
    conflictFiles: [],
    progress: 85,
    queueBeads: [
      { id: "bd-001", label: "API routes", assignedTo: null },
      { id: "bd-002", label: "Auth flow", assignedTo: null },
      { id: "bd-003", label: "UI components", assignedTo: null },
      { id: "bd-004", label: "DB schema", assignedTo: null },
      { id: "bd-005", label: "Test suite", assignedTo: null },
      { id: "bd-006", label: "Type defs", assignedTo: null },
    ],
  },
  {
    title: "7. Swarm Complete",
    subtitle: "Reservations are released and the final handoff is posted in-thread",
    command: "release_file_reservations(...) && send_message(...)",
    agentStatuses: {
      "claude-1": "done",
      "claude-2": "done",
      "codex-1": "done",
      "gemini-1": "done",
      "claude-3": "done",
      "codex-2": "done",
    },
    connections: [],
    messages: [],
    reservations: {},
    conflictFiles: [],
    progress: 100,
    queueBeads: [],
  },
];

// -- Panels under the agent list ----------------------------------------------

function TaskQueuePanel({ beads }: { beads: SwarmScenario["queueBeads"] }) {
  if (beads.length === 0) return <p>Queue empty - all tasks complete</p>;
  return (
    <ul className="grid gap-x-8 gap-y-1.5 sm:grid-cols-2">
      {beads.map((bead) => (
        <li key={bead.id} className="flex items-baseline gap-2">
          <span className="font-mono text-xs">{bead.id}</span>
          <span className="text-foreground">{bead.label}</span>
          {bead.assignedTo && (
            <span className="ml-auto">
              {"\u2192"} <AgentName id={bead.assignedTo} />
            </span>
          )}
        </li>
      ))}
    </ul>
  );
}

function FileReservationPanel({
  reservations,
  conflictFiles,
}: {
  reservations: Record<string, string[]>;
  conflictFiles: string[];
}) {
  const entries = Object.entries(reservations);
  if (entries.length === 0) return <p>No active file reservations</p>;
  return (
    <ul className="grid gap-x-8 gap-y-2.5 sm:grid-cols-2">
      {entries.map(([agentId, files]) => (
        <li key={agentId} className="grid grid-cols-[4.5rem_minmax(0,1fr)] gap-x-2">
          <AgentName id={agentId} />
          <span className="font-mono text-xs leading-5">
            {files.map((file) => (
              <span
                key={file}
                className={cn(
                  "block truncate",
                  conflictFiles.includes(file) && "font-bold text-destructive",
                )}
              >
                {file}
                {conflictFiles.includes(file) && " !!"}
              </span>
            ))}
          </span>
        </li>
      ))}
    </ul>
  );
}

function MailMessagePanel({ messages }: { messages: MailMessage[] }) {
  if (messages.length === 0) return <p>No active messages</p>;
  return (
    <ul className="space-y-1.5">
      {messages.map((message) => (
        <li
          key={`${message.from}-${message.to}`}
          className="flex flex-wrap gap-x-4 sm:grid sm:grid-cols-[11rem_minmax(0,1fr)]"
        >
          <span>
            <AgentName id={message.from} /> {"\u2192"} <AgentName id={message.to} />
          </span>
          <span className="text-foreground">&ldquo;{message.subject}&rdquo;</span>
        </li>
      ))}
    </ul>
  );
}

type PanelTab = "queue" | "files" | "mail";

const PANEL_TABS: { key: PanelTab; label: string }[] = [
  { key: "queue", label: "Task Queue" },
  { key: "files", label: "File Map" },
  { key: "mail", label: "Agent Mail" },
];

const PAGER_BUTTON =
  "flex h-11 flex-1 items-center justify-center border-b-2 border-transparent text-sm text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-40 sm:flex-none sm:px-4";

// =============================================================================
// MAIN COMPONENT
// =============================================================================

function InteractiveSwarmOrchestrator() {
  const [step, setStep] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [activePanel, setActivePanel] = useState<PanelTab>("queue");
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const totalSteps = SCENARIOS.length;
  const scenario = SCENARIOS[step];
  const doneCount = AGENTS.filter((a) => scenario.agentStatuses[a.id] === "done").length;

  // Auto-advance when playing
  const advanceStep = useCallback(() => {
    setStep((s) => {
      const next = s + 1;
      if (next >= SCENARIOS.length) {
        return s; // stay at last step, effect below will stop playing
      }
      return next;
    });
  }, []);

  // Stop playing when at last step
  useEffect(() => {
    if (playing && step >= SCENARIOS.length - 1) {
      setTimeout(() => setPlaying(false), 0);
    }
  }, [playing, step]);

  useEffect(() => {
    if (playing) {
      timerRef.current = setTimeout(() => {
        advanceStep();
      }, 3200);
    }
    return () => {
      if (timerRef.current) clearTimeout(timerRef.current);
    };
  }, [playing, step, advanceStep]);

  // Auto-select relevant panel when step changes
  useEffect(() => {
    const s = SCENARIOS[step];
    if (s.messages.length > 0) {
      setTimeout(() => setActivePanel("mail"), 0);
    } else if (s.conflictFiles.length > 0 || Object.keys(s.reservations).length > 0) {
      setTimeout(() => setActivePanel("files"), 0);
    } else {
      setTimeout(() => setActivePanel("queue"), 0);
    }
  }, [step]);

  const goToStep = (index: number) => {
    setPlaying(false);
    setStep(index);
  };

  const togglePlay = () => {
    if (step >= totalSteps - 1 && !playing) {
      setStep(0);
      setPlaying(true);
    } else {
      setPlaying((p) => !p);
    }
  };

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Steps */}
      <div className="flex border-b border-border sm:px-1">
        <button
          type="button"
          onClick={() => goToStep(step - 1)}
          disabled={step === 0}
          className={PAGER_BUTTON}
          aria-label="Previous step"
        >
          <ChevronLeft className="size-4" aria-hidden="true" />
        </button>
        {SCENARIOS.map((s, i) => (
          <button
            key={s.title}
            type="button"
            onClick={() => goToStep(i)}
            className={cn(
              PAGER_BUTTON,
              i === step && "border-primary font-semibold text-foreground",
            )}
            aria-current={i === step ? "step" : undefined}
            aria-label={`Go to step ${i + 1}: ${s.title}`}
          >
            {i + 1}
          </button>
        ))}
        <button
          type="button"
          onClick={() => goToStep(step + 1)}
          disabled={step >= totalSteps - 1}
          className={PAGER_BUTTON}
          aria-label="Next step"
        >
          <ChevronRight className="size-4" aria-hidden="true" />
        </button>
      </div>

      <div className="space-y-4 px-4 py-4 sm:px-5">
        <div className="flex items-start justify-between gap-4">
          <div className="min-w-0 text-sm leading-relaxed">
            <h3 className="text-base font-semibold text-foreground">
              {scenario.title}{" "}
              <span className="ml-1 whitespace-nowrap text-xs font-normal text-muted-foreground">
                Step {step + 1}/{totalSteps}
              </span>
            </h3>
            <p className="mt-0.5 text-muted-foreground max-sm:min-h-[4.5rem]">
              {scenario.subtitle}
            </p>
          </div>
          <Button
            variant="outline"
            size="icon"
            disableMotion
            onClick={togglePlay}
            aria-label={playing ? "Pause" : "Play"}
          >
            {playing ? <Pause aria-hidden="true" /> : <Play aria-hidden="true" />}
          </Button>
        </div>
        <p className="rounded-md bg-background p-3 font-mono text-xs leading-relaxed text-foreground [overflow-wrap:anywhere] max-sm:min-h-[3.75rem]">
          <span className="text-green">$</span> {scenario.command}
        </p>
      </div>

      {/* Agents: who is doing what, and with whom */}
      <ul
        aria-label="Swarm command center showing agent coordination"
        className="divide-y divide-border border-t border-border text-sm"
      >
        {AGENTS.map((agent) => {
          const status = STATUS[scenario.agentStatuses[agent.id] ?? "idle"];
          const partners = scenario.connections.filter(([from]) => from === agent.id);
          return (
            <li
              key={agent.id}
              className="grid grid-cols-[minmax(0,1fr)_auto] gap-x-4 px-4 py-2.5 sm:grid-cols-[6rem_minmax(0,1fr)_16rem] sm:px-5"
            >
              <AgentName id={agent.id} />
              <span className="text-muted-foreground max-sm:order-last max-sm:col-span-full">
                <span className="text-foreground">{agent.task}</span>, {agent.provider}
              </span>
              <span className={cn("max-sm:text-right", status.tone)}>
                {status.label}
                {partners.map(([, to], i) => (
                  <span key={to} className="text-muted-foreground">
                    {i === 0 ? " \u2192 " : ", "}
                    <AgentName id={to} />
                  </span>
                ))}
              </span>
            </li>
          );
        })}
      </ul>

      {/* Progress */}
      <div className="border-t border-border px-4 py-4 text-sm sm:px-5">
        <p className="flex items-baseline justify-between gap-4">
          <span className="text-foreground">
            Swarm Progress <span className="ml-1 font-mono font-bold">{scenario.progress}%</span>
          </span>
          <span className="text-muted-foreground">
            {doneCount}/{AGENTS.length} agents done
          </span>
        </p>
        <div className="mt-2 h-1.5 overflow-hidden rounded-full bg-border">
          <div
            className={cn(
              "h-full rounded-full transition-[width] duration-500",
              scenario.progress === 100 ? "bg-green" : "bg-primary",
            )}
            style={{ width: `${scenario.progress}%` }}
          />
        </div>
      </div>

      {/* Queue, reservations, mail */}
      <div className="flex border-y border-border px-1 sm:px-2">
        {PANEL_TABS.map((tab) => (
          <button
            key={tab.key}
            type="button"
            aria-pressed={activePanel === tab.key}
            onClick={() => setActivePanel(tab.key)}
            className={cn(
              "min-h-11 border-b-2 px-3 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              activePanel === tab.key
                ? "border-primary font-semibold text-foreground"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            {tab.label}
            {tab.key === "mail" && scenario.messages.length > 0 && (
              <span className="ml-1.5 font-mono text-xs text-primary">
                {scenario.messages.length}
              </span>
            )}
          </button>
        ))}
      </div>
      <div className="min-h-[10.5rem] px-4 py-4 text-sm text-muted-foreground sm:px-5">
        {activePanel === "queue" && <TaskQueuePanel beads={scenario.queueBeads} />}
        {activePanel === "files" && (
          <FileReservationPanel
            reservations={scenario.reservations}
            conflictFiles={scenario.conflictFiles}
          />
        )}
        {activePanel === "mail" && <MailMessagePanel messages={scenario.messages} />}
      </div>
    </div>
  );
}
