"use client";

import {
  Activity,
  AlertTriangle,
  Bug,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  DollarSign,
  RefreshCw,
  Search,
  Wifi,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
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

const InteractiveDebugDashboard = InteractiveDebugDashboardImpl;

export function DebuggingAgentsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Diagnose agent failures, rate limits, cost overruns, and network issues using RANO, CAUT,
        FrankenTerm, and CASS together.
      </GoalBanner>

      {/* Section 1: The Debugging Toolkit */}
      <Section title="The Debugging Toolkit" icon={<Bug className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          When agents stop working, you need to answer:{" "}
          <Highlight>
            Is it a rate limit? A network issue? A cost overrun? A bug in the prompt?
          </Highlight>{" "}
          Four tools answer that between them.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Wifi className="h-5 w-5" />}
            title="RANO"
            description="Network observer: which process talks to which provider"
          />
          <FeatureCard
            icon={<DollarSign className="h-5 w-5" />}
            title="CAUT"
            description="Usage tracking: quota windows and per-session cost"
          />
          <FeatureCard
            icon={<Activity className="h-5 w-5" />}
            title="FrankenTerm"
            description="Terminal state: pattern detection across panes (ft, installed separately)"
          />
          <FeatureCard
            icon={<Search className="h-5 w-5" />}
            title="CASS"
            description="History: search past sessions for solutions"
          />
        </FeatureGrid>

        <InteractiveDebugDashboard />
      </Section>

      <Divider />

      {/* Section 2: Rate Limit Diagnosis */}
      <Section
        title="Rate Limit Diagnosis"
        icon={<AlertTriangle className="h-5 w-5" />}
        delay={0.15}
      >
        <Paragraph>
          Rate limits are the most common agent failure. Here&apos;s how to diagnose and work around
          them.
        </Paragraph>

        <CodeBlock
          code={`# Step 1: Look for reconnect storms (RANO sees sockets, not HTTP status codes)
rano --pattern claude --retry-threshold 5 --retry-window-ms 30000
# Look for: retry-pattern warnings against one provider endpoint

# Step 2: Check which provider is throttling
caut usage --provider all
# Shows each provider's remaining session/weekly quota and reset time

# Step 3: Check FrankenTerm for usage-limit events across panes
ft robot events --rule-id "claude_code.usage.reached" --unhandled

# Step 4: Rotate to a fresh account
caam limits claude
caam next claude

# Step 5: Check CASS for how you solved this before
cass search "rate limit workaround rotation" --limit 3`}
          filename="Rate Limit Workflow"
        />

        <TipBox variant="tip">
          If RANO shows reconnect storms but CAUT shows low token usage, you&apos;re likely hitting
          requests-per-minute limits, not token limits. Space out your requests or use CAAM to
          rotate accounts.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Network Issues */}
      <Section title="Network Debugging" icon={<Wifi className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          RANO attributes every socket your agents open to a process and provider (it does not
          decrypt or log payloads), so you can see which agent is talking to which endpoint and
          how often.
        </Paragraph>

        <CommandList
          commands={[
            { command: "rano status", description: "One-line activity summary for your prompt" },
            {
              command: "rano report --latest",
              description: "Session summary: providers, top domains/IPs",
            },
            {
              command: "rano export --format csv --provider anthropic",
              description: "Export one provider's events",
            },
            {
              command: "rano --alert-duration-ms 10000",
              description: "Alert on connections lasting over 10 seconds",
            },
            {
              command: "rano diff --old <run-id> --new <run-id>",
              description: "Compare two sessions",
            },
          ]}
        />

        <CodeBlock
          code={`# Common patterns and what they mean:

# Rapid reconnects to one endpoint → Retry storm, often rate limiting (use CAAM to rotate)
# Connection timeouts → Network/DNS issue (check VPS connectivity)
# 500/503 errors in agent output → Provider outage (switch to different provider)
# Connections far longer than your baseline → Slow responses, provider overloaded (try off-peak)
# SSL errors → Certificate issue (check system time/certs)`}
          filename="Error Pattern Guide"
        />
      </Section>

      <Divider />

      {/* Section 4: Cost Tracking */}
      <Section title="Cost Investigation" icon={<DollarSign className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          When costs spike unexpectedly, use CAUT to find the expensive sessions and RANO to see
          what they&apos;re doing.
        </Paragraph>

        <CodeBlock
          code={`# Find your most expensive sessions today
caut session --today

# Usage trend over the last two days
caut history show --days 2

# Rescan local logs for cost totals
caut cost --refresh

# Drill into one RANO session's connections
rano report --run-id <run-id>

# Common cost culprits:
# 1. Agents re-reading large files repeatedly
# 2. Long context windows with low-value content
# 3. Agents stuck in retry loops
# 4. Using Claude Fable or Opus when Sonnet would suffice`}
          filename="Cost Analysis"
        />

        <TipBox variant="warning">
          If an agent&apos;s input tokens are 10x its output tokens, it&apos;s probably stuffing too
          much context. Trim what you feed it, and use TRU to encode JSON tool output as TOON.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 5: Stuck Agent Detection */}
      <Section title="Stuck Agent Detection" icon={<Activity className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          FrankenTerm (<code>ft</code>, the successor to WezTerm Automata; ACFS doesn&apos;t
          install it) detects when agents go silent. An idle pane usually means the agent is
          waiting for approval, hit an error, or is genuinely stuck.
        </Paragraph>

        <CodeBlock
          code={`# List every pane the mux can see
ft robot state

# Get the last 50 lines from a stuck pane
ft robot get-text <pane_id> --tail 50

# Search captured output from that pane
ft search "error" --pane <pane_id>

# Check if agent is waiting for approval
ft robot events --rule-id "claude_code.approval_needed"

# Force-send a nudge to wake up a stuck agent (policy-gated)
ft robot send <pane_id> "Continue with the task"`}
          filename="Stuck Agent Diagnosis"
        />
      </Section>

      <Divider />

      {/* Section 6: Learning from History */}
      <Section title="Learning from History" icon={<Search className="h-5 w-5" />} delay={0.35}>
        <Paragraph>
          CASS stores all past agent sessions. When you encounter a new problem, search for how you
          (or another agent) solved it before.
        </Paragraph>

        <CodeBlock
          code={`# Search for how a specific error was resolved
cass search "ECONNREFUSED anthropic API fix" --limit 5

# Find sessions that worked with a specific tool
cass search "successfully deployed with docker" --limit 3

# Search across all agent types
cass search "memory leak node process" --robot --limit 5

# Use CM to check if there's a playbook rule
cm context "debugging API connection failures" --json`}
          filename="Historical Search"
        />

        <FeatureGrid>
          <FeatureCard
            icon={null}
            title="Quick Diagnosis"
            description="rano status plus caut usage, for a health check"
          />
          <FeatureCard
            icon={null}
            title="Deep Investigation"
            description="FrankenTerm events plus RANO reports, for a full connection trace"
          />
          <FeatureCard
            icon={null}
            title="Cost Audit"
            description="caut cost, then caut session, to see where the money went"
          />
          <FeatureCard
            icon={null}
            title="Pattern Recognition"
            description="CASS history plus the CM playbook, so you do not solve a problem twice"
          />
        </FeatureGrid>
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Interactive Debug War Room: six failures to diagnose
// ---------------------------------------------------------------------------

interface DebugScenario {
  id: string;
  title: string;
  contextFill: number;
  tokenUsage: { input: number; output: number };
  conversationTurns: number;
  stackFrames: StackFrame[];
  agentView: string[];
  reality: string[];
  fixes: FixSuggestion[];
  sessionLog: LogEntry[];
}

interface StackFrame {
  layer: string;
  file: string;
  isError: boolean;
  description: string;
}

interface FixSuggestion {
  rank: number;
  label: string;
  command: string;
  confidence: number;
}

interface LogEntry {
  time: string;
  level: "info" | "warn" | "error";
  message: string;
}

function makeScenarios(): DebugScenario[] {
  return [
    {
      id: "infinite-loop",
      title: "Infinite Loop Detected",
      contextFill: 97,
      tokenUsage: { input: 198000, output: 4200 },
      conversationTurns: 47,
      stackFrames: [
        {
          layer: "Agent Loop",
          file: "agent/main.ts",
          isError: true,
          description: "runLoop() called 47 times without progress",
        },
        {
          layer: "Tool Call",
          file: "tools/edit.ts",
          isError: true,
          description: "Same edit applied and reverted repeatedly",
        },
        {
          layer: "File System",
          file: "fs/write.ts",
          isError: false,
          description: "Write succeeds but lint fails",
        },
        {
          layer: "Lint Check",
          file: "lint/eslint.ts",
          isError: true,
          description: "Error persists after each edit attempt",
        },
      ],
      agentView: [
        "I need to fix this lint error",
        "Let me edit the file...",
        "Edit applied successfully",
        "Running lint check...",
        "Lint failed. Let me try again...",
        "(repeats 47 times)",
      ],
      reality: [
        "Agent applies correct fix",
        "BUT: another rule conflicts",
        "Lint reports different error",
        "Agent reverts to original approach",
        "Same conflict triggers again",
        "Context window filling with retries",
      ],
      fixes: [
        {
          rank: 1,
          label: "Kill loop and reset context",
          command: 'ntm send myproject --pane=1 "/clear"',
          confidence: 95,
        },
        {
          rank: 2,
          label: "Add eslint-disable for conflicting rule",
          command: 'Agent: "Add eslint-disable comment"',
          confidence: 82,
        },
        {
          rank: 3,
          label: "Break task into two separate steps",
          command: 'ntm send myproject --pane=1 "Fix only the type error first"',
          confidence: 78,
        },
      ],
      sessionLog: [
        { time: "14:02:01", level: "info", message: "Agent started task: fix lint errors" },
        { time: "14:02:15", level: "info", message: "Edit applied to src/utils.ts" },
        { time: "14:02:18", level: "warn", message: "Lint check failed: no-unused-vars" },
        { time: "14:02:22", level: "info", message: "Agent retrying edit..." },
        { time: "14:03:45", level: "warn", message: "Loop detected: 12 identical edits" },
        {
          time: "14:05:30",
          level: "error",
          message: "Context 97% full, 47 turns with no progress",
        },
      ],
    },
    {
      id: "stale-context",
      title: "Stale Context Window",
      contextFill: 89,
      tokenUsage: { input: 178000, output: 12400 },
      conversationTurns: 31,
      stackFrames: [
        {
          layer: "Context Manager",
          file: "context/window.ts",
          isError: true,
          description: "Stale file content from 28 turns ago",
        },
        {
          layer: "File Read",
          file: "tools/read.ts",
          isError: false,
          description: "Last read at turn 3, file changed at turn 15",
        },
        {
          layer: "Git State",
          file: "git/status.ts",
          isError: true,
          description: "Branch diverged, agent unaware",
        },
        {
          layer: "Edit Engine",
          file: "tools/edit.ts",
          isError: false,
          description: "Edits based on outdated file content",
        },
      ],
      agentView: [
        "File has function getUserData() on line 42",
        "I will modify line 42...",
        "Edit applied to line 42",
        "Tests should pass now",
        "Running tests...",
        "Tests pass (agent believes)",
      ],
      reality: [
        "Another agent moved getUserData() to line 78",
        "Line 42 now contains unrelated code",
        "Edit corrupted the wrong function",
        "Tests are actually failing",
        "Agent context has stale file snapshot",
        "Git shows 3 conflicting commits",
      ],
      fixes: [
        {
          rank: 1,
          label: "Force context refresh",
          command: 'ntm send myproject --pane=2 "Read the file again"',
          confidence: 92,
        },
        {
          rank: 2,
          label: "Clear conversation and restart",
          command: 'ntm send myproject --pane=2 "/clear"',
          confidence: 88,
        },
        {
          rank: 3,
          label: "Pull latest changes first",
          command: 'ntm send myproject --pane=2 "Run git pull first"',
          confidence: 85,
        },
      ],
      sessionLog: [
        { time: "13:45:00", level: "info", message: "Agent read src/api.ts (snapshot stored)" },
        {
          time: "13:52:00",
          level: "info",
          message: "Pane-3 agent committed changes to src/api.ts",
        },
        { time: "14:01:00", level: "warn", message: "Agent editing based on stale content" },
        { time: "14:01:30", level: "error", message: "Edit target not found at expected line" },
        { time: "14:02:00", level: "warn", message: "Agent forced edit, corrupted function" },
        { time: "14:03:00", level: "error", message: "Test suite: 7 failures, 2 errors" },
      ],
    },
    {
      id: "wrong-file",
      title: "Wrong File Edited",
      contextFill: 54,
      tokenUsage: { input: 92000, output: 8700 },
      conversationTurns: 14,
      stackFrames: [
        {
          layer: "File Resolution",
          file: "tools/resolve.ts",
          isError: true,
          description: "Ambiguous path resolved to wrong file",
        },
        {
          layer: "Search",
          file: "tools/grep.ts",
          isError: false,
          description: "Found 3 files matching pattern",
        },
        {
          layer: "Edit Engine",
          file: "tools/edit.ts",
          isError: false,
          description: "Edit succeeded on wrong target",
        },
        {
          layer: "Test Runner",
          file: "test/runner.ts",
          isError: true,
          description: "Unrelated test broke from wrong edit",
        },
      ],
      agentView: [
        "Need to edit utils.ts",
        "Found file at src/utils.ts",
        "Applying type fix...",
        "Edit successful",
        "Running tests...",
        "All passing",
      ],
      reality: [
        "There are 3 utils.ts files in project",
        "Agent picked src/utils.ts (shared lib)",
        "Should have edited app/utils.ts (app-specific)",
        "Shared lib change broke other consumers",
        "Original bug still present",
        "2 other modules now broken",
      ],
      fixes: [
        {
          rank: 1,
          label: "Revert the wrong edit",
          command: "git checkout src/utils.ts",
          confidence: 98,
        },
        {
          rank: 2,
          label: "Be explicit about file path",
          command: 'ntm send myproject --pane=1 "Edit app/utils.ts specifically"',
          confidence: 90,
        },
        {
          rank: 3,
          label: "Add path context to prompt",
          command: 'cm playbook add "Always use full paths" --category workflow',
          confidence: 72,
        },
      ],
      sessionLog: [
        { time: "15:10:00", level: "info", message: "Task: fix type error in utils.ts" },
        { time: "15:10:05", level: "info", message: 'Search found 3 files matching "utils.ts"' },
        { time: "15:10:08", level: "warn", message: "Agent chose src/utils.ts (ambiguous)" },
        { time: "15:10:20", level: "info", message: "Edit applied to src/utils.ts:42" },
        { time: "15:10:45", level: "error", message: 'Module "shared/auth" now fails import' },
        { time: "15:11:00", level: "error", message: "Cascade: 2 downstream modules broken" },
      ],
    },
    {
      id: "test-cascade",
      title: "Test Failure Cascade",
      contextFill: 72,
      tokenUsage: { input: 145000, output: 21000 },
      conversationTurns: 23,
      stackFrames: [
        {
          layer: "Test Suite",
          file: "test/suite.ts",
          isError: true,
          description: "23 tests failing from 1 root cause",
        },
        {
          layer: "Shared Fixture",
          file: "test/fixtures.ts",
          isError: true,
          description: "Setup function returns wrong shape",
        },
        {
          layer: "Type Layer",
          file: "types/api.ts",
          isError: false,
          description: "Interface changed, fixtures not updated",
        },
        {
          layer: "Agent Focus",
          file: "agent/context.ts",
          isError: true,
          description: "Agent fixing tests one-by-one instead of root",
        },
      ],
      agentView: [
        "Test 1 failing: expected object got undefined",
        "Fixed test 1 by adding null check",
        "Test 2 failing: same pattern",
        "Fixed test 2 with null check",
        "Test 3 failing: same pattern...",
        "Fixing each test individually...",
      ],
      reality: [
        "All 23 tests share one fixture",
        "Fixture returns old API shape",
        "API interface was updated yesterday",
        "Fixing fixture once fixes all 23 tests",
        "Agent wasting tokens on symptoms",
        "Cost: $4.20 for individual fixes vs $0.18 for root cause",
      ],
      fixes: [
        {
          rank: 1,
          label: "Fix the shared test fixture",
          command: 'ntm send myproject --pane=1 "Fix test/fixtures.ts to match new API shape"',
          confidence: 96,
        },
        {
          rank: 2,
          label: "Show agent the failure pattern",
          command: 'ntm send myproject --pane=1 "All 23 failures share fixtures.ts"',
          confidence: 91,
        },
        {
          rank: 3,
          label: "Regenerate fixtures from types",
          command: 'ntm send myproject --pane=1 "Generate fixtures from types/api.ts"',
          confidence: 84,
        },
      ],
      sessionLog: [
        { time: "11:00:00", level: "info", message: "Agent started: fix failing tests" },
        { time: "11:00:30", level: "warn", message: "23 tests failing in test suite" },
        { time: "11:01:00", level: "info", message: "Agent fixing test #1 individually" },
        { time: "11:05:00", level: "info", message: "Agent fixing test #8 individually" },
        {
          time: "11:12:00",
          level: "warn",
          message: "Pattern detected: same null check added 8 times",
        },
        { time: "11:15:00", level: "error", message: "Cost alert: $4.20 spent, 15 tests remain" },
      ],
    },
    {
      id: "rate-spiral",
      title: "Rate Limit Spiral",
      contextFill: 63,
      tokenUsage: { input: 87000, output: 2100 },
      conversationTurns: 52,
      stackFrames: [
        {
          layer: "Rate Limiter",
          file: "api/rateLimit.ts",
          isError: true,
          description: "Provider returning 429 on every request",
        },
        {
          layer: "Retry Logic",
          file: "api/retry.ts",
          isError: true,
          description: "Exponential backoff not increasing fast enough",
        },
        {
          layer: "Agent Scheduler",
          file: "agent/schedule.ts",
          isError: false,
          description: "3 agents hitting same provider simultaneously",
        },
        {
          layer: "Account Pool",
          file: "auth/caam.ts",
          isError: true,
          description: "All accounts in pool exhausted",
        },
      ],
      agentView: [
        "Sending API request...",
        "Got 429, retrying in 1s...",
        "Got 429, retrying in 2s...",
        "Got 429, retrying in 4s...",
        "Request succeeded!",
        "Sending next request... (429 again)",
      ],
      reality: [
        "3 agents sharing same API key",
        "Combined rate: 180 req/min (limit: 60)",
        "Backoff resets too quickly",
        "Agents compete for same rate budget",
        "Each retry adds to queue pressure",
        "Spiral: more retries = more 429s",
      ],
      fixes: [
        {
          rank: 1,
          label: "Rotate to a fresh account",
          command: "caam next claude --usage-aware",
          confidence: 94,
        },
        {
          rank: 2,
          label: "Stagger agent requests",
          command: "ntm spawn myproject --cc=3 --stagger-mode=smart",
          confidence: 87,
        },
        {
          rank: 3,
          label: "Interrupt the agents",
          command: "ntm interrupt myproject",
          confidence: 80,
        },
      ],
      sessionLog: [
        { time: "09:30:00", level: "info", message: "All 3 agents active, same provider" },
        { time: "09:30:15", level: "warn", message: "First 429 response from Anthropic API" },
        { time: "09:31:00", level: "warn", message: "429 rate: 12/min across all agents" },
        { time: "09:33:00", level: "error", message: "429 rate: 45/min, spiral detected" },
        { time: "09:35:00", level: "error", message: "All CAAM accounts exhausted" },
        {
          time: "09:36:00",
          level: "error",
          message: "Agents fully blocked, 0 successful requests",
        },
      ],
    },
    {
      id: "conflicting-edits",
      title: "Conflicting Agent Edits",
      contextFill: 68,
      tokenUsage: { input: 134000, output: 18500 },
      conversationTurns: 19,
      stackFrames: [
        {
          layer: "Git Merge",
          file: "git/merge.ts",
          isError: true,
          description: "Merge conflict in 3 files",
        },
        {
          layer: "Agent A Edit",
          file: "src/auth.ts",
          isError: true,
          description: "Refactored function signature",
        },
        {
          layer: "Agent B Edit",
          file: "src/auth.ts",
          isError: true,
          description: "Added parameter to same function",
        },
        {
          layer: "Coordination",
          file: "agents/mail.ts",
          isError: true,
          description: "No lock acquired before edits",
        },
      ],
      agentView: [
        "Agent A: Refactoring auth module",
        "Agent B: Adding OAuth parameter",
        "Both working on src/auth.ts",
        "Agent A commits first",
        "Agent B commits...",
        "Both report success",
      ],
      reality: [
        "Neither agent checked for locks",
        "Both read same file version",
        "Agent A changed function signature",
        "Agent B added param to old signature",
        "Git merge produces conflict markers",
        "Build broken, both agents unaware",
      ],
      fixes: [
        {
          rank: 1,
          label: "Resolve conflicts manually",
          command: "git mergetool src/auth.ts",
          confidence: 97,
        },
        {
          rank: 2,
          label: "Add file locking via Agent Mail",
          command:
            'am mail send --project ~/projects/myproject --from cc-1 --to cc-2,cc-3 --subject "Lock src/auth.ts" --body "Reserve src/auth.ts before editing"',
          confidence: 85,
        },
        {
          rank: 3,
          label: "Assign files to specific agents",
          command: 'cm playbook add "Only pane-1 edits src/auth.ts" --category coordination',
          confidence: 79,
        },
      ],
      sessionLog: [
        { time: "16:00:00", level: "info", message: "Agent A starts auth refactor" },
        { time: "16:00:05", level: "info", message: "Agent B starts OAuth feature" },
        { time: "16:02:00", level: "info", message: "Agent A commits refactor to branch" },
        { time: "16:02:30", level: "info", message: "Agent B commits OAuth changes" },
        { time: "16:03:00", level: "error", message: "Merge conflict in src/auth.ts" },
        {
          time: "16:03:15",
          level: "error",
          message: "CI pipeline failed: conflict markers in source",
        },
      ],
    },
  ];
}

// ---------------------------------------------------------------------------
// War room panels
// ---------------------------------------------------------------------------

const TOKEN_LIMIT = 200000;

/** One reading of the agent's state, with a bar when it has a maximum. */
function Reading({
  label,
  value,
  percent,
  tone = "text-foreground",
}: {
  label: string;
  value: string;
  percent?: number;
  tone?: string;
}) {
  return (
    <div className="min-w-0 bg-card px-4 py-3">
      <dt className="text-sm text-muted-foreground">{label}</dt>
      <dd className={cn("mt-0.5 font-mono text-base font-bold", tone)}>
        {value}
        {percent !== undefined && (
          <span aria-hidden="true" className="mt-1.5 block h-1 rounded-full bg-border">
            <span
              className="block h-full rounded-full bg-current"
              style={{ width: `${Math.min(percent, 100)}%` }}
            />
          </span>
        )}
      </dd>
    </div>
  );
}

const formatTokens = (value: number) =>
  value >= 1000 ? `${(value / 1000).toFixed(0)}k` : `${value}`;

function contextTone(fill: number): string {
  if (fill >= 90) return "text-destructive";
  if (fill >= 70) return "text-amber";
  return "text-green";
}

const LOG_TONE: Record<LogEntry["level"], string> = {
  info: "text-muted-foreground",
  warn: "text-amber",
  error: "text-destructive",
};

function PanelTitle({ children }: { children: string }) {
  return <h4 className="text-sm font-semibold text-foreground">{children}</h4>;
}

function LineList({ lines }: { lines: string[] }) {
  return (
    <ul className="mt-1.5 space-y-1 text-sm leading-relaxed text-secondary-foreground">
      {lines.map((line, i) => (
        <li key={i}>{line}</li>
      ))}
    </ul>
  );
}

// ---------------------------------------------------------------------------
// Main War Room Component
// ---------------------------------------------------------------------------

function InteractiveDebugDashboardImpl() {
  const [scenarios] = useState<DebugScenario[]>(makeScenarios);
  const [activeIdx, setActiveIdx] = useState(0);
  const [isPlaying, setIsPlaying] = useState(false);
  const [debugPhase, setDebugPhase] = useState<"idle" | "scanning" | "analyzed">("idle");
  const phaseTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const scenario = scenarios[activeIdx];

  const cleanup = useCallback(() => {
    if (phaseTimerRef.current) {
      clearTimeout(phaseTimerRef.current);
      phaseTimerRef.current = null;
    }
  }, []);

  useEffect(() => {
    return cleanup;
  }, [cleanup]);

  // Handle step navigation
  const goToScenario = useCallback(
    (idx: number) => {
      cleanup();
      setActiveIdx(idx);
      setDebugPhase("idle");
      setIsPlaying(false);
    },
    [cleanup],
  );

  const goNext = useCallback(() => {
    if (activeIdx < scenarios.length - 1) {
      goToScenario(activeIdx + 1);
    }
  }, [activeIdx, scenarios.length, goToScenario]);

  const goPrev = useCallback(() => {
    if (activeIdx > 0) {
      goToScenario(activeIdx - 1);
    }
  }, [activeIdx, goToScenario]);

  // Run the diagnostic animation
  const handleDiagnose = useCallback(() => {
    if (isPlaying) return;
    cleanup();
    setIsPlaying(true);
    setDebugPhase("scanning");

    phaseTimerRef.current = setTimeout(() => {
      setDebugPhase("analyzed");
      setIsPlaying(false);
    }, 1800);
  }, [isPlaying, cleanup]);

  const handleReset = useCallback(() => {
    cleanup();
    setDebugPhase("idle");
    setIsPlaying(false);
  }, [cleanup]);

  const isAnalyzed = debugPhase === "analyzed";
  const isScanning = debugPhase === "scanning";

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="border-b border-border px-4 py-3">
        <div className="flex flex-wrap items-baseline justify-between gap-x-4">
          <h3 className="font-mono text-sm font-bold text-foreground">Agent Debug War Room</h3>
          <p className="text-sm text-muted-foreground">
            Scenario {activeIdx + 1}/{scenarios.length}
          </p>
        </div>
        <p className="mt-0.5 text-sm text-muted-foreground">
          Pick a scenario, read what the agent sees, then press Diagnose.
        </p>
      </div>

      <div className="grid grid-cols-2 gap-px border-b border-border bg-border sm:grid-cols-3">
        {scenarios.map((s, i) => (
          <button
            key={s.id}
            type="button"
            aria-pressed={i === activeIdx}
            onClick={() => goToScenario(i)}
            className={cn(
              "min-h-11 px-4 py-2 text-left text-sm font-semibold leading-snug transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              i === activeIdx ? "bg-muted text-primary" : "bg-card text-foreground hover:bg-muted",
            )}
          >
            {s.title}
          </button>
        ))}
      </div>

      {/* Agent State */}
      <dl className="grid grid-cols-2 gap-px border-b border-border bg-border sm:grid-cols-4">
        <Reading
          label="Context window"
          value={`${scenario.contextFill}%`}
          percent={scenario.contextFill}
          tone={contextTone(scenario.contextFill)}
        />
        <Reading
          label="Input tokens"
          value={formatTokens(scenario.tokenUsage.input)}
          percent={(scenario.tokenUsage.input / TOKEN_LIMIT) * 100}
        />
        <Reading
          label="Output tokens"
          value={formatTokens(scenario.tokenUsage.output)}
          percent={(scenario.tokenUsage.output / TOKEN_LIMIT) * 100}
        />
        <Reading label="Turns" value={String(scenario.conversationTurns)} />
      </dl>

      <div className="border-b border-border bg-background px-4 py-4">
        <PanelTitle>Session Log</PanelTitle>
        <ol className="mt-1.5 space-y-1 font-mono text-[0.8125rem] leading-relaxed">
          {scenario.sessionLog.map((entry) => (
            <li key={entry.time} className="grid grid-cols-[4.5rem_minmax(0,1fr)] gap-x-2">
              <span className="text-muted-foreground">{entry.time}</span>
              <span className={LOG_TONE[entry.level]}>{entry.message}</span>
            </li>
          ))}
        </ol>
      </div>

      {/* Model vs Reality */}
      <div className="grid gap-px border-b border-border bg-border sm:grid-cols-2">
        <div className="bg-card px-4 py-4">
          <PanelTitle>Agent Believes</PanelTitle>
          <LineList lines={scenario.agentView} />
        </div>
        <div className="bg-card px-4 py-4">
          <PanelTitle>Reality</PanelTitle>
          {isAnalyzed ? (
            <LineList lines={scenario.reality} />
          ) : (
            <p className="mt-1.5 text-sm leading-relaxed text-muted-foreground">
              Press Diagnose to compare.
            </p>
          )}
        </div>
      </div>

      {/* Controls. The diagnosis opens below them, so the button that opened it
          stays where it was. */}
      <div className="flex items-center justify-between gap-3 px-4 py-3">
        <button type="button" onClick={goPrev} disabled={activeIdx === 0} className={quietButton}>
          <ChevronLeft className="size-4" aria-hidden="true" />
          Prev
        </button>

        {isAnalyzed ? (
          <button type="button" onClick={handleReset} className={cn(quietButton, "px-5")}>
            <RefreshCw className="size-4" aria-hidden="true" />
            Reset
          </button>
        ) : (
          <button
            type="button"
            onClick={handleDiagnose}
            disabled={isScanning}
            className="flex min-h-11 items-center gap-2 rounded-md bg-primary px-5 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 disabled:cursor-not-allowed disabled:bg-muted disabled:text-muted-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-card"
          >
            {isScanning && (
              <RefreshCw
                className="size-4 animate-spin motion-reduce:animate-none"
                aria-hidden="true"
              />
            )}
            {isScanning ? "Scanning..." : "Diagnose"}
          </button>
        )}

        <button
          type="button"
          onClick={goNext}
          disabled={activeIdx === scenarios.length - 1}
          className={quietButton}
        >
          Next
          <ChevronRight className="size-4" aria-hidden="true" />
        </button>
      </div>

      {isAnalyzed && (
        <div className="divide-y divide-border border-t border-border">
          <div className="px-4 py-4">
            <h4 className="flex items-center gap-2 text-sm font-semibold text-green">
              <CheckCircle2 className="size-4" aria-hidden="true" />
              Root Cause Identified
            </h4>
            <p className="mt-1 text-[0.9375rem] leading-relaxed text-foreground">
              {scenario.stackFrames.find((f) => f.isError)?.description ?? "Unknown error"}.{" "}
              <span className="text-muted-foreground">
                Best fix: {scenario.fixes[0]?.label ?? "Manual investigation needed"} (
                {scenario.fixes[0]?.confidence ?? 0}% confidence)
              </span>
            </p>
          </div>

          <div className="px-4 py-4">
            <PanelTitle>Error Trace</PanelTitle>
            <ol className="mt-1.5 space-y-2 text-sm">
              {scenario.stackFrames.map((frame) => (
                <li key={frame.layer} className="grid gap-x-4 sm:grid-cols-[17rem_minmax(0,1fr)]">
                  <span className="flex flex-wrap items-baseline gap-x-2">
                    <span className="text-foreground">{frame.layer}</span>
                    <span className="font-mono text-xs text-muted-foreground">{frame.file}</span>
                  </span>
                  <span className={frame.isError ? "text-destructive" : "text-muted-foreground"}>
                    {frame.description}
                  </span>
                </li>
              ))}
            </ol>
          </div>

          <div className="px-4 py-4">
            <PanelTitle>Ranked Fixes</PanelTitle>
            <ol className="mt-1.5 space-y-3 text-sm">
              {scenario.fixes.map((fix) => (
                <li key={fix.rank} className="grid grid-cols-[1.25rem_minmax(0,1fr)]">
                  <span className="font-mono text-primary">{fix.rank}</span>
                  <span>
                    <span className="flex items-baseline justify-between gap-3">
                      <span className="text-foreground">{fix.label}</span>
                      <span className="font-mono text-muted-foreground">{fix.confidence}%</span>
                    </span>
                    <code className="mt-0.5 block font-mono text-[0.8125rem] leading-relaxed text-muted-foreground [overflow-wrap:anywhere]">
                      {fix.command}
                    </code>
                  </span>
                </li>
              ))}
            </ol>
          </div>
        </div>
      )}
    </div>
  );
}

const quietButton =
  "flex min-h-11 items-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors enabled:hover:bg-muted disabled:cursor-not-allowed disabled:text-muted-foreground disabled:opacity-60 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";
