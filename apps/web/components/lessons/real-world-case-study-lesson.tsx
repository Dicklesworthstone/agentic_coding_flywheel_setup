"use client";

import {
  BookOpen,
  Brain,
  Check,
  ChevronDown,
  Circle,
  ExternalLink,
  FileText,
  GitBranch,
  Layers,
  LayoutDashboard,
  Mail,
  Pause,
  Play,
  SkipForward,
  TrendingUp,
  Users,
} from "lucide-react";
import { type ReactNode, useEffect, useRef, useState } from "react";
import { cn } from "@/lib/utils";
import {
  BulletList,
  CodeBlock,
  DiagramScroller,
  Divider,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
  StepList,
  TipBox,
} from "./lesson-components";

export function RealWorldCaseStudyLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Learn the full flywheel workflow through a real project: 693 beads, 282 commits on day one,
        85% complete in hours.
      </GoalBanner>

      {/* Introduction */}
      <Section
        title="The Challenge: Building a Memory System"
        icon={<Brain className="h-5 w-5" />}
        delay={0.1}
      >
        <Paragraph>
          On December 7, 2025, a new project was conceived: <Highlight>cass-memory</Highlight>, a
          procedural memory system for coding agents. The goal was to go from zero to a fully
          functional CLI tool in a single day using the flywheel workflow.
        </Paragraph>

        <Heading>Day 1 Results</Heading>
        <Stats
          stats={[
            ["693", "Total Beads"],
            ["282", "Day 1 Commits"],
            ["25+", "Agents Involved"],
            ["~5hrs", "To 85% Complete"],
          ]}
        />

        <InteractiveSwarmTimeline />

        <Paragraph>
          This lesson walks you through exactly how it was done, so you can replicate this workflow
          on your own projects.
        </Paragraph>
      </Section>

      <Divider />

      {/* Phase 1: Multi-Model Planning */}
      <Section
        title="Phase 1: Multi-Model Planning"
        icon={<FileText className="h-5 w-5" />}
        delay={0.15}
      >
        <Paragraph>
          Before any code, <Highlight>gather diverse perspectives</Highlight> on the problem.
        </Paragraph>

        <Heading>Collect Competing Proposals</Heading>
        <Paragraph>Ask multiple frontier models to propose implementation plans:</Paragraph>
        <Rows
          rows={[
            ["GPT 5.1 Pro", "Scientific validation approach"],
            ["Gemini 3 Ultra", "Search pointers & tombstones"],
            ["Grok 4.1", "Cross-agent enrichment"],
            ["Claude Opus 4.5", "ACE pipeline design"],
          ]}
        />

        <Paragraph>
          Each model received the same prompt with minimal guidance: just 2-3 messages to clarify
          the goal. The key instruction: &quot;Design a memory system that works for <em>all</em>{" "}
          coding agents, not just Claude.&quot;
        </Paragraph>

        <TipBox variant="tip">
          Save each conversation as markdown. The{" "}
          <InlineCode>chat_shared_conversation_to_file</InlineCode> tool makes this easy.
        </TipBox>
      </Section>

      <Divider />

      {/* Phase 2: Synthesis */}
      <Section title="Phase 2: Plan Synthesis" icon={<Layers className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          Next, one model synthesizes the best ideas from all the proposals into a single master
          plan.
        </Paragraph>

        <CodeBlock
          code={`# Put all proposal files in the project folder
competing_proposal_plans/
  2025-12-07-gemini-*.md
  2025-12-07-grok-*.md
  gpt_pro_version.md
  claude_version/

# Ask Opus 4.5 to create the hybrid plan
cc "Read all the files in competing_proposal_plans/.
Create a hybrid plan that takes the best parts of each.
Write it to PLAN_FOR_CASS_MEMORY_SYSTEM.md"`}
          showLineNumbers
        />

        <Heading>
          <span className="[overflow-wrap:anywhere]">PLAN_FOR_CASS_MEMORY_SYSTEM.md</span>
        </Heading>
        <BulletList
          items={[
            "5,600+ lines",
            "11 major sections",
            "Best ideas from 4 models",
            "Complete implementation roadmap",
          ]}
        />

        <Paragraph>
          It is a comprehensive blueprint covering architecture, data models, CLI commands, the
          reflection pipeline, storage, and implementation roadmap.
        </Paragraph>
      </Section>

      <Divider />

      {/* Anatomy of a Great Plan */}
      <Section title="Anatomy of a Great Plan" icon={<BookOpen className="h-5 w-5" />} delay={0.22}>
        <Paragraph>
          The rest of the project is built on the plan. Here is what makes{" "}
          <a
            href="https://github.com/Dicklesworthstone/cass_memory_system/blob/main/docs/planning/PLAN_FOR_CASS_MEMORY_SYSTEM.md"
            target="_blank"
            rel="noopener noreferrer"
            className="text-primary underline underline-offset-4"
          >
            the actual 5,600+ line plan
            <ExternalLink className="ml-1 inline size-3.5" aria-hidden="true" />
          </a>{" "}
          so effective.
        </Paragraph>

        <Heading>Document Structure: 11 Major Sections</Heading>
        <Rows
          numbered
          rows={[
            [
              "Executive Summary",
              "Problem statement, three-layer solution, key innovations table",
            ],
            ["Core Architecture", "Cognitive model, ACE pipeline, 7 design principles"],
            [
              "Data Models",
              "TypeScript schemas, confidence decay algorithm, validation rules",
            ],
            ["CLI Commands", "15+ commands with usage examples and JSON outputs"],
            ["Reflection Pipeline", "Generator, Reflector, Validator, Curator phases"],
            ["Integration", "Search wrapper, error handling, secret sanitization"],
            ["LLM Integration", "Provider abstraction, Zod schemas, prompt templates"],
            ["Storage & Persistence", "Directory structure, cascading config, embeddings"],
            ["Agent Integration", "AGENTS.md template, MCP server design"],
            ["Implementation Roadmap", "Phased delivery with ROI priorities"],
            ["Comparison Matrix", "Feature checklist against competing proposals"],
          ]}
        />

        <Heading>Patterns That Make Plans Effective</Heading>
        <Rows
          rows={[
            [
              "Theory-First Approach",
              "Each major feature includes: schema definition → algorithm → usage examples → implementation notes. Never jumps to code before explaining the why.",
            ],
            [
              "Progressive Elaboration",
              "Simple concepts expand into nested detail. 'Bullet maturity' starts as a concept, becomes a state machine, then includes transition rules and decay calculations.",
            ],
            [
              "Concrete Examples Throughout",
              "Not just 'validate inputs' but actual TypeScript interfaces, JSON outputs, bash command examples, and ASCII diagrams showing data flow.",
            ],
            [
              "Edge Cases Anticipated",
              "The plan addresses error handling for cass timeouts, toxic bullet blocking, stale rule detection, and secret sanitization before implementation begins.",
            ],
            [
              "Comparison Tables",
              "Key decisions contextualized against alternatives. Shows trade-offs between approaches from different model proposals.",
            ],
          ]}
        />

        <Heading>Distinctive Innovations in This Plan</Heading>
        <Rows
          rows={[
            [
              "Confidence Decay Half-Life",
              "Rules lose credibility over time. Harmful events weighted 4× helpful ones. Full algorithm with decay factors specified.",
            ],
            [
              "Anti-Pattern Inversion",
              "Harmful rules converted to 'DON'T do X' instead of deleted, preserving the learning while inverting the advice.",
            ],
            [
              "Evidence-Count Gate",
              "Pre-LLM heuristic filter that saves API calls. Rules need minimum evidence before promotion.",
            ],
            [
              "Cascading Config",
              "Global user playbooks + repo-level playbooks merged intelligently with conflict resolution.",
            ],
          ]}
        />

        <TipBox variant="tip">
          <strong>What Your Plans Should Include:</strong>
          <ul className="mt-2 list-disc space-y-1 pl-5 marker:text-muted-foreground">
            {[
              ["Executive summary", "Problem + solution in 1 page"],
              ["Data models", "TypeScript/Zod schemas for all entities"],
              ["CLI/API surface", "Every command with examples"],
              ["Architecture diagrams", "ASCII boxes showing data flow"],
              ["Error handling", "What can go wrong, how to recover"],
              ["Implementation roadmap", "Prioritized phases with dependencies"],
              ["Comparison tables", "Why this approach over alternatives"],
            ].map(([part, detail]) => (
              <li key={part}>
                <strong>{part}</strong>: {detail}
              </li>
            ))}
          </ul>
        </TipBox>

        <TipBox variant="info">
          The full plan is available at{" "}
          <a
            href="https://github.com/Dicklesworthstone/cass_memory_system/blob/main/docs/planning/PLAN_FOR_CASS_MEMORY_SYSTEM.md"
            target="_blank"
            rel="noopener noreferrer"
            className="text-primary underline underline-offset-4 [overflow-wrap:anywhere]"
          >
            github.com/Dicklesworthstone/cass_memory_system
          </a>
          . Study it as a template for your own project plans.
        </TipBox>
      </Section>

      <Divider />

      {/* Phase 3: Beads Transformation */}
      <Section
        title="Phase 3: From Plan to Beads"
        icon={<LayoutDashboard className="h-5 w-5" />}
        delay={0.25}
      >
        <Paragraph>
          A 5,600-line markdown file is great for humans, but agents need{" "}
          <Highlight>structured, trackable tasks</Highlight>. This is where beads comes in.
        </Paragraph>

        <CodeBlock
          code={`# Initialize beads in the project
br init

# Have an agent transform the plan into beads
cc "Read PLAN_FOR_CASS_MEMORY_SYSTEM.md carefully.

Transform each section, feature, and implementation detail
into individual beads using the br CLI.

Create epics for major phases, then break them into tasks.
Set up dependencies so blockers are clear.
Use priorities: P0 for foundation, P1-P2 for core features,
P3-P4 for polish and future work.

Create at least 300 beads covering the full implementation."`}
          showLineNumbers
        />

        <Heading>Beads Structure</Heading>
        <Stats
          stats={[
            ["14", "Epics"],
            ["350+", "Tasks"],
            ["13h", "Avg Lead Time"],
          ]}
        />
        <Paragraph>
          Tasks linked with dependencies so blockers are visible and agents know what to work on
          next.
        </Paragraph>

        <TipBox variant="info">
          This transformation took multiple passes to refine. The agents reviewed and improved the
          beads structure several times.
        </TipBox>
      </Section>

      <Divider />

      {/* Phase 4: Swarm Execution */}
      <Section title="Phase 4: Swarm Execution" icon={<Users className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          With 350+ beads ready, it&apos;s time to <Highlight>launch the swarm</Highlight>. Multiple
          agents work in parallel, each picking up tasks based on what&apos;s ready.
        </Paragraph>

        <Heading>The Agent Swarm</Heading>
        <Rows
          rows={[
            ["Claude Code", "5-6 agents (Opus 4.5)"],
            ["Codex CLI", "3 agents (5.1 Max)"],
            ["Antigravity CLI", "2 agents (review duty)"],
          ]}
        />

        <CodeBlock
          code={`# Launch the swarm with NTM
ntm spawn cass-memory --cc=6 --cod=3 --agy=2

# Each agent runs this workflow:
# 1. Check what's ready
bv --robot-triage

# 2. Claim a task
br update <id> --status in_progress

# 3. Implement
# (agent does the work)

# 4. Close when done
br close <id>

# 5. Repeat`}
          showLineNumbers
        />

        <Paragraph>
          The agents coordinate using <strong>bv</strong> (beads viewer) to see what&apos;s ready,
          avoiding conflicts and ensuring the most important blockers get cleared first.
        </Paragraph>
      </Section>

      <Divider />

      {/* Agent Coordination */}
      <Section
        title="Agent Coordination with Agent Mail"
        icon={<Mail className="h-5 w-5" />}
        delay={0.35}
      >
        <Paragraph>
          When agents need to share context or coordinate on overlapping work,{" "}
          <Highlight>Agent Mail</Highlight> provides the communication layer.
        </Paragraph>

        <BulletList
          items={[
            <span key="1">
              <strong>File reservations:</strong> Agents claim files before editing to avoid
              conflicts
            </span>,
            <span key="2">
              <strong>Status updates:</strong> Agents report progress so others know what&apos;s
              happening
            </span>,
            <span key="3">
              <strong>Handoffs:</strong> When one agent finishes a blocker, dependent agents get
              notified
            </span>,
            <span key="4">
              <strong>Review requests:</strong> Agents can ask each other to review their work
            </span>,
          ]}
        />

        <CodeBlock
          code={`# Example Agent Mail coordination

# Agent "BlueLake" reserves files before editing
mcp.file_reservation_paths(
  project_key="/data/projects/cass-memory",
  agent_name="BlueLake",
  paths=["src/playbook/*.ts"],
  ttl_seconds=3600,
  exclusive=true
)

# Agent "GreenCastle" messages about a blocker being cleared
mcp.send_message(
  project_key="/data/projects/cass-memory",
  sender_name="GreenCastle",
  to=["BlueLake", "RedFox"],
  subject="Types foundation complete",
  body_md="Zod schemas are done. You can now work on playbook and CLI."
)`}
          showLineNumbers
        />

        <TipBox variant="tip">
          The full Agent Mail archive from this project was{" "}
          <a
            href="https://dicklesworthstone.github.io/cass-memory-system-agent-mailbox-viewer/viewer/"
            target="_blank"
            rel="noopener noreferrer"
            className="text-primary underline underline-offset-4"
          >
            published as a static site
          </a>{" "}
          so you can see the actual agent-to-agent communication.
        </TipBox>
      </Section>

      <Divider />

      {/* The Commit Cadence */}
      <Section title="The Commit Cadence" icon={<GitBranch className="h-5 w-5" />} delay={0.4}>
        <Paragraph>
          With many agents working simultaneously, commits need careful orchestration. A dedicated{" "}
          <Highlight>commit agent</Highlight> runs continuously.
        </Paragraph>

        <CodeBlock
          code={`# The commit agent pattern (runs every 15-20 minutes)

# Step 1: Understand the project
cc "First read AGENTS.md, read the README, and explore
the project to understand what we're doing. Use /effort max."

# Step 2: Commit in logical groupings
cc "Based on your knowledge of the project, commit all
changed files now in a series of logically connected
groupings with super detailed commit messages for each
and then push.

Take your time to do it right. Don't edit the code at all.
Don't commit ephemeral files. Use /effort max."`}
          showLineNumbers
        />

        <Heading>Commit Statistics</Heading>
        <Stats
          stats={[
            ["282", "Day 1 Commits"],
            ["~12", "Per Hour"],
            ["Detailed", "Messages"],
          ]}
        />
        <Paragraph>
          The commit agent ran every 15-20 minutes, grouping changes logically and writing detailed
          commit messages.
        </Paragraph>

        <Paragraph>
          This pattern ensures atomic, well-documented commits even when 10+ agents are making
          changes simultaneously.
        </Paragraph>
      </Section>

      <Divider />

      {/* Results & Lessons */}
      <Section title="Results & Key Lessons" icon={<TrendingUp className="h-5 w-5" />} delay={0.45}>
        <Paragraph>
          After one day of flywheel-powered development, the cass-memory project achieved:
        </Paragraph>

        <Stats
          stats={[
            ["11K+", "Lines of Code"],
            ["282", "Day 1 Commits"],
            ["151", "Tests Passing"],
            ["85-90%", "Complete"],
          ]}
        />

        <Heading>Key Lessons</Heading>
        <StepList
          headingLevel={4}
          steps={[
            {
              title: "Planning is 80% of the work",
              description: "A detailed plan makes agent execution predictable and fast",
            },
            {
              title: "Multi-model synthesis beats single-model planning",
              description: "Each model brought unique insights that improved the final design",
            },
            {
              title: "Beads enable parallelism",
              description:
                "Structured tasks with dependencies let many agents work without conflicts",
            },
            {
              title: "Coordination tools are essential",
              description:
                "Agent Mail and file reservations prevent agents from stepping on each other",
            },
            {
              title: "Dedicated commit agent keeps history clean",
              description: "Separating commit responsibility from coding ensures atomic commits",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* Try It Yourself */}
      <Section title="Try It Yourself" icon={<Play className="h-5 w-5" />} delay={0.5}>
        <Paragraph>Here&apos;s the quickstart for running this workflow on your own project:</Paragraph>

        <CodeBlock
          code={`# 1. Gather proposals from multiple models
# (Claude Fable 5.2 leads; GPT-6 Pro, GPT-6.2 Astra and Gemini 4 Neon write competing plans)
# Save each as markdown in competing_proposal_plans/

# 2. Synthesize into a master plan
cc "Read all files in competing_proposal_plans/.
Create a hybrid plan taking the best of each.
Write to PLAN.md"

# 3. Transform plan into beads
br init
cc "Read PLAN.md. Transform into 100+ beads with
dependencies and priorities. Use br CLI."

# 4. Launch the swarm
ntm spawn myproject --cc=3 --cod=2 --agy=1

# 5. Monitor with bv
bv --robot-triage  # See what's ready

# 6. Watch the magic happen
ntm attach myproject

# 7. (Every 15-20 min) Run the commit agent
cc "Commit all changes in logical groupings with
detailed messages. Don't edit code. Push when done."`}
          showLineNumbers
        />

        <TipBox variant="info">
          Start smaller than the cass-memory example. Try this workflow with a project that would
          normally take you a day or two manually. Build your confidence before tackling larger
          projects.
        </TipBox>
      </Section>
    </div>
  );
}

// =============================================================================
// STATIC BLOCKS
// =============================================================================
function Heading({ children }: { children: ReactNode }) {
  return <h3 className="pt-3 font-mono text-lg font-bold text-foreground">{children}</h3>;
}

function Stats({ stats }: { stats: [value: string, label: string][] }) {
  return (
    <dl
      className={cn(
        "grid grid-cols-2 gap-x-6 gap-y-4 border-y border-border py-4",
        stats.length === 3 ? "sm:grid-cols-3" : "sm:grid-cols-4",
      )}
    >
      {stats.map(([value, label]) => (
        <div key={label} className="flex flex-col-reverse justify-end">
          <dt className="text-sm text-muted-foreground">{label}</dt>
          <dd className="font-mono text-2xl font-bold text-foreground">{value}</dd>
        </div>
      ))}
    </dl>
  );
}

function Rows({
  rows,
  numbered = false,
}: {
  rows: [title: string, detail: string][];
  numbered?: boolean;
}) {
  return (
    <dl className="divide-y divide-border border-y border-border">
      {rows.map(([title, detail], i) => (
        <div key={title} className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[15rem_minmax(0,1fr)]">
          <dt className="font-semibold text-foreground">
            {numbered && (
              <span className="mr-3 inline-block w-5 font-mono text-sm font-normal text-primary">
                {i + 1}
              </span>
            )}
            {title}
          </dt>
          <dd className={cn("text-muted-foreground", numbered && "pl-8 sm:pl-0")}>{detail}</dd>
        </div>
      ))}
    </dl>
  );
}

// =============================================================================
// INTERACTIVE SWARM TIMELINE - replay of the 5-hour session, minute by minute
// =============================================================================
const TOTAL_MIN = 300;

type Platform = "cc" | "codex" | "gemini";

const PLATFORMS: Record<Platform, { label: string; text: string; bar: string; tint: string }> = {
  cc: {
    label: "Claude Code (Opus 4.5)",
    text: "text-amber",
    bar: "bg-amber",
    tint: "bg-amber/35",
  },
  codex: {
    label: "Codex CLI (5.1 Max)",
    text: "text-green",
    bar: "bg-green",
    tint: "bg-green/35",
  },
  gemini: {
    label: "Antigravity CLI (Review)",
    text: "text-primary",
    bar: "bg-primary",
    tint: "bg-primary/35",
  },
};

type TaskKind = "Development" | "Conflict" | "Integration" | "Testing" | "Review" | "Deployment";
type Task = [startMin: number, endMin: number, label: string, kind: TaskKind];

interface SwarmAgent {
  name: string;
  platform: Platform;
  beads: number;
  lines: number;
  files: number;
  contributions: string[];
  tasks: Task[];
}

const AGENTS: SwarmAgent[] = [
  {
    name: "BlueLake",
    platform: "cc",
    beads: 72,
    lines: 2140,
    files: 12,
    contributions: [
      "Zod schemas for all data models",
      "Confidence decay algorithm",
      "Reflection pipeline (Generator, Reflector, Validator)",
      "Anti-pattern inversion logic",
      "Enrichment engine with cross-agent context",
    ],
    tasks: [
      [5, 75, "Zod schemas", "Development"],
      [75, 85, "Conflict fix", "Conflict"],
      [85, 200, "Reflection pipeline", "Development"],
      [200, 300, "Enrichment engine", "Integration"],
    ],
  },
  {
    name: "RedFox",
    platform: "cc",
    beads: 64,
    lines: 1890,
    files: 9,
    contributions: [
      "CLI entry point with Commander.js",
      "15 CLI commands with --json flag",
      "Output formatting (table, JSON, verbose)",
      "Interactive prompts for destructive ops",
    ],
    tasks: [
      [5, 75, "CLI scaffolding", "Development"],
      [80, 85, "Rebase", "Conflict"],
      [85, 220, "CLI commands", "Development"],
      [220, 300, "Output formatting", "Integration"],
    ],
  },
  {
    name: "GreenCastle",
    platform: "cc",
    beads: 58,
    lines: 1650,
    files: 8,
    contributions: [
      "SQLite storage adapter with migrations",
      "Cascading config (global + repo-level)",
      "Search index with prefix matching",
      "Tombstone management for deleted rules",
    ],
    tasks: [
      [5, 150, "Storage layer", "Development"],
      [155, 300, "Cascading config", "Development"],
    ],
  },
  {
    name: "GoldPeak",
    platform: "cc",
    beads: 45,
    lines: 1320,
    files: 7,
    contributions: [
      "LLM provider abstraction layer",
      "Prompt templates with variable injection",
      "Zod-validated structured outputs",
      "Error handling with retry logic",
    ],
    tasks: [
      [10, 120, "LLM provider", "Development"],
      [125, 250, "Prompt templates", "Development"],
      [255, 300, "Error handling", "Integration"],
    ],
  },
  {
    name: "SilverWind",
    platform: "cc",
    beads: 15,
    lines: 280,
    files: 0,
    contributions: [
      "282 atomic commits in logical groupings",
      "Detailed multi-line commit messages",
      "Regular push cadence every 15-20 min",
      "Zero merge conflicts in committed code",
    ],
    tasks: [
      [30, 50, "Commit round 1", "Integration"],
      [70, 90, "Commit round 2", "Integration"],
      [130, 155, "Commit round 3", "Integration"],
      [190, 210, "Commit round 4", "Integration"],
      [250, 275, "Commit round 5", "Integration"],
      [285, 300, "Final push", "Deployment"],
    ],
  },
  {
    name: "VioletStar",
    platform: "cc",
    beads: 52,
    lines: 1480,
    files: 11,
    contributions: [
      "MCP server with tool definitions",
      "Agent integration endpoints",
      "AGENTS.md template generation",
      "Search wrapper with caching",
    ],
    tasks: [
      [10, 140, "MCP server", "Development"],
      [145, 280, "Agent integration", "Development"],
      [280, 300, "AGENTS.md", "Deployment"],
    ],
  },
  {
    name: "CodBot-1",
    platform: "codex",
    beads: 38,
    lines: 890,
    files: 6,
    contributions: [
      "CI pipeline with GitHub Actions",
      "Docker multi-stage build",
      "Build scripts for TypeScript compilation",
      "Dependency lockfile management",
    ],
    tasks: [
      [5, 100, "CI pipeline", "Development"],
      [105, 200, "Docker setup", "Development"],
      [205, 300, "Build scripts", "Integration"],
    ],
  },
  {
    name: "CodBot-2",
    platform: "codex",
    beads: 48,
    lines: 1420,
    files: 14,
    contributions: [
      "78 unit tests covering core modules",
      "Integration tests for storage layer",
      "Mock fixtures for LLM responses",
      "Test coverage reporting setup",
    ],
    tasks: [
      [30, 180, "Unit tests", "Testing"],
      [185, 300, "Integration tests", "Testing"],
    ],
  },
  {
    name: "CodBot-3",
    platform: "codex",
    beads: 42,
    lines: 1180,
    files: 9,
    contributions: [
      "Test harness utilities",
      "CLI end-to-end tests (73 tests)",
      "Snapshot testing for JSON outputs",
      "Performance benchmarks",
    ],
    tasks: [
      [20, 120, "Test harness", "Development"],
      [125, 300, "CLI tests", "Testing"],
    ],
  },
  {
    name: "GmiReview-1",
    platform: "gemini",
    beads: 22,
    lines: 340,
    files: 2,
    contributions: [
      "Schema review and validation",
      "Conflict detection (types/index.ts)",
      "Code review for 180+ changes",
      "API surface consistency checks",
    ],
    tasks: [
      [15, 80, "Schema review", "Review"],
      [75, 85, "Conflict detect", "Conflict"],
      [90, 200, "Code review", "Review"],
      [205, 300, "Final review", "Testing"],
    ],
  },
  {
    name: "GmiReview-2",
    platform: "gemini",
    beads: 34,
    lines: 657,
    files: 5,
    contributions: [
      "Security review (secret sanitization)",
      "Edge-case tests for decay algorithm",
      "Toxic bullet blocking validation",
      "Final acceptance sweep",
    ],
    tasks: [
      [20, 150, "Security review", "Review"],
      [155, 250, "Edge case tests", "Testing"],
      [255, 300, "Validation sweep", "Deployment"],
    ],
  },
];

const ALL_AGENTS = AGENTS.map((a) => a.name);
const MAX_BEADS = Math.max(...AGENTS.map((a) => a.beads));

interface TimelineEvent {
  minute: number;
  title: string;
  kind: string;
  description: string;
  agents: string[];
  files: string[];
  command: string;
  detail: string;
}

const TIMELINE_EVENTS: TimelineEvent[] = [
  {
    minute: 0,
    title: "Project Kickoff",
    kind: "kickoff",
    description:
      "Master plan loaded, beads initialized. 693 beads with 14 epics ready for assignment. NTM session spawned.",
    agents: [],
    files: ["PLAN_FOR_CASS_MEMORY_SYSTEM.md", ".beads/issues.jsonl"],
    command: "ntm spawn cass-memory --cc=6 --cod=3 --agy=2",
    detail:
      "The 5,600-line hybrid plan from 4 competing AI proposals is loaded as the project source of truth. Beads are initialized with dependency chains so agents always know what is unblocked.",
  },
  {
    minute: 5,
    title: "Agent Assignment",
    kind: "assignment",
    description:
      "11 agents claim their first beads based on priority and dependencies. Foundation work distributed.",
    agents: ALL_AGENTS,
    files: ["src/types/index.ts", "src/schemas/bullet.ts", "src/config/defaults.ts"],
    command: "bv --robot-triage  # each agent picks top-priority unblocked bead",
    detail:
      "BlueLake takes Zod schemas, RedFox takes CLI scaffolding, GreenCastle takes storage layer. CodBot agents handle infrastructure (CI, Docker, test harness). Antigravity agents begin review duty.",
  },
  {
    minute: 30,
    title: "Parallel Development",
    kind: "parallel",
    description:
      "All 11 agents coding simultaneously. File reservations prevent collisions. 47 beads completed in first 30 min.",
    agents: ALL_AGENTS.slice(0, 9),
    files: ["src/playbook/*.ts", "src/cli/*.ts", "src/storage/*.ts", "src/reflect/*.ts"],
    command: "br close BEAD-042 && br update BEAD-043 --status in_progress",
    detail:
      "Peak parallelism achieved. Each agent works on an independent subtree of the dependency graph. Agent Mail file reservations ensure no two agents edit the same module simultaneously.",
  },
  {
    minute: 75,
    title: "First Conflict Detected",
    kind: "conflict",
    description:
      "BlueLake and RedFox both modify src/types/index.ts. GmiReview-1 detects the merge conflict during review.",
    agents: ["BlueLake", "RedFox", "GmiReview-1"],
    files: ["src/types/index.ts"],
    command: "# GmiReview-1 flags: conflicting type definitions in BulletSchema",
    detail:
      "BlueLake added confidence decay fields while RedFox added CLI output types. Both touched the BulletSchema interface. The Gemini review agent caught the divergence before it reached main.",
  },
  {
    minute: 80,
    title: "Conflict Resolution via Agent Mail",
    kind: "resolution",
    description:
      "Agent Mail coordinates: BlueLake rebases, RedFox waits. Conflict resolved in 5 minutes with zero human intervention.",
    agents: ["BlueLake", "RedFox", "GmiReview-1"],
    files: ["src/types/index.ts", ".agent-mail/inbox/RedFox/"],
    command:
      'mcp.send_message(to=["RedFox"], subject="Types conflict resolved", body_md="Merged decay fields. You can rebase now.")',
    detail:
      "GmiReview-1 instructs BlueLake to finalize the type merge (its changes are more foundational). RedFox receives an Agent Mail message to rebase. The reservation on src/types/index.ts is released 5 minutes later.",
  },
  {
    minute: 150,
    title: "Integration Checkpoint",
    kind: "integration",
    description:
      "Commit agent groups 87 pending changes into 34 atomic commits. All modules integrate cleanly. 240 beads done.",
    agents: ["SilverWind", "GmiReview-1", "GmiReview-2"],
    files: ["*"],
    command:
      'cc "Commit all changed files in logically connected groupings with detailed messages. Push when done."',
    detail:
      "SilverWind acts as the dedicated commit agent, running every 15-20 minutes. It reads the project context, groups related changes, writes detailed commit messages, and pushes. It never edits code.",
  },
  {
    minute: 225,
    title: "Test Suite Green",
    kind: "testing",
    description:
      "151 tests passing across unit, integration, and CLI tests. Coverage at 78%. GmiReview-2 validates edge cases.",
    agents: ["CodBot-2", "CodBot-3", "GmiReview-2"],
    files: ["tests/**/*.test.ts", "src/**/*.test.ts"],
    command: "bun test --coverage  # 151 passing, 0 failing",
    detail:
      "CodBot-2 and CodBot-3 wrote tests in parallel as features landed. GmiReview-2 did a final sweep adding edge-case tests for confidence decay, toxic bullet blocking, and stale rule detection.",
  },
  {
    minute: 300,
    title: "Deployment Ready",
    kind: "deployment",
    description:
      "282 commits pushed. 11K+ lines of code. 85-90% of all beads complete. CLI tool fully functional.",
    agents: ALL_AGENTS,
    files: ["package.json", "dist/**", "README.md"],
    command: "bv --robot-triage  # remaining: polish, docs, advanced features",
    detail:
      "From zero to a fully functional procedural memory CLI in 5 hours. The remaining 10-15% consists of documentation polish, advanced embedding search, and performance optimization, all tracked as P3-P4 beads.",
  },
];

const TERMINAL_COMMANDS: [time: string, agent: string, cmd: string][] = [
  ["0:00", "operator", "ntm spawn cass-memory --cc=6 --cod=3 --agy=2"],
  ["0:02", "BlueLake", "bv --robot-triage"],
  ["0:03", "BlueLake", "br update BEAD-001 --status in_progress"],
  ["0:04", "RedFox", "bv --robot-triage  # picking first unblocked bead"],
  [
    "0:05",
    "BlueLake",
    'mcp.file_reservation_paths(paths=["src/types/*.ts"], agent_name="BlueLake")',
  ],
  ["0:05", "RedFox", "br update BEAD-014 --status in_progress  # CLI scaffolding"],
  ["0:06", "GreenCastle", "br update BEAD-022 --status in_progress  # storage layer"],
  ["0:08", "RedFox", 'mcp.file_reservation_paths(paths=["src/cli/*.ts"], agent_name="RedFox")'],
  ["0:10", "GoldPeak", "br update BEAD-035 --status in_progress  # LLM provider abstraction"],
  ["0:12", "VioletStar", "br update BEAD-050 --status in_progress  # MCP server skeleton"],
  [
    "0:15",
    "GreenCastle",
    'mcp.file_reservation_paths(paths=["src/storage/*.ts"], agent_name="GreenCastle")',
  ],
  ["0:20", "CodBot-1", "br update BEAD-060 --status in_progress  # CI pipeline"],
  ["0:25", "BlueLake", "br close BEAD-001  # Zod base types done"],
  ["0:28", "BlueLake", "br update BEAD-002 --status in_progress  # BulletSchema"],
  ["0:30", "BlueLake", "br close BEAD-002 && br close BEAD-003"],
  ["0:35", "CodBot-2", "bun test src/types  # 12 passing"],
  [
    "0:45",
    "SilverWind",
    'git add -A && git commit -m "feat(types): add Zod schemas for Bullet, Playbook"',
  ],
  ["0:50", "SilverWind", 'git commit -m "feat(cli): scaffold commander.js entry point"'],
  ["0:55", "SilverWind", 'git commit -m "feat(storage): SQLite adapter with migrations"'],
  ["1:00", "SilverWind", "git push origin main  # 18 commits pushed"],
  ["1:05", "RedFox", "br close BEAD-014 BEAD-015 BEAD-016  # CLI commands done"],
  [
    "1:10",
    "BlueLake",
    'mcp.send_message(to=["GoldPeak"], subject="Types ready for LLM integration")',
  ],
  ["1:15", "GmiReview-1", "# CONFLICT: src/types/index.ts modified by BlueLake AND RedFox"],
  ["1:17", "GmiReview-1", 'mcp.send_message(to=["RedFox"], subject="Hold: types conflict")'],
  [
    "1:18",
    "GmiReview-1",
    'mcp.release_file_reservations(agent_name="RedFox", paths=["src/types/*.ts"])',
  ],
  ["1:20", "BlueLake", 'mcp.send_message(to=["RedFox"], subject="Resolved. Rebase now.")'],
  ["1:25", "RedFox", "git rebase main  # clean merge after BlueLake's fix"],
  ["1:30", "GreenCastle", "br close BEAD-022 BEAD-023  # storage layer complete"],
  ["1:45", "CodBot-2", "bun test  # 67 passing, 0 failing"],
  ["2:00", "GoldPeak", "br close BEAD-035 BEAD-036 BEAD-037  # LLM provider done"],
  [
    "2:15",
    "SilverWind",
    'mcp.send_message(to=["all"], subject="Halfway checkpoint: 240 beads done")',
  ],
  ["2:30", "SilverWind", "git log --oneline | wc -l  # => 134 commits"],
  ["2:45", "VioletStar", "br close BEAD-050 BEAD-051  # MCP server operational"],
  ["3:00", "operator", "bv --robot-triage  # 380/693 beads done, 55%"],
  ["3:15", "CodBot-1", "br close BEAD-060 BEAD-061  # CI pipeline green"],
  ["3:30", "CodBot-2", "bun test --coverage  # 128 passing, 72% coverage"],
  ["3:45", "CodBot-2", "bun test --coverage  # 151 passing, 0 failing, 78% coverage"],
  ["4:00", "SilverWind", "git push origin main  # 218 commits total"],
  [
    "4:15",
    "GmiReview-2",
    'mcp.send_message(to=["all"], subject="Test suite fully green, 151 tests")',
  ],
  ["4:30", "BlueLake", "br close BEAD-070..BEAD-085  # reflection pipeline done"],
  ["4:45", "VioletStar", 'git commit -m "docs: generate README and AGENTS.md"'],
  ["5:00", "operator", "bv --robot-triage  # 590/693 beads done (85%)"],
];

const VIEWS = [
  "Timeline",
  "Gantt",
  "Agents",
  "Conflict",
  "Metrics",
  "Before / After",
  "Terminal",
] as const;
type View = (typeof VIEWS)[number];

/** 75 -> "1:15" */
const clock = (min: number) => `${Math.floor(min / 60)}:${String(min % 60).padStart(2, "0")}`;
const toMinutes = (time: string) => {
  const [h, m] = time.split(":").map(Number);
  return h * 60 + m;
};
const plural = (n: number, word: string) => `${n.toLocaleString()} ${word}${n === 1 ? "" : "s"}`;

const consolePane =
  "rounded-md border border-border bg-background px-3 py-2.5 font-mono text-xs leading-relaxed text-muted-foreground";
const quietButton =
  "flex min-h-11 items-center gap-2 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function InteractiveSwarmTimeline() {
  const [view, setView] = useState<View>("Timeline");
  // Opens on the finished session; Play starts again from the kickoff.
  const [playhead, setPlayhead] = useState(TOTAL_MIN);
  const [isPlaying, setIsPlaying] = useState(false);
  const running = isPlaying && playhead < TOTAL_MIN;

  useEffect(() => {
    if (!running) return;
    const timer = setTimeout(() => setPlayhead((min) => Math.min(min + 2, TOTAL_MIN)), 80);
    return () => clearTimeout(timer);
  }, [running, playhead]);

  const togglePlay = () => {
    if (playhead >= TOTAL_MIN) setPlayhead(0);
    setIsPlaying(!running);
  };

  const jumpTo = (minute: number) => {
    setIsPlaying(false);
    setPlayhead(minute);
  };

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3 px-4 pt-3">
        <div>
          <h3 className="font-mono text-sm font-bold text-foreground">
            Swarm Replay: Zero to 85% in 5 Hours
          </h3>
          <p className="font-mono text-sm text-muted-foreground">{clock(playhead)} / 5:00</p>
        </div>
        <div className="flex gap-2">
          <button
            type="button"
            onClick={togglePlay}
            className={cn(quietButton, "min-w-24 justify-center")}
            aria-label={running ? "Pause replay" : "Play replay"}
          >
            {running ? (
              <Pause className="size-3.5" aria-hidden="true" />
            ) : (
              <Play className="size-3.5" aria-hidden="true" />
            )}
            {running ? "Pause" : "Play"}
          </button>
          <button
            type="button"
            onClick={() => jumpTo(TOTAL_MIN)}
            className={cn(quietButton, "min-w-11 justify-center")}
            aria-label="Skip to end"
          >
            <SkipForward className="size-3.5" aria-hidden="true" />
          </button>
        </div>
      </div>

      <div className="px-4 pb-2">
        <input
          type="range"
          min={0}
          max={TOTAL_MIN}
          step={5}
          value={playhead}
          onChange={(e) => jumpTo(Number(e.target.value))}
          aria-label="Time in the session"
          aria-valuetext={clock(playhead)}
          className="block h-11 w-full cursor-pointer accent-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
        />
        <div
          aria-hidden="true"
          className="-mt-2 flex justify-between font-mono text-xs text-muted-foreground"
        >
          {[0, 1, 2, 3, 4, 5].map((h) => (
            <span key={h}>{h}h</span>
          ))}
        </div>
      </div>

      <div className="grid grid-cols-4 gap-px border-y border-border bg-border md:grid-cols-7">
        {VIEWS.map((v) => (
          <button
            key={v}
            type="button"
            aria-pressed={view === v}
            onClick={() => setView(v)}
            className={cn(
              "min-h-11 px-2 py-1 text-left text-sm font-semibold leading-tight transition-colors last:col-span-2 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-4 md:px-2 md:last:col-span-1",
              view === v ? "bg-muted text-primary" : "bg-card text-foreground hover:bg-muted",
            )}
          >
            {v}
          </button>
        ))}
      </div>

      {view === "Timeline" && <TimelineView playhead={playhead} onSelect={jumpTo} />}
      {view === "Gantt" && <GanttView playhead={playhead} />}
      {view === "Agents" && <AgentsView playhead={playhead} />}
      {view === "Conflict" && <ConflictView playhead={playhead} />}
      {view === "Metrics" && <MetricsView playhead={playhead} />}
      {view === "Before / After" && <BeforeAfterView playhead={playhead} />}
      {view === "Terminal" && <TerminalView playhead={playhead} follow={running} />}
    </div>
  );
}

function ViewNote({ children }: { children: ReactNode }) {
  return <p className="px-4 pt-4 text-sm text-muted-foreground">{children}</p>;
}

// -- Timeline: the eight events, with the latest one reached written out ------

function TimelineView({
  playhead,
  onSelect,
}: {
  playhead: number;
  onSelect: (minute: number) => void;
}) {
  const current = TIMELINE_EVENTS.findLast((e) => e.minute <= playhead) ?? TIMELINE_EVENTS[0];

  return (
    <div className="grid md:min-h-[27rem] md:grid-cols-[16rem_minmax(0,1fr)]">
      <ol className="divide-y divide-border border-b border-border md:border-b-0 md:border-r">
        {TIMELINE_EVENTS.map((e) => (
          <li key={e.title}>
            <button
              type="button"
              aria-pressed={e === current}
              onClick={() => onSelect(e.minute)}
              className={cn(
                "flex min-h-11 w-full items-baseline gap-3 px-4 py-2.5 text-left text-sm font-semibold leading-snug transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                e === current
                  ? "bg-muted text-primary"
                  : e.minute <= playhead
                    ? "text-foreground"
                    : "text-muted-foreground",
              )}
            >
              <span className="font-mono text-xs font-normal">{clock(e.minute)}</span>
              {e.title}
            </button>
          </li>
        ))}
      </ol>

      <div className="min-h-[33rem] min-w-0 space-y-3 p-4 md:min-h-0 md:p-5">
        <div>
          <p className="font-mono text-xs text-muted-foreground">
            {clock(current.minute)} {current.kind}
          </p>
          <h4 className="font-mono text-lg font-bold text-foreground">{current.title}</h4>
        </div>
        <p className="text-foreground">{current.description}</p>
        <p className="text-sm text-muted-foreground">{current.detail}</p>
        <dl className="space-y-2 text-sm">
          {current.agents.length > 0 && (
            <div>
              <dt className="text-muted-foreground">Agents</dt>
              <dd className="text-foreground">{current.agents.join(", ")}</dd>
            </div>
          )}
          <div>
            <dt className="text-muted-foreground">Files</dt>
            <dd className="font-mono text-xs leading-relaxed text-foreground [overflow-wrap:anywhere]">
              {current.files.join(", ")}
            </dd>
          </div>
        </dl>
        <p className={cn(consolePane, "[overflow-wrap:anywhere]")}>
          {!current.command.startsWith("#") && <span className="select-none text-green">$ </span>}
          <span className="text-foreground">{current.command}</span>
        </p>
      </div>
    </div>
  );
}

// -- Gantt: every agent's tasks over the five hours ---------------------------

function GanttView({ playhead }: { playhead: number }) {
  const [selected, setSelected] = useState(AGENTS[0].name);
  const agent = AGENTS.find((a) => a.name === selected) ?? AGENTS[0];
  const allTasks = AGENTS.flatMap((a) => a.tasks);
  const active = AGENTS.filter((a) =>
    a.tasks.some(([start, end]) => start <= playhead && end > playhead),
  ).length;
  const done = allTasks.filter(([, end]) => end <= playhead).length;

  return (
    <div>
      <ViewNote>
        Overlapping agent activity across the 5-hour session.{" "}
        <span className="text-foreground">
          {plural(active, "agent")} active, {done}/{allTasks.length} tasks done.
        </span>{" "}
        Select an agent to list its tasks.
      </ViewNote>

      <div className="px-4 pb-3 pt-4">
        <DiagramScroller label="Agent tasks by time" minWidth={600}>
          <div aria-hidden="true" className="flex justify-between pl-24 font-mono text-xs text-muted-foreground">
            {Array.from({ length: 11 }, (_, i) => (
              <span key={i}>{clock(i * 30)}</span>
            ))}
          </div>
          <div className="mt-1 divide-y divide-border">
            {AGENTS.map((a) => (
              <button
                key={a.name}
                type="button"
                aria-pressed={a.name === selected}
                onClick={() => setSelected(a.name)}
                className="flex h-11 w-full items-center text-left transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring md:h-9"
              >
                <span
                  className={cn(
                    "sticky left-0 z-10 flex h-full w-24 shrink-0 items-center bg-card text-xs",
                    a.name === selected ? "font-semibold text-primary" : "text-foreground",
                  )}
                >
                  {a.name}
                </span>
                <span className="relative block h-full flex-1">
                  {a.tasks.map(([start, end, label, kind]) => {
                    const progress = Math.max(0, Math.min(1, (playhead - start) / (end - start)));
                    const wide = end - start > 30;
                    return (
                      <span
                        key={label}
                        className={cn(
                          "absolute inset-y-1.5 overflow-hidden rounded-sm border bg-muted",
                          kind === "Conflict" ? "border-destructive" : "border-input",
                        )}
                        style={{
                          left: `${(start / TOTAL_MIN) * 100}%`,
                          width: `${((end - start) / TOTAL_MIN) * 100}%`,
                        }}
                      >
                        <span
                          className={cn(
                            "absolute inset-y-0 left-0",
                            kind === "Conflict" ? "bg-destructive" : PLATFORMS[a.platform].tint,
                          )}
                          style={{ width: `${progress * 100}%` }}
                        />
                        {wide && (
                          <span className="relative flex h-full items-center px-1.5 text-xs text-foreground">
                            <span className="truncate">{label}</span>
                          </span>
                        )}
                      </span>
                    );
                  })}
                  <span
                    className="absolute inset-y-0 w-px bg-primary"
                    style={{ left: `${(playhead / TOTAL_MIN) * 100}%` }}
                  />
                </span>
              </button>
            ))}
          </div>
        </DiagramScroller>

        <ul className="mt-2 flex flex-wrap gap-x-5 gap-y-1 text-xs text-muted-foreground">
          {Object.values(PLATFORMS).map((p) => (
            <li key={p.label} className="flex items-center gap-2">
              <span aria-hidden="true" className={cn("h-2 w-4 rounded-sm", p.bar)} />
              {p.label}
            </li>
          ))}
          <li className="flex items-center gap-2">
            <span aria-hidden="true" className="h-2 w-4 rounded-sm bg-destructive" />
            Conflict
          </li>
        </ul>
      </div>

      <div className="border-t border-border px-4 py-3 md:min-h-60">
        <h4 className="font-semibold text-foreground">{agent.name}</h4>
        <ul className="mt-1 divide-y divide-border text-sm text-muted-foreground">
          {agent.tasks.map(([start, end, label, kind]) => (
            <li
              key={label}
              className="grid grid-cols-[minmax(0,1fr)_auto] gap-x-4 py-1.5 sm:grid-cols-[minmax(0,1fr)_7rem_9rem_5rem]"
            >
              <span className="text-foreground">{label}</span>
              <span className="text-right sm:text-left">{kind}</span>
              <span className="font-mono text-xs leading-5">
                {clock(start)} - {clock(end)} ({end - start}m)
              </span>
              <span className={cn("text-right", end <= playhead && "text-green")}>
                {end <= playhead
                  ? "Complete"
                  : start <= playhead
                    ? `${Math.round(((playhead - start) / (end - start)) * 100)}% done`
                    : "Pending"}
              </span>
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}

// -- Agents: who did what, compared by beads closed ---------------------------

function AgentsView({ playhead }: { playhead: number }) {
  const [expanded, setExpanded] = useState<string | null>(null);
  const progress = playhead / TOTAL_MIN;

  return (
    <div className="divide-y divide-border">
      {(Object.keys(PLATFORMS) as Platform[]).map((platform) => {
        const group = AGENTS.filter((a) => a.platform === platform).sort(
          (a, b) => b.beads - a.beads,
        );
        const total = (key: "beads" | "lines") =>
          Math.round(progress * group.reduce((sum, a) => sum + a[key], 0));
        return (
          <section key={platform} className="px-4 py-3">
            <div className="flex flex-wrap items-baseline justify-between gap-x-4 pb-1">
              <h4 className={cn("font-semibold", PLATFORMS[platform].text)}>
                {PLATFORMS[platform].label}
              </h4>
              <p className="text-sm tabular-nums text-muted-foreground">
                {plural(group.length, "agent")}, {plural(total("beads"), "bead")},{" "}
                {plural(total("lines"), "line")}
              </p>
            </div>
            <ul className="divide-y divide-border">
              {group.map((a) => {
                const working = a.tasks.filter(
                  ([start, end]) => start <= playhead && end > playhead,
                );
                const done = a.tasks.filter(([, end]) => end <= playhead).length;
                const isOpen = expanded === a.name;
                return (
                  <li key={a.name}>
                    <button
                      type="button"
                      aria-expanded={isOpen}
                      onClick={() => setExpanded(isOpen ? null : a.name)}
                      className="-mx-4 grid min-h-11 w-[calc(100%+2rem)] grid-cols-[minmax(0,1fr)_1rem] items-center gap-x-4 px-4 py-2 text-left text-sm transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring md:grid-cols-[6.5rem_minmax(0,1fr)_15rem_1rem]"
                    >
                      <span className="font-semibold text-foreground">{a.name}</span>
                      <span className="col-start-1 text-muted-foreground md:col-start-auto">
                        {working.length > 0 ? (
                          <>
                            Working on{" "}
                            <span className="text-foreground">
                              {working.map(([, , label]) => label).join(", ")}
                            </span>
                          </>
                        ) : done === a.tasks.length ? (
                          `Completed ${plural(done, "task")}`
                        ) : (
                          `Idle, ${plural(done, "task")} completed`
                        )}
                      </span>
                      <span className="col-start-1 mt-1 text-xs tabular-nums text-muted-foreground md:col-start-auto md:mt-0">
                        <span className="text-foreground">
                          {plural(Math.round(progress * a.beads), "bead")}
                        </span>
                        , {plural(Math.round(progress * a.lines), "line")},{" "}
                        {plural(Math.round(progress * a.files), "file")}
                        <span
                          aria-hidden="true"
                          className={cn(
                            "mt-1.5 block h-1 rounded-full",
                            PLATFORMS[platform].bar,
                          )}
                          style={{ width: `${progress * (a.beads / MAX_BEADS) * 100}%` }}
                        />
                      </span>
                      <ChevronDown
                        aria-hidden="true"
                        className={cn(
                          "col-start-2 row-start-1 size-4 text-muted-foreground md:col-start-4",
                          isOpen && "rotate-180",
                        )}
                      />
                    </button>
                    {isOpen && (
                      <div className="pb-3 text-sm text-muted-foreground md:pl-[7.5rem]">
                        <p className="font-semibold text-foreground">Key Contributions</p>
                        <ul className="mt-1 list-disc space-y-0.5 pl-4">
                          {a.contributions.map((c) => (
                            <li key={c}>{c}</li>
                          ))}
                        </ul>
                      </div>
                    )}
                  </li>
                );
              })}
            </ul>
          </section>
        );
      })}
    </div>
  );
}

// -- Conflict: how one was found, talked through and merged -------------------

function ConflictView({ playhead }: { playhead: number }) {
  return (
    <div>
      <ViewNote>
        How Agent Mail resolved a real file conflict between two agents without any human
        intervention.
      </ViewNote>
      <ol className="divide-y divide-border px-4 pb-1">
        <ConflictStep minute={75} title="Conflict Detected" playhead={playhead}>
          <p>
            GmiReview-1 detects that both BlueLake and RedFox have modified{" "}
            <InlineCode>src/types/index.ts</InlineCode>.
          </p>
          <div className="mt-3 grid gap-3 sm:grid-cols-2">
            <div>
              <p className="text-foreground">BlueLake&apos;s changes:</p>
              <pre className={cn(consolePane, "mt-1 overflow-x-auto text-green")}>
                {`+ confidenceDecay: number;
+ halfLifeDays: number;
+ harmfulWeight: number;`}
              </pre>
            </div>
            <div>
              <p className="text-foreground">RedFox&apos;s changes:</p>
              <pre
                className={cn(consolePane, "mt-1 whitespace-pre-wrap text-green")}
              >
                {`+ outputFormat: "json" | "table";
+ verboseMode: boolean;
+ colorOutput: boolean;`}
              </pre>
            </div>
          </div>
        </ConflictStep>

        <ConflictStep minute={77} title="Agent Mail Coordination" playhead={playhead}>
          <dl className="space-y-3">
            <div>
              <dt className="text-foreground">GmiReview-1 → RedFox</dt>
              <dd className={cn(consolePane, "mt-1 whitespace-pre-line")}>
                {`Subject: Hold on types changes
                Body: BlueLake is merging decay fields into BulletSchema.
                Please hold your CLI output types until the merge is done.
                Will notify when clear.`}
              </dd>
            </div>
            <div>
              <dt className="text-foreground">BlueLake → GmiReview-1</dt>
              <dd className={cn(consolePane, "mt-1 whitespace-pre-line")}>
                {`Subject: Types merge complete
                Body: Decay fields merged cleanly into BulletSchema.
                RedFox can rebase and add output types now.`}
              </dd>
            </div>
          </dl>
        </ConflictStep>

        <ConflictStep minute={80} title="Conflict Resolved" playhead={playhead}>
          <p>
            RedFox rebases onto BlueLake&apos;s merge. Both sets of fields now coexist cleanly.
            Total resolution time: <span className="whitespace-nowrap text-green">5 minutes</span>,
            zero human intervention.
          </p>
          <p className="mt-3 text-foreground">Final merged schema:</p>
          <pre
            className={cn(
              consolePane,
              "mt-1 overflow-x-auto focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
            )}
            tabIndex={0}
            role="region"
            aria-label="Final merged schema (scrollable)"
          >
            {`interface BulletSchema {
  // ... existing fields
  confidenceDecay: number;   // BlueLake
  halfLifeDays: number;      // BlueLake
  harmfulWeight: number;     // BlueLake
  outputFormat: OutputFmt;   // RedFox
  verboseMode: boolean;      // RedFox
  colorOutput: boolean;      // RedFox
}`}
          </pre>
        </ConflictStep>
      </ol>
    </div>
  );
}

function ConflictStep({
  minute,
  title,
  playhead,
  children,
}: {
  minute: number;
  title: string;
  playhead: number;
  children: ReactNode;
}) {
  const reached = playhead >= minute;
  // Steps not reached yet keep their text: fading it would drop below AA contrast.
  return (
    <li className="grid grid-cols-[1.75rem_minmax(0,1fr)] py-4 text-sm text-muted-foreground">
      {reached ? (
        <Check className="mt-1 size-4 text-green" aria-hidden="true" />
      ) : (
        <Circle className="mt-1 size-4" aria-hidden="true" />
      )}
      <div className="min-w-0">
        <h4 className="flex items-baseline justify-between gap-3">
          <span className={cn("text-base font-semibold", reached && "text-foreground")}>
            {title}
          </span>
          <span className="font-mono text-xs">{clock(minute)}</span>
        </h4>
        <div className="mt-1">{children}</div>
      </div>
    </li>
  );
}

// -- Metrics: totals as they stood at the chosen minute -----------------------

const COMMITS_PER_HOUR = [18, 34, 52, 68, 62, 48];

function MetricsView({ playhead }: { playhead: number }) {
  const progress = playhead / TOTAL_MIN;
  const at = (total: number) => Math.round(progress * total).toLocaleString();
  const peak = Math.max(...COMMITS_PER_HOUR);
  const metrics = [
    ["Wall Clock", `${Math.floor(playhead / 60)}h ${playhead % 60}m`, "5 hrs"],
    ["Lines of Code", at(11247), "11,247"],
    ["Commits", at(282), "282"],
    ["Agents Used", at(11), "11"],
    ["Beads Closed", `${at(590)} / 693`, "590 / 693"],
    ["Tests Passing", at(151), "151"],
  ];

  return (
    <div>
      <ViewNote>
        Metrics as they stand at {clock(playhead)}. They update as the replay progresses.
      </ViewNote>
      <dl className="mt-4 grid grid-cols-2 gap-px border-y border-border bg-border md:grid-cols-3">
        {metrics.map(([label, value, final]) => (
          <div key={label} className="bg-card px-4 py-3">
            <dt className="text-sm text-muted-foreground">{label}</dt>
            <dd>
              <span className="block font-mono text-xl font-bold text-foreground">{value}</span>
              <span className="text-xs text-muted-foreground">Final: {final}</span>
            </dd>
          </div>
        ))}
      </dl>

      <div className="border-b border-border px-4 py-4">
        <h4 className="flex justify-between text-sm font-semibold text-foreground">
          Overall Completion
          <span className="font-mono text-primary">{Math.round(progress * 85)}%</span>
        </h4>
        <div className="relative mt-3 h-1 rounded-full bg-border">
          <div
            className="h-1 rounded-full bg-primary"
            style={{ width: `${progress * 85}%` }}
          />
          <span
            aria-hidden="true"
            className="absolute -top-1 h-3 w-px bg-muted-foreground"
            style={{ left: "85%" }}
          />
        </div>
        <p className="relative mt-2 flex justify-between text-xs text-muted-foreground">
          <span>0%</span>
          <span className="absolute right-[15%] pr-1.5">85% target</span>
          <span>100%</span>
        </p>
      </div>

      <div className="px-4 py-4">
        <h4 className="text-sm font-semibold text-foreground">Commits Per Hour</h4>
        <ol className="mt-3 flex items-end gap-1.5">
          {COMMITS_PER_HOUR.map((count, hour) => {
            const reached = hour * 60 <= playhead;
            return (
              <li
                key={hour}
                className="flex-1 text-center font-mono text-xs tabular-nums text-muted-foreground"
              >
                <span className={cn(reached && "text-foreground")}>{count}</span>
                <span
                  aria-hidden="true"
                  className={cn("my-1 block rounded-t-sm", reached ? "bg-primary" : "bg-border")}
                  style={{ height: `${(count / peak) * 5}rem` }}
                />
                {hour}h
              </li>
            );
          })}
        </ol>
      </div>
    </div>
  );
}

// -- Before / After -----------------------------------------------------------

function BeforeAfterView({ playhead }: { playhead: number }) {
  const progress = playhead / TOTAL_MIN;
  const at = (total: number) => Math.round(progress * total);
  const rows = [
    ["Source Files", "0", at(67)],
    ["Test Files", "0", at(23)],
    ["CLI Commands", "0", at(15)],
    ["Type Definitions", "0", at(42)],
    ["Beads Completed", "0 / 693", `${at(590)} / 693`],
    ["Test Coverage", "0%", `${at(78)}%`],
  ];

  return (
    <div>
      <ViewNote>Project state at the start versus end of the 5-hour swarm session.</ViewNote>
      <div className="px-4 pb-4">
        <table className="mt-3 w-full text-sm">
          <thead className="text-muted-foreground">
            <tr>
              <td className="py-2" />
              <th className="py-2 text-right font-normal">Before (0h)</th>
              <th className="py-2 text-right font-normal">
                {playhead === TOTAL_MIN ? "After (5h)" : `At ${clock(playhead)}`}
              </th>
            </tr>
          </thead>
          <tbody>
            {rows.map(([label, before, after]) => (
              <tr key={label} className="border-t border-border">
                <th className="py-2 text-left font-semibold text-foreground">{label}</th>
                <td className="whitespace-nowrap py-2 text-right font-mono tabular-nums text-muted-foreground">
                  {before}
                </td>
                <td className="whitespace-nowrap py-2 pl-3 text-right font-mono tabular-nums text-foreground">
                  {after}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className="border-t border-border px-4 py-4">
        <h4 className="text-sm font-semibold text-foreground">Project Structure Growth</h4>
        <div className="mt-2 grid gap-3 text-sm sm:grid-cols-2">
          <div>
            <p className="text-muted-foreground">T=0h</p>
            <pre className={cn(consolePane, "mt-1 sm:min-h-52")}>
              {`cass-memory/
  package.json
  PLAN.md
  (empty project)`}
            </pre>
          </div>
          <div>
            <p className="text-muted-foreground">T=5h</p>
            <pre className={cn(consolePane, "mt-1 text-foreground sm:min-h-52")}>
              {`cass-memory/
  src/
    types/ cli/ storage/
    reflect/ playbook/
    mcp/ config/ llm/
  tests/
    unit/ integration/
  dist/ docs/
  67 source files`}
            </pre>
          </div>
        </div>
      </div>
    </div>
  );
}

// -- Terminal: the coordination commands, in order ----------------------------

function TerminalView({ playhead, follow }: { playhead: number; follow: boolean }) {
  const logRef = useRef<HTMLDivElement>(null);
  const visible = TERMINAL_COMMANDS.filter(([time]) => toMinutes(time) <= playhead);

  // Keep the newest command in view during a replay; leave a reader's scroll alone otherwise.
  useEffect(() => {
    if (follow && logRef.current) logRef.current.scrollTop = logRef.current.scrollHeight;
  }, [follow, visible.length]);

  return (
    <div>
      <ViewNote>The coordination commands used during the session.</ViewNote>
      <div
        ref={logRef}
        tabIndex={0}
        role="region"
        aria-label="cass-memory agent swarm session log"
        className="mt-4 h-[24rem] space-y-2 overflow-y-auto border-t border-border bg-background px-4 py-3 font-mono text-xs leading-relaxed focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring md:space-y-1"
      >
        {visible.map(([time, name, cmd], i) => {
          const agent = AGENTS.find((a) => a.name === name);
          const isNote = cmd.startsWith("#");
          return (
            <div
              key={i}
              className="grid grid-cols-[2.5rem_minmax(0,1fr)] md:grid-cols-[2.5rem_6.5rem_minmax(0,1fr)]"
            >
              <span className="text-muted-foreground">{time}</span>
              <span className={agent ? PLATFORMS[agent.platform].text : "text-foreground"}>
                {name}
              </span>
              <span
                className={cn(
                  "col-start-2 [overflow-wrap:anywhere] md:col-start-3",
                  isNote ? "text-destructive" : "text-foreground",
                )}
              >
                {!isNote && <span className="select-none text-muted-foreground">$ </span>}
                {cmd}
              </span>
            </div>
          );
        })}
      </div>
    </div>
  );
}
