"use client";

import {
  AlertTriangle,
  ArrowRight,
  BarChart3,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Clock,
  DollarSign,
  Info,
  PieChart,
} from "lucide-react";
import { useCallback, useMemo, useState } from "react";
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

const PAIRINGS = [
  { name: "CAUT + RANO", detail: "RANO shows raw traffic; CAUT shows quota and cost" },
  {
    name: "CAUT + CAAM",
    detail: "Check remaining quota per provider before CAAM switches accounts",
  },
  { name: "CAUT + NTM", detail: "Check provider quota before spawning a swarm" },
  { name: "CAUT + TRU", detail: "Measure TRU compression savings in real tokens" },
];

export function CautLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Track LLM API usage across providers and agents to understand costs and optimize spending.
      </GoalBanner>

      {/* Section 1: What Is CAUT */}
      <Section title="What Is CAUT?">
        <Paragraph>
          <Highlight>CAUT (Coding Agent Usage Tracker)</Highlight> checks remaining quota,
          rate-limit windows, and credits across 16 coding-agent providers (Codex, Claude, Gemini,
          Cursor, Copilot, and more) from one CLI, and computes local cost from agent JSONL logs.
        </Paragraph>
        <Paragraph>
          When running multiple agents simultaneously, quota and costs can run out quickly. CAUT
          shows which providers are close to their limits and which sessions cost the most, helping
          you optimize your workflow.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<DollarSign className="h-5 w-5" />}
            title="Cost Tracking"
            description="Per-provider spend analysis"
          />
          <FeatureCard
            icon={<PieChart className="h-5 w-5" />}
            title="Usage Breakdown"
            description="Input vs output tokens"
          />
          <FeatureCard
            icon={<Clock className="h-5 w-5" />}
            title="Time Series"
            description="Historical usage trends"
          />
          <FeatureCard
            icon={<BarChart3 className="h-5 w-5" />}
            title="Multi-Agent"
            description="Track across all sessions"
          />
        </FeatureGrid>

        <InteractiveCostDashboard />
      </Section>

      <Divider />

      {/* Section 2: Quick Start */}
      <Section title="Quick Start">
        <Paragraph>Get a quick overview of your usage.</Paragraph>

        <CodeBlock
          code={`# Remaining quota, rate-limit windows and credits per provider
caut usage --provider all

# Local cost from Claude/Codex JSONL logs
caut cost

# Usage trend for the past week
caut history show --days 7

# Recent sessions with cost attribution
caut session --list`}
          filename="Basic Usage"
        />

        <TipBox variant="tip">
          Run <InlineCode>caut usage</InlineCode> at the end of each day to understand your usage
          patterns.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Commands */}
      <Section title="Essential Commands">
        <CommandList
          commands={[
            {
              command: "caut usage",
              description: "Quota, rate-limit windows and credits per provider",
            },
            { command: "caut cost", description: "Local cost from agent JSONL logs" },
            {
              command: "caut session --today",
              description: "Cost attribution for today's sessions",
            },
            { command: "caut history export --format csv", description: "Export usage history" },
          ]}
        />

        <TipBox variant="info">
          CAUT queries each provider through its CLI, browser cookies, OAuth tokens or API, and
          scans local JSONL logs for cost.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Cost Optimization */}
      <Section title="Cost Optimization">
        <Paragraph>Use CAUT data to optimize your agent spending.</Paragraph>

        <CodeBlock
          code={`# Recent sessions and what they cost
caut session --list --limit 10

# Compare providers side by side
caut usage --provider all

# Live dashboard
caut dashboard

# Check provider setup and auth
caut doctor`}
          filename="Optimization"
        />
      </Section>

      <Divider />

      {/* Section 5: Integration */}
      <Section title="Flywheel Integration">
        <dl className="divide-y divide-border border-y border-border">
          {PAIRINGS.map((pairing) => (
            <div
              key={pairing.name}
              className="grid gap-x-6 gap-y-1 py-3.5 sm:grid-cols-[9rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{pairing.name}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">
                {pairing.detail}
              </dd>
            </div>
          ))}
        </dl>
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE COST OPERATIONS CENTER
// =============================================================================

type ProviderId = "anthropic" | "openai" | "google";

interface ProviderUsage {
  cost: number;
  tokensK: number;
  rateLimited: boolean;
  accountName: string;
}

interface ScenarioStep {
  id: string;
  label: string;
  description: string;
  budgetUsed: number; // 0-100
  totalCost: number;
  savings: number;
  providers: Record<ProviderId, ProviderUsage>;
  alerts: AlertItem[];
  logLines: string[];
}

interface AlertItem {
  level: "info" | "warn" | "error" | "success";
  message: string;
}

const SCENARIO_STEPS: ScenarioStep[] = [
  {
    id: "normal",
    label: "Normal Spend",
    description: "All providers running within budget. Steady token flow across 3 agents.",
    budgetUsed: 28,
    totalCost: 14.2,
    savings: 0,
    providers: {
      anthropic: { cost: 7.2, tokensK: 480, rateLimited: false, accountName: "work-primary" },
      openai: { cost: 4.5, tokensK: 450, rateLimited: false, accountName: "team-openai" },
      google: { cost: 2.5, tokensK: 360, rateLimited: false, accountName: "gcp-main" },
    },
    alerts: [{ level: "info", message: "3 agents active across 2 sessions" }],
    logLines: [
      "09:14:02  anthropic  480K tokens  $7.20  work-primary",
      "09:14:02  openai     450K tokens  $4.50  team-openai",
      "09:14:02  google     360K tokens  $2.50  gcp-main",
    ],
  },
  {
    id: "budget-alert",
    label: "Budget Alert",
    description: "Anthropic spend approaching daily budget threshold. CAUT fires a warning.",
    budgetUsed: 62,
    totalCost: 31.4,
    savings: 0,
    providers: {
      anthropic: { cost: 18.9, tokensK: 1260, rateLimited: false, accountName: "work-primary" },
      openai: { cost: 8.0, tokensK: 800, rateLimited: false, accountName: "team-openai" },
      google: { cost: 4.5, tokensK: 640, rateLimited: false, accountName: "gcp-main" },
    },
    alerts: [
      { level: "warn", message: "Daily budget 62% consumed - $31.40 of $50.00" },
      { level: "warn", message: "Anthropic spend rate: $2.70/hr (projected $43.20 today)" },
    ],
    logLines: [
      "11:42:18  WARN  Budget alert: 62% of daily $50 consumed",
      "11:42:18  WARN  Anthropic projected to hit limit by 16:00",
      "11:42:18  INFO  Recommendation: shift load to google (cheapest)",
    ],
  },
  {
    id: "cost-spike",
    label: "Cost Spike",
    description: "Agent swarm spawned 5 new sessions. Token burn rate triples in minutes.",
    budgetUsed: 84,
    totalCost: 42.1,
    savings: 0,
    providers: {
      anthropic: { cost: 24.8, tokensK: 1650, rateLimited: false, accountName: "work-primary" },
      openai: { cost: 11.3, tokensK: 1130, rateLimited: false, accountName: "team-openai" },
      google: { cost: 6.0, tokensK: 860, rateLimited: false, accountName: "gcp-main" },
    },
    alerts: [
      { level: "error", message: "SPIKE: Burn rate jumped from $4.20/hr to $12.60/hr" },
      { level: "warn", message: "Budget will be exhausted in ~38 minutes at current rate" },
      { level: "info", message: "5 new agent sessions in the last 10 minutes" },
    ],
    logLines: [
      "13:05:44  ALERT  Cost spike detected: 3x normal burn rate",
      "13:05:44  INFO   5 new agent sessions in the last 10 min",
      "13:05:44  WARN   Budget exhaustion ETA: 38 min",
      "13:05:45  INFO   Consider pausing agents or rotating accounts",
    ],
  },
  {
    id: "account-switch",
    label: "Account Switch",
    description: "CAAM rotates Anthropic to a backup account. Cost tracking seamlessly follows.",
    budgetUsed: 84,
    totalCost: 42.1,
    savings: 0,
    providers: {
      anthropic: { cost: 24.8, tokensK: 1650, rateLimited: false, accountName: "work-backup" },
      openai: { cost: 11.3, tokensK: 1130, rateLimited: false, accountName: "team-openai" },
      google: { cost: 6.0, tokensK: 860, rateLimited: false, accountName: "gcp-main" },
    },
    alerts: [
      { level: "info", message: "CAAM rotated anthropic: work-primary -> work-backup" },
      { level: "success", message: "CAUT detected the account switch from the credential files" },
    ],
    logLines: [
      "13:06:01  CAAM   Rotating anthropic account...",
      "13:06:01  CAAM   work-primary -> work-backup (0ms downtime)",
      "13:06:02  CAUT   Account switch detected: now reporting work-backup",
      "13:06:02  OK     Seamless handoff complete",
    ],
  },
  {
    id: "rate-limit",
    label: "Rate Limit Hit",
    description:
      "OpenAI account hits its limit. CAAM swaps to backup while CAUT shows when the window resets.",
    budgetUsed: 88,
    totalCost: 44.3,
    savings: 0,
    providers: {
      anthropic: { cost: 25.5, tokensK: 1700, rateLimited: false, accountName: "work-backup" },
      openai: { cost: 12.8, tokensK: 1280, rateLimited: true, accountName: "team-openai-2" },
      google: { cost: 6.0, tokensK: 860, rateLimited: false, accountName: "gcp-main" },
    },
    alerts: [
      { level: "error", message: "OpenAI team-openai: 429 Too Many Requests (TPM limit)" },
      { level: "info", message: "CAAM auto-rotated to team-openai-2 in 12ms" },
      { level: "warn", message: "team-openai cooldown: ~45s remaining" },
    ],
    logLines: [
      "13:12:33  ERROR  openai/team-openai: 429 rate_limit_exceeded",
      "13:12:33  CAAM   Scanning available openai accounts...",
      "13:12:33  CAAM   Switching to team-openai-2 (12ms)",
      "13:12:34  CAUT   team-openai rate-limit window resets in 45s",
    ],
  },
  {
    id: "optimization",
    label: "Optimization",
    description:
      "Acting on CAUT's numbers, you shift heavy tasks to cheaper providers and reuse cached context.",
    budgetUsed: 64,
    totalCost: 32.0,
    savings: 12.3,
    providers: {
      anthropic: { cost: 16.2, tokensK: 1080, rateLimited: false, accountName: "work-backup" },
      openai: { cost: 8.4, tokensK: 840, rateLimited: false, accountName: "team-openai-2" },
      google: { cost: 7.4, tokensK: 1060, rateLimited: false, accountName: "gcp-main" },
    },
    alerts: [
      { level: "success", message: "Optimization applied: shifted 30% of prompts to google" },
      { level: "success", message: "Prompt caching enabled: $5.80 saved on repeated context" },
      { level: "success", message: "Total savings this session: $12.30" },
    ],
    logLines: [
      "13:18:00  COST   caut cost: anthropic is the priciest per task",
      "13:18:00  USER   Moved bulk tasks: anthropic -> google (-38%)",
      "13:18:01  USER   Reused cached context blocks across prompts",
      "13:18:01  SAVE   $12.30 recovered vs pre-optimization trajectory",
      "13:18:01  OK     Budget utilization dropped from 88% to 64%",
    ],
  },
];

const PROVIDERS: {
  id: ProviderId;
  name: string;
  volatility: number;
  bar: string;
  line: string;
}[] = [
  {
    id: "anthropic",
    name: "Anthropic (Claude)",
    volatility: 8,
    bar: "bg-amber",
    line: "stroke-amber",
  },
  { id: "openai", name: "OpenAI (GPT)", volatility: 6, bar: "bg-green", line: "stroke-green" },
  {
    id: "google",
    name: "Google (Gemini)",
    volatility: 5,
    bar: "bg-primary",
    line: "stroke-primary",
  },
];

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

const PANEL_TITLE = "text-sm font-semibold text-foreground";

function formatTokens(tokensK: number): string {
  return tokensK >= 1000 ? `${(tokensK / 1000).toFixed(1)}M` : `${tokensK}K`;
}

function hashSeed(seedKey: string): number {
  let hash = 2166136261;
  for (let i = 0; i < seedKey.length; i++) {
    hash ^= seedKey.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return hash >>> 0;
}

function seededUnitInterval(seed: number, index: number): number {
  const value = Math.sin((seed + index * 131) * 12.9898) * 43758.5453123;
  return value - Math.floor(value);
}

// Generates deterministic sparkline data points to avoid hydration mismatches.
function generateSparkline(
  base: number,
  volatility: number,
  points: number,
  seedKey: string,
): number[] {
  const result: number[] = [];
  let current = base;
  const seed = hashSeed(`${seedKey}:${base}:${volatility}:${points}`);
  for (let i = 0; i < points; i++) {
    current = Math.max(0, current + (seededUnitInterval(seed, i) - 0.45) * volatility);
    result.push(Math.round(current));
  }
  return result;
}

function SparklineChart({ data, className }: { data: number[]; className: string }) {
  const width = 80;
  const height = 20;
  if (data.length < 2) return null;
  const max = Math.max(...data);
  const min = Math.min(...data);
  const range = max - min || 1;

  const points = data
    .map((val, i) => {
      const x = (i / (data.length - 1)) * width;
      const y = height - ((val - min) / range) * (height - 4) - 2;
      return `${x},${y}`;
    })
    .join(" ");

  return (
    <svg width={width} height={height} className="overflow-visible" aria-hidden="true">
      <polyline
        points={points}
        fill="none"
        className={className}
        strokeWidth={1.5}
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

const ALERT_STYLES = {
  info: { text: "text-muted-foreground", Icon: Info },
  warn: { text: "text-amber", Icon: AlertTriangle },
  error: { text: "text-destructive", Icon: AlertTriangle },
  success: { text: "text-green", Icon: CheckCircle2 },
};

function InteractiveCostDashboard() {
  const [stepIndex, setStepIndex] = useState(0);

  const step = SCENARIO_STEPS[stepIndex];
  const previousStep = SCENARIO_STEPS[Math.max(0, stepIndex - 1)];

  const providers = useMemo(
    () =>
      PROVIDERS.map((provider) => {
        const usage = step.providers[provider.id];
        return {
          ...provider,
          ...usage,
          sparkline: generateSparkline(
            usage.tokensK / 20,
            provider.volatility,
            12,
            `${step.id}:${provider.id}`,
          ),
        };
      }),
    [step],
  );

  const totalTokensK = providers.reduce((sum, provider) => sum + provider.tokensK, 0);
  const budgetTone =
    step.budgetUsed < 50
      ? { text: "text-green", bar: "bg-green" }
      : step.budgetUsed < 75
        ? { text: "text-amber", bar: "bg-amber" }
        : { text: "text-destructive", bar: "bg-destructive" };

  const goTo = useCallback((next: number) => {
    setStepIndex(Math.max(0, Math.min(SCENARIO_STEPS.length - 1, next)));
  }, []);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">Cost Operations Center</h3>
        <p className="mt-0.5 text-sm text-muted-foreground">
          Step through scenarios to see how CAUT tracks costs, detects spikes, and applies
          optimizations in real time.
        </p>
      </div>

      {/* Scenarios */}
      <div className="grid grid-cols-2 border-b border-border px-2 py-1 sm:grid-cols-3 sm:px-3">
        {SCENARIO_STEPS.map((s, idx) => (
          <button
            key={s.id}
            type="button"
            onClick={() => goTo(idx)}
            aria-current={stepIndex === idx ? "step" : undefined}
            className={cn(
              "min-h-11 rounded-sm px-2 text-left text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              stepIndex === idx
                ? "font-semibold text-primary"
                : "text-muted-foreground hover:text-foreground",
            )}
          >
            {s.label}
          </button>
        ))}
      </div>

      {/* Current step + controls */}
      <div className="flex flex-col gap-4 border-b border-border px-4 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-5">
        <div className="min-w-0 max-sm:min-h-[5.75rem] sm:min-h-[4.5rem]">
          <p className="font-semibold leading-snug text-foreground">
            {step.label}
            <span className="ml-3 font-mono text-xs font-normal text-muted-foreground">
              Step {stepIndex + 1}/{SCENARIO_STEPS.length}
            </span>
          </p>
          <p className="mt-0.5 text-[0.9375rem] leading-relaxed text-muted-foreground">
            {step.description}
          </p>
        </div>
        <div className="grid shrink-0 grid-cols-2 gap-2">
          <button
            type="button"
            onClick={() => goTo(stepIndex - 1)}
            aria-label="Previous step"
            disabled={stepIndex === 0}
            className={CONTROL_BUTTON}
          >
            <ChevronLeft className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={() => goTo(stepIndex + 1)}
            aria-label="Next step"
            disabled={stepIndex === SCENARIO_STEPS.length - 1}
            className={cn(
              CONTROL_BUTTON,
              "border-primary bg-primary text-primary-foreground hover:bg-primary/90",
            )}
          >
            <ChevronRight className="size-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      {/* Totals */}
      <dl className="grid grid-cols-2 gap-x-6 gap-y-5 border-b border-border px-4 py-4 text-sm sm:px-5 md:grid-cols-4">
        <div>
          <dt className="text-muted-foreground">Total Spend</dt>
          <dd className="font-mono text-2xl font-bold text-foreground">
            ${step.totalCost.toFixed(2)}
          </dd>
          <dd className={step.totalCost > 30 ? "text-destructive" : "text-green"}>
            {step.totalCost > 30 ? "Above daily average" : "Within normal range"}
          </dd>
        </div>
        <div>
          <dt className="text-muted-foreground">Total Tokens</dt>
          <dd className="font-mono text-2xl font-bold text-foreground">
            {formatTokens(totalTokensK)}
          </dd>
          <dd className="text-muted-foreground">
            Across {providers.filter((p) => !p.rateLimited).length} active providers
          </dd>
        </div>
        <div>
          <dt className="text-muted-foreground">Daily Budget</dt>
          <dd className={cn("font-mono text-2xl font-bold", budgetTone.text)}>
            {step.budgetUsed}%
          </dd>
          <dd>
            <span
              className="my-1.5 block h-1.5 overflow-hidden rounded-full bg-muted"
              aria-hidden="true"
            >
              <span
                className={cn(
                  "block h-full transition-[width] duration-500 motion-reduce:transition-none",
                  budgetTone.bar,
                )}
                style={{ width: `${step.budgetUsed}%` }}
              />
            </span>
            <span className="flex justify-between font-mono text-xs text-muted-foreground">
              <span>$0</span>
              <span>$50 limit</span>
            </span>
          </dd>
        </div>
        <div>
          <dt className="text-muted-foreground">Savings Recovered</dt>
          <dd
            className={cn(
              "font-mono text-2xl font-bold",
              step.savings > 0 ? "text-green" : "text-muted-foreground",
            )}
          >
            ${step.savings.toFixed(2)}
          </dd>
          <dd className="text-muted-foreground">
            {step.savings > 0
              ? "Prompt caching + provider shifting"
              : "No optimizations applied yet"}
          </dd>
        </div>
      </dl>

      {/* Providers: one bar for the split, one row each for the detail */}
      <div className="border-b border-border px-4 pt-4 sm:px-5">
        <h4 className={PANEL_TITLE}>Provider Breakdown</h4>
        <div
          className="mt-3 flex h-2 gap-px overflow-hidden rounded-full"
          role="img"
          aria-label={`Cost Distribution: ${providers
            .map((p) => `${p.name} $${p.cost.toFixed(2)}`)
            .join(", ")}`}
        >
          {providers.map((provider) => (
            <span
              key={provider.id}
              className={cn(
                "transition-[flex-grow] duration-500 motion-reduce:transition-none",
                provider.bar,
              )}
              style={{ flexGrow: provider.cost, flexBasis: 0 }}
            />
          ))}
        </div>
        <ul className="mt-1 divide-y divide-border/50">
          {providers.map((provider) => {
            const previousAccount = previousStep.providers[provider.id].accountName;
            return (
              <li
                key={provider.id}
                className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-4 gap-y-0.5 py-3 sm:grid-cols-[minmax(0,1fr)_5rem_6.5rem_4rem]"
              >
                <div className="min-w-0">
                  <p className="flex items-center gap-2 text-sm font-semibold text-foreground">
                    <span
                      className={cn("size-2 shrink-0 rounded-[2px]", provider.bar)}
                      aria-hidden="true"
                    />
                    {provider.name}
                    {provider.rateLimited && (
                      <span className="font-normal text-destructive">Rate Limited</span>
                    )}
                  </p>
                  <p className="mt-0.5 flex flex-wrap items-center gap-x-1.5 pl-4 font-mono text-xs text-muted-foreground">
                    {previousAccount !== provider.accountName && (
                      <>
                        <span className="line-through">{previousAccount}</span>
                        <ArrowRight className="size-3" aria-label="switched to" />
                      </>
                    )}
                    <span
                      className={cn(
                        previousAccount !== provider.accountName && "font-bold text-primary",
                      )}
                    >
                      {provider.accountName}
                    </span>
                  </p>
                </div>
                <span className="max-sm:hidden">
                  <SparklineChart data={provider.sparkline} className={provider.line} />
                </span>
                <p className="text-right font-mono max-sm:col-start-2 max-sm:row-start-1 sm:contents">
                  <span className="block text-xs text-muted-foreground max-sm:hidden sm:text-right">
                    {formatTokens(provider.tokensK)} tokens
                  </span>
                  <span className="block text-sm font-bold text-foreground sm:text-right">
                    ${provider.cost.toFixed(2)}
                  </span>
                  <span className="block text-xs text-muted-foreground sm:hidden">
                    {formatTokens(provider.tokensK)} tokens
                  </span>
                </p>
              </li>
            );
          })}
        </ul>
      </div>

      {/* Alerts */}
      <div className="min-h-[7.75rem] border-b border-border px-4 py-4 sm:px-5">
        <h4 className={PANEL_TITLE}>
          Alerts{" "}
          <span className="font-mono text-xs font-normal text-muted-foreground">
            {step.alerts.length}
          </span>
        </h4>
        <ul className="mt-2 space-y-1.5">
          {step.alerts.map((alert) => {
            const { text, Icon } = ALERT_STYLES[alert.level];
            return (
              <li key={alert.message} className={cn("flex items-start gap-2 text-sm", text)}>
                <Icon className="mt-0.5 size-4 shrink-0" aria-label={alert.level} />
                {alert.message}
              </li>
            );
          })}
        </ul>
      </div>

      {/* Log */}
      <div className="min-h-[9.5rem] bg-background px-4 py-3 sm:px-5">
        <h4 className="text-sm text-muted-foreground">Live Feed</h4>
        <ul className="mt-1.5 space-y-1 font-mono text-xs leading-relaxed text-secondary-foreground">
          {step.logLines.map((line) => (
            <li key={line} className="whitespace-pre-wrap">
              {line}
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}
