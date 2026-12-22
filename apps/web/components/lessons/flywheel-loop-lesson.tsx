"use client";

import { Pause, Play, RefreshCw, Terminal, TrendingUp, Zap } from "lucide-react";
import { type ReactNode, useEffect, useState } from "react";
import { cn } from "@/lib/utils";
import {
  BulletList,
  CodeBlock,
  CommandList,
  Divider,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function FlywheelLoopLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Understand how all the tools work together.</GoalBanner>

      {/* The ACFS Flywheel */}
      <Section title="The ACFS Flywheel" icon={<RefreshCw className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          Together, the tools form a <Highlight>compounding loop</Highlight>:
        </Paragraph>

        <ToolLoop />

        <Paragraph>Each cycle makes the next one better.</Paragraph>
      </Section>

      <Divider />

      {/* The Twenty Tools */}
      <Section
        title="The Twenty Tools (And When To Use Them)"
        icon={<Zap className="h-5 w-5" />}
        delay={0.15}
      >
        <ol className="divide-y divide-border border-y border-border">
          {TOOLS.map((tool, i) => (
            <ToolRow key={tool.name} number={i + 1} {...tool} />
          ))}
        </ol>
      </Section>

      <Divider />

      {/* A Complete Workflow */}
      <Section
        title="A Complete Workflow"
        icon={<Terminal className="h-5 w-5" />}
        delay={0.2}
      >
        <Paragraph>Here&apos;s how a real session might look:</Paragraph>

        <CodeBlock
          code={`# 1. Plan your work
bv --robot-triage                # Check tasks
br ready                        # See what's ready to work on

# 2. Start your agents
ntm spawn myproject --cc=2 --cod=1

# 3. Set context
cm context "Implementing user authentication" --json

# 4. Send initial prompt
ntm send myproject "Let's implement user authentication.
Here's the context: [paste cm output]"

# 5. Monitor and guide
ntm attach myproject            # Watch progress

# 6. Scan before committing
ubs .                           # Check for bugs

# 7. Update memory
cm reflect                      # Distill learnings

# 8. Close the task
br close <task-id>`}
          showLineNumbers
        />
      </Section>

      <Divider />

      {/* The Flywheel Effect */}
      <Section
        title="The Flywheel Effect"
        icon={<TrendingUp className="h-5 w-5" />}
        delay={0.25}
      >
        <Paragraph>With each cycle:</Paragraph>

        <BulletList
          items={[
            ["CASS", "remembers what worked"],
            ["CM", "distills reusable patterns"],
            ["UBS", "catches more issues"],
            ["DCG", "blocks before damage happens"],
            ["Agent Mail", "improves coordination"],
            ["NTM", "sessions become more effective"],
          ].map(([tool, effect]) => (
            <span key={tool}>
              <Highlight>{tool}</Highlight> {effect}
            </span>
          ))}
        />

        <InteractiveFlywheelCycle />

        <TipBox variant="info">
          This is why it&apos;s called a <strong>flywheel</strong>: it gets better the more you use
          it.
        </TipBox>
      </Section>

      <Divider />

      {/* Your First Real Task */}
      <Section title="Your First Real Task" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <Paragraph>You&apos;re ready. Here&apos;s how to start your first project:</Paragraph>

        <CodeBlock
          code={`# 1. Create a project directory
mkcd /data/projects/my-first-project

# 2. Initialize git
git init

# 3. Initialize beads for task tracking
br init
# br never commits, pushes, or uses worktrees: commit .beads/ with your code

# 4. Spawn your agents
ntm spawn my-first-project --cc=2 --cod=1 --agy=1

# 5. Start building!
ntm send my-first-project "Let's build something awesome.
What kind of project should we create?"`}
          showLineNumbers
        />
      </Section>

      <Divider />

      {/* Getting Help */}
      <Section title="Getting Help" icon={<Zap className="h-5 w-5" />} delay={0.35}>
        <CommandList
          commands={[
            { command: "acfs doctor", description: "Check everything is working" },
            { command: "ntm --help", description: "NTM help" },
            { command: "onboard", description: "Re-run this tutorial anytime" },
          ]}
        />
      </Section>
    </div>
  );
}

// =============================================================================
// TOOL ROWS - each tool, what to use it for, and an example
// =============================================================================
interface ToolRowProps {
  name: string;
  subtitle: string;
  command: string;
  useCases: string[];
  example?: string;
}

const TOOLS: ToolRowProps[] = [
  {
    name: "NTM",
    subtitle: "Your Cockpit",
    command: "ntm",
    useCases: [
      "Spawn agent sessions",
      "Send prompts to multiple agents",
      "Orchestrate parallel work",
    ],
  },
  {
    name: "MCP Agent Mail",
    subtitle: "Coordination",
    command: "am",
    useCases: [
      "Multiple agents need to share context",
      'You want agents to "talk" to each other',
      "Coordinating complex multi-agent workflows",
    ],
  },
  {
    name: "UBS",
    subtitle: "Quality Guardrails",
    command: "ubs",
    useCases: [
      "Scan code for bugs before committing",
      "Run comprehensive static analysis",
      "Catch issues early",
    ],
    example: "ubs .  # Scan current directory",
  },
  {
    name: "CASS",
    subtitle: "Session Search",
    command: "cass",
    useCases: [
      "Search across all agent session history",
      "Find previous solutions",
      "Review what agents have done",
    ],
    example: 'cass search "authentication error" --robot --limit 5',
  },
  {
    name: "CASS Memory (CM)",
    subtitle: "Procedural Memory",
    command: "cm",
    useCases: [
      "Build persistent agent memory",
      "Distill learnings from sessions",
      "Give agents context from past work",
    ],
    example: `cm context "Building an API"  # Get relevant memories
cm reflect                     # Update procedural memory`,
  },
  {
    name: "Beads Viewer",
    subtitle: "Task Management",
    command: "bv",
    useCases: [
      "Track tasks and issues",
      "Kanban view of work",
      "Keep agents focused on goals",
    ],
    example: "bv --robot-triage  # Deterministic triage output",
  },
  {
    name: "CAAM",
    subtitle: "Account Switching",
    command: "caam",
    useCases: [
      "You hit rate limits",
      "You want to switch between accounts",
      "Testing with different credentials",
    ],
    example: `caam status         # See current accounts
caam activate claude backup-account`,
  },
  {
    name: "SLB",
    subtitle: "Safety Guardrails",
    command: "slb",
    useCases: [
      "Dangerous commands (when you want them reviewed)",
      "Two-person rule for destructive operations",
      "Optional safety layer",
    ],
  },
  {
    name: "RU",
    subtitle: "Multi-Repo Sync",
    command: "ru",
    useCases: [
      "Sync dozens of repos with one command",
      "Group dirty worktrees into conventional commits",
      "Parallel workflow management",
    ],
    example: `ru sync -j4                  # Parallel sync
ru commit-sweep              # Preview the commit plan (dry-run)`,
  },
  {
    name: "DCG",
    subtitle: "Pre-Execution Guard",
    command: "dcg",
    useCases: [
      "Blocks dangerous commands before execution",
      "Protects git, filesystem, and databases",
      "Automatic, with no manual calls needed",
    ],
    example: `dcg test "rm -rf /" --explain  # Test if blocked
dcg doctor                     # Check status`,
  },
];

function ToolRow({
  number,
  name,
  subtitle,
  command,
  useCases,
  example,
}: ToolRowProps & { number: number }) {
  return (
    <li className="grid grid-cols-[2rem_minmax(0,1fr)] py-5">
      <span aria-hidden="true" className="font-mono text-sm leading-6 text-primary">
        {number}
      </span>
      <div className="grid gap-x-6 gap-y-3 sm:grid-cols-[11rem_minmax(0,1fr)]">
        <div>
          <h3 className="font-semibold leading-6 text-foreground">{name}</h3>
          <p className="text-sm text-muted-foreground">{subtitle}</p>
          <code className="font-mono text-sm text-foreground">{command}</code>
        </div>
        <div className="min-w-0">
          <ul className="text-muted-foreground" aria-label={`Use ${name} to`}>
            {useCases.map((useCase) => (
              <li key={useCase}>{useCase}</li>
            ))}
          </ul>
          {example && (
            <pre
              className="mt-3 overflow-x-auto rounded-md border border-border bg-card px-3 py-2 font-mono text-xs leading-relaxed text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
              tabIndex={0}
              role="region"
              aria-label={`${name} example (scrollable)`}
            >
              {example}
            </pre>
          )}
        </div>
      </div>
    </li>
  );
}

// =============================================================================
// LOOP RING - stages on a circle, clockwise, each one a button
// =============================================================================
const RING_RADIUS = 38; // percent of the square

function LoopRing({
  label,
  nodes,
  activeIdx,
  onSelect,
  progress = 0,
  children,
}: {
  label: string;
  nodes: { label: string; sublabel?: string }[];
  activeIdx: number;
  onSelect: (index: number) => void;
  /** Stages completed this time round, drawn as an arc from the top. */
  progress?: number;
  /** Written in the middle of the ring. */
  children: ReactNode;
}) {
  const step = 360 / nodes.length;
  return (
    <div className="relative mx-auto aspect-square w-full max-w-[20rem]">
      <svg viewBox="0 0 100 100" className="absolute inset-0 size-full" aria-hidden="true">
        <g fill="none" strokeWidth="1.5" transform="rotate(-90 50 50)">
          <circle
            cx="50"
            cy="50"
            r={RING_RADIUS}
            className="stroke-muted-foreground/50"
            vectorEffect="non-scaling-stroke"
          />
          {progress > 0 && (
            <circle
              cx="50"
              cy="50"
              r={RING_RADIUS}
              className="stroke-primary"
              pathLength={nodes.length}
              strokeDasharray={`${progress} ${nodes.length}`}
              strokeWidth="0.7"
            />
          )}
        </g>
        {nodes.map((node, i) => (
          <path
            key={node.label}
            d={`M49 ${50 - RING_RADIUS - 2} L51 ${50 - RING_RADIUS} L49 ${50 - RING_RADIUS + 2}`}
            transform={`rotate(${(i + 0.5) * step} 50 50)`}
            fill="none"
            strokeWidth="0.7"
            className={i < progress ? "stroke-primary" : "stroke-muted-foreground"}
          />
        ))}
      </svg>

      <div className="absolute inset-0 grid place-content-center text-center">{children}</div>

      <ol aria-label={label}>
        {nodes.map((node, i) => {
          const angle = (i * step * Math.PI) / 180;
          const active = i === activeIdx;
          return (
            <li
              key={node.label}
              className="absolute -translate-x-1/2 -translate-y-1/2"
              style={{
                left: `${(50 + RING_RADIUS * Math.sin(angle)).toFixed(2)}%`,
                top: `${(50 - RING_RADIUS * Math.cos(angle)).toFixed(2)}%`,
              }}
            >
              <button
                type="button"
                aria-pressed={active}
                onClick={() => onSelect(i)}
                className={cn(
                  "min-h-11 whitespace-nowrap rounded-md border bg-card px-1.5 py-1 text-center text-sm font-semibold leading-tight transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
                  active
                    ? "border-primary text-primary"
                    : "border-transparent text-foreground hover:bg-muted",
                )}
              >
                {node.label}
                {node.sublabel && (
                  <span className="block text-xs font-normal text-muted-foreground">
                    {node.sublabel}
                  </span>
                )}
              </button>
            </li>
          );
        })}
      </ol>
    </div>
  );
}

// =============================================================================
// TOOL LOOP - which tools carry each part of the loop
// =============================================================================
const LOOP_NODES = [
  {
    label: "Plan",
    sublabel: "Beads",
    command: "bv / br",
    cases: ["Track tasks", "Find ready work", "Manage dependencies"],
  },
  {
    label: "Coordinate",
    sublabel: "Agent Mail",
    command: "am",
    cases: ["Agent messaging", "File reservations", "Thread tracking"],
  },
  {
    label: "Execute",
    sublabel: "NTM + Agents",
    command: "ntm",
    cases: ["Spawn agents", "Send prompts", "Monitor progress"],
  },
  {
    label: "Scan",
    sublabel: "UBS",
    command: "ubs",
    cases: ["Bug detection", "Code quality", "Pre-commit checks"],
  },
  {
    label: "Remember",
    sublabel: "CASS Memory",
    command: "cm / cass",
    cases: ["Session search", "Procedural memory", "Pattern reuse"],
  },
  {
    label: "Guard",
    sublabel: "DCG + SLB",
    command: "dcg / slb",
    cases: ["Block dangerous commands", "Two-person rule", "Account switching"],
  },
];

function ToolLoop() {
  const [activeIdx, setActiveIdx] = useState(0);
  const node = LOOP_NODES[activeIdx];

  return (
    <div className="grid overflow-hidden rounded-lg border border-border bg-card md:grid-cols-[22rem_minmax(0,1fr)]">
      <div className="p-4">
        <LoopRing
          label="Agent Flywheel tools"
          nodes={LOOP_NODES}
          activeIdx={activeIdx}
          onSelect={setActiveIdx}
        >
          <span className="font-mono text-sm font-bold text-foreground">ACFS</span>
          <span className="text-xs text-muted-foreground">Flywheel</span>
        </LoopRing>
      </div>

      <div
        aria-live="polite"
        className="border-t border-border p-4 md:flex md:flex-col md:justify-center md:border-l md:border-t-0 md:p-6"
      >
        <h3 className="font-mono text-lg font-bold text-foreground">{node.label}</h3>
        <p className="text-muted-foreground">
          {node.sublabel}, <code className="font-mono text-sm text-foreground">{node.command}</code>
        </p>
        <ul className="mt-4 divide-y divide-border border-y border-border">
          {node.cases.map((c) => (
            <li key={c} className="py-2 text-foreground">
              {c}
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}

// =============================================================================
// INTERACTIVE FLYWHEEL CYCLE - five trips round the loop, each one faster
// =============================================================================
interface FlywheelStage {
  label: string;
  shortLabel: string;
  tools: string[];
  agent: string;
  description: string;
  commands: string[];
}

const FLYWHEEL_STAGES: FlywheelStage[] = [
  {
    label: "Identify Task",
    shortLabel: "Identify",
    tools: ["Beads Viewer (bv)", "br ready"],
    agent: "Brenner",
    description:
      "Scan the backlog, triage issues by priority, and pick the highest-impact task. Beads keeps everything ranked and visible.",
    commands: ["bv --robot-triage", "br ready"],
  },
  {
    label: "Plan Approach",
    shortLabel: "Plan",
    tools: ["CM context", "CLAUDE.md"],
    agent: "Context Master",
    description:
      "Pull the procedural-memory rules that apply to this task, outline the approach, and decide which agents to spawn for parallel work.",
    commands: ['cm context "$TASK_TITLE" --json', "cat CLAUDE.md"],
  },
  {
    label: "Implement",
    shortLabel: "Code",
    tools: ["NTM spawn", "Agent Mail (am)"],
    agent: "NTM Swarm",
    description:
      "Spawn parallel coding agents with NTM. Each agent works on a slice of the task, coordinating via Agent Mail.",
    commands: [
      "ntm spawn myproject --cc=3",
      'am mail send --project myproject --from cc-1 --to cc-2 --subject "merge ready" --body "auth slice done"',
    ],
  },
  {
    label: "Test & Verify",
    shortLabel: "Test",
    tools: ["UBS scan", "CAUT usage"],
    agent: "UBS Scanner",
    description:
      "Run automated bug scanning on the changed files, verify the changes pass all quality gates, and check how much agent quota the run consumed.",
    commands: ["ubs --diff --format=json", "caut usage"],
  },
  {
    label: "Code Review",
    shortLabel: "Review",
    tools: ["DCG test", "RU review"],
    agent: "DCG Guardian",
    description:
      "DCG blocks dangerous commands before they run. RU orchestrates AI-assisted review of open issues and pull requests across your repos.",
    commands: ['dcg test "git push --force origin main"', "ru review --dry-run"],
  },
  {
    label: "Deploy & Ship",
    shortLabel: "Deploy",
    tools: ["RU sync", "git push"],
    agent: "RU Deployer",
    description:
      "RU handles multi-repo sync and groups leftover changes into conventional commits, then you push across all projects.",
    commands: ["ru sync", "git push origin main"],
  },
  {
    label: "Monitor & Observe",
    shortLabel: "Monitor",
    tools: ["DSR status", "acfs status"],
    agent: "DSR Reporter",
    description:
      "Track release health and the last run summary, check that every installed tool is current, and surface regressions immediately.",
    commands: ["dsr status", "acfs status --check-updates"],
  },
  {
    label: "Learn & Improve",
    shortLabel: "Learn",
    tools: ["CASS index", "CM reflect"],
    agent: "CASS Indexer",
    description:
      "CASS indexes session history for future retrieval. CM reflects on recent sessions to extract reusable rules into procedural memory for the next cycle.",
    commands: ["cass index", "cm reflect --days 7"],
  },
];

const STAGE_COUNT = FLYWHEEL_STAGES.length;

/** Cycle velocity data: shows improvement over time. `playMs` is one trip round the ring. */
const CYCLE_METRICS = [
  {
    duration: "4 hrs",
    minutes: 240,
    tasks: 1,
    bugs: 3,
    label: "Cold start",
    speed: "Cold start",
    playMs: 10000,
  },
  {
    duration: "2 hrs",
    minutes: 120,
    tasks: 2,
    bugs: 1,
    label: "Warming up",
    speed: "Building momentum",
    playMs: 8000,
  },
  {
    duration: "45 min",
    minutes: 45,
    tasks: 3,
    bugs: 0,
    label: "In the zone",
    speed: "Accelerating",
    playMs: 6000,
  },
  {
    duration: "20 min",
    minutes: 20,
    tasks: 5,
    bugs: 0,
    label: "Peak velocity",
    speed: "High velocity",
    playMs: 4000,
  },
  {
    duration: "12 min",
    minutes: 12,
    tasks: 8,
    bugs: 0,
    label: "Compound mode",
    speed: "Peak flywheel",
    playMs: 2000,
  },
];

const LAST_STEP = CYCLE_METRICS.length * STAGE_COUNT - 1;

const FLYWHEEL_TABS = ["Details", "Terminal", "Velocity", "Agents"] as const;

const quietButton =
  "flex min-h-11 items-center gap-2 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function InteractiveFlywheelCycle() {
  // Stages passed since the start, over all five cycles.
  const [step, setStep] = useState(0);
  const [isPlaying, setIsPlaying] = useState(false);
  const [activeTab, setActiveTab] = useState<(typeof FLYWHEEL_TABS)[number]>("Details");

  const cycleIdx = Math.floor(step / STAGE_COUNT);
  const stageIdx = step % STAGE_COUNT;
  const metric = CYCLE_METRICS[cycleIdx];
  const stage = FLYWHEEL_STAGES[stageIdx];
  const running = isPlaying && step < LAST_STEP;

  useEffect(() => {
    if (!running) return;
    const timer = setTimeout(() => setStep((s) => s + 1), metric.playMs / STAGE_COUNT);
    return () => clearTimeout(timer);
  }, [running, step, metric.playMs]);

  const togglePlay = () => {
    if (step === LAST_STEP) setStep(0);
    setIsPlaying(!running);
  };

  const selectStage = (index: number) => {
    setIsPlaying(false);
    setStep(cycleIdx * STAGE_COUNT + index);
  };

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3 border-b border-border px-4 py-3">
        <div>
          <h3 className="font-mono text-sm font-bold text-foreground">The Flywheel in Action</h3>
          <p className="text-sm text-muted-foreground">
            {STAGE_COUNT} stages, {CYCLE_METRICS.length} cycles
          </p>
        </div>
        <div className="flex gap-2">
          <button
            type="button"
            onClick={() => {
              setIsPlaying(false);
              setStep(0);
            }}
            className={quietButton}
          >
            <RefreshCw className="size-3.5" aria-hidden="true" /> Reset
          </button>
          <button type="button" onClick={togglePlay} className={cn(quietButton, "min-w-24 justify-center")}>
            {running ? (
              <>
                <Pause className="size-3.5" aria-hidden="true" /> Pause
              </>
            ) : (
              <>
                <Play className="size-3.5" aria-hidden="true" /> Play
              </>
            )}
          </button>
        </div>
      </div>

      <div className="grid md:min-h-[25.25rem] md:grid-cols-[22rem_minmax(0,1fr)]">
        <div className="p-4 md:self-center">
          <LoopRing
            label="Flywheel iteration stages"
            nodes={FLYWHEEL_STAGES.map((s) => ({ label: s.shortLabel }))}
            activeIdx={stageIdx}
            onSelect={selectStage}
            progress={stageIdx}
          >
            <span className="font-mono text-base font-bold text-foreground">
              Cycle {cycleIdx + 1}
            </span>
            <span className="text-xs text-muted-foreground">{metric.speed}</span>
            <span className="text-xs text-muted-foreground">{metric.duration}</span>
          </LoopRing>
        </div>

        <div className="min-w-0 border-t border-border md:border-l md:border-t-0">
          <div className="grid grid-cols-4 gap-px border-b border-border bg-border">
            {FLYWHEEL_TABS.map((tab) => (
              <button
                key={tab}
                type="button"
                aria-pressed={activeTab === tab}
                onClick={() => setActiveTab(tab)}
                className={cn(
                  "min-h-11 px-2 text-left text-sm font-semibold transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-4 md:px-2 lg:px-4",
                  activeTab === tab
                    ? "bg-muted text-primary"
                    : "bg-card text-foreground hover:bg-muted",
                )}
              >
                {tab}
              </button>
            ))}
          </div>

          {activeTab === "Details" && (
            <div className="min-h-60 px-4 py-4">
              <p className="text-sm text-muted-foreground">
                Stage {stageIdx + 1} of {STAGE_COUNT}
              </p>
              <h4 className="font-mono text-lg font-bold text-foreground">{stage.label}</h4>
              <p className="mt-2 text-muted-foreground">{stage.description}</p>
              <p className="mt-3 font-mono text-sm text-foreground">{stage.tools.join(", ")}</p>
            </div>
          )}

          {activeTab === "Terminal" && (
            <div className="min-h-60 px-4 py-4">
              <h4 className="font-mono text-lg font-bold text-foreground">{stage.label}</h4>
              <div className="mt-3 space-y-2 rounded-md border border-border bg-background px-3 py-2.5 font-mono text-xs leading-relaxed text-foreground [overflow-wrap:anywhere]">
                {stage.commands.map((command) => (
                  <p key={command}>
                    <span className="select-none text-green">$</span> {command}
                  </p>
                ))}
              </div>
            </div>
          )}

          {activeTab === "Velocity" && <VelocityTable cycleIdx={cycleIdx} />}

          {activeTab === "Agents" && (
            <div className="divide-y divide-border">
              <h4 className="sr-only">Agent Assignment</h4>
              {FLYWHEEL_STAGES.map((s, i) => (
                <button
                  key={s.label}
                  type="button"
                  aria-pressed={i === stageIdx}
                  onClick={() => selectStage(i)}
                  className={cn(
                    "flex min-h-11 w-full items-center justify-between gap-4 px-4 text-left text-sm transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                    i === stageIdx ? "text-primary" : "text-foreground",
                  )}
                >
                  <span className="font-semibold">{s.shortLabel}</span>
                  <span className={cn(i !== stageIdx && "text-muted-foreground")}>{s.agent}</span>
                </button>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  );
}

function VelocityTable({ cycleIdx }: { cycleIdx: number }) {
  const speedup = Math.round(CYCLE_METRICS[0].minutes / CYCLE_METRICS[cycleIdx].minutes);
  return (
    <div className="px-4 py-4">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4">
        <h4 className="font-semibold text-foreground">Velocity Over Cycles</h4>
        <p className="text-sm text-muted-foreground">Time per iteration</p>
      </div>
      <ol className="mt-2 divide-y divide-border">
        {CYCLE_METRICS.map((m, i) => {
          const reached = i <= cycleIdx;
          return (
            <li
              key={m.label}
              aria-current={i === cycleIdx ? "step" : undefined}
              className="py-1.5 text-sm text-muted-foreground"
            >
              <p className="flex items-baseline justify-between gap-3">
                <span
                  className={cn(
                    "font-semibold",
                    i === cycleIdx ? "text-primary" : reached && "text-foreground",
                  )}
                >
                  {i + 1}. {m.label}
                </span>
                <span className="text-xs tabular-nums">
                  {m.tasks} task{m.tasks !== 1 ? "s" : ""}, {m.bugs} bug{m.bugs !== 1 ? "s" : ""}
                </span>
              </p>
              <p className="flex items-center gap-3">
                <span className="h-1 flex-1">
                  <span
                    className={cn(
                      "block h-1 rounded-full",
                      i === cycleIdx ? "bg-primary" : reached ? "bg-muted-foreground" : "bg-input",
                    )}
                    style={{ width: `${(m.minutes / CYCLE_METRICS[0].minutes) * 100}%` }}
                  />
                </span>
                <span
                  className={cn("w-14 text-right font-mono text-xs", reached && "text-foreground")}
                >
                  {m.duration}
                </span>
              </p>
            </li>
          );
        })}
      </ol>
      <p className="mt-2 flex items-baseline justify-between gap-3 text-sm text-muted-foreground">
        Each cycle compounds improvements
        <span className={cn("font-semibold", cycleIdx > 0 && "text-green")}>
          {cycleIdx > 0 ? `${speedup}x faster` : "Baseline"}
        </span>
      </p>
    </div>
  );
}
