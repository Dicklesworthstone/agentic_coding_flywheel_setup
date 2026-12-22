"use client";

import {
  AlertTriangle,
  Ban,
  Check,
  CheckCircle,
  Eye,
  Key,
  Lock,
  RefreshCw,
  Shield,
  ShieldAlert,
  ShieldCheck,
  Terminal,
  UserCheck,
  Users,
  Zap,
} from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion } from "@/components/motion";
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

const SAFETY_TOOLS = [
  ["DCG", "Pre-execution blocking of destructive commands"],
  ["SLB", "Two-person rule for dangerous commands"],
  ["CAAM", "Agent authentication switching"],
] as const;

const SLB_CASES = [
  {
    command: "rm -rf /",
    risk: "Deletes entire filesystem",
    slb: "Requires confirmation from two agents",
  },
  {
    command: "git push --force origin main",
    risk: "Overwrites shared history",
    slb: "Requires explicit approval",
  },
  {
    command: "DROP DATABASE production",
    risk: "Destroys production data",
    slb: "Two-person verification",
  },
  {
    command: "kubectl delete namespace prod",
    risk: "Takes down production services",
    slb: "Mandatory review",
  },
];

const CAAM_USE_CASES = [
  ["Personal vs Work", "Switch between personal and work subscriptions"],
  ["Rate Limits", "Rotate to a fresh account when hitting usage caps"],
  ["Cost Separation", "Use different subscriptions for different projects"],
  ["Multi-Account", "Manage multiple Claude Max / Codex accounts"],
] as const;

const BEST_PRACTICES = [
  {
    tool: "SLB",
    tips: [
      "Never bypass approval requirements",
      "Review commands before approving",
      "Use descriptive request messages",
      "Set up notifications for pending requests",
    ],
  },
  {
    tool: "DCG",
    tips: [
      "Read the block explanation before acting",
      "Prefer safer alternatives over allow-once",
      "Enable only the packs you need",
      "Re-register after updates: dcg install",
    ],
  },
  {
    tool: "CAAM",
    tips: [
      "Backup profiles before switching",
      "Use email as profile identifier",
      "Verify active profile with caam status",
      "Delete old profiles when no longer needed",
    ],
  },
];

const QUICK_REFERENCE = [
  {
    tool: "SLB",
    commands: [
      "slb pending",
      "slb run <cmd> --reason ...",
      "slb approve <id> --session-id ... --session-key ...",
      "slb status <id>",
    ],
  },
  {
    tool: "DCG",
    commands: [
      "dcg test '<cmd>' --explain",
      "dcg packs",
      "dcg allow-once <code>",
      "dcg doctor",
    ],
  },
  {
    tool: "CAAM",
    commands: [
      "caam ls [tool]",
      "caam backup <tool> <email>",
      "caam activate <tool> <email>",
      "caam status [tool]",
    ],
  },
];

export function SafetyToolsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Use DCG, SLB and CAAM for layered safety and account management.</GoalBanner>

      {/* Introduction */}
      <Section title="Safety First" icon={<Shield className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          AI agents are powerful but can cause damage if misused. The Agent Flywheel stack includes
          three safety tools:
        </Paragraph>

        <DefinitionRows rows={SAFETY_TOOLS} />
      </Section>

      <Divider />

      {/* SLB Section */}
      <Section
        title="SLB: Simultaneous Launch Button"
        icon={<Users className="h-5 w-5" />}
        delay={0.15}
      >
        <Paragraph>
          <Highlight>SLB</Highlight> implements a &quot;two-person rule&quot; for dangerous
          commands. Just like nuclear launch codes require two keys, SLB requires two approvals
          before executing risky operations.
        </Paragraph>

        <InteractiveSafetyDemo />
      </Section>

      {/* When to Use SLB */}
      <Section title="When to Use SLB" icon={<AlertTriangle className="h-5 w-5" />} delay={0.2}>
        <ul className="divide-y divide-border border-y border-border">
          {SLB_CASES.map((item) => (
            <li key={item.command} className="grid gap-x-8 gap-y-1 py-3.5 sm:grid-cols-2">
              <div>
                <code className="font-mono text-sm text-foreground">{item.command}</code>
                <p className="mt-0.5 text-[0.9375rem] text-muted-foreground">{item.risk}</p>
              </div>
              <p className="text-[0.9375rem] leading-relaxed text-secondary-foreground">
                {item.slb}
              </p>
            </li>
          ))}
        </ul>

        <TipBox variant="warning">
          Never bypass SLB protections. If a command requires two approvals, there&apos;s a reason.
          Get a second opinion.
        </TipBox>
      </Section>

      {/* SLB Commands */}
      <Section title="SLB Commands" icon={<Terminal className="h-5 w-5" />} delay={0.25}>
        <CommandList
          commands={[
            {
              command: "slb pending",
              description: "Show pending requests",
            },
            {
              command: 'slb run "rm -rf /tmp" --reason "Clean build"',
              description: "Request approval and execute when approved",
            },
            {
              command: "slb approve <id> --session-id <sid> --session-key <key>",
              description: "Approve a pending request",
            },
            {
              command: 'slb reject <id> --session-id <sid> --session-key <key> --reason "..."',
              description: "Reject a pending request",
            },
            {
              command: "slb status <request-id>",
              description: "Check status of a specific request",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* DCG Section */}
      <Section
        title="DCG: Destructive Command Guard"
        icon={<ShieldAlert className="h-5 w-5" />}
        delay={0.3}
      >
        <Paragraph>
          <Highlight>DCG</Highlight> blocks dangerous commands before they run. It inspects every
          shell command from Claude Code, Codex, Antigravity, and other hooked agent CLIs and stops
          destructive patterns like hard resets, force pushes, and recursive deletes.
        </Paragraph>
        <Paragraph>
          If a command is safe, it runs normally. If it&apos;s risky, DCG blocks it and suggests a
          safer alternative.
        </Paragraph>

        <TipBox variant="warning">
          Treat a DCG block as a safety checkpoint. Read the explanation and prefer the safer
          command whenever possible.
        </TipBox>
      </Section>

      {/* DCG Commands */}
      <Section title="DCG Commands" icon={<Terminal className="h-5 w-5" />} delay={0.35}>
        <CommandList
          commands={[
            {
              command: "dcg test '<command>' --explain",
              description: "Explain why a command would be blocked",
            },
            {
              command: "dcg packs",
              description: "List available protection packs",
            },
            {
              command: "dcg install",
              description: "Register the hook in Claude Code (--agy, --grok, etc. for other agents)",
            },
            {
              command: "dcg allow-once <code>",
              description: "Bypass a single approved command",
            },
            {
              command: "dcg doctor",
              description: "Check installation and hook status",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* CAAM Section */}
      <Section
        title="CAAM: Coding Agent Account Manager"
        icon={<Key className="h-5 w-5" />}
        delay={0.3}
      >
        <Paragraph>
          <Highlight>CAAM</Highlight> enables sub-100ms account switching for subscription-based AI
          services (Claude Max, Codex CLI, and Google/Antigravity access). Swap OAuth tokens
          instantly without re-authenticating.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Key className="h-5 w-5" />}
            title="Token Management"
            description="Backup and restore OAuth tokens for each tool"
          />
          <FeatureCard
            icon={<RefreshCw className="h-5 w-5" />}
            title="Instant Switching"
            description="Switch accounts in under 100ms by swapping auth files"
          />
          <FeatureCard
            icon={<Eye className="h-5 w-5" />}
            title="Multi-Tool Support"
            description="Works with Claude, Codex, Antigravity, Gemini, Grok, OpenCode, and Cursor"
          />
          <FeatureCard
            icon={<Lock className="h-5 w-5" />}
            title="Profile Backup"
            description="Save profiles by email for easy restoration"
          />
        </FeatureGrid>
      </Section>

      {/* CAAM Use Cases */}
      <Section title="CAAM Use Cases" icon={<UserCheck className="h-5 w-5" />} delay={0.35}>
        <DefinitionRows rows={CAAM_USE_CASES} />
      </Section>

      {/* CAAM Commands */}
      <Section title="CAAM Commands" icon={<Terminal className="h-5 w-5" />} delay={0.4}>
        <CommandList
          commands={[
            {
              command: "caam ls [tool]",
              description: "List saved profiles (claude, codex, agy)",
            },
            {
              command: "caam backup <tool> <email>",
              description: "Save current auth as a named profile",
            },
            {
              command: "caam activate <tool> <email>",
              description: "Activate a saved profile",
            },
            {
              command: "caam status [tool]",
              description: "Show currently active profile",
            },
            {
              command: "caam delete <tool> <email>",
              description: "Remove a saved profile",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* Integration with Agents */}
      <Section title="Integration with Agents" icon={<Zap className="h-5 w-5" />} delay={0.45}>
        <Paragraph>DCG, SLB, and CAAM integrate with Claude Code, Codex, and Antigravity:</Paragraph>

        <CodeBlock
          code={`# Example: DCG blocks a destructive command
$ claude "reset the repo"
> DCG: blocked git reset --hard
> Suggestion: git restore --staged .

# Example: Dangerous command triggers SLB
$ claude "delete all test files"
> SLB: This command requires approval
> Waiting for second approval...
> Run 'slb approve req-123 --session-id <sid> --session-key <key>' from another session

# Example: Switch Claude accounts for a project
$ caam activate claude work@company.com
> Activated profile 'work@company.com' for claude
> Auth files swapped in 47ms

$ claude "continue the project"
> Using profile: work@company.com`}
          language="bash"
        />
      </Section>

      <Divider />

      {/* Best Practices */}
      <Section title="Best Practices" icon={<CheckCircle className="h-5 w-5" />} delay={0.5}>
        <div className="grid gap-x-8 gap-y-6 md:grid-cols-3">
          {BEST_PRACTICES.map(({ tool, tips }) => (
            <div key={tool} className="border-t border-border pt-4">
              <h3 className="font-semibold text-foreground">{tool} Best Practices</h3>
              <ul className="mt-2 space-y-2 text-[0.9375rem] leading-snug text-muted-foreground">
                {tips.map((tip) => (
                  <li key={tip}>{tip}</li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      </Section>

      <Divider />

      {/* Quick Reference */}
      <Section title="Quick Reference" icon={<Terminal className="h-5 w-5" />} delay={0.55}>
        <div className="divide-y divide-border border-y border-border">
          {QUICK_REFERENCE.map(({ tool, commands }) => (
            <div key={tool} className="grid gap-x-6 gap-y-1.5 py-4 sm:grid-cols-[6rem_minmax(0,1fr)]">
              <h3 className="font-semibold text-foreground">{tool}</h3>
              <ul className="space-y-1.5 font-mono text-[0.8125rem] leading-6 text-secondary-foreground">
                {commands.map((cmd) => (
                  <li key={cmd} className="[overflow-wrap:anywhere]">
                    <span className="text-green">$ </span>
                    {cmd}
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      </Section>
    </div>
  );
}

function DefinitionRows({ rows }: { rows: readonly (readonly [string, string])[] }) {
  return (
    <dl className="divide-y divide-border border-y border-border">
      {rows.map(([term, detail]) => (
        <div key={term} className="grid gap-x-6 gap-y-0.5 py-3.5 sm:grid-cols-[10rem_minmax(0,1fr)]">
          <dt className="font-semibold text-foreground">{term}</dt>
          <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{detail}</dd>
        </div>
      ))}
    </dl>
  );
}

// =============================================================================
// INTERACTIVE SAFETY DEMO - try DCG and SLB side by side
// =============================================================================

interface DcgCommand {
  cmd: string;
  blocked: boolean;
  rule?: string;
  label: string;
}

const DCG_COMMANDS: DcgCommand[] = [
  {
    cmd: "rm -rf /",
    blocked: true,
    rule: "Recursive delete at root - catastrophic",
    label: "rm -rf /",
  },
  {
    cmd: "git reset --hard HEAD~10",
    blocked: true,
    rule: "Hard reset destroys uncommitted work",
    label: "git reset --hard",
  },
  {
    cmd: "DROP TABLE users;",
    blocked: true,
    rule: "DROP TABLE on production database",
    label: "DROP TABLE",
  },
  { cmd: "git status", blocked: false, label: "git status" },
  { cmd: "ls -la /tmp", blocked: false, label: "ls -la /tmp" },
  { cmd: "echo 'hello world'", blocked: false, label: "echo hello" },
];

const SLB_CRITICAL_CMD = "kubectl delete namespace production";

interface SecurityEvent {
  id: number;
  time: string;
  type: "blocked" | "allowed" | "approved";
  cmd: string;
}

const EVENT_TONE: Record<SecurityEvent["type"], string> = {
  blocked: "text-destructive",
  allowed: "text-green",
  approved: "text-amber",
};

function useTypewriter(text: string, isActive: boolean, speed = 40): string {
  const [displayed, setDisplayed] = useState("");
  const prevTextRef = useRef("");

  useEffect(() => {
    if (!isActive) {
      // eslint-disable-next-line react-hooks/set-state-in-effect -- reset the typewriter when it is deactivated
      setDisplayed("");
      prevTextRef.current = "";
      return;
    }
    if (text === prevTextRef.current) return;
    prevTextRef.current = text;
    setDisplayed("");
    let i = 0;
    const interval = setInterval(() => {
      i++;
      if (i <= text.length) {
        setDisplayed(text.slice(0, i));
      } else {
        clearInterval(interval);
      }
    }, speed);
    return () => clearInterval(interval);
  }, [text, isActive, speed]);

  return displayed;
}

function InteractiveSafetyDemo() {
  const [isProtected, setIsProtected] = useState(true);
  const [activeDcgCmd, setActiveDcgCmd] = useState<DcgCommand | null>(null);
  const [dcgResult, setDcgResult] = useState<"blocked" | "allowed" | null>(null);
  const [slbApproval1, setSlbApproval1] = useState(false);
  const [slbApproval2, setSlbApproval2] = useState(false);
  const [slbCountdown, setSlbCountdown] = useState<number | null>(null);
  const [slbExecuted, setSlbExecuted] = useState(false);
  const [events, setEvents] = useState<SecurityEvent[]>([
    { id: 0, time: "14:31:02", type: "blocked", cmd: "rm -rf /" },
    { id: 1, time: "14:31:15", type: "allowed", cmd: "git status" },
    { id: 2, time: "14:31:28", type: "approved", cmd: "slb approve req-42" },
  ]);
  const eventCounterRef = useRef(3);
  const dcgTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const slbTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const typedText = useTypewriter(
    activeDcgCmd?.cmd ?? "",
    activeDcgCmd !== null && dcgResult === null,
  );

  // Cleanup timers on unmount
  useEffect(() => {
    return () => {
      if (dcgTimerRef.current) clearTimeout(dcgTimerRef.current);
      if (slbTimerRef.current) clearTimeout(slbTimerRef.current);
    };
  }, []);

  const addEvent = (type: SecurityEvent["type"], cmd: string) => {
    const now = new Date();
    const time = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}:${String(now.getSeconds()).padStart(2, "0")}`;
    const id = eventCounterRef.current;
    eventCounterRef.current += 1;
    setEvents((prev) => [{ id, time, type, cmd }, ...prev].slice(0, 8));
  };

  const handleDcgCommand = (command: DcgCommand) => {
    if (dcgTimerRef.current) clearTimeout(dcgTimerRef.current);
    setDcgResult(null);
    setActiveDcgCmd(command);

    const typingDuration = command.cmd.length * 40 + 200;
    dcgTimerRef.current = setTimeout(() => {
      if (isProtected && command.blocked) {
        setDcgResult("blocked");
        addEvent("blocked", command.cmd);
      } else {
        setDcgResult("allowed");
        addEvent("allowed", command.cmd);
      }
    }, typingDuration);
  };

  const handleSlbApproval = (slot: 1 | 2) => {
    if (slbExecuted) return;
    if (slot === 1 && !slbApproval1) {
      setSlbApproval1(true);
      addEvent("approved", "Approval 1 granted");
    }
    if (slot === 2 && !slbApproval2) {
      setSlbApproval2(true);
      addEvent("approved", "Approval 2 granted");
    }
  };

  // Start countdown when both approvals are in
  useEffect(() => {
    if (slbApproval1 && slbApproval2 && !slbExecuted && slbCountdown === null) {
      const t = setTimeout(() => {
        setSlbCountdown(3);
      }, 0);
      return () => clearTimeout(t);
    }
  }, [slbApproval1, slbApproval2, slbExecuted, slbCountdown]);

  // Run countdown
  useEffect(() => {
    if (slbCountdown === null || slbCountdown <= 0) return;
    slbTimerRef.current = setTimeout(() => {
      setSlbCountdown((c) => (c !== null ? c - 1 : null));
    }, 1000);
    return () => {
      if (slbTimerRef.current) clearTimeout(slbTimerRef.current);
    };
  }, [slbCountdown]);

  // Execute when countdown reaches 0
  useEffect(() => {
    if (slbCountdown === 0 && !slbExecuted) {
      slbTimerRef.current = setTimeout(() => {
        setSlbExecuted(true);
        addEvent("approved", "kubectl delete namespace production");
      }, 200);
    }
  }, [slbCountdown, slbExecuted]);

  const resetSlb = () => {
    setSlbApproval1(false);
    setSlbApproval2(false);
    setSlbCountdown(null);
    setSlbExecuted(false);
  };

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex items-center justify-between gap-4 border-b border-border py-1.5 pl-4 pr-3 sm:pl-5">
        <h3 className="font-mono text-sm font-bold text-foreground">Safety Control Room</h3>
        <button
          type="button"
          onClick={() => setIsProtected((p) => !p)}
          className={cn(
            "flex min-h-11 items-center gap-2.5 rounded-md px-2 text-sm font-semibold focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
            isProtected ? "text-green" : "text-destructive",
          )}
        >
          <span
            aria-hidden="true"
            className={cn(
              "relative h-5 w-9 shrink-0 rounded-full transition-colors",
              isProtected ? "bg-green" : "bg-destructive",
            )}
          >
            <span
              className={cn(
                "absolute left-0.5 top-0.5 size-4 rounded-full bg-background transition-transform",
                isProtected && "translate-x-4",
              )}
            />
          </span>
          {isProtected ? "Protected" : "Unprotected"}
        </button>
      </div>

      <div className="grid lg:grid-cols-2">
        {/* DCG terminal */}
        <div className="min-w-0 px-4 py-4 sm:px-5">
          <p className="flex flex-wrap items-baseline justify-between gap-x-3 text-sm">
            <span className="font-semibold text-foreground">DCG Terminal</span>
            <span className="text-xs text-muted-foreground">destructive-command-guard v3.1</span>
          </p>

          <div className="mt-3 min-h-[7.5rem] rounded-md bg-background p-3 font-mono text-xs leading-5">
            {activeDcgCmd ? (
              <>
                <p className="text-foreground">
                  <span className="text-green">$</span>{" "}
                  {dcgResult !== null ? activeDcgCmd.cmd : `${typedText}|`}
                </p>
                {dcgResult === "blocked" && (
                  <div className="mt-2">
                    <p className="flex items-center gap-2 font-bold text-destructive">
                      <Ban className="size-4" aria-hidden="true" />
                      BLOCKED
                    </p>
                    <p className="mt-1 text-secondary-foreground">
                      <span className="text-muted-foreground">Rule:</span> {activeDcgCmd.rule}
                    </p>
                  </div>
                )}
                {dcgResult === "allowed" && (
                  <p
                    className={cn(
                      "mt-2 flex items-center gap-2",
                      isProtected ? "text-green" : "text-amber",
                    )}
                  >
                    <CheckCircle className="size-4 shrink-0" aria-hidden="true" />
                    {isProtected ? "ALLOWED - safe command" : "PASSED - no protection active"}
                  </p>
                )}
              </>
            ) : (
              <p className="text-muted-foreground">Click a command below to test DCG...</p>
            )}
          </div>

          <div className="mt-3 flex flex-wrap gap-2">
            {DCG_COMMANDS.map((command) => (
              <button
                key={command.cmd}
                type="button"
                onClick={() => handleDcgCommand(command)}
                className={cn(
                  "flex min-h-11 grow items-center gap-2 whitespace-nowrap rounded-md border px-3 font-mono text-xs text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
                  activeDcgCmd?.cmd === command.cmd ? "border-primary" : "border-border",
                )}
              >
                {command.blocked ? (
                  <ShieldAlert className="size-4 shrink-0 text-destructive" aria-hidden="true" />
                ) : (
                  <ShieldCheck className="size-4 shrink-0 text-green" aria-hidden="true" />
                )}
                {command.label}
              </button>
            ))}
          </div>
        </div>

        {/* SLB launch console */}
        <div className="min-w-0 border-border px-4 py-4 max-lg:border-t sm:px-5 lg:border-l">
          <p className="flex flex-wrap items-baseline justify-between gap-x-3 text-sm">
            <span className="font-semibold text-foreground">SLB Launch Console</span>
            <span className="text-xs text-muted-foreground">two-person rule</span>
          </p>

          <div className="mt-3 rounded-md bg-background p-3">
            <p className="text-xs text-amber">Critical Command Pending</p>
            <code className="mt-1 block whitespace-normal font-mono text-xs leading-5 text-foreground">
              {SLB_CRITICAL_CMD}
            </code>
          </div>

          <div className="mt-3 grid grid-cols-2 gap-2">
            <ApprovalSlot
              label="Approval 1"
              approved={slbApproval1}
              executed={slbExecuted}
              onApprove={() => handleSlbApproval(1)}
            />
            <ApprovalSlot
              label="Approval 2"
              approved={slbApproval2}
              executed={slbExecuted}
              onApprove={() => handleSlbApproval(2)}
            />
          </div>

          <div className="mt-3 flex min-h-11 items-center text-sm text-muted-foreground">
            {slbExecuted ? (
              <div className="flex flex-1 flex-wrap items-center justify-between gap-x-3">
                <p className="flex items-center gap-2 font-semibold text-green">
                  <CheckCircle className="size-4" aria-hidden="true" />
                  Executed successfully
                </p>
                <button
                  type="button"
                  onClick={resetSlb}
                  className="min-h-11 rounded-md px-1 text-primary underline underline-offset-4 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                >
                  Reset demo
                </button>
              </div>
            ) : slbCountdown !== null && slbCountdown > 0 ? (
              <p className="flex items-baseline gap-2 text-amber">
                Executing in...
                <span className="font-mono text-xl font-bold">{slbCountdown}</span>
              </p>
            ) : slbApproval1 || slbApproval2 ? (
              <p>
                {slbApproval1 && slbApproval2
                  ? "Both approvals in - preparing execution..."
                  : `Waiting for second approval (${slbApproval1 || slbApproval2 ? 1 : 0}/2)...`}
              </p>
            ) : (
              <p>Two approvals required to execute</p>
            )}
          </div>
        </div>
      </div>

      {/* Security events */}
      <div className="border-t border-border px-4 py-4 sm:px-5">
        <p className="text-sm font-semibold text-foreground">Security Events</p>
        <ul className="mt-2 font-mono text-xs leading-6">
          <AnimatePresence initial={false}>
            {events.slice(0, 5).map((event) => (
              <motion.li
                key={event.id}
                initial={{ opacity: 0, height: 0 }}
                animate={{ opacity: 1, height: "auto" }}
                exit={{ opacity: 0, height: 0 }}
                transition={{ type: "spring", stiffness: 200, damping: 25 }}
                className="grid grid-cols-[4.5rem_4.5rem_minmax(0,1fr)] gap-x-2 overflow-hidden"
              >
                <span className="text-muted-foreground">{event.time}</span>
                <span className={EVENT_TONE[event.type]}>{event.type}</span>
                <span className="truncate text-secondary-foreground">{event.cmd}</span>
              </motion.li>
            ))}
          </AnimatePresence>
        </ul>
      </div>
    </div>
  );
}

function ApprovalSlot({
  label,
  approved,
  executed,
  onApprove,
}: {
  label: string;
  approved: boolean;
  executed: boolean;
  onApprove: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onApprove}
      disabled={approved || executed}
      className={cn(
        "flex min-h-[4.5rem] flex-col items-start justify-center gap-0.5 rounded-md border px-3 text-left text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:cursor-default",
        approved ? "border-green" : "border-border hover:bg-muted",
      )}
    >
      <span className="flex items-center gap-2 font-semibold text-foreground">
        {approved ? (
          <Check className="size-4 text-green" aria-hidden="true" />
        ) : (
          <Key className="size-4 text-muted-foreground" aria-hidden="true" />
        )}
        {approved ? "Approved" : label}
      </span>
      {!approved && !executed && <span className="text-xs text-primary">Click to approve</span>}
    </button>
  );
}
