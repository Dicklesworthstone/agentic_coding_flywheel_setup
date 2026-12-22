"use client";

import {
  AlertTriangle,
  BellRing,
  BookOpen,
  Brain,
  CheckCircle2,
  FileText,
  Play,
  RefreshCw,
  RotateCcw,
  ShieldAlert,
  ShieldCheck,
  Shrink,
  Terminal,
  XCircle,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence, motion } from "@/components/motion";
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
  TipBox,
} from "./lesson-components";

function CompactionSimulator() {
  return <CompactionSimulatorImpl />;
}

export function PcrLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Keep agents aligned after context compaction with Post-Compact Reminder.
      </GoalBanner>

      {/* Section 1: What Is PCR */}
      <Section title="What Is PCR?" icon={<BellRing className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>PCR (Post-Compact Reminder)</Highlight> is a Claude Code hook that fires after
          context compaction and forces the agent to re-read AGENTS.md. This prevents agents from
          &ldquo;forgetting&rdquo; project rules and conventions after their context window is
          compressed.
        </Paragraph>
        <Paragraph>
          Without PCR, agents that hit context limits lose awareness of project-specific
          instructions. PCR ensures continuity by automatically injecting a reminder to re-read the
          project guidelines.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<BellRing className="h-5 w-5" />}
            title="Auto-Reminder"
            description="Triggers on every context compaction event"
          />
          <FeatureCard
            icon={<BookOpen className="h-5 w-5" />}
            title="AGENTS.md Re-read"
            description="Forces re-reading project guidelines"
          />
          <FeatureCard
            icon={<RefreshCw className="h-5 w-5" />}
            title="Context Recovery"
            description="Restores lost project awareness after compaction"
          />
          <FeatureCard
            icon={<FileText className="h-5 w-5" />}
            title="Zero Config"
            description="Installs as a Claude Code hook, works automatically"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Section 2: Setup */}
      <Section title="Setup & Verification" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            {
              command:
                'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/post_compact_reminder/main/install-post-compact-reminder.sh" | bash -s -- --yes',
              description: "Install or repair PCR",
            },
            {
              command: 'test -x "$HOME/.local/bin/claude-post-compact-reminder"',
              description: "Verify the hook script exists",
            },
            {
              command:
                'echo \'{"session_id":"demo","source":"compact"}\' | ~/.local/bin/claude-post-compact-reminder',
              description: "Simulate a compact event and inspect the reminder output",
            },
          ]}
        />

        <TipBox>
          Restart Claude Code after installing or repairing PCR so the updated{" "}
          <InlineCode>SessionStart</InlineCode> hook configuration is loaded. If you are running
          from a local copy of the installer script,{" "}
          <InlineCode>./install-post-compact-reminder.sh --status</InlineCode> and{" "}
          <InlineCode>--doctor</InlineCode> provide fuller health checks than the raw file probes
          above.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: How It Works */}
      <Section title="How It Works" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <CodeBlock
          code={`# PCR registers a SessionStart hook in Claude Code settings
# with matcher: "compact". Claude sends JSON on stdin when that event fires.

# Simulate the exact compact payload locally:
echo '{"session_id":"demo","source":"compact"}' | \\
  ~/.local/bin/claude-post-compact-reminder

# Normal startup events stay quiet because the hook only emits output when
# source == "compact".`}
        />

        <Paragraph>
          PCR does not parse <Highlight>AGENTS.md</Highlight> or <Highlight>CLAUDE.md</Highlight>{" "}
          itself. Its job is narrower and safer: emit a reminder after compaction so the agent
          re-reads the project instructions before continuing.
        </Paragraph>

        <Paragraph>
          You can also change the reminder tone without touching the hook script by re-running the
          installer with templates like <Highlight>minimal</Highlight>,{" "}
          <Highlight>detailed</Highlight>, <Highlight>checklist</Highlight>, or{" "}
          <Highlight>default</Highlight>.
        </Paragraph>
      </Section>

      <Divider />

      {/* Section 4: Interactive Compaction Simulator */}
      <Section title="See PCR in Action" icon={<Zap className="h-5 w-5" />} delay={0.35}>
        <Paragraph>
          Watch what happens when context compaction hits, with and without PCR. Click{" "}
          <Highlight>Fill Context</Highlight> to simulate a long session, then
          <Highlight> Compact</Highlight> to trigger compaction. Toggle PCR on/off to compare the
          outcomes.
        </Paragraph>
        <CompactionSimulator />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE COMPACTION SIMULATOR
// =============================================================================

/** Represents an item in the agent's context window. */
interface ContextItem {
  id: number;
  label: string;
  type: "rule" | "message" | "code";
}

/** Project rules that the agent must remember. */
const PROJECT_RULES: ContextItem[] = [
  { id: 1, label: "Never delete files without permission", type: "rule" },
  { id: 2, label: "Use bun, never npm", type: "rule" },
  { id: 3, label: "Follow RCH offloading requirements", type: "rule" },
  { id: 4, label: "Read AGENTS.md for task assignments", type: "rule" },
];

/** Conversation messages that accumulate over time. */
const SESSION_MESSAGES: ContextItem[] = [
  { id: 10, label: "Implement auth middleware", type: "message" },
  { id: 11, label: "Add PKCE flow support", type: "message" },
  { id: 12, label: "Refactor token storage", type: "message" },
  { id: 13, label: "Debug OAuth callback", type: "message" },
  { id: 14, label: "Write integration tests", type: "message" },
  { id: 15, label: "Update API documentation", type: "message" },
  { id: 16, label: "Fix session expiry handling", type: "code" },
  { id: 17, label: "Add rate limiting logic", type: "code" },
  { id: 18, label: "Optimize DB queries", type: "code" },
  { id: 19, label: "Configure CI pipeline", type: "code" },
];

const ITEM_TAG = { rule: "[RULE]", message: "[MSG]", code: "[CODE]" } as const;

type SimPhase =
  | "empty"
  | "filling"
  | "full"
  | "compacting"
  | "compacted"
  | "pcr-firing"
  | "restored";

const FILL_INTERVAL_MS = 300;
const COMPACT_ANIM_MS = 800;
const PCR_FIRE_MS = 1200;
const RESTORE_MS = 600;

function CompactionSimulatorImpl() {
  const [phase, setPhase] = useState<SimPhase>("empty");
  const [pcrEnabled, setPcrEnabled] = useState(true);
  const [contextItems, setContextItems] = useState<ContextItem[]>([]);
  const [fillIndex, setFillIndex] = useState(0);
  const [pcrMessage, setPcrMessage] = useState(false);

  const fillTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const transitionTimersRef = useRef<ReturnType<typeof setTimeout>[]>([]);
  const pcrEnabledRef = useRef(pcrEnabled);

  const clearTransitionTimers = useCallback(() => {
    transitionTimersRef.current.forEach((timer) => clearTimeout(timer));
    transitionTimersRef.current = [];
  }, []);

  const scheduleTransition = useCallback((callback: () => void, delay: number) => {
    const timer = setTimeout(() => {
      transitionTimersRef.current = transitionTimersRef.current.filter(
        (pendingTimer) => pendingTimer !== timer,
      );
      callback();
    }, delay);
    transitionTimersRef.current.push(timer);
  }, []);

  // Keep ref in sync via useEffect
  useEffect(() => {
    pcrEnabledRef.current = pcrEnabled;
  }, [pcrEnabled]);

  // Cleanup timers on unmount
  useEffect(() => {
    return () => {
      if (fillTimerRef.current) clearTimeout(fillTimerRef.current);
      clearTransitionTimers();
    };
  }, [clearTransitionTimers]);

  // Drive the fill animation with sequential timeouts
  useEffect(() => {
    if (phase !== "filling") return;

    const allItems = [...PROJECT_RULES, ...SESSION_MESSAGES];

    if (fillIndex < allItems.length) {
      fillTimerRef.current = setTimeout(() => {
        setContextItems((prev) => [...prev, allItems[fillIndex]]);
        setFillIndex((prev) => prev + 1);
      }, FILL_INTERVAL_MS);
    } else {
      // Filling done - move to full
      fillTimerRef.current = setTimeout(() => {
        setPhase("full");
      }, 200);
    }

    return () => {
      if (fillTimerRef.current) clearTimeout(fillTimerRef.current);
    };
  }, [phase, fillIndex]);

  const handleFillContext = useCallback(() => {
    if (phase !== "empty") return;
    clearTransitionTimers();
    setContextItems([]);
    setFillIndex(0);
    setPcrMessage(false);
    setPhase("filling");
  }, [clearTransitionTimers, phase]);

  const handleCompact = useCallback(() => {
    if (phase !== "full") return;
    clearTransitionTimers();
    setPhase("compacting");

    // After compaction animation: remove old messages and rules
    scheduleTransition(() => {
      // Keep only the last 3 messages (simulating compaction keeping recent context)
      setContextItems((prev) => prev.filter((item) => item.type !== "rule").slice(-3));
      setPhase("compacted");

      // If PCR is enabled, fire the reminder after a short delay
      if (pcrEnabledRef.current) {
        scheduleTransition(() => {
          setPhase("pcr-firing");
          setPcrMessage(true);

          // After PCR fires, restore rules
          scheduleTransition(() => {
            setContextItems((prev) => [...PROJECT_RULES, ...prev]);
            setPhase("restored");
          }, RESTORE_MS);
        }, PCR_FIRE_MS);
      }
    }, COMPACT_ANIM_MS);
  }, [clearTransitionTimers, phase, scheduleTransition]);

  const handleReset = useCallback(() => {
    if (fillTimerRef.current) clearTimeout(fillTimerRef.current);
    clearTransitionTimers();
    setPhase("empty");
    setContextItems([]);
    setFillIndex(0);
    setPcrMessage(false);
  }, [clearTransitionTimers]);

  // Compute context usage percentage
  const maxItems = PROJECT_RULES.length + SESSION_MESSAGES.length;
  const usagePercent = Math.round((contextItems.length / maxItems) * 100);

  const statusInfo = getStatusInfo(phase, pcrEnabled);
  const canToggle = phase === "empty" || phase === "full";

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* PCR toggle and the one action that applies now */}
      <div className="flex min-h-16 items-center justify-between gap-4 border-b border-border px-4 py-2 sm:px-5">
        <button
          type="button"
          aria-pressed={pcrEnabled}
          aria-disabled={!canToggle}
          onClick={() => {
            if (canToggle) setPcrEnabled((prev) => !prev);
          }}
          className={cn(
            "flex min-h-11 items-center gap-3 rounded-md text-left text-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
            !canToggle && "cursor-default",
          )}
        >
          <span
            aria-hidden="true"
            className={cn(
              "relative h-5 w-9 shrink-0 rounded-full transition-colors",
              pcrEnabled ? "bg-green" : "bg-muted-foreground/40",
            )}
          >
            <span
              className={cn(
                "absolute left-0.5 top-0.5 size-4 rounded-full bg-background transition-transform",
                pcrEnabled && "translate-x-4",
              )}
            />
          </span>
          <span>
            <span className="font-semibold text-foreground">PCR Hook</span>{" "}
            <span className={pcrEnabled ? "text-green" : "text-muted-foreground"}>
              {pcrEnabled ? "Enabled" : "Disabled"}
            </span>
          </span>
        </button>

        {phase === "empty" && (
          <Button disableMotion onClick={handleFillContext}>
            Fill Context
          </Button>
        )}
        {phase === "full" && (
          <Button disableMotion onClick={handleCompact}>
            <Shrink aria-hidden="true" />
            Compact
          </Button>
        )}
        {(phase === "compacted" || phase === "restored") && (
          <Button variant="outline" disableMotion onClick={handleReset}>
            <RotateCcw aria-hidden="true" />
            Reset
          </Button>
        )}
      </div>

      {/* Context usage */}
      <div className="space-y-3 border-b border-border px-4 py-4 sm:px-5">
        <div className="flex items-baseline justify-between gap-3 text-sm text-muted-foreground">
          <span>Context Window Usage</span>
          <span className="font-mono text-xs">
            {contextItems.length}/{maxItems} items
          </span>
        </div>
        <div className="h-1.5 overflow-hidden rounded-full bg-border">
          <motion.div
            animate={{ width: `${usagePercent}%` }}
            transition={{ type: "spring", stiffness: 100, damping: 20 }}
            className={cn(
              "h-full rounded-full transition-colors",
              usagePercent >= 90 ? "bg-destructive" : usagePercent >= 60 ? "bg-amber" : "bg-primary",
            )}
          />
        </div>
        <p className={cn("flex items-start gap-2 text-sm", statusInfo.tone)}>
          <statusInfo.Icon className="mt-0.5 size-4 shrink-0" aria-hidden="true" />
          {statusInfo.label}
        </p>
      </div>

      {/* Context window contents */}
      <div className="min-h-[200px] px-4 py-4 sm:px-5">
        <p className="mb-2 text-sm font-semibold text-foreground">Agent Context Window</p>

        {contextItems.length === 0 && phase === "empty" && (
          <p className="text-sm text-muted-foreground">
            Empty. Click &ldquo;Fill Context&rdquo; to simulate a session.
          </p>
        )}

        <ul className="font-mono text-xs leading-5">
          <AnimatePresence mode="popLayout">
            {contextItems.map((item) => (
              <motion.li
                key={`${item.type}-${item.id}`}
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                exit={{ opacity: 0 }}
                transition={{ type: "spring", stiffness: 200, damping: 25 }}
                layout
                className="grid grid-cols-[3.75rem_minmax(0,1fr)] py-1"
              >
                <span className={item.type === "rule" ? "text-primary" : "text-muted-foreground"}>
                  {ITEM_TAG[item.type]}
                </span>
                <span className={item.type === "rule" ? "text-foreground" : "text-muted-foreground"}>
                  {item.label}
                </span>
              </motion.li>
            ))}
          </AnimatePresence>
        </ul>
      </div>

      {/* PCR hook output */}
      <AnimatePresence>
        {pcrMessage && (
          <motion.div
            initial={{ opacity: 0, height: 0 }}
            animate={{ opacity: 1, height: "auto" }}
            exit={{ opacity: 0, height: 0 }}
            transition={{ type: "spring", stiffness: 200, damping: 25 }}
            className="overflow-hidden"
          >
            <div className="border-t border-border px-4 py-4 sm:px-5">
              <p className="text-sm font-semibold text-foreground">PCR Hook Fired</p>
              <code className="mt-2 block whitespace-pre-wrap font-mono text-xs leading-5 text-green">
                {`[PCR] Context compaction detected.\n[PCR] Reminder: Re-read AGENTS.md now.\n[PCR] Restoring project rules and conventions...`}
              </code>
            </div>
          </motion.div>
        )}
      </AnimatePresence>

      {/* Outcome summary */}
      <AnimatePresence>
        {(phase === "compacted" || phase === "restored") && (
          <motion.div
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            transition={{ type: "spring", stiffness: 200, damping: 25 }}
            className="border-t border-border px-4 py-4 sm:px-5"
          >
            <p
              className={cn(
                "flex items-center gap-2 font-semibold",
                phase === "restored" ? "text-green" : "text-destructive",
              )}
            >
              {phase === "restored" ? (
                <CheckCircle2 className="size-4 shrink-0" aria-hidden="true" />
              ) : (
                <XCircle className="size-4 shrink-0" aria-hidden="true" />
              )}
              {phase === "restored" ? "Rules Restored Successfully" : "Rules Lost After Compaction"}
            </p>
            <p className="mt-1.5 max-w-[65ch] text-sm leading-relaxed text-muted-foreground">
              {phase === "restored"
                ? "PCR detected the compaction event and reminded the agent to re-read AGENTS.md. All project rules and conventions have been restored to the context window."
                : "Without PCR, the agent has no reminder to re-read project rules. It will continue working but may violate conventions like using npm instead of bun, or deleting files without permission."}
            </p>
            {phase === "compacted" && !pcrEnabled && (
              <p className="mt-2 text-sm text-foreground">
                Toggle PCR on and reset to see how the hook prevents this.
              </p>
            )}
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

/** Returns status indicator props based on current simulation phase. */
function getStatusInfo(phase: SimPhase, pcrEnabled: boolean) {
  switch (phase) {
    case "empty":
      return {
        Icon: Brain,
        tone: "text-muted-foreground",
        label: "Agent idle, ready to start a session",
      };
    case "filling":
      return {
        Icon: Brain,
        tone: "text-foreground",
        label: "Agent working, context window filling up...",
      };
    case "full":
      return {
        Icon: AlertTriangle,
        tone: "text-amber",
        label: "Context window full, compaction required",
      };
    case "compacting":
      return {
        Icon: Shrink,
        tone: "text-amber",
        label: "Compacting context, removing old messages...",
      };
    case "compacted":
      return pcrEnabled
        ? {
            Icon: BellRing,
            tone: "text-foreground",
            label: "Compaction complete, PCR hook will fire...",
          }
        : {
            Icon: ShieldAlert,
            tone: "text-destructive",
            label: "Compaction complete, project rules lost",
          };
    case "pcr-firing":
      return {
        Icon: BellRing,
        tone: "text-foreground",
        label: "PCR firing, reminding agent to re-read AGENTS.md...",
      };
    case "restored":
      return {
        Icon: ShieldCheck,
        tone: "text-green",
        label: "Context restored, agent has re-read project rules",
      };
  }
}
