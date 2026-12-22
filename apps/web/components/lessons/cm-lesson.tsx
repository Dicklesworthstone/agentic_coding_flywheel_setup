"use client";

import {
  AlertCircle,
  BookOpen,
  Brain,
  Check,
  CheckCircle,
  ChevronRight,
  FileText,
  Pause,
  Play,
  RefreshCw,
  Search,
  Settings,
  Target,
  Terminal,
  Zap,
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
  InlineCode,
  Paragraph,
  Section,
  StepList,
  TipBox,
} from "./lesson-components";

const ONBOARDING_STEPS = [
  {
    cmd: "cm onboard status",
    desc: "Check status and see recommendations",
  },
  {
    cmd: "cm onboard sample --fill-gaps",
    desc: "Get sessions filtered by playbook gaps",
  },
  {
    cmd: "cm onboard read /path/session.jsonl --template",
    desc: "Read session with rich context",
  },
  {
    cmd: 'cm playbook add "rule" --category "category"',
    desc: "Add extracted rules",
  },
  {
    cmd: "cm onboard mark-done /path/session.jsonl",
    desc: "Mark session as processed",
  },
];

const RULE_CATEGORIES = [
  ["debugging", "Problem-solving techniques"],
  ["security", "Security best practices"],
  ["performance", "Optimization patterns"],
  ["architecture", "Design decisions"],
  ["testing", "Test strategies"],
  ["tooling", "Tool-specific knowledge"],
] as const;

const BEST_PRACTICES = [
  [
    "Run cm context before complex tasks",
    "Don't reinvent the wheel: check what you've learned",
  ],
  ["Extract specific, actionable rules", "'Use bcrypt cost ≥12' is better than 'be secure'"],
  ["Include anti-patterns", "What NOT to do is as valuable as what to do"],
  ["Categorize rules properly", "Makes retrieval more accurate"],
  ["Provide feedback on rules", "Helps the system learn which rules are actually useful"],
] as const;

export function CmLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Build procedural memory for agents that improves over time.</GoalBanner>

      {/* What Is CM */}
      <Section title="What Is CM?" icon={<Brain className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>CM (CASS Memory System)</Highlight> gives AI agents effective memory by
          extracting lessons from past sessions and making them retrievable for future work.
        </Paragraph>
        <Paragraph>
          Think of it like how humans learn: you encounter a problem, solve it, and remember the
          solution. CM does this for your agents automatically.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<BookOpen className="h-5 w-5" />}
            title="Lesson Extraction"
            description="Automatically extract rules from past sessions"
          />
          <FeatureCard
            icon={<Target className="h-5 w-5" />}
            title="Context Retrieval"
            description="Get relevant rules before starting tasks"
          />
          <FeatureCard
            icon={<AlertCircle className="h-5 w-5" />}
            title="Anti-Patterns"
            description="Learn what NOT to do from past mistakes"
          />
          <FeatureCard
            icon={<RefreshCw className="h-5 w-5" />}
            title="Continuous Learning"
            description="Memory improves with every session"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* How It Works */}
      <Section title="How It Works" icon={<Settings className="h-5 w-5" />} delay={0.15}>
        <InteractiveMemoryPipeline />

        <TipBox variant="info">
          CM builds a &quot;playbook&quot; of rules over time. The more sessions you analyze, the
          more your agents have to draw on.
        </TipBox>
      </Section>

      <Divider />

      {/* The Onboarding Flow */}
      <Section
        title="Onboarding: Building Your Playbook"
        icon={<BookOpen className="h-5 w-5" />}
        delay={0.2}
      >
        <Paragraph>
          The <InlineCode>cm onboard</InlineCode> command guides you through analyzing past
          sessions and extracting valuable rules:
        </Paragraph>

        <ol className="space-y-4">
          {ONBOARDING_STEPS.map((step, i) => (
            <li key={step.cmd} className="grid grid-cols-[2rem_minmax(0,1fr)]">
              <span aria-hidden="true" className="font-mono text-sm leading-6 text-primary">
                {i + 1}
              </span>
              <div>
                <code className="font-mono text-sm leading-6 text-foreground [overflow-wrap:anywhere]">
                  {step.cmd}
                </code>
                <p className="mt-0.5 text-[0.9375rem] leading-relaxed text-muted-foreground">
                  {step.desc}
                </p>
              </div>
            </li>
          ))}
        </ol>
      </Section>

      <Divider />

      {/* Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.25}>
        <CommandList
          commands={[
            {
              command: "cm onboard status",
              description: "Check playbook status and recommendations",
            },
            {
              command: "cm onboard sample --fill-gaps",
              description: "Get sessions to analyze (filtered by gaps)",
            },
            {
              command: "cm onboard read /path/session.jsonl --template",
              description: "Read a session with rich context",
            },
            {
              command: 'cm playbook add "rule" --category "debugging"',
              description: "Add an extracted rule",
            },
            {
              command: "cm onboard mark-done /path/session.jsonl",
              description: "Mark session as processed",
            },
            {
              command: 'cm context "task description" --json',
              description: "Get relevant context for a task",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* Using Context */}
      <Section title="Using Context Before Tasks" icon={<Target className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          Before starting complex tasks, retrieve relevant context from your playbook:
        </Paragraph>

        <CodeBlock
          code={`$ cm context "implement user authentication" --json

{
  "relevantBullets": [
    {
      "id": "b-8f3a2c",
      "rule": "Always use bcrypt with cost factor ≥12 for password hashing",
      "category": "security"
    },
    {
      "id": "b-2d4e1f",
      "rule": "Store JWT secrets in environment variables, never in code",
      "category": "security"
    }
  ],
  "antiPatterns": [
    {
      "id": "ap-9c7b3d",
      "pattern": "Using MD5 for password storage",
      "consequence": "Trivially reversible, security vulnerability"
    }
  ],
  "historySnippets": [
    {
      "session": "2025-01-10.jsonl",
      "summary": "Implemented OAuth2 flow with refresh tokens"
    }
  ],
  "suggestedCassQueries": [
    "authentication error handling",
    "JWT refresh token"
  ]
}`}
          language="json"
        />

        <TipBox variant="tip">
          Reference rule IDs in your work. For example: &quot;Following b-8f3a2c, using bcrypt with
          cost 12...&quot;
        </TipBox>
      </Section>

      <Divider />

      {/* The Protocol */}
      <Section title="The Memory Protocol" icon={<Zap className="h-5 w-5" />} delay={0.35}>
        <StepList
          steps={[
            {
              title: "Start",
              description: 'Run cm context "<task>" --json before non-trivial work',
            },
            {
              title: "Work",
              description: 'Reference rule IDs when following them (e.g., "Following b-8f3a2c...")',
            },
            { title: "Feedback", description: "Leave inline comments when rules help or hurt" },
            {
              title: "End",
              description: "Just finish your work. Learning happens automatically.",
            },
          ]}
        />

        <CodeBlock
          code={`// Feedback format in code:
// [cass: helpful b-8f3a2c] - bcrypt recommendation prevented weak hashing
// [cass: harmful b-xyz123] - this rule didn't apply to async context`}
          language="typescript"
        />
      </Section>

      <Divider />

      {/* Rule Categories */}
      <Section title="Rule Categories" icon={<FileText className="h-5 w-5" />} delay={0.4}>
        <dl className="divide-y divide-border border-y border-border">
          {RULE_CATEGORIES.map(([name, description]) => (
            <div
              key={name}
              className="grid grid-cols-[8.5rem_minmax(0,1fr)] items-baseline gap-x-4 py-3"
            >
              <dt className="font-mono text-sm text-foreground">{name}</dt>
              <dd className="text-[0.9375rem] text-muted-foreground">{description}</dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Best Practices */}
      <Section title="Best Practices" icon={<CheckCircle className="h-5 w-5" />} delay={0.45}>
        <dl className="divide-y divide-border border-y border-border">
          {BEST_PRACTICES.map(([title, description]) => (
            <div key={title} className="grid gap-x-8 gap-y-1 py-3.5 sm:grid-cols-2">
              <dt className="font-semibold leading-snug text-foreground">{title}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">
                {description}
              </dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now" icon={<Terminal className="h-5 w-5" />} delay={0.5}>
        <CodeBlock
          code={`# Check your playbook status
$ cm onboard status

# Get context for your current task
$ cm context "refactor database queries" --json

# See what sessions need analysis
$ cm onboard sample --fill-gaps`}
          showLineNumbers
        />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE MEMORY PIPELINE - Sessions in, rules out, rules back by task
// =============================================================================

interface SessionCard {
  id: string;
  date: string;
  topic: string;
}

interface MemoryRule {
  id: string;
  rule: string;
  category: "code" | "debug" | "arch" | "team";
  sourceSessions: string[];
  isNew: boolean;
}

interface QueryExample {
  label: string;
  query: string;
  matchingRules: string[];
  scores: Record<string, number>;
}

const SESSION_DATA: SessionCard[] = [
  { id: "s1", date: "Mar 10", topic: "Fix auth token refresh loop" },
  { id: "s2", date: "Mar 9", topic: "Refactor DB connection pool" },
  { id: "s3", date: "Mar 8", topic: "Add rate limiting middleware" },
  { id: "s4", date: "Mar 7", topic: "Migrate to TypeScript strict" },
  { id: "s5", date: "Mar 5", topic: "Setup CI/CD pipeline" },
  { id: "s6", date: "Mar 3", topic: "Debug memory leak in worker" },
  { id: "s7", date: "Mar 1", topic: "Implement caching layer" },
  { id: "s8", date: "Feb 28", topic: "Code review standards doc" },
];

const MEMORY_RULES: MemoryRule[] = [
  {
    id: "r1",
    rule: "Always use connection pooling with max 20 connections",
    category: "code",
    sourceSessions: ["s2", "s7"],
    isNew: false,
  },
  {
    id: "r2",
    rule: "Check for circular refs before debugging memory leaks",
    category: "debug",
    sourceSessions: ["s6"],
    isNew: false,
  },
  {
    id: "r3",
    rule: "Rate limiters need both IP and user-level buckets",
    category: "arch",
    sourceSessions: ["s3"],
    isNew: false,
  },
  {
    id: "r4",
    rule: "Use strict: true in tsconfig from project start",
    category: "code",
    sourceSessions: ["s4"],
    isNew: false,
  },
  {
    id: "r5",
    rule: "Token refresh needs mutex to prevent race conditions",
    category: "debug",
    sourceSessions: ["s1"],
    isNew: true,
  },
  {
    id: "r6",
    rule: "CI must run type-check before tests to fail fast",
    category: "arch",
    sourceSessions: ["s5"],
    isNew: false,
  },
  {
    id: "r7",
    rule: "PRs need at least one approval plus passing CI",
    category: "team",
    sourceSessions: ["s8"],
    isNew: false,
  },
  {
    id: "r8",
    rule: "Cache invalidation via TTL + event-driven hybrid",
    category: "arch",
    sourceSessions: ["s7", "s2"],
    isNew: true,
  },
];

const RULE_GROUPS = [
  { category: "code", label: "Code Patterns" },
  { category: "debug", label: "Debugging Tips" },
  { category: "arch", label: "Architecture Rules" },
  { category: "team", label: "Team Preferences" },
] as const;

const QUERY_EXAMPLES: QueryExample[] = [
  {
    label: "Fix database timeout",
    query: "fix database timeout",
    matchingRules: ["r1", "r8"],
    scores: { r1: 0.94, r8: 0.72 },
  },
  {
    label: "Debug memory issue",
    query: "debug memory issue",
    matchingRules: ["r2", "r5"],
    scores: { r2: 0.97, r5: 0.61 },
  },
  {
    label: "Setup new project",
    query: "setup new project",
    matchingRules: ["r4", "r6", "r7"],
    scores: { r4: 0.88, r6: 0.82, r7: 0.65 },
  },
];

const PROCESSING_STAGES = ["Extract", "Correlate", "Synthesize", "Store"] as const;

function InteractiveMemoryPipeline() {
  const [selectedSession, setSelectedSession] = useState<string | null>(null);
  const [activeQuery, setActiveQuery] = useState<QueryExample | null>(null);
  const [processingStage, setProcessingStage] = useState(-1);
  const [isAutoPlaying, setIsAutoPlaying] = useState(false);
  const [feedingSession, setFeedingSession] = useState<string | null>(null);
  const [glowingRules, setGlowingRules] = useState<Set<string>>(new Set());
  const autoPlayTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const autoPlayTimersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const clearAutoPlayTimers = useCallback(() => {
    for (const t of autoPlayTimersRef.current) clearTimeout(t);
    autoPlayTimersRef.current = [];
    if (autoPlayTimerRef.current) {
      clearTimeout(autoPlayTimerRef.current);
      autoPlayTimerRef.current = null;
    }
  }, []);

  // Auto-play demo flow
  useEffect(() => {
    if (!isAutoPlaying) {
      clearAutoPlayTimers();
      return;
    }
    clearAutoPlayTimers();

    const schedule = (fn: () => void, delay: number) => {
      const t = setTimeout(fn, delay);
      autoPlayTimersRef.current.push(t);
      autoPlayTimerRef.current = t;
      return t;
    };

    // Step 1: Select a session
    schedule(() => {
      setSelectedSession("s1");
      setFeedingSession("s1");

      // Step 2: Processing stages
      schedule(() => {
        setProcessingStage(0);
        schedule(() => {
          setProcessingStage(1);
          schedule(() => {
            setProcessingStage(2);
            schedule(() => {
              setProcessingStage(3);

              // Step 3: The new rule appears
              schedule(() => {
                setFeedingSession(null);
                setGlowingRules(new Set(["r5"]));
                setProcessingStage(-1);

                // Step 4: Query demonstration
                schedule(() => {
                  setSelectedSession(null);
                  setActiveQuery(QUERY_EXAMPLES[0]);
                  setGlowingRules(new Set());

                  // Step 5: Reset
                  schedule(() => {
                    setActiveQuery(null);
                    setIsAutoPlaying(false);
                  }, 3000);
                }, 2500);
              }, 1200);
            }, 800);
          }, 800);
        }, 800);
      }, 1200);
    }, 600);

    return clearAutoPlayTimers;
  }, [isAutoPlaying, clearAutoPlayTimers]);

  const handleSessionClick = useCallback(
    (sessionId: string) => {
      if (isAutoPlaying) return;
      setSelectedSession((prev) => (prev === sessionId ? null : sessionId));
      setActiveQuery(null);
    },
    [isAutoPlaying],
  );

  const handleQueryClick = useCallback(
    (example: QueryExample) => {
      if (isAutoPlaying) return;
      setActiveQuery((prev) => (prev?.label === example.label ? null : example));
      setSelectedSession(null);
      setGlowingRules(new Set());
    },
    [isAutoPlaying],
  );

  const toggleAutoPlay = useCallback(() => {
    if (isAutoPlaying) {
      clearAutoPlayTimers();
      setIsAutoPlaying(false);
      setSelectedSession(null);
      setFeedingSession(null);
      setProcessingStage(-1);
      setGlowingRules(new Set());
      setActiveQuery(null);
    } else {
      setIsAutoPlaying(true);
      // Removed broken condition and comment since auto-play handles starting its own sequence based on state
    }
  }, [isAutoPlaying, clearAutoPlayTimers]);

  const highlightedRuleIds = activeQuery
    ? new Set(activeQuery.matchingRules)
    : selectedSession
      ? new Set(
          MEMORY_RULES.filter((r) => r.sourceSessions.includes(selectedSession)).map((r) => r.id),
        )
      : new Set<string>();

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex items-center justify-between gap-4 border-b border-border py-2 pl-4 pr-2 sm:pl-5">
        <h3 className="font-mono text-sm font-bold text-foreground">Memory System Dashboard</h3>
        <Button variant="outline" disableMotion onClick={toggleAutoPlay}>
          {isAutoPlaying ? <Pause aria-hidden="true" /> : <Play aria-hidden="true" />}
          {isAutoPlaying ? "Stop Demo" : "Auto Demo"}
        </Button>
      </div>

      <div className="divide-y divide-border lg:grid lg:grid-cols-[minmax(0,1fr)_10rem_minmax(0,1.15fr)] lg:divide-x lg:divide-y-0">
        <MemorySessionArchive
          sessions={SESSION_DATA}
          selectedSession={selectedSession}
          feedingSession={feedingSession}
          onSessionClick={handleSessionClick}
        />
        <MemoryAnalysisEngine
          processingStage={processingStage}
          feedingSession={feedingSession}
          sessions={SESSION_DATA}
        />
        <MemoryRuleBank
          rules={MEMORY_RULES}
          highlightedRuleIds={highlightedRuleIds}
          glowingRules={glowingRules}
          activeQuery={activeQuery}
          selectedSession={selectedSession}
        />
      </div>

      <MemoryContextQuery
        examples={QUERY_EXAMPLES}
        activeQuery={activeQuery}
        onQueryClick={handleQueryClick}
      />
    </div>
  );
}

function PanelHeader({ title, note }: { title: string; note?: string }) {
  return (
    <p className="flex items-baseline justify-between gap-2 px-4 pb-2 pt-4 text-sm">
      <span className="font-semibold text-foreground">{title}</span>
      {note && <span className="text-xs text-muted-foreground">{note}</span>}
    </p>
  );
}

// =============================================================================
// SESSION ARCHIVE PANEL
// =============================================================================
function MemorySessionArchive({
  sessions,
  selectedSession,
  feedingSession,
  onSessionClick,
}: {
  sessions: SessionCard[];
  selectedSession: string | null;
  feedingSession: string | null;
  onSessionClick: (id: string) => void;
}) {
  return (
    <div className="min-w-0 pb-2">
      <PanelHeader title="Session Archive" note={`${sessions.length} sessions`} />
      <div className="max-h-[280px] overflow-y-auto lg:max-h-[400px]">
        {sessions.map((session) => {
          const isSelected = selectedSession === session.id;
          const isFeeding = feedingSession === session.id;

          return (
            <button
              key={session.id}
              type="button"
              aria-pressed={isSelected}
              onClick={() => onSessionClick(session.id)}
              className={cn(
                "flex min-h-11 w-full items-center gap-2 px-4 py-1.5 text-left text-xs leading-snug transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                isSelected ? "bg-muted text-foreground" : "text-secondary-foreground hover:bg-muted",
              )}
            >
              <span className="min-w-0 flex-1">
                <span className="block">{session.topic}</span>
                <span className="block text-muted-foreground">{session.date}</span>
              </span>
              {(isSelected || isFeeding) && (
                <ChevronRight className="size-4 shrink-0 text-primary" aria-hidden="true" />
              )}
            </button>
          );
        })}
      </div>
    </div>
  );
}

// =============================================================================
// ANALYSIS ENGINE PANEL
// =============================================================================
function MemoryAnalysisEngine({
  processingStage,
  feedingSession,
  sessions,
}: {
  processingStage: number;
  feedingSession: string | null;
  sessions: SessionCard[];
}) {
  const isProcessing = processingStage >= 0;
  const feedSession = feedingSession ? sessions.find((s) => s.id === feedingSession) : null;

  return (
    <div className="min-w-0 pb-4">
      <PanelHeader title="Analysis Engine" />
      <ol className="grid grid-cols-2 gap-x-4 px-4 text-sm lg:grid-cols-1">
        {PROCESSING_STAGES.map((stage, idx) => {
          const isActive = processingStage === idx;
          const isDone = processingStage > idx;

          return (
            <li
              key={stage}
              className={cn(
                "flex items-center gap-2 py-1.5",
                isActive
                  ? "font-semibold text-primary"
                  : isDone
                    ? "text-foreground"
                    : "text-muted-foreground",
              )}
            >
              <span className="flex w-4 shrink-0 justify-center font-mono text-xs" aria-hidden="true">
                {isDone ? <Check className="size-4 text-green" /> : idx + 1}
              </span>
              {stage}
            </li>
          );
        })}
      </ol>
      <p className="mt-2 px-4 text-xs leading-relaxed text-muted-foreground lg:min-h-[6rem]">
        {isProcessing && <span className="block text-amber">Processing...</span>}
        {feedSession
          ? feedSession.topic
          : !isProcessing && "Click a session or run auto-demo to see analysis"}
      </p>
    </div>
  );
}

// =============================================================================
// MEMORY RULE BANK PANEL
// =============================================================================
function MemoryRuleBank({
  rules,
  highlightedRuleIds,
  glowingRules,
  activeQuery,
  selectedSession,
}: {
  rules: MemoryRule[];
  highlightedRuleIds: Set<string>;
  glowingRules: Set<string>;
  activeQuery: QueryExample | null;
  selectedSession: string | null;
}) {
  return (
    <div className="min-w-0">
      <PanelHeader title="Memory Bank" note={`${rules.length} rules`} />
      <div
        className="max-h-[280px] space-y-3 overflow-y-auto pb-4 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring lg:max-h-[400px]"
        tabIndex={0}
        role="region"
        aria-label="Memory bank rules (scrollable)"
      >
        {RULE_GROUPS.map(({ category, label }) => (
          <div key={category}>
            <p className="px-4 py-1 text-xs text-muted-foreground">{label}</p>
            <ul>
              {rules
                .filter((r) => r.category === category)
                .map((rule) => {
                  const isHighlighted = highlightedRuleIds.has(rule.id);
                  const isGlowing = glowingRules.has(rule.id);
                  const score = activeQuery?.scores[rule.id];

                  return (
                    <li
                      key={rule.id}
                      className={cn(
                        "border-l-2 py-1.5 pl-3.5 pr-4 text-xs leading-snug transition-colors",
                        isHighlighted
                          ? "border-primary bg-muted text-foreground"
                          : "border-transparent text-secondary-foreground",
                      )}
                    >
                      {rule.rule}
                      {rule.isNew && isGlowing && (
                        <span className="ml-2 font-semibold text-green">New</span>
                      )}

                      {/* Where the rule came from */}
                      {isHighlighted && selectedSession && (
                        <span className="mt-0.5 block text-muted-foreground">
                          from:{" "}
                          <span className="font-mono">{rule.sourceSessions.join(", ")}</span>
                        </span>
                      )}

                      {/* Relevance score */}
                      {score !== undefined && (
                        <span className="mt-1 flex items-center gap-2">
                          <span className="h-1 flex-1 overflow-hidden rounded-full bg-border">
                            <span
                              className="block h-full rounded-full bg-primary"
                              style={{ width: `${score * 100}%` }}
                            />
                          </span>
                          <span className="font-mono text-primary">{Math.round(score * 100)}%</span>
                        </span>
                      )}
                    </li>
                  );
                })}
            </ul>
          </div>
        ))}
      </div>
    </div>
  );
}

// =============================================================================
// CONTEXT QUERY BAR
// =============================================================================
function MemoryContextQuery({
  examples,
  activeQuery,
  onQueryClick,
}: {
  examples: QueryExample[];
  activeQuery: QueryExample | null;
  onQueryClick: (example: QueryExample) => void;
}) {
  return (
    <div className="border-t border-border px-4 py-4 sm:px-5">
      <p className="flex items-start gap-2 text-sm text-muted-foreground">
        <Search className="mt-0.5 size-4 shrink-0" aria-hidden="true" />
        <span className={cn("min-w-0 flex-1", activeQuery && "text-foreground")}>
          {activeQuery ? activeQuery.query : "Describe your task to find relevant memories..."}
        </span>
        {activeQuery && (
          <span className="shrink-0 text-green">{activeQuery.matchingRules.length} matches</span>
        )}
      </p>

      <div className="mt-3 flex flex-wrap gap-2">
        {examples.map((example) => {
          const isActive = activeQuery?.label === example.label;

          return (
            <button
              key={example.label}
              type="button"
              aria-pressed={isActive}
              onClick={() => onQueryClick(example)}
              className={cn(
                "min-h-11 rounded-md border px-3 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
                isActive
                  ? "border-primary text-primary"
                  : "border-border text-muted-foreground hover:bg-muted hover:text-foreground",
              )}
            >
              {example.label}
            </button>
          );
        })}
      </div>
    </div>
  );
}
