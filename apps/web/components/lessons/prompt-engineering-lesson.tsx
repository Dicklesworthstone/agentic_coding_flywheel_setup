"use client";

import {
  Anchor,
  Brain,
  Check,
  CheckSquare,
  Clock,
  Eye,
  FileText,
  Layers,
  Lightbulb,
  Maximize2,
  Play,
  Plus,
  RotateCcw,
  Target,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, springs, useInView } from "@/components/motion";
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

export function PromptEngineeringLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Master the art of directing AI agents with precision and intention.</GoalBanner>

      {/* Introduction */}
      <Section title="Why Prompting Matters">
        <Paragraph>
          The difference between a mediocre agent session and a brilliant one often comes down to{" "}
          <Highlight>how you direct the agent</Highlight>. This lesson dissects the patterns that
          make prompts effective, drawn from real-world workflows that consistently produce
          excellent results.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Target className="h-5 w-5" />}
              title="Intensity Calibration"
              description="Signal how much attention to allocate"
              gradient="from-primary/20 to-violet-500/20"
            />
            <FeatureCard
              icon={<Maximize2 className="h-5 w-5" />}
              title="Scope Control"
              description="Expand or contract the search space"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Brain className="h-5 w-5" />}
              title="Metacognition"
              description="Force self-verification and reflection"
              gradient="from-amber-500/20 to-orange-500/20"
            />
            <FeatureCard
              icon={<Anchor className="h-5 w-5" />}
              title="Context Anchoring"
              description="Ground behavior in stable references"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Pattern 1: Intensity Calibration */}
      <Section
        title="Pattern 1: Intensity Calibration"
        icon={<Zap className="h-5 w-5" />}
        delay={0.15}
      >
        <Paragraph>
          AI models allocate &quot;compute&quot; based on perceived task importance.{" "}
          <Highlight>Stacked modifiers</Highlight> signal that this task deserves maximum attention:
        </Paragraph>

        <RuledList
          items={[
            { title: "“super carefully”", detail: "Elevates attention above baseline" },
            {
              title: "“super careful, methodical, and critical”",
              detail: "Triple-stacking for maximum precision",
            },
            {
              title: "“systematically and meticulously and intelligently”",
              detail: "Emphasizes both process and quality",
            },
          ]}
        />

        <div className="mt-6">
          <CodeBlock
            code={`# Low intensity (default behavior)
"Check the code for bugs"

# High intensity (elevated attention)
"Do a super careful, methodical, and critical check
with fresh eyes to find any obvious bugs, problems,
errors, issues, silly mistakes, etc. and then
systematically and meticulously and intelligently
correct them."`}
          />
        </div>

        <div className="mt-6">
          <TipBox variant="info">
            These aren&apos;t filler words. They&apos;re <strong>calibration signals</strong> that
            tell the model to allocate more reasoning depth to the task.
          </TipBox>
        </div>

        <div className="mt-6">
          <TipBox variant="tip">
            <strong>Claude Code feature:</strong> The <strong>/effort</strong> command (
            <code>/effort low/medium/high/max</code>) controls how much thinking Claude Code
            allocates to a task. Use <code>/effort max</code> for tasks requiring maximum reasoning
            depth. While it&apos;s a tool-level feature in Claude Code, using intensity words like
            &quot;think deeply&quot; or &quot;reason carefully&quot; can help other agents/models
            allocate more attention to complex tasks as well.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Pattern 2: Scope Control */}
      <Section
        title="Pattern 2: Scope Control"
        icon={<Maximize2 className="h-5 w-5" />}
        delay={0.2}
      >
        <Paragraph>
          Models tend to take shortcuts. Explicit scope directives push against premature narrowing:
        </Paragraph>

        <div className="grid gap-x-10 gap-y-6 md:grid-cols-2">
          <PhraseColumn
            title="Breadth"
            phrases={[
              "take ALL of that",
              "Don't restrict yourself",
              "cast a wider net",
              "comprehensive and granular",
            ]}
          />
          <PhraseColumn
            title="Depth"
            phrases={[
              "go super deep",
              "deeply investigate and understand",
              "trace their functionality and execution flows",
              "first-principle analysis",
            ]}
          />
        </div>

        <div className="mt-6">
          <CodeBlock
            code={`# Avoiding narrow focus
"Don't restrict yourself to the latest commits,
cast a wider net and go super deep!"

# Comprehensive coverage
"Take ALL of that and elaborate on it more,
then create a comprehensive and granular set..."

# Depth with breadth
"Randomly explore the code files in this project,
choosing code files to deeply investigate and understand
and trace their functionality and execution flows
through the related code files which they import
or which they are imported by."`}
          />
        </div>
      </Section>

      <Divider />

      {/* Pattern 3: Self-Verification */}
      <Section
        title="Pattern 3: Forcing Self-Verification"
        icon={<CheckSquare className="h-5 w-5" />}
        delay={0.25}
      >
        <Paragraph>
          Questions trigger <Highlight>metacognition</Highlight>—forcing the model to evaluate its
          own output before finalizing:
        </Paragraph>

        <RuledList
          items={[
            { title: "“Are you sure it makes sense?”", detail: "Basic sanity check" },
            { title: "“Is it optimal?”", detail: "Pushes beyond ‘good enough’" },
            {
              title: "“Could we change anything to make the system work better for users?”",
              detail: "User-centric optimization",
            },
            { title: "“Check over each bead super carefully”", detail: "Item-by-item review" },
          ]}
        />

        <div className="mt-6">
          <CodeBlock
            code={`# The Plan Review Pattern
"Check over each bead super carefully—
are you sure it makes sense?
Is it optimal?
Could we change anything to make the system work better?
If so, revise the beads.

It's a lot easier and faster to operate in 'plan space'
before we start implementing these things!"`}
          />
        </div>

        <div className="mt-6">
          <TipBox variant="tip">
            <strong>Plan Space Principle:</strong> Revising plans is 10x cheaper than debugging
            implementations. Force verification at the planning stage.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Pattern 4: Fresh Eyes Technique */}
      <Section
        title="Pattern 4: The Fresh Eyes Technique"
        icon={<Eye className="h-5 w-5" />}
        delay={0.3}
      >
        <Paragraph>
          <Highlight>Psychological reset techniques</Highlight> help agents approach code without
          prior assumptions or confirmation bias:
        </Paragraph>

        <RuledList
          items={[
            {
              title: "Explicit Reset",
              example: 'with "fresh eyes"',
              detail: "Signals to discard prior assumptions",
            },
            {
              title: "Random Exploration",
              example: '"randomly explore the code files"',
              detail: "Avoids tunnel vision on expected locations",
            },
            {
              title: "Peer Framing",
              example: '"reviewing code written by your fellow agents"',
              detail: "Creates psychological distance from own work",
            },
          ]}
        />

        <div className="mt-6">
          <CodeBlock
            code={`# The Fresh Eyes Code Review
"I want you to carefully read over all of the new code
you just wrote and other existing code you just modified
with 'fresh eyes' looking super carefully for any obvious
bugs, errors, problems, issues, confusion, etc.
Carefully fix anything you uncover."

# Peer Review Framing
"Turn your attention to reviewing the code written by
your fellow agents and checking for any issues, bugs,
errors, problems, inefficiencies, security problems,
reliability issues, etc. and carefully diagnose their
underlying root causes using first-principle analysis."`}
          />
        </div>
      </Section>

      <Divider />

      {/* Pattern 5: Temporal Awareness */}
      <Section
        title="Pattern 5: Temporal Awareness"
        icon={<Clock className="h-5 w-5" />}
        delay={0.35}
      >
        <Paragraph>
          Great prompts consider <Highlight>future contexts</Highlight>—the agent that will continue
          this work, the human who will review it, the &quot;future self&quot; who needs to
          understand it:
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Self-Documenting Output
"Create a comprehensive set of beads with detailed comments
so that the whole thing is totally self-contained and
self-documenting (including relevant background,
reasoning/justification, considerations, etc.—
anything we'd want our 'future self' to know about
the goals and intentions and thought process and how it
serves the over-arching goals of the project)."`}
          />
        </div>

        <RuledList
          items={[
            {
              title: "Future Self",
              detail: "Write as if explaining to someone with no context",
            },
            {
              title: "Self-Contained",
              detail: "Output should work independently of current conversation",
            },
            { title: "Over-Arching Goals", detail: "Connect current work to bigger picture" },
          ]}
        />
      </Section>

      <Divider />

      {/* Pattern 6: Context Anchoring */}
      <Section
        title="Pattern 6: Context Anchoring"
        icon={<Anchor className="h-5 w-5" />}
        delay={0.4}
      >
        <Paragraph>
          <Highlight>Stable reference documents</Highlight> (like AGENTS.md) serve as behavioral
          anchors. Re-reading them is especially critical after context compaction.
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# The Post-Compaction Refresh
"Reread AGENTS.md so it's still fresh in your mind.
Use /effort max."`}
          />
        </div>

        <div className="mt-6">
          <TipBox variant="warning">
            <strong>Why this matters after compaction:</strong>
            <br />
            <br />
            1. <strong>Context decay:</strong> Rules lose salience as more content is added
            <br />
            2. <strong>Summarization loss:</strong> Compaction may miss nuances
            <br />
            3. <strong>Drift prevention:</strong> Periodic grounding prevents behavioral divergence
            <br />
            4. <strong>Fresh frame:</strong> Re-reading establishes correct operating context
          </TipBox>
        </div>

        <div className="mt-6">
          <CodeBlock
            code={`# Grounding Throughout Work
"Be sure to comply with ALL rules in AGENTS.md."

# Making Rules Explicit
"You may NOT delete any file or directory unless I
explicitly give the exact command in this session."`}
          />
        </div>
      </Section>

      <Divider />

      {/* Pattern 7: First Principles */}
      <Section
        title="Pattern 7: First Principles Analysis"
        icon={<Layers className="h-5 w-5" />}
        delay={0.45}
      >
        <Paragraph>
          Push for <Highlight>deep understanding</Highlight> over surface-level pattern matching:
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Root Cause Emphasis
"Carefully diagnose their underlying root causes
using first-principle analysis and then fix or
revise them if necessary."

# Context Before Action
"Once you understand the purpose of the code in
the larger context of the workflows, I want you
to do a super careful, methodical check..."`}
          />
        </div>

        <RuledList
          items={[
            {
              title: "Understand Before Fixing",
              detail: "Trace execution flows and dependencies first",
            },
            {
              title: "Root Cause Over Symptom",
              detail: "Diagnose underlying issues, not surface manifestations",
            },
            {
              title: "Larger Context",
              detail: "Understand how code fits into overall workflows",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* Putting It Together */}
      <Section title="Putting It All Together" icon={<Lightbulb className="h-5 w-5" />} delay={0.5}>
        <Paragraph>Here&apos;s a real prompt that combines multiple patterns:</Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`"Reread AGENTS.md so it's still fresh in your mind.
Use /effort max.

I want you to sort of randomly explore the code files
in this project, choosing code files to deeply investigate
and understand and trace their functionality and execution
flows through the related code files which they import or
which they are imported by.

Once you understand the purpose of the code in the larger
context of the workflows, I want you to do a super careful,
methodical, and critical check with 'fresh eyes' to find
any obvious bugs, problems, errors, issues, silly mistakes,
etc. and then systematically and meticulously and
intelligently correct them.

Be sure to comply with ALL rules in AGENTS.md."`}
            language="markdown"
          />
        </div>

        <div className="mt-6">
          <InteractivePromptLab />
        </div>
      </Section>

      <Divider />

      {/* Quick Reference */}
      <Section title="Quick Reference" icon={<FileText className="h-5 w-5" />} delay={0.55}>
        <div className="divide-y divide-border border-y border-border">
          <div className="grid gap-6 py-2 text-sm text-muted-foreground max-sm:hidden sm:grid-cols-[9rem_minmax(0,1fr)_minmax(0,1.2fr)]">
            <span>Pattern</span>
            <span>When</span>
            <span>Key Phrases</span>
          </div>
          <QuickRefItem
            pattern="Intensity"
            when="Tasks requiring maximum precision"
            key_phrases="super carefully, methodical, use /effort max"
          />
          <QuickRefItem
            pattern="Scope Expansion"
            when="Avoiding narrow focus or shortcuts"
            key_phrases="take ALL, cast wider net, comprehensive"
          />
          <QuickRefItem
            pattern="Self-Verification"
            when="Before implementing or finalizing"
            key_phrases="are you sure?, is it optimal?, revise if needed"
          />
          <QuickRefItem
            pattern="Fresh Eyes"
            when="Code review, finding missed issues"
            key_phrases="fresh eyes, fellow agents, randomly explore"
          />
          <QuickRefItem
            pattern="Temporal"
            when="Creating persistent artifacts"
            key_phrases="future self, self-documenting, self-contained"
          />
          <QuickRefItem
            pattern="Anchoring"
            when="After compaction or drift risk"
            key_phrases="reread AGENTS.md, comply with ALL rules"
          />
          <QuickRefItem
            pattern="First Principles"
            when="Debugging or understanding complex code"
            key_phrases="root causes, first-principle, larger context"
          />
        </div>
      </Section>
    </div>
  );
}

// =============================================================================
// RULED LIST - A phrase or principle, and what it does
// =============================================================================
function RuledList({ items }: { items: { title: string; example?: string; detail: string }[] }) {
  return (
    <ul className="divide-y divide-border border-y border-border">
      {items.map((item) => (
        <li key={item.title} className="py-3">
          <p className="font-semibold text-foreground">{item.title}</p>
          {item.example && (
            <p className="mt-1 font-mono text-sm text-secondary-foreground">{item.example}</p>
          )}
          <p className="mt-0.5 text-muted-foreground">{item.detail}</p>
        </li>
      ))}
    </ul>
  );
}

// =============================================================================
// PHRASE COLUMN - Phrases that push scope one way
// =============================================================================
function PhraseColumn({ title, phrases }: { title: string; phrases: string[] }) {
  return (
    <div>
      <h3 className="font-semibold text-foreground">{title}</h3>
      <ul className="mt-2 divide-y divide-border border-y border-border">
        {phrases.map((phrase) => (
          <li key={phrase} className="py-2 font-mono text-sm text-secondary-foreground">
            &quot;{phrase}&quot;
          </li>
        ))}
      </ul>
    </div>
  );
}

// =============================================================================
// INTERACTIVE PROMPT LAB -- TYPES & DATA
// =============================================================================

type TechniqueId =
  | "system"
  | "fewShot"
  | "chainOfThought"
  | "constraints"
  | "outputFormat"
  | "contextMgmt";

interface Technique {
  id: TechniqueId;
  label: string;
  shortLabel: string;
  description: string;
  effectiveness: number;
  tokenCost: number;
  promptLayer: string;
  withoutText: string;
  withText: string;
  agentOutputBefore: string;
  agentOutputAfter: string;
}

const TECHNIQUES: Technique[] = [
  {
    id: "system",
    label: "System Prompts",
    shortLabel: "System",
    description:
      "Set the agent's role, persona, and operating constraints before it sees the user task.",
    effectiveness: 95,
    tokenCost: 180,
    promptLayer:
      "You are a senior TypeScript engineer. Follow clean-code principles. Never use `any` types. Always add JSDoc comments to exported functions.",
    withoutText: "Fix the login bug.",
    withText: "[SYSTEM] You are a senior TypeScript engineer...\n[USER] Fix the login bug.",
    agentOutputBefore:
      "function login(user, pass) {\n  // fixed the bug\n  return fetch('/api/login', {\n    method: 'POST',\n    body: JSON.stringify({user, pass})\n  })\n}",
    agentOutputAfter:
      '/** Authenticates user with credentials via API. */\nasync function login(\n  user: string,\n  pass: string\n): Promise<AuthResult> {\n  // Root cause: missing await + no error handling\n  const res = await fetch("/api/login", {\n    method: "POST",\n    headers: { "Content-Type": "application/json" },\n    body: JSON.stringify({ user, pass }),\n  });\n  if (!res.ok) throw new AuthError(res.status);\n  return res.json();\n}',
  },
  {
    id: "fewShot",
    label: "Few-Shot Examples",
    shortLabel: "Few-Shot",
    description:
      "Provide 2-3 input/output examples so the agent learns the exact format and style you want.",
    effectiveness: 88,
    tokenCost: 350,
    promptLayer:
      'Example 1:\nInput: "usr not found"\nOutput: { code: "USR_404", message: "User not found", action: "Check user ID" }\n\nExample 2:\nInput: "db timeout"\nOutput: { code: "DB_TIMEOUT", message: "Database timeout", action: "Retry with backoff" }',
    withoutText: "Parse this error log and categorize the errors.",
    withText:
      "Here are examples of how to categorize errors:\n[examples...]\n\nNow parse this error log and categorize the errors.",
    agentOutputBefore:
      "Errors found:\n- Line 12: user not found\n- Line 45: database timeout\n- Line 78: permission denied",
    agentOutputAfter:
      '[\n  { code: "USR_404", message: "User not found",\n    action: "Check user ID", line: 12 },\n  { code: "DB_TIMEOUT", message: "Database timeout",\n    action: "Retry with backoff", line: 45 },\n  { code: "AUTH_403", message: "Permission denied",\n    action: "Verify API key scope", line: 78 }\n]',
  },
  {
    id: "chainOfThought",
    label: "Chain-of-Thought",
    shortLabel: "CoT",
    description:
      "Ask the agent to reason step-by-step before producing a final answer, dramatically reducing errors.",
    effectiveness: 92,
    tokenCost: 120,
    promptLayer:
      "Think step-by-step:\n1. First, identify what the function is supposed to do\n2. Trace the execution path for both success and failure cases\n3. Identify where the actual behavior diverges from expected\n4. Only then propose a fix with your reasoning",
    withoutText: "Why is this function returning null?",
    withText:
      "Think step-by-step: first identify intent, then trace execution, then find divergence. Why is this function returning null?",
    agentOutputBefore:
      "The function returns null because the variable\nis undefined. Try adding a null check.",
    agentOutputAfter:
      "Step 1 - Intent: getData() should fetch user\n  profile and return a UserProfile object.\nStep 2 - Trace: On line 14, `result` is assigned\n  from cache. If cache miss, falls through to\n  line 22 without assignment.\nStep 3 - Divergence: Missing else-branch for\n  cache miss. `result` stays undefined -> null.\nFix: Add API fetch in the else-branch (line 22).",
  },
  {
    id: "constraints",
    label: "Constraints & Guardrails",
    shortLabel: "Guards",
    description:
      "Set explicit boundaries on what the agent must NOT do, preventing costly mistakes before they happen.",
    effectiveness: 90,
    tokenCost: 90,
    promptLayer:
      "CONSTRAINTS:\n- Do NOT delete any existing tests\n- Do NOT modify the public API surface\n- Do NOT add new dependencies without asking\n- Maximum 50 lines changed per file\n- All changes must be backwards-compatible",
    withoutText: "Refactor the auth module.",
    withText:
      "Refactor the auth module.\nCONSTRAINTS: No API changes, no deleted tests, no new deps, max 50 lines/file.",
    agentOutputBefore:
      "Refactored auth module:\n- Replaced bcrypt with argon2 (new dep)\n- Changed AuthResult interface (breaking)\n- Removed 3 legacy test files\n- Rewrote 400 lines across 6 files",
    agentOutputAfter:
      "Refactored auth module (within constraints):\n- Extracted helpers (no API change)\n- All 47 existing tests pass\n- Zero new dependencies\n- 12, 8, 31 lines changed (3 files)\n- Fully backwards-compatible",
  },
  {
    id: "outputFormat",
    label: "Output Formatting",
    shortLabel: "Format",
    description:
      "Specify the exact structure, format, and sections you expect in the response for machine-parseable output.",
    effectiveness: 85,
    tokenCost: 100,
    promptLayer:
      "Respond in this exact format:\n## Summary\n[1-2 sentences]\n## Root Cause\n[technical explanation]\n## Fix\n```typescript\n[code]\n```\n## Verification\n[how to confirm the fix works]",
    withoutText: "Investigate and fix the race condition in the queue worker.",
    withText:
      "Investigate and fix the race condition.\nRespond with: ## Summary, ## Root Cause, ## Fix (code), ## Verification.",
    agentOutputBefore:
      "I looked at the queue worker and found a race\ncondition. Here's the fix:\n[300 lines of mixed explanation and code]",
    agentOutputAfter:
      '## Summary\nQueue worker processes duplicate jobs when\ntwo workers poll simultaneously.\n## Root Cause\nMissing atomic lock acquisition in dequeue().\n## Fix\n```typescript\nawait redis.set(lockKey, workerId, "NX", 5000);\n```\n## Verification\nRun: bun test queue.race.test.ts',
  },
  {
    id: "contextMgmt",
    label: "Context Management",
    shortLabel: "Context",
    description:
      "Strategically load, refresh, and prioritize context to keep the agent grounded across long sessions.",
    effectiveness: 93,
    tokenCost: 60,
    promptLayer:
      "Before you begin:\n1. Reread AGENTS.md so rules are fresh\n2. Review the last 3 commits for recent changes\n3. Check the test file for expected behavior\n\nPrioritize: AGENTS.md rules > test expectations > existing patterns",
    withoutText: "Continue working on the feature from earlier.",
    withText:
      "Reread AGENTS.md, review last 3 commits, check tests. Then continue working on the feature. Prioritize: rules > tests > patterns.",
    agentOutputBefore:
      "Sure, continuing from where we left off...\n[makes assumptions about prior context]\n[violates a rule from AGENTS.md]\n[breaks an existing test]",
    agentOutputAfter:
      "Refreshed context:\n- AGENTS.md: 12 rules loaded (key: no `any`)\n- Last 3 commits: added UserProfile type\n- Tests expect: validate() returns Result<T>\n\nContinuing with full alignment to rules\nand existing test expectations...",
  },
];

const MAX_CONTEXT_TOKENS = 1200;

// =============================================================================
// TERMINAL LINE TYPES
// =============================================================================

interface TerminalLine {
  type: "prompt" | "response" | "system" | "divider";
  text: string;
}

// =============================================================================
// INTERACTIVE PROMPT LAB -- MAIN COMPONENT
// =============================================================================
function InteractivePromptLab() {
  const [activeTechnique, setActiveTechnique] = useState<TechniqueId>("system");
  const [enabledTechniques, setEnabledTechniques] = useState<Set<TechniqueId>>(
    () => new Set<TechniqueId>(["system"]),
  );
  const [activeTab, setActiveTab] = useState<"builder" | "compare" | "anatomy" | "terminal">(
    "builder",
  );
  const [builderStep, setBuilderStep] = useState(0);
  const [isAnimatingTerminal, setIsAnimatingTerminal] = useState(false);
  const [terminalLines, setTerminalLines] = useState<TerminalLine[]>([]);
  const terminalRef = useRef<HTMLDivElement>(null);
  const terminalIntervalRef = useRef<number | null>(null);
  const pendingTimersRef = useRef<number[]>([]);

  const technique = TECHNIQUES.find((t) => t.id === activeTechnique)!;

  const toggleTechnique = useCallback((id: TechniqueId) => {
    setEnabledTechniques((prev) => {
      const next = new Set(prev);
      if (next.has(id)) {
        next.delete(id);
      } else {
        next.add(id);
      }
      return next;
    });
    setActiveTechnique(id);
  }, []);

  const enabledList = TECHNIQUES.filter((t) => enabledTechniques.has(t.id));
  const totalTokens = enabledList.reduce((sum, t) => sum + t.tokenCost, 0);
  const avgEffectiveness =
    enabledList.length > 0
      ? Math.round(enabledList.reduce((sum, t) => sum + t.effectiveness, 0) / enabledList.length)
      : 0;

  // Builder step cycling
  const advanceBuilder = useCallback(() => {
    setBuilderStep((s) => (s + 1) % (enabledList.length + 1));
  }, [enabledList.length]);

  const resetBuilder = useCallback(() => {
    setBuilderStep(0);
  }, []);

  const clearPendingTerminalWork = useCallback(() => {
    if (terminalIntervalRef.current !== null) {
      clearInterval(terminalIntervalRef.current);
      terminalIntervalRef.current = null;
    }

    for (const timer of pendingTimersRef.current) {
      clearTimeout(timer);
    }
    pendingTimersRef.current.length = 0;
  }, []);

  const queuePendingTimer = useCallback((callback: () => void, delay = 0) => {
    const timer = window.setTimeout(() => {
      pendingTimersRef.current = pendingTimersRef.current.filter(
        (pendingTimer) => pendingTimer !== timer,
      );
      callback();
    }, delay);

    pendingTimersRef.current.push(timer);
    return timer;
  }, []);

  // Terminal simulation
  const runTerminal = useCallback(() => {
    if (isAnimatingTerminal) return;

    clearPendingTerminalWork();
    setIsAnimatingTerminal(true);
    setTerminalLines([]);

    const lines: TerminalLine[] = [
      { type: "system", text: "# Prompt Engineering Lab - Simulation" },
      { type: "divider", text: "---" },
    ];

    for (const t of enabledList) {
      lines.push({
        type: "system",
        text: `[Applying: ${t.label}]`,
      });
      lines.push({
        type: "prompt",
        text: t.promptLayer.split("\n")[0] + "...",
      });
    }

    lines.push({ type: "divider", text: "---" });
    lines.push({
      type: "system",
      text: `[Sending prompt with ${enabledList.length} techniques]`,
    });
    lines.push({
      type: "prompt",
      text: `$ agent --techniques=${enabledList.map((t) => t.shortLabel).join(",")}`,
    });
    lines.push({ type: "divider", text: "---" });
    lines.push({
      type: "response",
      text: `Agent responding with ${avgEffectiveness}% effectiveness...`,
    });
    lines.push({
      type: "response",
      text: technique.agentOutputAfter.split("\n").slice(0, 3).join("\n"),
    });
    lines.push({ type: "divider", text: "---" });
    lines.push({
      type: "system",
      text: `[Tokens used: ${totalTokens}/${MAX_CONTEXT_TOKENS} | Quality: ${avgEffectiveness}%]`,
    });

    let i = 0;
    const interval = window.setInterval(() => {
      if (i < lines.length) {
        const line = lines[i];
        setTerminalLines((prev) => [...prev, line]);
        i++;
      } else {
        clearInterval(interval);
        terminalIntervalRef.current = null;
        // Wrap in setTimeout to avoid setState during render
        queuePendingTimer(() => {
          setIsAnimatingTerminal(false);
        });
      }
    }, 300);
    terminalIntervalRef.current = interval;
  }, [
    isAnimatingTerminal,
    enabledList,
    avgEffectiveness,
    technique.agentOutputAfter,
    totalTokens,
    clearPendingTerminalWork,
    queuePendingTimer,
  ]);

  // Auto-scroll terminal
  useEffect(() => {
    if (terminalRef.current) {
      const el = terminalRef.current;
      queuePendingTimer(() => {
        el.scrollTop = el.scrollHeight;
      });
    }
  }, [terminalLines, queuePendingTimer]);

  // Cleanup interval and timers on unmount
  useEffect(() => clearPendingTerminalWork, [clearPendingTerminalWork]);

  const tabs = [
    { id: "builder" as const, label: "Prompt Builder" },
    { id: "compare" as const, label: "Before / After" },
    { id: "anatomy" as const, label: "Anatomy & Tokens" },
    { id: "terminal" as const, label: "Live Terminal" },
  ];

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="p-4 sm:p-5">
        <h3 className="font-semibold text-foreground">Interactive Prompt Engineering Lab</h3>
        <p className="mt-1 text-sm text-muted-foreground">
          Toggle techniques, watch prompts build layer by layer, and compare agent output quality.
        </p>

        {/* Technique toggles */}
        <div className="mt-4 grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
          {TECHNIQUES.map((t) => {
            const isEnabled = enabledTechniques.has(t.id);
            return (
              <button
                key={t.id}
                type="button"
                aria-pressed={isEnabled}
                onClick={() => toggleTechnique(t.id)}
                className={cn(
                  "flex min-h-11 items-center gap-2 rounded-md border px-3 text-sm font-medium transition-colors",
                  isEnabled
                    ? "border-primary text-primary"
                    : "border-border text-muted-foreground hover:text-foreground",
                )}
              >
                {isEnabled ? (
                  <Check className="size-4 shrink-0" aria-hidden="true" />
                ) : (
                  <Plus className="size-4 shrink-0" aria-hidden="true" />
                )}
                {t.shortLabel}
              </button>
            );
          })}
        </div>
      </div>

      {/* Tab bar */}
      <div className="grid grid-cols-2 border-y border-border px-4 sm:flex sm:gap-6 sm:px-5">
        {tabs.map((tab) => (
          <button
            key={tab.id}
            type="button"
            onClick={() => setActiveTab(tab.id)}
            className={cn(
              "min-h-11 text-left text-sm font-medium transition-colors sm:-mb-px sm:border-b-2",
              activeTab === tab.id
                ? "text-primary sm:border-primary"
                : "text-muted-foreground hover:text-foreground sm:border-transparent",
            )}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {/* Tab content */}
      <div className="p-4 sm:p-5">
        {activeTab === "builder" && (
          <PromptBuilderPanel
            techniques={enabledList}
            step={builderStep}
            onAdvance={advanceBuilder}
            onReset={resetBuilder}
          />
        )}
        {activeTab === "compare" && <BeforeAfterPanel technique={technique} />}
        {activeTab === "anatomy" && (
          <AnatomyPanel
            techniques={TECHNIQUES}
            enabledTechniques={enabledTechniques}
            totalTokens={totalTokens}
            avgEffectiveness={avgEffectiveness}
          />
        )}
        {activeTab === "terminal" && (
          <TerminalPanel
            lines={terminalLines}
            isAnimating={isAnimatingTerminal}
            onRun={runTerminal}
            terminalRef={terminalRef}
            enabledCount={enabledList.length}
          />
        )}
      </div>

      {/* Technique detail strip */}
      <div className="border-t border-border p-4 text-sm sm:px-5">
        <p className="flex flex-wrap items-baseline justify-between gap-x-4">
          <span className="font-semibold text-foreground">{technique.label}</span>
          <span className="font-mono text-xs text-muted-foreground">
            {technique.effectiveness}% · {technique.tokenCost} tokens
          </span>
        </p>
        <p className="mt-1 leading-relaxed text-muted-foreground">{technique.description}</p>
      </div>
    </div>
  );
}

// =============================================================================
// PROMPT BUILDER PANEL -- animated layer-by-layer build
// =============================================================================
function PromptBuilderPanel({
  techniques,
  step,
  onAdvance,
  onReset,
}: {
  techniques: Technique[];
  step: number;
  onAdvance: () => void;
  onReset: () => void;
}) {
  const visibleLayers = techniques.slice(0, step);
  const hasMore = step < techniques.length;
  const isComplete = step >= techniques.length && techniques.length > 0;

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <span className="text-sm text-muted-foreground">
          Building prompt layer by layer ({step}/{techniques.length})
        </span>
        <div className="flex gap-2">
          {isComplete && (
            <button
              type="button"
              onClick={onReset}
              className="flex min-h-11 items-center gap-2 rounded-md border border-border px-4 text-sm font-semibold text-foreground transition-colors hover:bg-muted"
            >
              <RotateCcw className="size-4" aria-hidden="true" />
              Reset
            </button>
          )}
          {/* Before the first layer "Start Building" is the same action. */}
          {hasMore && (
            <button
              type="button"
              onClick={onAdvance}
              className="flex min-h-11 items-center gap-2 rounded-md bg-primary px-4 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90"
            >
              <Play className="size-4" aria-hidden="true" />
              {step === 0 ? "Start Building" : "Add Next Layer"}
            </button>
          )}
        </div>
      </div>

      {/* Prompt preview area */}
      <div className="min-h-[200px] rounded-md border border-border bg-background p-4 font-mono text-xs">
        {step === 0 && (
          <p className="leading-relaxed text-muted-foreground">
            Click &quot;Start Building&quot; to watch prompt layers stack up. Toggle techniques
            above to customize which layers appear.
          </p>
        )}

        <AnimatePresence mode="popLayout">
          {visibleLayers.map((t, i) => (
            <motion.div
              key={t.id}
              initial={{ opacity: 0, height: 0, y: 10 }}
              animate={{ opacity: 1, height: "auto", y: 0 }}
              exit={{ opacity: 0, height: 0 }}
              transition={{
                type: "spring",
                stiffness: 200,
                damping: 25,
                delay: 0.05,
              }}
              className="overflow-hidden border-t border-border py-3 first:border-t-0 first:pt-0"
            >
              <p className="font-semibold text-primary">
                Layer {i + 1}: {t.label}
              </p>
              <pre className="mt-1 whitespace-pre-wrap font-mono leading-relaxed text-muted-foreground">
                {t.promptLayer}
              </pre>
            </motion.div>
          ))}
        </AnimatePresence>

        {isComplete && (
          <motion.div
            initial={{ opacity: 0, y: 6 }}
            animate={{ opacity: 1, y: 0 }}
            transition={{ delay: 0.2, ...springs.smooth }}
            className="border-t border-border pt-3"
          >
            <p className="font-semibold text-foreground">User Task</p>
            <pre className="mt-1 whitespace-pre-wrap font-mono text-muted-foreground">
              Now execute the task with all layers applied...
            </pre>
          </motion.div>
        )}
      </div>

      {/* Progress bar */}
      <div className="h-1.5 overflow-hidden rounded-full bg-muted">
        <motion.div
          className="h-full rounded-full bg-primary"
          initial={{ width: "0%" }}
          animate={{
            width: techniques.length > 0 ? `${(step / techniques.length) * 100}%` : "0%",
          }}
          transition={springs.smooth}
        />
      </div>
    </div>
  );
}

// =============================================================================
// BEFORE / AFTER PANEL -- side-by-side comparison
// =============================================================================
function BeforeAfterPanel({ technique }: { technique: Technique }) {
  return (
    <div className="space-y-5">
      <p className="text-sm text-muted-foreground">
        Compare agent output quality without vs with the{" "}
        <span className="text-foreground">{technique.label}</span> technique applied.
      </p>

      <div className="grid gap-6 md:grid-cols-2">
        {[
          {
            title: `Without ${technique.shortLabel}`,
            tone: "text-destructive",
            prompt: technique.withoutText,
            output: technique.agentOutputBefore,
          },
          {
            title: `With ${technique.shortLabel}`,
            tone: "text-green",
            prompt: technique.withText,
            output: technique.agentOutputAfter,
          },
        ].map((side) => (
          <div key={side.title} className="min-w-0 text-sm">
            <p className={cn("font-semibold", side.tone)}>{side.title}</p>
            <p className="mt-2 border-t border-border pt-2 text-muted-foreground">Prompt</p>
            <p className="mt-1 whitespace-pre-wrap font-mono text-xs leading-relaxed text-foreground">
              {side.prompt}
            </p>
            <p className="mt-3 border-t border-border pt-2 text-muted-foreground">Agent Output</p>
            <pre className="mt-1 whitespace-pre-wrap font-mono text-xs leading-relaxed text-foreground">
              {side.output}
            </pre>
          </div>
        ))}
      </div>

      {/* Effectiveness score comparison */}
      <div className="grid gap-4 border-t border-border pt-4 text-xs sm:grid-cols-2 sm:gap-6">
        <div>
          <div className="mb-1 flex items-center justify-between text-destructive">
            <span>Without</span>
            <span className="font-mono">~40%</span>
          </div>
          <div className="h-1.5 overflow-hidden rounded-full bg-muted">
            <motion.div
              className="h-full rounded-full bg-destructive"
              initial={{ width: "0%" }}
              animate={{ width: "40%" }}
              transition={{ delay: 0.3, duration: 0.8, ease: "easeOut" }}
            />
          </div>
        </div>
        <div>
          <div className="mb-1 flex items-center justify-between text-green">
            <span>With {technique.shortLabel}</span>
            <span className="font-mono">{technique.effectiveness}%</span>
          </div>
          <div className="h-1.5 overflow-hidden rounded-full bg-muted">
            <motion.div
              className="h-full rounded-full bg-green"
              initial={{ width: "0%" }}
              animate={{ width: `${technique.effectiveness}%` }}
              transition={{ delay: 0.5, duration: 0.8, ease: "easeOut" }}
            />
          </div>
        </div>
      </div>
    </div>
  );
}

// =============================================================================
// ANATOMY & TOKEN PANEL -- prompt sections + token budget visualization
// =============================================================================
function AnatomyPanel({
  techniques,
  enabledTechniques,
  totalTokens,
  avgEffectiveness,
}: {
  techniques: Technique[];
  enabledTechniques: Set<TechniqueId>;
  totalTokens: number;
  avgEffectiveness: number;
}) {
  const tokenPercent = Math.min((totalTokens / MAX_CONTEXT_TOKENS) * 100, 100);
  const isOverBudget = totalTokens > MAX_CONTEXT_TOKENS;

  return (
    <div className="space-y-5">
      {/* Token budget bar */}
      <div>
        <div className="mb-2 flex items-center justify-between text-sm">
          <h4 className="font-semibold text-foreground">Token Budget</h4>
          <span
            className={cn(
              "font-mono text-xs",
              isOverBudget ? "text-destructive" : "text-muted-foreground",
            )}
          >
            {totalTokens} / {MAX_CONTEXT_TOKENS} tokens
          </span>
        </div>
        <div className="relative h-4 overflow-hidden rounded-sm bg-muted">
          <motion.div
            className={cn("h-full", isOverBudget ? "bg-destructive" : "bg-primary")}
            initial={{ width: "0%" }}
            animate={{ width: `${tokenPercent}%` }}
            transition={springs.smooth}
          />
          {/* Segment markers */}
          <div className="absolute inset-0 flex">
            {techniques.map((t) => {
              if (!enabledTechniques.has(t.id)) return null;
              const w = (t.tokenCost / MAX_CONTEXT_TOKENS) * 100;
              return (
                <div
                  key={t.id}
                  className="h-full border-r-2 border-card"
                  style={{ width: `${w}%` }}
                  title={`${t.label}: ${t.tokenCost} tokens`}
                />
              );
            })}
          </div>
        </div>
      </div>

      {/* Prompt anatomy diagram */}
      <AnatomyBars
        title="Prompt Anatomy"
        rows={techniques.map((t) => ({
          label: t.shortLabel,
          enabled: enabledTechniques.has(t.id),
          percent: (t.tokenCost / MAX_CONTEXT_TOKENS) * 100,
          value: `${t.tokenCost}t`,
        }))}
      />

      {/* Effectiveness bars per technique */}
      <AnatomyBars
        title="Technique Effectiveness"
        rows={techniques.map((t) => ({
          label: t.shortLabel,
          enabled: enabledTechniques.has(t.id),
          percent: t.effectiveness,
          value: `${t.effectiveness}%`,
        }))}
      />

      {/* Effectiveness scores */}
      <dl className="flex flex-wrap gap-x-8 gap-y-2 border-t border-border pt-4 text-sm">
        <div className="flex items-baseline gap-2">
          <dt className="text-muted-foreground">Avg Effectiveness</dt>
          <dd className="font-mono font-bold text-foreground">{avgEffectiveness}%</dd>
        </div>
        <div className="flex items-baseline gap-2">
          <dt className="text-muted-foreground">Active Techniques</dt>
          <dd className="font-mono font-bold text-foreground">{enabledTechniques.size}</dd>
        </div>
      </dl>
    </div>
  );
}

function AnatomyBars({
  title,
  rows,
}: {
  title: string;
  rows: { label: string; enabled: boolean; percent: number; value: string }[];
}) {
  return (
    <div>
      <h4 className="text-sm font-semibold text-foreground">{title}</h4>
      <ul className="mt-2 space-y-2">
        {rows.map((row) => (
          <li key={row.label} className="flex items-center gap-3 text-xs">
            <span
              className={cn(
                "w-16 shrink-0",
                row.enabled ? "text-foreground" : "text-muted-foreground",
              )}
            >
              {row.label}
            </span>
            <span className="h-1.5 min-w-0 flex-1 overflow-hidden rounded-full bg-muted">
              <motion.span
                className="block h-full rounded-full bg-primary"
                initial={{ width: "0%" }}
                animate={{ width: row.enabled ? `${row.percent}%` : "0%" }}
                transition={springs.smooth}
              />
            </span>
            <span className="w-10 text-right font-mono text-muted-foreground">{row.value}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

// =============================================================================
// TERMINAL PANEL -- simulated terminal showing prompts and responses
// =============================================================================
function TerminalPanel({
  lines,
  isAnimating,
  onRun,
  terminalRef,
  enabledCount,
}: {
  lines: TerminalLine[];
  isAnimating: boolean;
  onRun: () => void;
  terminalRef: React.RefObject<HTMLDivElement | null>;
  enabledCount: number;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { amount: 0.15 });
  return (
    <div ref={ref} className="space-y-3">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <span className="text-sm text-muted-foreground">
          Simulated agent session with {enabledCount} technique
          {enabledCount !== 1 ? "s" : ""}
        </span>
        <button
          type="button"
          onClick={onRun}
          disabled={isAnimating}
          className="flex min-h-11 items-center gap-2 rounded-md bg-primary px-4 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 disabled:cursor-not-allowed disabled:opacity-60"
        >
          {!isAnimating && <Play className="size-4" aria-hidden="true" />}
          {isAnimating ? "Running..." : "Run Simulation"}
        </button>
      </div>

      {/* Terminal window */}
      <div className="overflow-hidden rounded-md border border-border bg-background">
        {/* Title bar */}
        <p className="border-b border-border px-4 py-2 font-mono text-xs text-muted-foreground">
          prompt-lab ~ agent-session
        </p>

        {/* Terminal body */}
        <div
          ref={terminalRef}
          tabIndex={0}
          role="region"
          aria-label="Simulated agent session output"
          className="max-h-[360px] min-h-[240px] overflow-y-auto p-4 font-mono text-xs"
        >
          {lines.length === 0 && !isAnimating && (
            <p className="text-muted-foreground">
              Click &quot;Run Simulation&quot; to see your prompt techniques in action.
            </p>
          )}

          <AnimatePresence mode="popLayout">
            {lines.map((line, i) => (
              <motion.div
                key={`${line.type}-${i}`}
                initial={{ opacity: 0, x: -6 }}
                animate={{ opacity: 1, x: 0 }}
                transition={{
                  type: "spring",
                  stiffness: 300,
                  damping: 30,
                }}
                className="mb-1"
              >
                {line.type === "divider" ? (
                  <div className="my-2 border-t border-border" />
                ) : line.type === "system" ? (
                  <span className="text-muted-foreground">{line.text}</span>
                ) : line.type === "prompt" ? (
                  <span className="text-primary">{line.text}</span>
                ) : (
                  <span className="whitespace-pre-wrap text-foreground">{line.text}</span>
                )}
              </motion.div>
            ))}
          </AnimatePresence>

          {isAnimating && (
            <motion.span
              initial={{ opacity: 0 }}
              animate={inView ? { opacity: [0.2, 1, 0.2] } : { opacity: 1 }}
              transition={inView ? { repeat: Infinity, duration: 1 } : { duration: 0.2 }}
              className="ml-0.5 inline-block h-3.5 w-2 bg-primary"
            />
          )}
        </div>
      </div>
    </div>
  );
}

// =============================================================================
// QUICK REF ITEM
// =============================================================================
function QuickRefItem({
  pattern,
  when,
  key_phrases,
}: {
  pattern: string;
  when: string;
  key_phrases: string;
}) {
  return (
    <div className="grid gap-x-6 gap-y-1 py-3 sm:grid-cols-[9rem_minmax(0,1fr)_minmax(0,1.2fr)]">
      <p className="font-semibold text-foreground">{pattern}</p>
      <p className="text-[0.9375rem] text-muted-foreground">{when}</p>
      <p className="font-mono text-sm text-secondary-foreground">{key_phrases}</p>
    </div>
  );
}
