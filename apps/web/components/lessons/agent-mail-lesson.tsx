"use client";

import {
  AlertTriangle,
  ArrowRight,
  Check,
  CheckCircle,
  ChevronLeft,
  ChevronRight,
  FileText,
  Lock,
  Mail,
  MessageSquare,
  Pause,
  Play,
  RotateCcw,
  Search,
  Send,
  Unlock,
  X,
} from "lucide-react";
import { type ReactNode, useCallback, useEffect, useMemo, useState } from "react";
import { AnimatePresence, motion } from "@/components/motion";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function AgentMailLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Coordinate multiple agents without conflicts using Agent Mail.</GoalBanner>

      {/* What Is Agent Mail */}
      <Section title="What Is Agent Mail?">
        <Paragraph>
          <Highlight>MCP Agent Mail</Highlight> is a coordination system that lets multiple AI
          agents work on the same project without stepping on each other&apos;s toes.
        </Paragraph>
        <Paragraph>
          Think of it as email + file locking for agents. Agents can send messages, claim files
          they&apos;re working on, and stay in sync, all persisted in git.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<MessageSquare className="h-5 w-5" />}
            title="Messaging"
            description="Agents send and receive messages with context"
          />
          <FeatureCard
            icon={<Lock className="h-5 w-5" />}
            title="File Reservations"
            description="Advisory locks prevent edit conflicts"
          />
          <FeatureCard
            icon={<Search className="h-5 w-5" />}
            title="Searchable Threads"
            description="Find past decisions and discussions"
          />
          <FeatureCard
            icon={<FileText className="h-5 w-5" />}
            title="Git Persistence"
            description="All artifacts are human-auditable in git"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Why Coordination Matters */}
      <Section title="Why Coordination Matters">
        <Paragraph>
          Without coordination, multiple agents working on the same codebase can:
        </Paragraph>

        <ul className="divide-y divide-border border-y border-border">
          <ProblemRow
            problem="Overwrite each other's changes"
            solution="File reservations prevent conflicts"
          />
          <ProblemRow
            problem="Duplicate work on the same task"
            solution="Message threads track who's doing what"
          />
          <ProblemRow
            problem="Make conflicting architectural decisions"
            solution="Shared context via searchable threads"
          />
        </ul>

        <TipBox variant="info">
          Agent Mail is available as an MCP server. Your agents can use it automatically when
          configured.
        </TipBox>
      </Section>

      <Divider />

      {/* Core Concepts */}
      <Section title="Core Concepts">
        <div className="space-y-10">
          {/* Project & Agents */}
          <CodeTopic
            title="Projects & Agents"
            description="Each project has registered agents with unique names"
            code={`# Agent names are adjective+noun combinations
# Examples: "BlueLake", "GreenCastle", "RedStone"

# Register an agent
ensure_project(human_key="/data/projects/my-app")
register_agent(
  project_key="/data/projects/my-app",
  program="claude-code",
  model="opus-5.6"
)`}
          />

          {/* Messages */}
          <CodeTopic
            title="Sending Messages"
            description="Agents communicate via structured messages"
            code={`send_message(
  project_key="/data/projects/my-app",
  sender_name="BlueLake",
  to=["GreenCastle"],
  subject="API design question",
  body_md="Should we use REST or GraphQL for the new endpoint?"
)`}
          />

          {/* File Reservations */}
          <CodeTopic
            title="File Reservations"
            description="Claim files before editing to prevent conflicts"
            code={`# Reserve files before editing
file_reservation_paths(
  project_key="/data/projects/my-app",
  agent_name="BlueLake",
  paths=["src/api/*.py", "src/routes/*.py"],
  ttl_seconds=3600,  # 1 hour lease
  exclusive=true     # No one else can edit
)

# Release when done
release_file_reservations(
  project_key="/data/projects/my-app",
  agent_name="BlueLake"
)`}
          />

          {/* Inbox */}
          <CodeTopic
            title="Checking Your Inbox"
            description="Fetch messages addressed to you"
            code={`# Check for new messages
fetch_inbox(
  project_key="/data/projects/my-app",
  agent_name="BlueLake",
  since_ts="2025-01-15T10:00:00Z",
  include_bodies=true
)

# Acknowledge important messages
acknowledge_message(
  project_key="/data/projects/my-app",
  agent_name="BlueLake",
  message_id=1234
)`}
          />
        </div>
      </Section>

      <Divider />

      {/* Common Patterns */}
      <Section title="Common Patterns">
        <div className="space-y-10">
          <CodeTopic
            title="Starting a Session"
            description="Use the macro for quick setup"
            code={`macro_start_session(
  human_key="/data/projects/my-app",
  program="claude-code",
  model="opus-5.6",
  task_description="Implementing auth"
)`}
          />

          <CodeTopic
            title="Replying to a Thread"
            description="Keep discussions organized"
            code={`reply_message(
  project_key="/data/projects/my-app",
  message_id=1234,
  sender_name="GreenCastle",
  body_md="I agree, let's use GraphQL. Starting work now."
)`}
          />

          <CodeTopic
            title="Searching Past Discussions"
            description="Find relevant context"
            code={`search_messages(
  project_key="/data/projects/my-app",
  query="authentication AND JWT",
  limit=10
)`}
          />
        </div>
      </Section>

      <Divider />

      {/* The Coordination Flow */}
      <Section title="The Coordination Flow">
        <InteractiveCoordinationSim />
      </Section>

      <Divider />

      {/* Best Practices */}
      <Section title="Best Practices">
        <dl className="divide-y divide-border border-y border-border">
          <BestPractice
            title="Reserve before editing"
            description="Always claim files before making changes to prevent conflicts"
          />
          <BestPractice
            title="Keep subjects specific"
            description="Use descriptive subjects (≤80 chars) for easy searching"
          />
          <BestPractice
            title="Use thread_id consistently"
            description="Keep related discussions in the same thread"
          />
          <BestPractice
            title="Set realistic TTLs"
            description="Don't hold file reservations longer than needed"
          />
          <BestPractice
            title="Acknowledge when required"
            description="Use acknowledge_message for ack_required messages"
          />
        </dl>

        <TipBox variant="warning">
          If you see{" "}
          <code className="font-mono text-[0.88em] [overflow-wrap:anywhere]">
            FILE_RESERVATION_CONFLICT
          </code>
          , another agent has the file. Wait for expiry, adjust your patterns, or use non-exclusive
          reservations.
        </TipBox>
      </Section>

      <Divider />

      {/* Quick Reference */}
      <Section title="Quick Reference">
        <h3 className="font-semibold text-foreground">Key Functions</h3>
        <dl className="divide-y divide-border border-y border-border">
          <FunctionRow name="ensure_project" purpose="Initialize a project" />
          <FunctionRow name="register_agent" purpose="Register your identity" />
          <FunctionRow name="send_message" purpose="Send a message" />
          <FunctionRow name="reply_message" purpose="Reply to a thread" />
          <FunctionRow name="fetch_inbox" purpose="Get your messages" />
          <FunctionRow name="acknowledge_message" purpose="Confirm receipt" />
          <FunctionRow name="file_reservation_paths" purpose="Claim files" />
          <FunctionRow name="release_file_reservations" purpose="Release files" />
          <FunctionRow name="search_messages" purpose="Search threads" />
          <FunctionRow name="macro_start_session" purpose="Quick session setup" />
        </dl>
      </Section>
    </div>
  );
}

// =============================================================================
// STATIC ROWS
// =============================================================================
function ProblemRow({ problem, solution }: { problem: string; solution: string }) {
  return (
    <li className="grid gap-x-8 gap-y-1.5 py-3.5 leading-relaxed sm:grid-cols-2">
      <span className="flex min-w-0 items-start gap-2.5 text-muted-foreground">
        <X className="mt-1 size-4 shrink-0 text-destructive" aria-hidden="true" />
        {problem}
      </span>
      <span className="flex min-w-0 items-start gap-2.5 text-foreground">
        <Check className="mt-1 size-4 shrink-0 text-green" aria-hidden="true" />
        {solution}
      </span>
    </li>
  );
}

function CodeTopic({
  title,
  description,
  code,
}: {
  title: string;
  description: string;
  code: string;
}) {
  return (
    <div>
      <h3 className="text-lg font-semibold leading-snug text-foreground">{title}</h3>
      <p className="mb-3 mt-1 text-[0.9375rem] leading-relaxed text-muted-foreground">
        {description}
      </p>
      <CodeBlock code={code} language="python" />
    </div>
  );
}

function BestPractice({ title, description }: { title: string; description: string }) {
  return (
    <div className="grid gap-x-6 gap-y-1 py-3.5 sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]">
      <dt className="font-semibold text-foreground">{title}</dt>
      <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{description}</dd>
    </div>
  );
}

function FunctionRow({ name, purpose }: { name: string; purpose: string }) {
  return (
    <div className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)] sm:items-baseline">
      <dt className="font-mono text-sm text-primary [overflow-wrap:anywhere]">{name}</dt>
      <dd className="text-[0.9375rem] text-muted-foreground">{purpose}</dd>
    </div>
  );
}

// =============================================================================
// INTERACTIVE COORDINATION SIMULATION - Mail System Visualization
// =============================================================================

type AgentId = "agent1" | "agent2" | "agent3";
type StepKind = "reserve" | "conflict" | "message" | "ack" | "release";

interface MailMessage {
  id: number;
  from: AgentId;
  to: AgentId;
  subject: string;
  body: string;
  timestamp: string;
  acknowledged: boolean;
  threadId: number;
}

interface FileReservation {
  path: string;
  owner: AgentId | null;
  conflictFlash: boolean;
}

interface AgentInbox {
  id: AgentId;
  name: string;
  task: string;
  registered: boolean;
  messages: MailMessage[];
  reservedFiles: string[];
}

interface ActivityLogEntry {
  id: number;
  step: number;
  type: StepKind;
  agent: AgentId;
  text: string;
  timestamp: string;
}

interface SimState {
  agents: AgentInbox[];
  files: FileReservation[];
  flyingEnvelope: { from: AgentId; to: AgentId; subject: string } | null;
  activityLog: ActivityLogEntry[];
  conflict: { agent: AgentId; file: string } | null;
}

interface SimStepDef {
  label: string;
  description: string;
  icon: StepKind;
}

const SIM_FILES: string[] = [
  "src/api.ts",
  "src/auth.ts",
  "src/ui.tsx",
  "src/db.ts",
  "src/utils.ts",
  "src/config.ts",
];

const SIM_STEP_DEFS: SimStepDef[] = [
  {
    label: "Agent-1 registers & claims files",
    description: "BlueLake claims src/api.ts and src/auth.ts for exclusive editing",
    icon: "reserve",
  },
  {
    label: "Agent-2 attempts overlapping claim",
    description: "GreenCastle tries to claim src/api.ts and is told about the conflict",
    icon: "conflict",
  },
  {
    label: "Agent-2 claims different file",
    description: "GreenCastle claims src/ui.tsx instead, which succeeds",
    icon: "reserve",
  },
  {
    label: "Agent-1 sends message",
    description: 'BlueLake sends "API ready for integration" to GreenCastle',
    icon: "message",
  },
  {
    label: "Agent-2 acknowledges",
    description: "GreenCastle confirms receipt of the message",
    icon: "ack",
  },
  {
    label: "Agent-1 releases reservations",
    description: "BlueLake releases src/api.ts and src/auth.ts back to the pool",
    icon: "release",
  },
];

const AGENT_CONFIGS: { id: AgentId; name: string; task: string }[] = [
  { id: "agent1", name: "BlueLake", task: "API development" },
  { id: "agent2", name: "GreenCastle", task: "UI integration" },
  { id: "agent3", name: "RedStone", task: "Database layer" },
];

function computeSimState(step: number): SimState {
  const agents: AgentInbox[] = AGENT_CONFIGS.map((c) => ({
    ...c,
    registered: false,
    messages: [],
    reservedFiles: [],
  }));
  const files: FileReservation[] = SIM_FILES.map((p) => ({
    path: p,
    owner: null,
    conflictFlash: false,
  }));
  const activityLog: ActivityLogEntry[] = [];
  let flyingEnvelope: SimState["flyingEnvelope"] = null;
  let conflict: SimState["conflict"] = null;

  // Step 0: Agent-1 registers and claims files
  if (step >= 0) {
    agents[0].registered = true;
    agents[1].registered = true;
    agents[2].registered = true;
    // BlueLake claims src/api.ts and src/auth.ts
    agents[0].reservedFiles = ["src/api.ts", "src/auth.ts"];
    files[0].owner = "agent1";
    files[1].owner = "agent1";
    activityLog.push({
      id: 1,
      step: 0,
      type: "reserve",
      agent: "agent1",
      text: "BlueLake claimed src/api.ts, src/auth.ts",
      timestamp: "10:00:01",
    });
  }

  // Step 1: Agent-2 tries overlapping claim -- CONFLICT
  if (step >= 1) {
    conflict = { agent: "agent2", file: "src/api.ts" };
    files[0].conflictFlash = true;
    activityLog.push({
      id: 2,
      step: 1,
      type: "conflict",
      agent: "agent2",
      text: "CONFLICT: GreenCastle denied src/api.ts (held by BlueLake)",
      timestamp: "10:00:05",
    });
  }

  // Step 2: Agent-2 claims src/ui.tsx instead
  if (step >= 2) {
    conflict = null;
    files[0].conflictFlash = false;
    agents[1].reservedFiles = ["src/ui.tsx"];
    files[2].owner = "agent2";
    activityLog.push({
      id: 3,
      step: 2,
      type: "reserve",
      agent: "agent2",
      text: "GreenCastle claimed src/ui.tsx",
      timestamp: "10:00:08",
    });
  }

  // Step 3: BlueLake sends message to GreenCastle
  if (step >= 3) {
    const msg: MailMessage = {
      id: 1,
      from: "agent1",
      to: "agent2",
      subject: "API ready for integration",
      body: "The /api/login and /api/auth endpoints are done. You can import { authMiddleware } from src/auth.ts for your UI routes.",
      timestamp: "10:01:12",
      acknowledged: false,
      threadId: 1,
    };
    agents[0].messages.push(msg);
    agents[1].messages.push(msg);
    flyingEnvelope = {
      from: "agent1",
      to: "agent2",
      subject: "API ready for integration",
    };
    activityLog.push({
      id: 4,
      step: 3,
      type: "message",
      agent: "agent1",
      text: 'BlueLake -> GreenCastle: "API ready for integration"',
      timestamp: "10:01:12",
    });
  }

  // Step 4: GreenCastle acknowledges
  if (step >= 4) {
    flyingEnvelope = null;
    // Mark message as acknowledged
    for (const a of agents) {
      for (const m of a.messages) {
        if (m.id === 1) m.acknowledged = true;
      }
    }
    activityLog.push({
      id: 5,
      step: 4,
      type: "ack",
      agent: "agent2",
      text: "GreenCastle acknowledged message #1",
      timestamp: "10:01:20",
    });
  }

  // Step 5: BlueLake releases reservations
  if (step >= 5) {
    agents[0].reservedFiles = [];
    files[0].owner = null;
    files[1].owner = null;
    activityLog.push({
      id: 6,
      step: 5,
      type: "release",
      agent: "agent1",
      text: "BlueLake released src/api.ts, src/auth.ts",
      timestamp: "10:02:00",
    });
  }

  return { agents, files, flyingEnvelope, activityLog, conflict };
}

const STEP_ICONS: Record<StepKind, ReactNode> = {
  reserve: <Lock className="size-3.5" aria-hidden="true" />,
  conflict: <AlertTriangle className="size-3.5" aria-hidden="true" />,
  message: <Send className="size-3.5" aria-hidden="true" />,
  ack: <CheckCircle className="size-3.5" aria-hidden="true" />,
  release: <Unlock className="size-3.5" aria-hidden="true" />,
};

/** Only the two outcomes carry a colour: denied, and confirmed. */
function stepTone(kind: StepKind): string {
  if (kind === "conflict") return "text-destructive";
  if (kind === "ack") return "text-green";
  return "text-muted-foreground";
}

function getAgentNameById(id: AgentId): string {
  const found = AGENT_CONFIGS.find((a) => a.id === id);
  return found ? found.name : id;
}

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

const PANEL_TITLE = "font-mono text-sm font-bold text-foreground";

// ---------------------------------------------------------------------------
// Thread viewer modal
// ---------------------------------------------------------------------------
function ThreadViewer({ message, onClose }: { message: MailMessage; onClose: () => void }) {
  return (
    <motion.div
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={{ duration: 0.15 }}
      className="absolute inset-0 z-30 flex items-center justify-center rounded-lg bg-background/85 p-4"
      onClick={onClose}
    >
      <div
        className="w-full max-w-md overflow-hidden rounded-lg border border-border bg-card"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center justify-between gap-3 border-b border-border py-1.5 pl-4 pr-1.5">
          <div className="min-w-0">
            <p className={PANEL_TITLE}>Thread #{message.threadId}</p>
            <p className="text-sm text-muted-foreground">{message.subject}</p>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Close thread"
            className="flex size-11 shrink-0 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
          >
            <X className="size-4" aria-hidden="true" />
          </button>
        </div>

        <div className="space-y-3 p-4">
          <p className="flex flex-wrap items-center gap-x-2 text-sm font-semibold text-foreground">
            {getAgentNameById(message.from)}
            <ArrowRight className="size-3.5 text-muted-foreground" aria-hidden="true" />
            {getAgentNameById(message.to)}
            <span className="ml-auto font-mono text-xs font-normal text-muted-foreground">
              {message.timestamp}
            </span>
          </p>
          <p className="leading-relaxed text-secondary-foreground [overflow-wrap:anywhere]">
            {message.body}
          </p>
          {message.acknowledged && (
            <p className="flex items-center gap-2 text-sm font-medium text-green">
              <CheckCircle className="size-4" aria-hidden="true" />
              Acknowledged by {getAgentNameById(message.to)}
            </p>
          )}
        </div>
      </div>
    </motion.div>
  );
}

// ---------------------------------------------------------------------------
// Agent inbox column
// ---------------------------------------------------------------------------
function AgentInboxColumn({
  agent,
  conflictFile,
  onMessageClick,
}: {
  agent: AgentInbox;
  /** The file this agent was just refused, if any. */
  conflictFile: string | null;
  onMessageClick: (msg: MailMessage) => void;
}) {
  const unreadCount = agent.messages.filter((m) => !m.acknowledged && m.to === agent.id).length;
  const messages = agent.messages.filter((m) => m.to === agent.id || m.from === agent.id);

  return (
    <div className="min-w-0 px-4 py-4 sm:px-5">
      <p className="flex items-baseline justify-between gap-2">
        <span className="font-semibold text-foreground">{agent.name}</span>
        <span
          className={cn("text-xs", agent.registered ? "text-green" : "text-muted-foreground")}
        >
          {agent.registered ? "registered" : "not registered"}
        </span>
      </p>
      <p className="text-sm text-muted-foreground">{agent.task}</p>

      <div className="mt-3 md:min-h-11">
        {conflictFile ? (
          <p className="flex items-start gap-1.5 text-sm font-medium text-destructive">
            <AlertTriangle className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
            Denied: {conflictFile} is reserved
          </p>
        ) : agent.reservedFiles.length > 0 ? (
          <ul className="space-y-1 font-mono text-xs text-foreground">
            {agent.reservedFiles.map((f) => (
              <li key={f} className="flex items-center gap-1.5">
                <Lock className="size-3 shrink-0 text-primary" aria-hidden="true" />
                {f}
              </li>
            ))}
          </ul>
        ) : (
          <p className="text-sm text-muted-foreground">No file reservations</p>
        )}
      </div>

      {/* A phone stacks the three agents, so an empty inbox is left out there. */}
      <div
        className={cn("mt-3 border-t border-border pt-3", messages.length === 0 && "max-md:hidden")}
      >
        <p className="text-xs font-semibold text-foreground">
          Messages
          {unreadCount > 0 && <span className="text-amber"> · {unreadCount} unread</span>}
        </p>
        {messages.map((msg) => {
          const isSender = msg.from === agent.id;
          return (
            <button
              type="button"
              key={`${msg.id}-${isSender ? "sent" : "rcvd"}`}
              onClick={() => onMessageClick(msg)}
              className="mt-1.5 flex min-h-11 w-full items-start gap-2 rounded-md border border-border px-3 py-2 text-left text-sm leading-snug text-secondary-foreground transition-colors hover:bg-muted hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
            >
              {isSender ? (
                <Send className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
              ) : (
                <Mail className="mt-0.5 size-3.5 shrink-0" aria-hidden="true" />
              )}
              <span className="min-w-0 flex-1">
                {isSender
                  ? `To ${getAgentNameById(msg.to)}`
                  : `From ${getAgentNameById(msg.from)}`}
                : {msg.subject}
              </span>
              {msg.acknowledged && (
                <CheckCircle className="mt-0.5 size-3.5 shrink-0 text-green" aria-label="Acknowledged" />
              )}
            </button>
          );
        })}
        {messages.length === 0 && (
          <p className="mt-1 text-sm text-muted-foreground">No messages yet</p>
        )}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// The simulation
// ---------------------------------------------------------------------------
function InteractiveCoordinationSim() {
  const [currentStep, setCurrentStep] = useState(-1);
  const [isPlaying, setIsPlaying] = useState(false);
  const [selectedMessage, setSelectedMessage] = useState<MailMessage | null>(null);

  const totalSteps = SIM_STEP_DEFS.length;

  const goNext = useCallback(() => {
    setCurrentStep((s) => Math.min(s + 1, totalSteps - 1));
  }, [totalSteps]);

  const goPrev = useCallback(() => {
    setCurrentStep((s) => Math.max(s - 1, -1));
  }, []);

  const togglePlay = useCallback(() => {
    setIsPlaying((p) => !p);
  }, []);

  const resetSim = useCallback(() => {
    setCurrentStep(-1);
    setIsPlaying(false);
    setSelectedMessage(null);
  }, []);

  // Auto-advance when playing
  useEffect(() => {
    if (!isPlaying) return;
    const timer = setTimeout(() => {
      if (currentStep >= totalSteps - 1) {
        setIsPlaying(false);
      } else {
        goNext();
      }
    }, 2000);
    return () => clearTimeout(timer);
  }, [isPlaying, currentStep, totalSteps, goNext]);

  const simState = useMemo(() => computeSimState(currentStep), [currentStep]);
  const { agents, files, flyingEnvelope, activityLog, conflict } = simState;
  const step = currentStep >= 0 ? SIM_STEP_DEFS[currentStep] : null;

  return (
    <div className="relative overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 border-b border-border px-4 py-3 sm:px-5">
        <h3 className={PANEL_TITLE}>Agent Mail System</h3>
        <p className="text-sm text-muted-foreground">Real-time coordination simulation</p>
      </div>

      {/* ---- What is happening, and the controls ---- */}
      <div className="space-y-4 border-b border-border px-4 py-4 sm:px-5">
        <div className="min-h-[4.5rem] sm:min-h-[3.25rem]" aria-live="polite">
          {step ? (
            <>
              <p className="flex items-start gap-2 font-semibold leading-snug text-foreground">
                <span className={cn("mt-1 shrink-0", stepTone(step.icon))}>
                  {STEP_ICONS[step.icon]}
                </span>
                Step {currentStep + 1}: {step.label}
              </p>
              <p className="mt-1 text-[0.9375rem] leading-relaxed text-muted-foreground">
                {step.description}
              </p>
            </>
          ) : (
            <p className="text-[0.9375rem] leading-relaxed text-muted-foreground">
              Three agents, six files and nobody registered yet. Press Play or Next to begin the
              coordination simulation.
            </p>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-x-6 gap-y-3">
          <div className="grid w-full grid-cols-[auto_repeat(3,minmax(0,1fr))] gap-2 sm:w-auto sm:grid-cols-[auto_auto_auto_auto]">
            <button
              type="button"
              onClick={resetSim}
              disabled={currentStep < 0}
              className={CONTROL_BUTTON}
            >
              <RotateCcw className="size-4" aria-hidden="true" />
              <span className="max-sm:sr-only">Reset</span>
            </button>
            <button
              type="button"
              onClick={goPrev}
              disabled={currentStep < 0}
              className={CONTROL_BUTTON}
            >
              <ChevronLeft className="size-4 max-[22rem]:hidden" aria-hidden="true" />
              Prev
            </button>
            <button
              type="button"
              onClick={togglePlay}
              className={cn(
                CONTROL_BUTTON,
                "border-primary bg-primary text-primary-foreground hover:bg-primary/90",
              )}
            >
              {isPlaying ? (
                <>
                  <Pause className="size-4" aria-hidden="true" />
                  Pause
                </>
              ) : (
                <>
                  <Play className="size-4" aria-hidden="true" />
                  Play
                </>
              )}
            </button>
            <button
              type="button"
              onClick={goNext}
              disabled={currentStep >= totalSteps - 1}
              className={CONTROL_BUTTON}
            >
              Next
              <ChevronRight className="size-4 max-[22rem]:hidden" aria-hidden="true" />
            </button>
          </div>

          <div className="grid flex-1 grid-cols-6 gap-1 max-sm:w-full max-sm:flex-none">
            {SIM_STEP_DEFS.map((stepDef, i) => (
              <button
                type="button"
                key={stepDef.label}
                onClick={() => {
                  setCurrentStep(i);
                  setIsPlaying(false);
                }}
                aria-label={`Go to step ${i + 1}: ${stepDef.label}`}
                aria-current={i === currentStep ? "step" : undefined}
                className={cn(
                  "min-h-11 border-b-2 font-mono text-sm transition-colors hover:text-foreground focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
                  i === currentStep
                    ? stepDef.icon === "conflict"
                      ? "border-destructive text-destructive hover:text-destructive"
                      : "border-primary text-primary hover:text-primary"
                    : i < currentStep
                      ? "border-muted-foreground text-foreground"
                      : "border-border text-muted-foreground",
                )}
              >
                {i + 1}
              </button>
            ))}
          </div>
        </div>
      </div>

      {/* ---- Agents ---- */}
      <div className="grid divide-y divide-border border-b border-border md:grid-cols-3 md:divide-x md:divide-y-0">
        {agents.map((agent) => (
          <AgentInboxColumn
            key={agent.id}
            agent={agent}
            conflictFile={conflict?.agent === agent.id ? conflict.file : null}
            onMessageClick={setSelectedMessage}
          />
        ))}
      </div>

      {/* ---- The message in transit ---- */}
      {flyingEnvelope && (
        <div className="overflow-hidden border-b border-border px-4 py-3 sm:px-5">
          <motion.p
            initial={{ x: "-40%", opacity: 0 }}
            animate={{ x: 0, opacity: 1 }}
            transition={{ duration: 0.6, ease: "easeOut" }}
            className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-sm text-foreground"
          >
            <Mail className="size-4 shrink-0 text-primary" aria-hidden="true" />
            <span className="font-semibold">{getAgentNameById(flyingEnvelope.from)}</span>
            <ArrowRight className="size-3.5 text-muted-foreground" aria-hidden="true" />
            <span className="font-semibold">{getAgentNameById(flyingEnvelope.to)}</span>
            <span className="text-muted-foreground">{flyingEnvelope.subject}</span>
          </motion.p>
        </div>
      )}

      {/* ---- File Reservation Map ---- */}
      <div className="border-b border-border px-4 py-4 sm:px-5">
        <p className={PANEL_TITLE}>File Reservation Map</p>
        <ul className="mt-2 grid gap-x-8 sm:grid-cols-2">
          {files.map((file) => (
            <li
              key={file.path}
              className="flex min-h-9 items-center justify-between gap-3 border-b border-border/50 text-sm"
            >
              <code
                className={cn(
                  "font-mono text-[0.8125rem]",
                  file.conflictFlash
                    ? "text-destructive"
                    : file.owner
                      ? "text-foreground"
                      : "text-muted-foreground",
                )}
              >
                {file.path}
              </code>
              <span
                className={cn(
                  "flex items-center gap-1.5",
                  file.owner ? "font-medium text-foreground" : "text-muted-foreground",
                )}
              >
                {file.conflictFlash ? (
                  <X className="size-3.5 text-destructive" aria-hidden="true" />
                ) : file.owner ? (
                  <Lock className="size-3.5 text-primary" aria-hidden="true" />
                ) : (
                  <Unlock className="size-3.5" aria-hidden="true" />
                )}
                {file.owner ? getAgentNameById(file.owner) : "Free"}
              </span>
            </li>
          ))}
        </ul>
      </div>

      {/* ---- Activity Log ---- */}
      <div className="px-4 py-4 sm:px-5">
        <p className="flex items-baseline justify-between gap-3">
          <span className={PANEL_TITLE}>Activity Log</span>
          {activityLog.length > 0 && (
            <span className="font-mono text-xs text-muted-foreground">
              {activityLog.length} event{activityLog.length !== 1 ? "s" : ""}
            </span>
          )}
        </p>
        {activityLog.length === 0 ? (
          <p className="mt-2 text-sm text-muted-foreground">Start the simulation to see activity</p>
        ) : (
          <ol className="mt-2 space-y-1.5">
            {activityLog.map((entry) => (
              <li
                key={entry.id}
                className="grid grid-cols-[4.25rem_1.25rem_minmax(0,1fr)] items-start text-sm leading-snug"
              >
                <span className="font-mono text-xs leading-5 text-muted-foreground">
                  {entry.timestamp}
                </span>
                <span className={cn("pt-[0.1875rem]", stepTone(entry.type))}>
                  {STEP_ICONS[entry.type]}
                </span>
                <span
                  className={
                    entry.type === "conflict" ? "text-destructive" : "text-secondary-foreground"
                  }
                >
                  {entry.text}
                </span>
              </li>
            ))}
          </ol>
        )}
      </div>

      {/* ---- Thread Viewer Modal ---- */}
      <AnimatePresence>
        {selectedMessage && (
          <ThreadViewer message={selectedMessage} onClose={() => setSelectedMessage(null)} />
        )}
      </AnimatePresence>
    </div>
  );
}
