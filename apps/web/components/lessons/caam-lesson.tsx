"use client";

import {
  ArrowLeftRight,
  ChevronLeft,
  ChevronRight,
  Gauge,
  Key,
  RefreshCw,
  ShieldCheck,
  Terminal,
  Timer,
  Users,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { cn, handleHorizontalScrollKeyDown } from "@/lib/utils";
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

export function CaamLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Manage multiple AI provider accounts and automatically rotate when rate limits hit to keep
        your agents running continuously.
      </GoalBanner>

      {/* Section 1: What Is CAAM */}
      <Section title="What Is CAAM?" icon={<Users className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>CAAM (Coding Agent Account Manager)</Highlight> saves the subscription logins
          (Claude Max, GPT Pro, Gemini Ultra, and more) of each agent CLI and swaps between them
          when usage limits hit. Instead of waiting for cooldowns, your agents keep working on the
          next available account.
        </Paragraph>
        <Paragraph>
          When running agent swarms with NTM, each agent consumes quota fast. CAAM tracks
          per-profile cooldown state and swaps auth files so agents experience near-zero downtime
          from throttling.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<ArrowLeftRight className="h-5 w-5" />}
              title="Account Switching"
              description="Swap saved subscription logins in under 100ms"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<Timer className="h-5 w-5" />}
              title="Cooldown Tracking"
              description="Per-account rate limit state with TTL"
              gradient="from-violet-500/20 to-purple-500/20"
            />
            <FeatureCard
              icon={<Gauge className="h-5 w-5" />}
              title="Usage Metrics"
              description="Track tokens and costs per account"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Key className="h-5 w-5" />}
              title="Multi-Provider"
              description="Claude, Codex, Antigravity, Gemini, Grok, OpenCode, Cursor"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
        <div className="mt-8">
          <InteractiveAccountRotation />
        </div>
      </Section>

      <Divider />

      {/* Section 2: Quick Start */}
      <Section title="Quick Start" icon={<Key className="h-5 w-5" />} delay={0.15}>
        <Paragraph>Save each logged-in account once, then let CAAM handle switching.</Paragraph>

        <CodeBlock
          code={`# Log in to each account once with the tool's normal flow, then save it
caam backup claude work@example.com

# /login to the second account inside Claude Code, then save it too
caam backup claude personal@example.com

# Same for Codex, Antigravity (agy), Gemini, Grok, OpenCode, Cursor
caam backup codex team@example.com

# List saved profiles
caam ls

# Check which profile is active for each tool
caam status`}
          filename="Account Setup"
        />

        <TipBox variant="warning">
          Saved profiles are copies of each CLI&apos;s auth files under
          ~/.local/share/caam/vault. Treat that directory like credentials and never commit it.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "caam ls", description: "List saved profiles" },
            { command: "caam status", description: "Show the active profile and health per tool" },
            {
              command: "caam activate <tool> <profile>",
              description: "Switch to a specific saved profile",
            },
            {
              command: "caam next <tool>",
              description: "Rotate to the best available profile (alias: rotate)",
            },
            {
              command: "caam cooldown set <tool>/<profile>",
              description: "Mark a profile as rate-limited",
            },
            { command: "caam cooldown clear <tool>/<profile>", description: "Clear a cooldown early" },
            { command: "caam delete <tool> <profile>", description: "Remove a saved profile" },
          ]}
        />

        <TipBox variant="tip">
          Use <code>caam next claude</code> in your agent startup scripts. It picks the healthiest
          profile that is not cooling down (add --usage-aware to factor in live quota).
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Rate Limit Strategy */}
      <Section title="Rate Limit Strategy" icon={<RefreshCw className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          CAAM combines cooldowns, profile health, and live quota to make rotation decisions:
        </Paragraph>

        <CodeBlock
          code={`# Live quota for every saved Claude profile
caam limits claude

# Pick the best profile (cooldown, health, recency, plan, live quota)
caam next claude --usage-aware

# When an agent hits a rate limit, mark the active profile (default 60 min)
caam cooldown set claude

# Or mark a specific profile for a custom duration
caam cooldown set claude/work-account --minutes 5

# Rotation skips profiles that are still cooling down
caam next claude`}
          filename="Rate Limit Management"
        />

        <TipBox variant="info">
          CAAM&apos;s smart rotation scores cooldown state, token health, recency (it avoids
          profiles used in the last 30 minutes) and plan type, plus a little random jitter. This
          prevents hot-spotting on a single account.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 5: NTM Integration */}
      <Section title="CAAM + Agent Swarms" icon={<ShieldCheck className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          When NTM spawns multiple agents, each one can run in its own isolated CAAM profile to
          maximize throughput.
        </Paragraph>

        <CodeBlock
          code={`# Give each parallel agent its own isolated profile
caam profile add claude agent-2

# Claude logs in from inside the session: start it once and type /login
caam exec claude agent-2

# Later runs reuse that login
caam exec claude agent-2 -- -p "implement feature X"

# List running caam sessions
caam sessions

# Usage history across profiles for the last day
caam usage --days 1`}
          filename="Multi-Agent Setup"
        />

        <dl className="divide-y divide-border border-y border-border">
          {[
            ["CAAM + NTM", "Assign accounts per spawned agent for parallel throughput"],
            ["CAAM + CAUT", "Check each provider's remaining quota before CAAM switches accounts"],
            ["CAAM + SLB", "SLB gates dangerous commands; CAAM keeps every agent logged in"],
            [
              "CAAM + ASB",
              "Back up agent settings with ASB (credential files are excluded by default; CAAM keeps the logins)",
            ],
          ].map(([term, detail]) => (
            <div
              key={term}
              className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[11rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{term}</dt>
              <dd className="text-muted-foreground">{detail}</dd>
            </div>
          ))}
        </dl>
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Interactive Account Rotation Control Panel
// ---------------------------------------------------------------------------

type AccountStatus = "active" | "standby" | "cooldown" | "recovering";

interface Account {
  id: string;
  name: string;
  provider: "Anthropic" | "OpenAI" | "Google";
  usagePct: number;
  rateLimitPct: number;
  tokensSent: number;
  status: AccountStatus;
  cooldownSec: number;
  sparkline: number[];
}

interface Scenario {
  id: string;
  label: string;
  description: string;
  accounts: Account[];
  activeAccountId: string;
  terminalLines: string[];
  rotationEvent: { from: string; to: string } | null;
  switchTimeMs: number;
}

function makeSparkline(base: number, variance: number, length: number): number[] {
  const result: number[] = [];
  for (let i = 0; i < length; i++) {
    result.push(
      Math.max(
        0,
        Math.min(
          100,
          base + (i % 3 === 0 ? variance : i % 3 === 1 ? -variance * 0.6 : variance * 0.3),
        ),
      ),
    );
  }
  return result;
}

const SCENARIOS: Scenario[] = [
  {
    id: "normal",
    label: "Normal Usage",
    description:
      "All accounts healthy. Active account handling requests at moderate load. Rate limits well within safe range.",
    accounts: [
      {
        id: "a1",
        name: "work-primary",
        provider: "Anthropic",
        usagePct: 34,
        rateLimitPct: 22,
        tokensSent: 142000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(30, 8, 12),
      },
      {
        id: "a2",
        name: "work-backup",
        provider: "Anthropic",
        usagePct: 8,
        rateLimitPct: 5,
        tokensSent: 23000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(8, 3, 12),
      },
      {
        id: "o1",
        name: "openai-main",
        provider: "OpenAI",
        usagePct: 15,
        rateLimitPct: 10,
        tokensSent: 67000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(15, 5, 12),
      },
      {
        id: "g1",
        name: "gemini-pro",
        provider: "Google",
        usagePct: 3,
        rateLimitPct: 2,
        tokensSent: 11000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(3, 2, 12),
      },
    ],
    activeAccountId: "a1",
    terminalLines: [
      "$ caam limits",
      "Live limits for saved profiles",
      "",
      "TOOL        PROFILE        STATUS   COOLDOWN  TOKENS/24H",
      "claude      work-primary   active   --        142,000",
      "claude      work-backup    standby  --         23,000",
      "codex       openai-main    standby  --         67,000",
      "gemini      gemini-pro     standby  --         11,000",
      "",
      "Active: work-primary (claude)",
      "Rate limit headroom: 78%",
    ],
    rotationEvent: null,
    switchTimeMs: 0,
  },
  {
    id: "approaching",
    label: "Rate Limit Near",
    description:
      "Primary account approaching rate limit. CAAM detects 87% usage and pre-selects the next account for rotation.",
    accounts: [
      {
        id: "a1",
        name: "work-primary",
        provider: "Anthropic",
        usagePct: 87,
        rateLimitPct: 85,
        tokensSent: 392000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(75, 12, 12),
      },
      {
        id: "a2",
        name: "work-backup",
        provider: "Anthropic",
        usagePct: 8,
        rateLimitPct: 5,
        tokensSent: 23000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(8, 3, 12),
      },
      {
        id: "o1",
        name: "openai-main",
        provider: "OpenAI",
        usagePct: 22,
        rateLimitPct: 14,
        tokensSent: 97000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(20, 6, 12),
      },
      {
        id: "g1",
        name: "gemini-pro",
        provider: "Google",
        usagePct: 5,
        rateLimitPct: 3,
        tokensSent: 18000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(5, 2, 12),
      },
    ],
    activeAccountId: "a1",
    terminalLines: [
      "$ caam limits",
      "! WARNING: work-primary at 87% rate limit",
      "",
      "TOOL        PROFILE        STATUS   COOLDOWN  TOKENS/24H",
      "claude      work-primary   active   --        392,000",
      "claude      work-backup    standby  --         23,000",
      "codex       openai-main    standby  --         97,000",
      "gemini      gemini-pro     standby  --         18,000",
      "",
      "! Best next claude profile: work-backup",
      "  Estimated switch time: <100ms",
    ],
    rotationEvent: null,
    switchTimeMs: 0,
  },
  {
    id: "switch",
    label: "Instant Switch",
    description:
      "Rate limit hit! CAAM instantly rotates to work-backup in 47ms. No agent downtime. The depleted account enters cooldown.",
    accounts: [
      {
        id: "a1",
        name: "work-primary",
        provider: "Anthropic",
        usagePct: 100,
        rateLimitPct: 100,
        tokensSent: 450000,
        status: "cooldown",
        cooldownSec: 300,
        sparkline: makeSparkline(90, 10, 12),
      },
      {
        id: "a2",
        name: "work-backup",
        provider: "Anthropic",
        usagePct: 12,
        rateLimitPct: 8,
        tokensSent: 31000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(10, 4, 12),
      },
      {
        id: "o1",
        name: "openai-main",
        provider: "OpenAI",
        usagePct: 22,
        rateLimitPct: 14,
        tokensSent: 97000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(20, 6, 12),
      },
      {
        id: "g1",
        name: "gemini-pro",
        provider: "Google",
        usagePct: 5,
        rateLimitPct: 3,
        tokensSent: 18000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(5, 2, 12),
      },
    ],
    activeAccountId: "a2",
    terminalLines: [
      "! Rate limit hit on work-primary",
      "$ caam cooldown set claude/work-primary --minutes 5",
      "Recorded cooldown for claude/work-primary (5m remaining)",
      "",
      "$ caam next claude",
      "Switched claude to 'work-backup' (1 other profile available)",
      "  Switch completed in 47ms",
      "",
      "$ caam status",
      "Active: work-backup (claude)",
      "Cooldown: work-primary (4m 53s)",
    ],
    rotationEvent: { from: "a1", to: "a2" },
    switchTimeMs: 47,
  },
  {
    id: "cooldown",
    label: "Cooldown Timer",
    description:
      "Primary account cooling down with 3:42 remaining. Backup account handling all traffic. Usage rising steadily on backup.",
    accounts: [
      {
        id: "a1",
        name: "work-primary",
        provider: "Anthropic",
        usagePct: 100,
        rateLimitPct: 100,
        tokensSent: 450000,
        status: "cooldown",
        cooldownSec: 222,
        sparkline: makeSparkline(95, 5, 12),
      },
      {
        id: "a2",
        name: "work-backup",
        provider: "Anthropic",
        usagePct: 48,
        rateLimitPct: 38,
        tokensSent: 156000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(35, 10, 12),
      },
      {
        id: "o1",
        name: "openai-main",
        provider: "OpenAI",
        usagePct: 22,
        rateLimitPct: 14,
        tokensSent: 97000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(20, 6, 12),
      },
      {
        id: "g1",
        name: "gemini-pro",
        provider: "Google",
        usagePct: 5,
        rateLimitPct: 3,
        tokensSent: 18000,
        status: "standby",
        cooldownSec: 0,
        sparkline: makeSparkline(5, 2, 12),
      },
    ],
    activeAccountId: "a2",
    terminalLines: [
      "$ caam limits",
      "Live limits for saved profiles",
      "",
      "TOOL        PROFILE        STATUS    COOLDOWN  TOKENS/24H",
      "claude      work-primary   cooldown  3m 42s    450,000",
      "claude      work-backup    active    --        156,000",
      "codex       openai-main    standby   --         97,000",
      "gemini      gemini-pro     standby   --         18,000",
      "",
      "Active: work-backup (claude)",
      "work-primary rejoins rotation when its cooldown ends",
    ],
    rotationEvent: null,
    switchTimeMs: 0,
  },
  {
    id: "multi-balance",
    label: "Multi-Provider",
    description:
      "High-throughput swarm: each agent runs in its own isolated profile via caam exec, so load spreads across every account and no single one hits its limit.",
    accounts: [
      {
        id: "a1",
        name: "work-primary",
        provider: "Anthropic",
        usagePct: 42,
        rateLimitPct: 35,
        tokensSent: 189000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(40, 8, 12),
      },
      {
        id: "a2",
        name: "work-backup",
        provider: "Anthropic",
        usagePct: 38,
        rateLimitPct: 30,
        tokensSent: 164000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(35, 7, 12),
      },
      {
        id: "o1",
        name: "openai-main",
        provider: "OpenAI",
        usagePct: 55,
        rateLimitPct: 48,
        tokensSent: 245000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(50, 10, 12),
      },
      {
        id: "g1",
        name: "gemini-pro",
        provider: "Google",
        usagePct: 31,
        rateLimitPct: 22,
        tokensSent: 134000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(28, 6, 12),
      },
    ],
    activeAccountId: "a1",
    terminalLines: [
      "$ caam sessions",
      "",
      "PROVIDER  PROFILE        PID    STARTED      STATUS",
      "--------  -------        ---    -------      ------",
      "claude    work-primary   41022  2 hours ago  active",
      "claude    work-backup    41187  2 hours ago  active",
      "codex     openai-main    41355  2 hours ago  active",
      "gemini    gemini-pro     41520  2 hours ago  active",
      "",
      "4 agents on 4 separate profiles (caam exec)",
      "No profile above 60% of its limit",
    ],
    rotationEvent: null,
    switchTimeMs: 0,
  },
  {
    id: "failover",
    label: "Emergency",
    description:
      "Both Claude profiles are exhausted. CAAM activates the best Codex and Gemini profiles so agents restarted on those CLIs keep working.",
    accounts: [
      {
        id: "a1",
        name: "work-primary",
        provider: "Anthropic",
        usagePct: 100,
        rateLimitPct: 100,
        tokensSent: 450000,
        status: "cooldown",
        cooldownSec: 999,
        sparkline: makeSparkline(95, 5, 12),
      },
      {
        id: "a2",
        name: "work-backup",
        provider: "Anthropic",
        usagePct: 100,
        rateLimitPct: 100,
        tokensSent: 412000,
        status: "cooldown",
        cooldownSec: 999,
        sparkline: makeSparkline(92, 5, 12),
      },
      {
        id: "o1",
        name: "openai-main",
        provider: "OpenAI",
        usagePct: 68,
        rateLimitPct: 58,
        tokensSent: 305000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(55, 12, 12),
      },
      {
        id: "g1",
        name: "gemini-pro",
        provider: "Google",
        usagePct: 52,
        rateLimitPct: 42,
        tokensSent: 228000,
        status: "active",
        cooldownSec: 0,
        sparkline: makeSparkline(42, 10, 12),
      },
    ],
    activeAccountId: "o1",
    terminalLines: [
      "$ caam next claude",
      "!! No usable claude profile",
      "  work-primary: cooldown (limit hit)",
      "  work-backup:  cooldown (limit hit)",
      "",
      "$ caam next codex --usage-aware",
      "Switched codex to 'openai-main' (38ms)",
      "$ caam next gemini",
      "Switched gemini to 'gemini-pro' (44ms)",
      "  Total failover time: 82ms",
      "",
      "Restart agents on codex and gemini to keep working",
    ],
    rotationEvent: { from: "a1", to: "o1" },
    switchTimeMs: 82,
  },
];

// ---------------------------------------------------------------------------
// Sub-components
// ---------------------------------------------------------------------------

function SparklineChart({ data }: { data: number[] }) {
  const width = 64;
  const height = 20;
  const points = data
    .map((v, i) => {
      const x = (i / (data.length - 1)) * width;
      const y = height - (v / 100) * height;
      return `${x},${y}`;
    })
    .join(" ");

  return (
    <svg width={width} height={height} aria-hidden="true" className="overflow-visible">
      <polyline
        points={points}
        fill="none"
        stroke="var(--muted-foreground)"
        strokeWidth={1.5}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

function UsageMeter({ label, pct, detail }: { label: string; pct: number; detail?: string }) {
  return (
    <div className="min-w-0">
      <p className="flex justify-between gap-2 text-xs text-muted-foreground">
        {label}
        <span className="font-mono text-foreground">{detail ?? `${pct}%`}</span>
      </p>
      <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-muted">
        <div
          className={cn(
            "h-full",
            pct >= 90 ? "bg-destructive" : pct >= 70 ? "bg-amber" : "bg-green",
          )}
          style={{ width: `${pct}%` }}
        />
      </div>
    </div>
  );
}

const STATUS_STYLES: Record<AccountStatus, { label: string; text: string }> = {
  active: { label: "Active", text: "text-green" },
  standby: { label: "Standby", text: "text-muted-foreground" },
  cooldown: { label: "Cooldown", text: "text-destructive" },
  recovering: { label: "Recovering", text: "text-amber" },
};

function formatCooldown(seconds: number) {
  return `${Math.floor(seconds / 60)}:${(seconds % 60).toString().padStart(2, "0")}`;
}

function formatTokens(n: number): string {
  if (n >= 1000000) return `${(n / 1000000).toFixed(1)}M`;
  if (n >= 1000) return `${(n / 1000).toFixed(0)}K`;
  return String(n);
}

function MiniTerminal({ lines }: { lines: string[] }) {
  return (
    <pre
      tabIndex={0}
      role="region"
      aria-label="Terminal output (scrollable)"
      onKeyDown={handleHorizontalScrollKeyDown}
      className="h-60 overflow-auto border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 focus-visible:-outline-offset-2 sm:px-5"
    >
      {lines.map((line, i) => (
        <span
          key={`${i}-${line.slice(0, 20)}`}
          className={cn(
            "block min-h-5",
            line.startsWith("$")
              ? "text-foreground"
              : line.startsWith("!")
                ? "text-amber"
                : "text-muted-foreground",
          )}
        >
          {line}
        </span>
      ))}
    </pre>
  );
}

function AccountRow({ account, isCurrent }: { account: Account; isCurrent: boolean }) {
  const status = STATUS_STYLES[account.status];

  return (
    <li className="grid grid-cols-2 items-center gap-x-5 gap-y-3 py-3 sm:grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)_minmax(0,1fr)_7rem_7rem]">
      <div className="min-w-0">
        <p className={cn("truncate text-sm font-medium", isCurrent ? "text-primary" : "text-foreground")}>
          {account.name}
        </p>
        <p className="text-xs text-muted-foreground">{account.provider}</p>
      </div>
      <p className={cn("text-right text-xs sm:order-last", status.text)}>
        {status.label}
        {account.status === "cooldown" && account.cooldownSec > 0 && (
          <span className="ml-1.5 font-mono">{formatCooldown(account.cooldownSec)}</span>
        )}
      </p>
      <UsageMeter label="Usage" pct={account.usagePct} />
      <UsageMeter label="Rate Limit" pct={account.rateLimitPct} />
      <div className="flex items-center justify-between gap-2 max-sm:col-span-2">
        <SparklineChart data={account.sparkline} />
        <span className="font-mono text-xs text-muted-foreground">
          {formatTokens(account.tokensSent)}
        </span>
      </div>
    </li>
  );
}

function RecoveryTimeline({ accounts }: { accounts: Account[] }) {
  const cooldownAccounts = accounts.filter((a) => a.status === "cooldown");

  return (
    <div className="min-w-0 p-4 sm:p-5">
      <p className="mb-3 text-sm font-semibold text-foreground">Recovery Timeline</p>
      {cooldownAccounts.length === 0 && (
        <p className="text-sm text-muted-foreground">No accounts cooling down</p>
      )}
      <div className="space-y-3">
        {cooldownAccounts.map((acc) => (
          <div key={acc.id}>
            <p className="flex justify-between gap-2 text-xs text-muted-foreground">
              {acc.name}
              <span className="font-mono text-foreground">{formatCooldown(acc.cooldownSec)}</span>
            </p>
            <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-muted">
              <div
                className="h-full bg-primary"
                style={{ width: `${Math.min((acc.cooldownSec / 300) * 100, 100)}%` }}
              />
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}

function ProviderSummary({ accounts }: { accounts: Account[] }) {
  const providers = ["Anthropic", "OpenAI", "Google"] as const;

  return (
    <div className="min-w-0 p-4 sm:p-5">
      <p className="mb-3 text-sm font-semibold text-foreground">Provider Load</p>
      <div className="space-y-3">
        {providers.map((provider) => {
          const provAccounts = accounts.filter((a) => a.provider === provider);
          if (provAccounts.length === 0) return null;
          const avgUsage = Math.round(
            provAccounts.reduce((s, a) => s + a.usagePct, 0) / provAccounts.length,
          );
          const totalTokens = provAccounts.reduce((s, a) => s + a.tokensSent, 0);
          return (
            <UsageMeter
              key={provider}
              label={provider}
              pct={avgUsage}
              detail={`${formatTokens(totalTokens)} total`}
            />
          );
        })}
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Main interactive component
// ---------------------------------------------------------------------------

function InteractiveAccountRotation() {
  const [scenarioIdx, setScenarioIdx] = useState(0);
  const [animatedAccounts, setAnimatedAccounts] = useState<Account[]>(SCENARIOS[0].accounts);
  const animRef = useRef(0);
  const prevAccountsRef = useRef<Account[]>(SCENARIOS[0].accounts);

  const scenario = SCENARIOS[scenarioIdx];

  // Animate account values toward new targets
  useEffect(() => {
    const targetAccounts = scenario.accounts;
    const startAccounts = prevAccountsRef.current;
    const duration = 900;
    const t0 = performance.now();
    let running = true;

    function tick(now: number) {
      if (!running) return;
      const elapsed = now - t0;
      const progress = Math.min(elapsed / duration, 1);
      const ease = 1 - (1 - progress) ** 3;

      const interpolated = targetAccounts.map((target, i) => {
        const start = startAccounts[i] ?? target;
        return {
          ...target,
          usagePct: Math.round(start.usagePct + (target.usagePct - start.usagePct) * ease),
          rateLimitPct: Math.round(
            start.rateLimitPct + (target.rateLimitPct - start.rateLimitPct) * ease,
          ),
          tokensSent: Math.round(start.tokensSent + (target.tokensSent - start.tokensSent) * ease),
          cooldownSec: Math.round(
            start.cooldownSec + (target.cooldownSec - start.cooldownSec) * ease,
          ),
        };
      });

      setAnimatedAccounts(interpolated);

      if (progress < 1) {
        animRef.current = requestAnimationFrame(tick);
      } else {
        prevAccountsRef.current = targetAccounts;
      }
    }

    animRef.current = requestAnimationFrame(tick);
    return () => {
      running = false;
      cancelAnimationFrame(animRef.current);
    };
  }, [scenario.accounts]);

  const handleSelectScenario = useCallback((idx: number) => {
    setScenarioIdx(idx);
  }, []);

  const handleStepForward = useCallback(() => {
    setScenarioIdx((prev) => (prev + 1) % SCENARIOS.length);
  }, []);

  const handleStepBack = useCallback(() => {
    setScenarioIdx((prev) => (prev - 1 + SCENARIOS.length) % SCENARIOS.length);
  }, []);

  const rotFromName = scenario.rotationEvent
    ? (scenario.accounts.find((a) => a.id === scenario.rotationEvent?.from)?.name ?? "")
    : "";
  const rotToName = scenario.rotationEvent
    ? (scenario.accounts.find((a) => a.id === scenario.rotationEvent?.to)?.name ?? "")
    : "";

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="p-4 sm:p-5">
        <h3 className="font-semibold text-foreground">Account Rotation Control Panel</h3>
        <p className="mt-1 max-w-[65ch] text-sm text-muted-foreground">
          Step through scenarios to see how CAAM manages accounts, rate limits, and emergency
          failover
        </p>

        <div className="mt-4 grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
          {SCENARIOS.map((s, i) => (
            <button
              key={s.id}
              type="button"
              onClick={() => handleSelectScenario(i)}
              aria-pressed={scenarioIdx === i}
              className={cn(
                "min-h-11 rounded-md border px-3 text-sm font-medium transition-colors",
                scenarioIdx === i
                  ? "border-primary text-primary"
                  : "border-border text-muted-foreground hover:text-foreground",
              )}
            >
              {s.label}
            </button>
          ))}
        </div>

        <div className="mt-4 flex items-start justify-between gap-4">
          <div className="min-w-0 text-sm sm:min-h-16">
            <p className="max-w-[60ch] text-foreground">{scenario.description}</p>
            {scenario.rotationEvent && (
              <p className="mt-1 text-muted-foreground">
                Rotated {rotFromName} → <span className="text-green">{rotToName}</span>
                {scenario.switchTimeMs > 0 && (
                  <span className="ml-2 font-mono text-xs">{scenario.switchTimeMs}ms</span>
                )}
              </p>
            )}
          </div>
          <div className="flex shrink-0 gap-2">
            <button
              type="button"
              onClick={handleStepBack}
              aria-label="Previous scenario"
              className="flex h-11 w-11 items-center justify-center rounded-md border border-border text-foreground transition-colors hover:bg-muted"
            >
              <ChevronLeft className="h-4 w-4" />
            </button>
            <button
              type="button"
              onClick={handleStepForward}
              aria-label="Next scenario"
              className="flex h-11 w-11 items-center justify-center rounded-md border border-border text-foreground transition-colors hover:bg-muted"
            >
              <ChevronRight className="h-4 w-4" />
            </button>
          </div>
        </div>
      </div>

      <div className="border-t border-border p-4 sm:p-5">
        <div className="mb-3 flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
          <p className="text-sm font-semibold text-foreground">Accounts</p>
          <p className="flex flex-wrap gap-x-4 font-mono text-xs text-muted-foreground">
            <span>Active: {animatedAccounts.filter((a) => a.status === "active").length}</span>
            <span>Cooldown: {animatedAccounts.filter((a) => a.status === "cooldown").length}</span>
            <span>
              Total tokens: {formatTokens(animatedAccounts.reduce((s, a) => s + a.tokensSent, 0))}
            </span>
          </p>
        </div>
        <ul className="divide-y divide-border border-y border-border">
          {animatedAccounts.map((account) => (
            <AccountRow
              key={account.id}
              account={account}
              isCurrent={account.id === scenario.activeAccountId}
            />
          ))}
        </ul>
      </div>

      <div className="grid border-t border-border max-sm:divide-y max-sm:divide-border sm:grid-cols-2 sm:divide-x sm:divide-border">
        <ProviderSummary accounts={animatedAccounts} />
        <RecoveryTimeline accounts={animatedAccounts} />
      </div>

      <MiniTerminal lines={scenario.terminalLines} />
    </div>
  );
}
