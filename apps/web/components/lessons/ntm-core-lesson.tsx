"use client";

import { CheckCircle2, ChevronLeft, ChevronRight, Circle, Loader2, Pause, Play } from "lucide-react";
import { Fragment, type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { cn, handleHorizontalScrollKeyDown } from "@/lib/utils";
import { useInView } from "@/components/motion";
import {
  BulletList,
  CodeBlock,
  Divider,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  StepList,
  TipBox,
} from "./lesson-components";

export function NtmCoreLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Use NTM (Named Tmux Manager) to orchestrate agents.</GoalBanner>

      {/* What Is NTM */}
      <Section title="What Is NTM?">
        <Paragraph>
          NTM is your <Highlight>command center</Highlight> for managing multiple coding agents. It
          creates organized tmux sessions with dedicated panes for each agent.
        </Paragraph>

        <InteractiveNtmOrchestrator />
      </Section>

      <Divider />

      {/* The NTM Tutorial */}
      <Section title="The NTM Tutorial">
        <Paragraph>NTM has a built-in tutorial. Start it now:</Paragraph>
        <CodeBlock code="ntm tutorial" />
        <Paragraph>This will walk you through the basics interactively.</Paragraph>
      </Section>

      <Divider />

      {/* Essential NTM Commands */}
      <Section title="Essential NTM Commands">
        <div className="space-y-10">
          <CommandSection
            title="Check Dependencies"
            code="ntm deps -v"
            description="Verifies all required tools are installed."
          />

          <CommandSection
            title="Create a Project Session"
            code="ntm spawn myproject --cc=2 --cod=1 --agy=1"
            description="Creates a tmux session with multiple agent panes."
          >
            <BulletList
              items={[
                "2 Claude Code panes",
                "1 Codex pane",
                "1 Antigravity pane",
                'Session: "myproject"',
              ]}
            />
          </CommandSection>

          <CommandSection
            title="List Sessions"
            code="ntm list"
            description="See all running NTM sessions."
          />

          <CommandSection
            title="Attach to a Session"
            code="ntm attach myproject"
            description="Jump into an existing session to see agent output."
          />

          <CommandSection
            title="Send a Command to All Agents"
            code='ntm send myproject "Analyze this codebase and summarize what it does"'
            description="This sends the same prompt to every agent in the session."
          />

          <TipBox variant="warning">
            If <Highlight>ntm send</Highlight> fails with a CASS error (for example: “unrecognized
            subcommand &apos;robot&apos;”), bypass duplicate-checking:
            <div className="mt-4 space-y-3">
              <CodeBlock code='ntm send myproject --no-cass-check "Analyze this codebase and summarize what it does"' />
              <CodeBlock code='ntm --robot-send myproject --msg "Analyze this codebase and summarize what it does"' />
            </div>
          </TipBox>

          <CommandSection
            title="Send to Specific Agent Type"
            code={`ntm send myproject --cc "Focus on the API layer"
ntm send myproject --cod "Focus on the frontend"`}
            description="Target specific agent types with different tasks."
          />
        </div>
      </Section>

      <Divider />

      {/* The Power of NTM */}
      <Section title="The Power of NTM">
        <Paragraph>Imagine this workflow:</Paragraph>

        <StepList
          steps={[
            { title: "Spawn a session with multiple agents" },
            { title: "Send a high-level task to all of them" },
            { title: "Each agent works in parallel" },
            { title: "Compare their solutions" },
            { title: "Take the best parts from each" },
          ]}
        />

        <TipBox variant="info">
          This is what multi-agent development gives you: different perspectives working in
          parallel.
        </TipBox>
      </Section>

      <Divider />

      {/* Quick Session Template */}
      <Section title="Quick Session Template">
        <Paragraph>For a typical project:</Paragraph>

        <CodeBlock code="ntm spawn myproject --cc=2 --cod=1 --agy=1" />

        <div>
          <h3 className="mb-3 font-semibold text-foreground">Why this ratio?</h3>
          <dl className="divide-y divide-border border-y border-border">
            <RatioItem
              count="2"
              name="Claude"
              reason="Great for architecture and complex reasoning"
            />
            <RatioItem count="1" name="Codex" reason="Fast iteration and testing" />
            <RatioItem
              count="1"
              name="Antigravity"
              reason="Different perspective from Gemini 4 Neon (XHigh), good for docs"
            />
          </dl>
        </div>
      </Section>

      <Divider />

      {/* Session Navigation */}
      <Section title="Session Navigation">
        <Paragraph>Once inside an NTM session:</Paragraph>

        <KeyboardShortcutTable
          shortcuts={[
            { keys: ["Ctrl+a", "n"], action: "Next window" },
            { keys: ["Ctrl+a", "p"], action: "Previous window" },
            { keys: ["Ctrl+a", "h/j/k/l"], action: "Move between panes" },
            { keys: ["Ctrl+a", "z"], action: "Zoom current pane" },
          ]}
        />
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now">
        <CodeBlock
          code={`# Create a test session
$ ntm spawn test-session --cc=1

# List sessions
$ ntm list

# Send a simple task
$ ntm send test-session "Say hello and confirm you're working"

# Attach to see the result
$ ntm attach test-session`}
          showLineNumbers
        />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE NTM ORCHESTRATOR - One spawn command, drawn as the tmux window it opens
// =============================================================================

interface AgentPane {
  id: string;
  name: string;
  model: string;
  /** The part of the spawn command that opens this pane. */
  flag: string;
  /** The same three colours the home page gives these agents. */
  tone: string;
  spawnStep: number; // which step this pane spawns at
  terminalLines: string[];
}

type AgentStatus = "idle" | "working" | "done";

const AGENTS: AgentPane[] = [
  {
    id: "cc1",
    name: "Claude-1",
    model: "claude-opus-5-6",
    flag: "--cc=2",
    tone: "text-amber",
    spawnStep: 1,
    terminalLines: [
      "$ claude --model opus",
      "Analyzing codebase...",
      "Found 147 source files",
      "Mapping dependencies...",
      "Drafting architecture...",
      "Writing summary report...",
    ],
  },
  {
    id: "cc2",
    name: "Claude-2",
    model: "claude-opus-5-6",
    flag: "--cc=2",
    tone: "text-amber",
    spawnStep: 2,
    terminalLines: [
      "$ claude --model opus",
      "Scanning test coverage...",
      "Running static checks...",
      "Checking type safety...",
      "Auditing error paths...",
      "Compiling review notes...",
    ],
  },
  {
    id: "cod1",
    name: "Codex",
    model: "gpt-6.3-astra",
    flag: "--cod=1",
    tone: "text-green",
    spawnStep: 3,
    terminalLines: [
      "$ codex -m gpt-6.3-astra",
      "Linting source files...",
      "Auto-fixing 23 issues...",
      "Optimizing imports...",
      "Running formatter...",
      "All checks passing",
    ],
  },
  {
    id: "agy1",
    name: "Antigravity",
    model: "Gemini 4 Neon (XHigh)",
    flag: "--agy=1",
    tone: "text-primary",
    spawnStep: 4,
    terminalLines: [
      "$ agy",
      "Reading documentation...",
      "Cross-referencing APIs...",
      "Generating type stubs...",
      "Adding integration tests",
      "Documentation complete",
    ],
  },
];

const TOTAL_STEPS = 8;

const BROADCAST_PROMPT = "Analyze this codebase";

const STEP_COMMANDS: Record<number, string> = {
  0: "ntm spawn myproject --cc=2 --cod=1 --agy=1",
  1: "Spawning Claude-1 (claude-opus-5-6)...",
  2: "Spawning Claude-2 (claude-opus-5-6)...",
  3: "Spawning Codex (gpt-6.3-astra)...",
  4: "Spawning Antigravity: Gemini 4 Neon (XHigh)...",
  5: `ntm send myproject "${BROADCAST_PROMPT}"`,
  6: "Agents working in parallel...",
  7: "All agents complete",
};

const STEP_DURATIONS: Record<number, number> = {
  0: 1600,
  1: 1400,
  2: 1400,
  3: 1400,
  4: 1400,
  5: 1800,
  6: 3000,
  7: 2000,
};

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

function InteractiveNtmOrchestrator() {
  const [step, setStep] = useState(0);
  const [playing, setPlaying] = useState(false);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { amount: 0.15 });
  const [terminalProgress, setTerminalProgress] = useState<Record<string, number>>({});
  const [progressValues, setProgressValues] = useState<Record<string, number>>({});

  const spawnedCount = useMemo(() => AGENTS.filter((a) => step >= a.spawnStep).length, [step]);

  const showBroadcast = step >= 5;
  const showWorking = step >= 6;
  const showComplete = step >= 7;
  const status: AgentStatus = showComplete ? "done" : showWorking ? "working" : "idle";

  // Terminal text scrolling during working phase
  useEffect(() => {
    if (!showWorking || showComplete || !inView) return;
    const interval = setInterval(() => {
      setTerminalProgress((prev) => {
        const next = { ...prev };
        for (const agent of AGENTS) {
          const current = prev[agent.id] ?? 0;
          if (current < agent.terminalLines.length - 1) {
            next[agent.id] = current + 1;
          }
        }
        return next;
      });
    }, 500);
    return () => clearInterval(interval);
  }, [showWorking, showComplete, inView]);

  // Progress bar animation during working phase
  useEffect(() => {
    if (!showWorking || showComplete || !inView) return;
    const interval = setInterval(() => {
      setProgressValues((prev) => {
        const next = { ...prev };
        for (const agent of AGENTS) {
          const current = prev[agent.id] ?? 0;
          if (current < 95) {
            next[agent.id] = Math.min(current + Math.random() * 15 + 5, 95);
          }
        }
        return next;
      });
    }, 400);
    return () => clearInterval(interval);
  }, [showWorking, showComplete, inView]);

  // Reset terminal progress when going backwards
  useEffect(() => {
    if (step < 6) {
      const t = setTimeout(() => {
        setTerminalProgress({});
        setProgressValues({});
      }, 0);
      return () => clearTimeout(t);
    }
  }, [step]);

  // Auto-play timer
  useEffect(() => {
    if (!playing) return;
    const duration = STEP_DURATIONS[step] ?? 1800;
    timerRef.current = setTimeout(() => {
      setStep((s) => {
        const next = s + 1;
        if (next >= TOTAL_STEPS) {
          // Use setTimeout to avoid synchronous setState in the updater
          setTimeout(() => setPlaying(false), 0);
          return TOTAL_STEPS - 1;
        }
        return next;
      });
    }, duration);
    return () => {
      if (timerRef.current) clearTimeout(timerRef.current);
    };
  }, [playing, step]);

  const goNext = useCallback(() => {
    setPlaying(false);
    setStep((s) => Math.min(s + 1, TOTAL_STEPS - 1));
  }, []);

  const goPrev = useCallback(() => {
    setPlaying(false);
    setStep((s) => Math.max(s - 1, 0));
  }, []);

  const togglePlay = useCallback(() => {
    setStep((currentStep) => {
      if (currentStep >= TOTAL_STEPS - 1) {
        setTimeout(() => setPlaying(true), 0);
        return 0;
      }
      setTimeout(() => setPlaying((p) => !p), 0);
      return currentStep;
    });
  }, []);

  const goToStep = useCallback((i: number) => {
    setPlaying(false);
    setStep(i);
  }, []);

  const isCommand = step === 0 || step === 5;

  return (
    <div ref={ref} className="overflow-hidden rounded-lg border border-border bg-card">
      {/* What was typed, or what NTM is reporting */}
      <p className="flex min-h-[4.25rem] items-start gap-2.5 px-4 pt-4 font-mono text-[0.8125rem] leading-6 text-foreground sm:min-h-0 sm:px-5">
        {isCommand ? (
          <span className="select-none text-green">$</span>
        ) : showComplete ? (
          <CheckCircle2 className="mt-1 size-4 shrink-0 text-green" aria-hidden="true" />
        ) : (
          <span className="select-none text-muted-foreground">›</span>
        )}
        {/* Word by word, so a line never breaks inside a flag's leading dashes. */}
        <span className="min-w-0">
          {STEP_COMMANDS[step].split(" ").map((word, i) => (
            <Fragment key={i}>
              <span className="whitespace-nowrap">{word}</span>{" "}
            </Fragment>
          ))}
        </span>
      </p>

      {/* Controls */}
      <div className="flex flex-wrap items-center gap-x-6 gap-y-3 px-4 py-4 sm:px-5">
        <div className="grid w-full grid-cols-3 gap-2 sm:w-auto">
          <button
            type="button"
            onClick={goPrev}
            disabled={step === 0}
            className={CONTROL_BUTTON}
            aria-label="Previous step"
          >
            <ChevronLeft className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={togglePlay}
            className={cn(
              CONTROL_BUTTON,
              "border-primary bg-primary text-primary-foreground hover:bg-primary/90",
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
            onClick={goNext}
            disabled={step >= TOTAL_STEPS - 1}
            className={CONTROL_BUTTON}
            aria-label="Next step"
          >
            <ChevronRight className="size-4" aria-hidden="true" />
          </button>
        </div>

        <div className="grid grid-cols-8 gap-1 max-sm:w-full sm:flex-1">
          {Array.from({ length: TOTAL_STEPS }).map((_, i) => (
            <button
              key={i}
              type="button"
              onClick={() => goToStep(i)}
              aria-label={`Go to step ${i + 1}: ${STEP_COMMANDS[i]}`}
              aria-current={i === step ? "step" : undefined}
              className={cn(
                "min-h-11 border-b-2 font-mono text-sm transition-colors hover:text-foreground focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
                i === step
                  ? "border-primary text-primary hover:text-primary"
                  : i < step
                    ? "border-muted-foreground text-foreground"
                    : "border-border text-muted-foreground",
              )}
            >
              {i + 1}
            </button>
          ))}
        </div>
      </div>

      {/* The tmux window. It keeps two readable columns, so a narrow container
          scrolls it sideways instead of shrinking the panes. */}
      <div
        className="scroll-fade overflow-x-auto border-t border-border bg-background focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
        tabIndex={0}
        role="region"
        aria-label="NTM cockpit diagram (scrolls sideways on small screens)"
        onKeyDown={handleHorizontalScrollKeyDown}
      >
        <div className="min-w-[29rem] font-mono text-xs leading-5">
          <p className="flex items-center gap-4 bg-muted px-4 py-1.5 sm:justify-between sm:px-5">
            <span>
              <span className="font-bold text-primary">myproject</span>
              <span className="text-muted-foreground max-sm:hidden"> tmux layout</span>
            </span>
            <span className="text-muted-foreground">
              {spawnedCount === 0
                ? "No agents spawned yet"
                : `${spawnedCount} of ${AGENTS.length} panes`}
            </span>
          </p>
          <div className="grid grid-cols-2">
            {AGENTS.map((agent, i) => (
              <OrchestratorPane
                key={agent.id}
                agent={agent}
                spawned={step >= agent.spawnStep}
                status={status}
                promptSent={showBroadcast}
                line={
                  showComplete ? agent.terminalLines.length - 1 : (terminalProgress[agent.id] ?? 0)
                }
                progress={showComplete ? 100 : (progressValues[agent.id] ?? 0)}
                className={cn(i % 2 === 1 && "border-l", i > 1 && "border-t")}
              />
            ))}
          </div>
        </div>
      </div>

      {/* A phone shows one and a half panes at a time, so it also gets the list. */}
      <ul className="grid grid-cols-2 gap-x-4 gap-y-1.5 border-t border-border px-4 py-3 text-sm sm:hidden">
        {AGENTS.map((agent) => (
          <li key={agent.id} className="flex items-center gap-2 text-secondary-foreground">
            <StatusIcon spawned={step >= agent.spawnStep} status={status} />
            {agent.name}
          </li>
        ))}
      </ul>
    </div>
  );
}

function StatusIcon({ spawned, status }: { spawned: boolean; status: AgentStatus }) {
  if (spawned && status === "done") {
    return <CheckCircle2 className="size-3.5 shrink-0 text-green" aria-hidden="true" />;
  }
  if (spawned && status === "working") {
    return (
      <Loader2
        className="size-3.5 shrink-0 animate-spin text-amber motion-reduce:animate-none"
        aria-hidden="true"
      />
    );
  }
  return (
    <Circle
      className={cn("size-3.5 shrink-0", spawned ? "text-foreground" : "text-muted-foreground")}
      aria-hidden="true"
    />
  );
}

function OrchestratorPane({
  agent,
  spawned,
  status,
  promptSent,
  line,
  progress,
  className,
}: {
  agent: AgentPane;
  spawned: boolean;
  status: AgentStatus;
  promptSent: boolean;
  line: number;
  progress: number;
  className?: string;
}) {
  const running = status === "working" || status === "done";

  return (
    <div className={cn("flex h-40 min-w-0 flex-col border-border px-4 py-3 sm:px-5", className)}>
      <p className="flex items-center justify-between gap-2">
        <span className={cn("font-bold", spawned ? agent.tone : "text-muted-foreground")}>
          {agent.name}
        </span>
        {spawned && <StatusIcon spawned status={status} />}
      </p>
      <p className="truncate text-muted-foreground">{agent.model}</p>

      <div className="mt-2 flex-1 text-muted-foreground">
        {!spawned ? (
          <p>
            Opened by <span className="text-foreground">{agent.flag}</span>
          </p>
        ) : !running ? (
          <>
            {promptSent && <p className="truncate text-foreground">› {BROADCAST_PROMPT}</p>}
            <p>{promptSent ? "Prompt received" : "Waiting for task..."}</p>
          </>
        ) : (
          agent.terminalLines.slice(Math.max(0, line - 2), line + 1).map((text, i, shown) => (
            <p
              key={text}
              className={cn("truncate", i === shown.length - 1 && "text-foreground")}
            >
              {text}
            </p>
          ))
        )}
      </div>

      {spawned && running && (
        <p className="flex items-center gap-3">
          <span className="h-1 flex-1 overflow-hidden rounded-full bg-muted">
            <span
              className={cn(
                "block h-full w-[var(--pane-progress)] transition-[width] duration-300 motion-reduce:transition-none",
                status === "done" ? "bg-green" : "bg-amber",
              )}
              style={{ "--pane-progress": `${progress}%` } as React.CSSProperties}
            />
          </span>
          <span className={cn("text-right", status === "done" ? "text-green" : "text-foreground")}>
            {status === "done" ? "Done 100%" : `${Math.round(progress)}%`}
          </span>
        </p>
      )}
    </div>
  );
}

// =============================================================================
// STATIC BLOCKS
// =============================================================================
function CommandSection({
  title,
  code,
  description,
  children,
}: {
  title: string;
  code: string;
  description: string;
  children?: ReactNode;
}) {
  return (
    <div className="space-y-3">
      <h3 className="text-lg font-semibold leading-snug text-foreground">{title}</h3>
      <CodeBlock code={code} />
      <p className="max-w-[65ch] text-[0.9375rem] leading-relaxed text-muted-foreground">
        {description}
      </p>
      {children}
    </div>
  );
}

function RatioItem({ count, name, reason }: { count: string; name: string; reason: string }) {
  return (
    <div className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[10rem_minmax(0,1fr)] sm:items-baseline">
      <dt className="font-semibold text-foreground">
        <span className="mr-3 font-mono font-bold text-primary">{count}</span>
        {name}
      </dt>
      <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground max-sm:pl-6">
        {reason}
      </dd>
    </div>
  );
}

function KeyboardShortcutTable({ shortcuts }: { shortcuts: { keys: string[]; action: string }[] }) {
  return (
    <table className="w-full border-y border-border text-left">
      <thead className="text-sm text-muted-foreground">
        <tr>
          <th scope="col" className="w-1/2 py-2.5 pr-4 font-normal">
            Keys
          </th>
          <th scope="col" className="py-2.5 font-normal">
            Action
          </th>
        </tr>
      </thead>
      <tbody>
        {shortcuts.map((shortcut) => (
          <tr key={shortcut.action} className="border-t border-border">
            <td className="py-2.5 pr-4">
              <span className="flex flex-wrap items-center gap-2">
                {shortcut.keys.map((key, j) => (
                  <span key={key} className="flex items-center gap-2">
                    {j > 0 && <span className="text-sm text-muted-foreground">then</span>}
                    <kbd className="rounded-sm border border-border bg-card px-2 py-1 font-mono text-xs text-foreground">
                      {key}
                    </kbd>
                  </span>
                ))}
              </span>
            </td>
            <td className="py-2.5 text-secondary-foreground">{shortcut.action}</td>
          </tr>
        ))}
      </tbody>
    </table>
  );
}
