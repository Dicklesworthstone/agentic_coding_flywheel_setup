"use client";

import {
  ArrowRight,
  ArrowRightLeft,
  Check,
  ChevronLeft,
  ChevronRight,
  FileText,
  Lightbulb,
  Play,
  Repeat,
  Terminal,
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
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function CasrLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Resume coding sessions across AI providers with Cross-Agent Session Resumer.
      </GoalBanner>

      {/* Section 1: What Is CASR */}
      <Section title="What Is CASR?" icon={<Repeat className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>CASR (Cross-Agent Session Resumer)</Highlight> converts and resumes AI coding
          sessions across different providers. Start a session in Claude Code, continue it in Codex
          CLI, and pick it back up in Gemini CLI without losing context. (Antigravity sessions can
          be read and resumed elsewhere, but agy is not a conversion target.)
        </Paragraph>
        <Paragraph>
          CASR extracts conversation context, code changes, and decisions into a portable format
          that any agent can ingest. This enables provider-hopping when you hit rate limits or want
          a second opinion.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<ArrowRightLeft className="h-5 w-5" />}
            title="Provider Agnostic"
            description="Convert sessions between Claude, Codex, Gemini, and 14 more providers"
          />
          <FeatureCard
            icon={<FileText className="h-5 w-5" />}
            title="Context Preservation"
            description="Decisions, code changes, and rationale carry over"
          />
          <FeatureCard
            icon={<Repeat className="h-5 w-5" />}
            title="Direct Handoff"
            description="Resume mid-task without re-explaining context"
          />
          <FeatureCard
            icon={<Lightbulb className="h-5 w-5" />}
            title="Rate Limit Recovery"
            description="Switch providers instantly when throttled"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            {
              command: "casr list",
              description: "List sessions found for this project (--all for every workspace)",
            },
            {
              command: "casr info <session-id> --peek",
              description: "Inspect a session and its last few turns",
            },
            {
              command: "casr resume cod <session-id>",
              description: "Convert a session and resume it in Codex CLI",
            },
            { command: "casr providers", description: "Show detected providers" },
            { command: "casr --help", description: "Show all options" },
          ]}
        />

        <TipBox>
          Use CASR when you hit a rate limit on one provider and want to continue your work on
          another without losing context.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Common Scenarios */}
      <Section title="Common Scenarios" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <CodeBlock
          code={`# Find the Claude Code session you were working in
casr list --provider claude-code

# Preview the conversion without writing anything
casr resume cod <session-id> --dry-run

# Convert it and resume in Codex CLI
casr resume cod <session-id>

# Target aliases: cc, cod, gmi, cur, cln, aid, amp, gpt, pi, fac, kr, grk, cwb, vib, ocl
# (agy is source-only; opc writes legacy DBs only)`}
        />
      </Section>

      <Divider />

      {/* Section 4: Interactive Session Handoff */}
      <Section
        title="Try a Session Handoff"
        icon={<ArrowRightLeft className="h-5 w-5" />}
        delay={0.35}
      >
        <Paragraph>
          Step through the full session handoff pipeline. An agent session is captured, distilled,
          and injected into a new agent, with the token count at each step.
        </Paragraph>
        <InteractiveSessionHandoff />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE SESSION HANDOFF - one Claude session moved to Codex, step by step
// =============================================================================

interface ScenarioStep {
  id: string;
  label: string;
  shortLabel: string;
  description: string;
  terminalLines: string[];
  tokensBefore: number;
  tokensAfter: number;
}

const SCENARIO_STEPS: ScenarioStep[] = [
  {
    id: "capture",
    label: "Session Discovery",
    shortLabel: "Discover",
    description:
      "CASR discovers the current agent's session on disk: every conversation turn, tool call, file edit, and reasoning trace the provider recorded.",
    terminalLines: [
      "$ casr list --provider claude-code",
      "Scanning session history...",
      "Found 47 conversation turns",
      "Found 12 tool invocations",
      "Found 8 file modifications",
      "Session: 3f9a1c2e (claude-code, ~/projects/auth)",
    ],
    tokensBefore: 128000,
    tokensAfter: 128000,
  },
  {
    id: "extract",
    label: "Context Inspection",
    shortLabel: "Inspect",
    description:
      "Key context is inspected before the handoff: task description, code changes, architectural decisions, and unresolved questions are read from the raw session.",
    terminalLines: [
      "$ casr info 3f9a1c2e --peek",
      "Parsing conversation graph...",
      "Extracting task context... done",
      "Extracting code diffs... 8 files",
      "Extracting decisions... 5 items",
      "Extraction complete: 42KB context",
    ],
    tokensBefore: 128000,
    tokensAfter: 48200,
  },
  {
    id: "distill",
    label: "History Trimming",
    shortLabel: "Trim",
    description:
      "The transferred history is trimmed to fit the target window: tool output is truncated, the oldest turns are dropped first, and the original task plus the most recent history are pinned.",
    terminalLines: [
      "$ casr resume cod 3f9a1c2e --dry-run --max-context-tokens 8000 --max-tool-output 2000",
      "Truncating tool output to 2000 chars...",
      "Dropping oldest turns first...",
      "Pinning original task + recent history",
      "Dropping source reasoning traces...",
      "Would write: 128K -> 8.2K tokens (93.6%)",
    ],
    tokensBefore: 48200,
    tokensAfter: 8200,
  },
  {
    id: "bootstrap",
    label: "New Agent Bootstrap",
    shortLabel: "Bootstrap",
    description:
      "The target provider is checked and the session file is planned. Nothing is written yet; the dry run shows exactly where the converted session will land.",
    terminalLines: [
      "$ casr resume cod 3f9a1c2e --dry-run",
      "Target: Codex CLI (installed)",
      "Planning session file...",
      "Workspace: ~/projects/auth",
      "Would write ~/.codex/sessions/2026/03/12/rollout-3f9a1c2e.jsonl",
      "Dry run complete, nothing written.",
    ],
    tokensBefore: 0,
    tokensAfter: 2100,
  },
  {
    id: "inject",
    label: "Context Injection",
    shortLabel: "Inject",
    description:
      "The converted session is written into the target provider's own session store and the agent is launched on it. The agent now has full awareness of the prior session's work.",
    terminalLines: [
      "$ casr resume cod 3f9a1c2e --enrich",
      "Writing converted session...",
      "Loading task: auth middleware refactor",
      "Loading 8 file contexts...",
      "Loading 5 key decisions...",
      "Context injection complete: 10.3K tokens",
    ],
    tokensBefore: 2100,
    tokensAfter: 10300,
  },
  {
    id: "verify",
    label: "Verification",
    shortLabel: "Verify",
    description:
      "The new agent verifies it understands the handoff by summarizing the task, confirming key decisions, and identifying the next action to take. Ask it, or peek at the converted session.",
    terminalLines: [
      "$ casr info 3f9a1c2e --source cod --peek",
      "Agent confirms task understanding...",
      "Verified: 5/5 decisions acknowledged",
      "Verified: 8/8 files in workspace",
      "Next action: implement PKCE verifier",
      "Handoff verified. Session ready.",
    ],
    tokensBefore: 10300,
    tokensAfter: 10300,
  },
];

const CONTEXT_WINDOW_MAX = 128000;

/** What fills the target's context once the handoff is injected. */
const CONTEXT_PARTS = [
  { label: "sys", share: 20, tone: "bg-muted-foreground" },
  { label: "task+diffs", share: 50, tone: "bg-primary" },
  { label: "decisions", share: 30, tone: "bg-foreground" },
];

function terminalLineTone(line: string): string {
  if (line.startsWith("$")) return "text-foreground";
  return /complete|done|ready|verified|Verified/.test(line)
    ? "text-green"
    : "text-muted-foreground";
}

function InteractiveSessionHandoff() {
  const [currentStep, setCurrentStep] = useState(0);
  const [terminalVisibleLines, setTerminalVisibleLines] = useState(0);
  const [animatedTokens, setAnimatedTokens] = useState(0);
  const [animatedCompressed, setAnimatedCompressed] = useState(0);
  const terminalRef = useRef<HTMLDivElement>(null);
  const animFrameRef = useRef(0);

  const step = SCENARIO_STEPS[currentStep];
  const isLastStep = currentStep === SCENARIO_STEPS.length - 1;

  // Animate terminal lines appearing one by one when step changes
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- restart the line-by-line animation for the new step
    setTerminalVisibleLines(0);
    const totalLines = SCENARIO_STEPS[currentStep].terminalLines.length;
    const timers: ReturnType<typeof setTimeout>[] = [];
    for (let i = 0; i < totalLines; i++) {
      const timer = setTimeout(
        () => {
          setTerminalVisibleLines(i + 1);
        },
        200 + i * 280,
      );
      timers.push(timer);
    }
    return () => {
      timers.forEach(clearTimeout);
    };
  }, [currentStep]);

  // Auto-scroll terminal
  useEffect(() => {
    if (terminalRef.current) {
      terminalRef.current.scrollTop = terminalRef.current.scrollHeight;
    }
  }, [terminalVisibleLines]);

  // Animate token counter
  useEffect(() => {
    const targetTokens = step.tokensBefore;
    const targetCompressed = step.tokensAfter;
    let running = true;
    const duration = 600;
    const t0 = performance.now();
    const startTokens = animatedTokens;
    const startCompressed = animatedCompressed;

    function tick(now: number) {
      if (!running) return;
      const elapsed = now - t0;
      const progress = Math.min(elapsed / duration, 1);
      const ease = 1 - (1 - progress) ** 3;

      setAnimatedTokens(Math.round(startTokens + (targetTokens - startTokens) * ease));
      setAnimatedCompressed(
        Math.round(startCompressed + (targetCompressed - startCompressed) * ease),
      );

      if (progress < 1) {
        animFrameRef.current = requestAnimationFrame(tick);
      }
    }

    animFrameRef.current = requestAnimationFrame(tick);
    return () => {
      running = false;
      cancelAnimationFrame(animFrameRef.current);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [step.tokensBefore, step.tokensAfter]);

  const goNext = useCallback(() => {
    setCurrentStep((prev) => Math.min(prev + 1, SCENARIO_STEPS.length - 1));
  }, []);

  const goPrev = useCallback(() => {
    setCurrentStep((prev) => Math.max(prev - 1, 0));
  }, []);

  // Compression ratio for current step
  const compressionRatio =
    animatedTokens > 0 ? Math.round((1 - animatedCompressed / animatedTokens) * 100) : 0;

  // Context window fill percentage
  const contextFillPct = Math.min((animatedCompressed / CONTEXT_WINDOW_MAX) * 100, 100);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">Session Handoff Pipeline</h3>
      </div>

      {/* Stepper */}
      <div className="grid grid-cols-3 border-b border-border px-1 sm:grid-cols-6 sm:px-2">
        {SCENARIO_STEPS.map((s, i) => {
          const isActive = i === currentStep;
          return (
            <button
              key={s.id}
              type="button"
              onClick={() => setCurrentStep(i)}
              aria-label={`${s.shortLabel}: step ${i + 1}`}
              aria-current={isActive ? "step" : undefined}
              className={cn(
                "flex min-h-11 items-center justify-center gap-1.5 border-b-2 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                isActive
                  ? "border-primary font-semibold text-foreground"
                  : "border-transparent text-muted-foreground hover:text-foreground",
              )}
            >
              {i < currentStep && <Check className="size-3.5 text-green" aria-hidden="true" />}
              {s.shortLabel}
            </button>
          );
        })}
      </div>

      <div className="space-y-5 px-4 py-4 sm:px-5">
        <div>
          <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3">
            <p className="font-semibold text-foreground">
              {step.label}{" "}
              <span className="ml-1 font-mono text-xs font-normal text-muted-foreground">
                {currentStep + 1}/{SCENARIO_STEPS.length}
              </span>
            </p>
            <div className="flex gap-2 max-sm:w-full">
              <Button
                variant="outline"
                disableMotion
                className="max-sm:flex-1"
                onClick={goPrev}
                disabled={currentStep === 0}
              >
                <ChevronLeft aria-hidden="true" />
                Previous
              </Button>
              <Button
                disableMotion
                className="max-sm:flex-1"
                onClick={goNext}
                disabled={isLastStep}
              >
                {isLastStep ? "Complete" : "Next"}
                <ChevronRight aria-hidden="true" />
              </Button>
            </div>
          </div>
          <p className="mt-3 text-sm leading-relaxed text-muted-foreground">{step.description}</p>
        </div>

        <div
          ref={terminalRef}
          className="h-48 overflow-y-auto rounded-md bg-background p-3 font-mono text-xs leading-relaxed [overflow-wrap:anywhere] focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:h-44"
          tabIndex={0}
          role="region"
          aria-label="Terminal output (scrollable)"
        >
          {step.terminalLines.slice(0, terminalVisibleLines).map((line, i) => (
            <p key={`${step.id}-${i}`} className={terminalLineTone(line)}>
              {line.startsWith("$") && <span className="text-muted-foreground">~/project </span>}
              {line}
            </p>
          ))}
          {terminalVisibleLines === step.terminalLines.length && (
            <p className="mt-2 flex items-center gap-1.5 text-green">
              <Check className="size-3.5" aria-hidden="true" />
              Step complete
            </p>
          )}
        </div>

        {/* Where the session is: in the source, in CASR, in the target */}
        <div className="grid grid-cols-[1fr_auto_1.5fr_auto_1fr] items-stretch gap-2 text-center text-sm sm:gap-3">
          <HandoffStop
            name="Claude"
            role="Source"
            tone="text-amber"
            border="border-amber"
            isActive={currentStep <= 2}
          />
          <HandoffArrow reached={currentStep >= 1} />
          <HandoffStop
            name="CASR Archive"
            role={currentStep >= 2 ? "93.6% compressed" : "Extract + Distill"}
            tone="text-foreground"
            border="border-foreground"
            isActive={currentStep >= 1 && currentStep <= 3}
          />
          <HandoffArrow reached={currentStep >= 3} />
          <HandoffStop
            name="Codex"
            role="Target"
            tone="text-green"
            border="border-green"
            isActive={currentStep >= 3}
          />
        </div>

        <div className="grid gap-x-8 gap-y-5 border-t border-border pt-4 text-sm sm:grid-cols-2">
          <div>
            <p className="flex items-baseline justify-between gap-3">
              <span className="font-semibold text-foreground">Token Compression</span>
              <span
                className={cn(
                  "font-mono font-bold",
                  compressionRatio > 80
                    ? "text-green"
                    : compressionRatio > 0
                      ? "text-amber"
                      : "text-muted-foreground",
                )}
              >
                {compressionRatio > 0 ? `${compressionRatio}%` : "--"}
              </span>
            </p>
            <TokenBar label="Input" tokens={animatedTokens} tone="bg-amber" />
            <TokenBar label="Output" tokens={animatedCompressed} tone="bg-green" />
          </div>

          <div>
            <p className="flex items-baseline justify-between gap-3">
              <span className="font-semibold text-foreground">Target Context Window</span>
              <span className="font-mono text-xs text-foreground">
                {contextFillPct > 0 ? `${contextFillPct.toFixed(1)}% used` : "empty"}
              </span>
            </p>
            <div className="mt-3 h-3 bg-border">
              <div className="flex h-full bg-primary" style={{ width: `${contextFillPct}%` }}>
                {currentStep >= 4 &&
                  CONTEXT_PARTS.map((part) => (
                    <span
                      key={part.label}
                      className={part.tone}
                      style={{ width: `${part.share}%` }}
                    />
                  ))}
              </div>
            </div>
            <p className="mt-1 flex justify-between font-mono text-xs text-muted-foreground">
              <span>0K</span>
              <span>128K</span>
            </p>
            {currentStep >= 4 && (
              <p className="mt-1 flex flex-wrap gap-x-4 gap-y-1 text-xs text-muted-foreground">
                {CONTEXT_PARTS.map((part) => (
                  <span key={part.label} className="flex items-center gap-1.5">
                    <span aria-hidden="true" className={cn("size-2", part.tone)} />
                    {part.label}
                  </span>
                ))}
              </p>
            )}
            <p className="mt-2 text-xs text-muted-foreground">
              Handoff uses{" "}
              <span className="font-mono text-foreground">
                {animatedCompressed.toLocaleString()} / {CONTEXT_WINDOW_MAX.toLocaleString()}
              </span>{" "}
              tokens
            </p>
          </div>
        </div>

        {/* Handoff payload */}
        <div className="border-t border-border pt-4 text-sm">
          <p className="font-semibold text-foreground">Handoff Payload</p>
          <dl className="mt-2 grid gap-x-6 gap-y-3 text-muted-foreground sm:grid-cols-3">
            <div>
              <dt className="text-foreground">Task</dt>
              {/* The session's task is known from the start; only the
                  captured files and decisions appear step by step. */}
              <dd>Refactoring auth middleware to support OAuth2 PKCE flow</dd>
            </div>
            <div>
              <dt className="text-foreground">Files ({currentStep >= 1 ? 8 : 0})</dt>
              {currentStep >= 1 && (
                <dd>
                  <span className="font-mono text-xs">middleware.ts, pkce.ts, login.ts</span>, +5
                  more
                </dd>
              )}
            </div>
            <div>
              <dt className="text-foreground">Decisions ({currentStep >= 2 ? 5 : 0})</dt>
              {currentStep >= 2 && (
                <dd>httpOnly cookie storage, Token rotation on use, +3 more decisions</dd>
              )}
            </div>
          </dl>
        </div>
      </div>
    </div>
  );
}

function HandoffStop({
  name,
  role,
  tone,
  border,
  isActive,
}: {
  name: string;
  role: string;
  tone: string;
  border: string;
  isActive: boolean;
}) {
  return (
    <div
      className={cn(
        "rounded-md border px-1 py-2.5 leading-tight transition-colors",
        isActive ? border : "border-border",
      )}
    >
      <p className={cn("font-semibold", isActive ? tone : "text-muted-foreground")}>{name}</p>
      <p className="mt-1 text-xs text-muted-foreground">{role}</p>
    </div>
  );
}

function HandoffArrow({ reached }: { reached: boolean }) {
  return (
    <ArrowRight
      aria-hidden="true"
      className={cn("size-4 self-center", reached ? "text-foreground" : "text-muted-foreground")}
    />
  );
}

function TokenBar({ label, tokens, tone }: { label: string; tokens: number; tone: string }) {
  return (
    <div className="mt-3">
      <p className="flex items-baseline justify-between text-xs text-muted-foreground">
        {label}
        <span className="font-mono text-foreground">{tokens.toLocaleString()}</span>
      </p>
      <div className="mt-1 h-1.5 bg-border">
        <div
          className={cn("h-full", tone)}
          style={{ width: `${Math.min((tokens / CONTEXT_WINDOW_MAX) * 100, 100)}%` }}
        />
      </div>
    </div>
  );
}
