"use client";

import { CheckCircle, KeyRound, Layers, RotateCcw, ShieldCheck, XCircle, Zap } from "lucide-react";
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { cn } from "@/lib/utils";
import {
  BulletList,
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

export function DcgLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Use DCG to block destructive commands before they do damage.</GoalBanner>

      <Section title="What Is DCG?">
        <Paragraph>
          <Highlight>DCG (Destructive Command Guard)</Highlight> is a pre-execution hook for Claude
          Code, Codex, Antigravity and other agent CLIs that blocks dangerous commands before they
          execute. It protects your repos from hard resets, recursive deletes, destructive
          database commands, and more.
        </Paragraph>
        <Paragraph>
          Think of it as a safety interlock: if a command looks destructive, DCG stops it and
          suggests a safer alternative.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<ShieldCheck className="h-5 w-5" />}
            title="Pre-Execution Blocking"
            description="Stops damage before it happens"
          />
          <FeatureCard
            icon={<Layers className="h-5 w-5" />}
            title="Protection Packs"
            description="Git, filesystem, database, cloud, and more"
          />
          <FeatureCard
            icon={<KeyRound className="h-5 w-5" />}
            title="Allow-Once Codes"
            description="Explicit bypass when you know it is safe"
          />
          <FeatureCard
            icon={<Zap className="h-5 w-5" />}
            title="Bounded Failure Policy"
            description="Unreadable input passes with a warning; unfinished analysis asks or blocks"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      <Section title="How DCG Intercepts Commands">
        <Paragraph>
          DCG runs as a <Highlight>PreToolUse hook</Highlight> inside Claude Code (and the
          equivalent hook in Codex, Gemini, Cursor, agy and others). Every command is checked
          against a set of rules before it runs.
        </Paragraph>

        <CodeBlock
          code={`# Example: test a command before running it
$ dcg test "git reset --hard" --explain
Decision: DENY
Rule ID:  core.git:reset-hard
Reason:   git reset --hard destroys uncommitted changes. Use 'git stash' first.
Safer:    git reset --soft HEAD~1  (keeps your changes)`}
          language="bash"
        />

        <InteractiveDcgDemo />

        <TipBox variant="warning">
          If DCG blocks a command, slow down and read the explanation. It is showing you the
          dangerous part and a safer path.
        </TipBox>
      </Section>

      <Divider />

      <Section title="Essential Commands">
        <CommandList
          commands={[
            {
              command: "dcg test '<command>'",
              description: "Check if a command would be blocked",
            },
            {
              command: "dcg test '<command>' --explain",
              description: "Explain why a command is unsafe",
            },
            {
              command: "dcg packs",
              description: "List available protection packs",
            },
            {
              command: "dcg install",
              description:
                "Register the Claude Code hook (--agy, --grok, --opencode, ... for other agents)",
            },
            {
              command: "dcg uninstall",
              description: "Remove the hook (use --purge for full removal)",
            },
            {
              command: "dcg allow-once <code>",
              description: "Bypass for a single approved command",
            },
            {
              command: "dcg doctor",
              description: "Check installation and hook status",
            },
          ]}
        />
      </Section>

      <Divider />

      <Section title="Uninstalling DCG">
        <Paragraph>
          If you need to remove DCG, you can uninstall the hook and optionally purge its config.
          You can always re-enable it later with <Highlight>dcg install</Highlight>.
        </Paragraph>

        <CodeBlock
          code={`# Remove hook only (keeps dcg installed)
$ dcg uninstall

# Remove the hook and dcg's config directory (binary stays)
$ dcg uninstall --purge

# Full removal: run uninstall.sh from a local dcg checkout you trust
$ bash ./uninstall.sh

# Verify removal
$ dcg doctor
$ claude /hooks`}
          language="bash"
        />

        <TipBox variant="info">
          If you still want command safety but fewer blocks, prefer adjusting packs instead of
          uninstalling.
        </TipBox>
      </Section>

      <Divider />

      <Section title="Protection Packs">
        <Paragraph>
          Packs let you enable or disable rules based on your workflow. Keep the ones you need to
          avoid false positives.
        </Paragraph>

        <CodeBlock
          code={`# ~/.config/dcg/config.toml
[packs]
enabled = ["database.postgresql", "containers.docker"]  # core.git + core.filesystem are always on`}
          language="toml"
          filename="config.toml"
        />

        <TipBox variant="info">
          <Highlight>core.git</Highlight> and <Highlight>core.filesystem</Highlight> are always on.
          Add database or cloud packs only when you use those tools.
        </TipBox>
      </Section>

      <Divider />

      <Section title="When You See a Block">
        <Paragraph>A block is a warning, not a dead end. Use it as a checkpoint:</Paragraph>
        <BulletList
          items={[
            "Read the explanation carefully.",
            "Prefer the safer alternative when possible.",
            "Use allow-once only if you are confident.",
            "Document the decision in your commit or notes.",
          ]}
        />
      </Section>

      <Divider />

      <Section title="DCG + SLB">
        <Paragraph>
          DCG blocks obvious destructive commands instantly. SLB handles contextual risk that needs
          human approval. Together, they form a layered safety system.
        </Paragraph>
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Scenario data
// ---------------------------------------------------------------------------

type ThreatLevel = "critical" | "high" | "medium" | "safe" | "info";

interface DcgScenario {
  id: string;
  command: string;
  blocked: boolean;
  rule: string | null;
  pack: string;
  threatLevel: ThreatLevel;
  explanation: string;
  safer: string | null;
  detail: string;
  allowOnceCode: string | null;
}

const DCG_SCENARIOS: DcgScenario[] = [
  {
    id: "rm-rf",
    command: "rm -rf /",
    blocked: true,
    rule: "core.filesystem:rm-rf-root-home",
    pack: "core.filesystem",
    threatLevel: "critical",
    explanation: "Recursive force delete of root filesystem. Catastrophic data loss.",
    safer: "rm -r ./build  (scoped, no -f)",
    detail:
      "Pattern match: rm with -r and -f flags targeting / or broad paths. This is the most dangerous filesystem command possible.",
    allowOnceCode: null,
  },
  {
    id: "git-reset",
    command: "git reset --hard HEAD~5",
    blocked: true,
    rule: "core.git:reset-hard",
    pack: "core.git",
    threatLevel: "high",
    explanation: "Hard reset discards 5 commits of uncommitted work permanently.",
    safer: "git stash && git reset --soft HEAD~5",
    detail:
      "Pattern match: git reset with --hard flag. Destroys working tree changes and staged files with no recovery path.",
    allowOnceCode: "481207",
  },
  {
    id: "safe-cmd",
    command: "git status && cargo build",
    blocked: false,
    rule: null,
    pack: "core.git",
    threatLevel: "safe",
    explanation: "Read-only git command chained with build. No destructive effects.",
    safer: null,
    detail:
      "No destructive patterns detected. git status is read-only, cargo build creates artifacts in target/ directory.",
    allowOnceCode: null,
  },
  {
    id: "allow-once",
    command: "git push --force origin main",
    blocked: true,
    rule: "core.git:push-force-long",
    pack: "core.git",
    threatLevel: "high",
    explanation: "Force push overwrites remote history. Others may lose work.",
    safer: "git push --force-with-lease origin main",
    detail:
      "Pattern match: git push with --force flag. Bypass available if you have confirmed no one else has pushed.",
    allowOnceCode: "730514",
  },
  {
    id: "drop-table",
    command: "DROP TABLE users CASCADE",
    blocked: true,
    rule: "database.postgresql:drop-table",
    pack: "database.postgresql",
    threatLevel: "critical",
    explanation: "Destroys table and all dependent objects. Unrecoverable without backup.",
    safer: "pg_dump -t users > backup.sql  (backup first)",
    detail:
      "Pattern match: DROP TABLE with CASCADE. Removes the table, indexes, constraints, and anything referencing it.",
    allowOnceCode: null,
  },
  {
    id: "docker-prune",
    command: "docker system prune -af --volumes",
    blocked: true,
    rule: "containers.docker:system-prune",
    pack: "containers.docker",
    threatLevel: "medium",
    explanation: "Removes all unused images, containers, networks, and volumes.",
    safer: "docker image prune  (just dangling images)",
    detail:
      "Pattern match: docker system prune with -a and --volumes. Will delete named volumes with data.",
    allowOnceCode: "205968",
  },
  {
    id: "dcg-doctor",
    command: "dcg doctor",
    blocked: false,
    rule: null,
    pack: "system",
    threatLevel: "info",
    explanation: "Health check of DCG installation. Reports hook status and pack config.",
    safer: null,
    detail:
      "DCG internal command. Checks: hook registered, config valid, packs loaded, binary version.",
    allowOnceCode: null,
  },
  {
    id: "chmod-777",
    command: "chmod -R 777 /etc",
    blocked: true,
    rule: "system.permissions:chmod-777",
    pack: "system.permissions",
    threatLevel: "critical",
    explanation: "Makes /etc world-writable. Massive security vulnerability.",
    safer: "chmod 755 ./my-script.sh  (specific file, sane perms)",
    detail:
      "Pattern match: chmod with 777 on system directory. Opens every config file to modification by any user.",
    allowOnceCode: null,
  },
];

// Rule counts are each pack's destructive patterns (`dcg pack info <pack>`, dcg 0.15).
const PACKS_DATA = [
  { name: "core.git", rules: 28, desc: "Reset, force push, branch delete", enabled: true },
  { name: "core.filesystem", rules: 39, desc: "rm -rf outside temp dirs", enabled: true },
  { name: "database.postgresql", rules: 10, desc: "DROP, TRUNCATE, ALTER", enabled: true },
  { name: "containers.docker", rules: 9, desc: "Prune, remove, system wipe", enabled: true },
  { name: "cloud.aws", rules: 41, desc: "AWS resource deletes", enabled: false },
  { name: "infrastructure.terraform", rules: 8, desc: "terraform destroy, state rm", enabled: false },
];

type Pack = (typeof PACKS_DATA)[number];

const DOCTOR_CHECKS = [
  "Hook registered",
  "Config file valid",
  "Binary in PATH",
  "Packs loaded",
  "Version: v2.1.0",
];

const THREAT: Record<ThreatLevel, { label: string; text: string; bar: string; width: string }> = {
  critical: { label: "Critical", text: "text-destructive", bar: "bg-destructive", width: "100%" },
  high: { label: "High", text: "text-amber", bar: "bg-amber", width: "75%" },
  medium: { label: "Medium", text: "text-amber", bar: "bg-amber", width: "50%" },
  safe: { label: "Safe", text: "text-green", bar: "bg-green", width: "10%" },
  info: { label: "Info", text: "text-primary", bar: "bg-primary", width: "5%" },
};

/** Simulated clock: the first run is at 14:00, each later one three minutes on. */
function formatTimestamp(run: number): string {
  const minutes = run * 3;
  return `${14 + Math.floor(minutes / 60)}:${String(minutes % 60).padStart(2, "0")}`;
}

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

const PANEL = "border-t border-border px-4 py-4 sm:px-5";
const PANEL_TITLE = "text-sm font-semibold text-foreground";
const TERMINAL =
  "border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 text-muted-foreground sm:px-5";

/** In the order the demo runs through them. */
const PHASES = ["idle", "typing", "intercepted", "matching", "verdict"] as const;
type PipelinePhase = (typeof PHASES)[number];

type Tab = "pipeline" | "packs" | "log";

const TABS: { key: Tab; label: string }[] = [
  { key: "pipeline", label: "Pipeline" },
  { key: "packs", label: "Packs" },
  { key: "log", label: "History" },
];

interface LogEntry {
  run: number;
  scenario: DcgScenario;
}

// ---------------------------------------------------------------------------
// Interactive DCG demo
// ---------------------------------------------------------------------------

function InteractiveDcgDemo() {
  const [activeTab, setActiveTab] = useState<Tab>("pipeline");
  const [scenario, setScenario] = useState<DcgScenario | null>(null);
  const [phase, setPhase] = useState<PipelinePhase>("idle");
  const [typedChars, setTypedChars] = useState(0);
  const [log, setLog] = useState<LogEntry[]>([]);
  const [packs, setPacks] = useState<Pack[]>(PACKS_DATA);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const clearTimer = useCallback(() => {
    if (timerRef.current) clearTimeout(timerRef.current);
  }, []);

  useEffect(() => clearTimer, [clearTimer]);

  const runPipeline = (next: DcgScenario) => {
    clearTimer();
    setScenario(next);
    setPhase("typing");
    setTypedChars(0);
    setActiveTab("pipeline");

    const after = (ms: number, run: () => void) => {
      timerRef.current = setTimeout(run, ms);
    };

    const finish = () => {
      setPhase("verdict");
      setLog((prev) =>
        [{ run: prev.length ? prev[0].run + 1 : 0, scenario: next }, ...prev].slice(0, 20),
      );
    };

    const type = (count: number) => {
      setTypedChars(count);
      if (count < next.command.length) {
        after(25 + (count % 3) * 10, () => type(count + 1));
        return;
      }
      after(300, () => {
        setPhase("intercepted");
        after(500, () => {
          setPhase("matching");
          after(600, finish);
        });
      });
    };

    after(80, () => type(1));
  };

  const resetPipeline = () => {
    clearTimer();
    setScenario(null);
    setPhase("idle");
    setTypedChars(0);
  };

  const togglePack = (name: string) =>
    setPacks((prev) => prev.map((p) => (p.name === name ? { ...p, enabled: !p.enabled } : p)));

  const activeRules = packs.filter((p) => p.enabled).reduce((sum, p) => sum + p.rules, 0);
  const blockedCount = log.filter((entry) => entry.scenario.blocked).length;

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1 border-b border-border px-4 py-3 sm:px-5">
        <div>
          <h3 className="font-mono text-sm font-bold text-foreground">DCG Control Room</h3>
          <p className="mt-0.5 text-sm text-muted-foreground">Command Guard v2.1 active</p>
        </div>
        <p className="font-mono text-xs text-muted-foreground">
          <span className="text-foreground">{activeRules}</span> rules,{" "}
          <span className={blockedCount > 0 ? "text-destructive" : "text-foreground"}>
            {blockedCount}
          </span>{" "}
          blocked
        </p>
      </div>

      {/* Commands */}
      <div className="px-2 py-3 sm:px-3">
        <h4 className={cn(PANEL_TITLE, "mb-1 px-2")}>Select Command to Analyze</h4>
        <div className="grid sm:grid-cols-2">
          {DCG_SCENARIOS.map((s) => {
            const Icon = s.blocked ? XCircle : CheckCircle;
            return (
              <button
                key={s.id}
                type="button"
                onClick={() => runPipeline(s)}
                aria-pressed={scenario?.id === s.id}
                className={cn(
                  "flex min-h-11 items-center gap-2.5 rounded-sm px-2 text-left font-mono text-xs transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                  scenario?.id === s.id
                    ? "font-bold text-primary"
                    : "text-muted-foreground hover:text-foreground",
                )}
              >
                <Icon
                  className={cn("size-3.5 shrink-0", s.blocked ? "text-destructive" : "text-green")}
                  aria-hidden="true"
                />
                {s.command}
              </button>
            );
          })}
        </div>
      </div>

      {/* Views */}
      <div className="flex gap-5 border-t border-border px-4 sm:px-5">
        {TABS.map((tab) => (
          <button
            key={tab.key}
            type="button"
            aria-pressed={activeTab === tab.key}
            onClick={() => setActiveTab(tab.key)}
            className={cn(
              "-mb-px min-h-11 border-b-2 text-sm font-medium transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
              activeTab === tab.key
                ? "border-primary text-primary"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {activeTab === "pipeline" && (
        <PipelineView
          scenario={scenario}
          phase={phase}
          typedChars={typedChars}
          onReset={resetPipeline}
        />
      )}
      {activeTab === "packs" && <PacksBrowser packs={packs} onToggle={togglePack} />}
      {activeTab === "log" && <BlockHistory entries={log} />}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Pipeline: what happens to one command
// ---------------------------------------------------------------------------

function PipelineView({
  scenario,
  phase,
  typedChars,
  onReset,
}: {
  scenario: DcgScenario | null;
  phase: PipelinePhase;
  typedChars: number;
  onReset: () => void;
}) {
  const reached = PHASES.indexOf(phase);
  const done = phase === "verdict";
  const blocked = scenario?.blocked ?? false;
  const steps = [
    "Agent Types",
    "DCG Intercepts",
    "Rule Match",
    done ? (blocked ? "Blocked" : "Allowed") : "Verdict",
  ];

  return (
    <>
      <ol className="grid grid-cols-4 gap-2 border-t border-border px-4 py-4 sm:gap-3 sm:px-5">
        {steps.map((label, i) => {
          const isVerdict = done && i === steps.length - 1;
          const lit = reached > i;
          return (
            <li
              key={i}
              aria-current={reached === i + 1 ? "step" : undefined}
              className={cn(
                "border-t-2 pt-2 text-sm leading-snug transition-colors",
                isVerdict
                  ? blocked
                    ? "border-destructive font-semibold text-destructive"
                    : "border-green font-semibold text-green"
                  : lit
                    ? "border-primary text-foreground"
                    : "border-border text-muted-foreground",
              )}
            >
              {label}
            </li>
          );
        })}
      </ol>

      <div className={TERMINAL}>
        <div className={cn("mb-1 flex items-center justify-between gap-3", scenario && "min-h-11")}>
          <p>dcg-guard</p>
          {done && (
            <button type="button" onClick={onReset} className={cn(CONTROL_BUTTON, "font-sans")}>
              <RotateCcw className="size-4" aria-hidden="true" />
              Reset
            </button>
          )}
        </div>
        {scenario ? (
          <div className="space-y-1 [overflow-wrap:anywhere]">
            <p>
              <span className="text-foreground">$</span> dcg test &quot;
              <span className={cn("text-foreground", done && (blocked ? "text-destructive" : "text-green"))}>
                {phase === "typing" ? scenario.command.slice(0, typedChars) : scenario.command}
              </span>
              {phase === "typing" && (
                <span className="text-primary" aria-hidden="true">
                  |
                </span>
              )}
              &quot; --explain
            </p>
            {reached >= PHASES.indexOf("intercepted") && (
              <p>
                <span className="text-primary">[DCG]</span> Intercepting command...
              </p>
            )}
            {reached >= PHASES.indexOf("matching") &&
              (scenario.rule ? (
                <p>
                  <span className="text-amber">[MATCH]</span> Rule:{" "}
                  <span className="text-foreground">{scenario.rule}</span> (pack: {scenario.pack})
                </p>
              ) : (
                <p>
                  <span className="text-green">[SCAN]</span> No destructive patterns matched
                </p>
              ))}
            {done && (
              <>
                <p>
                  <span className={cn("font-bold", blocked ? "text-destructive" : "text-green")}>
                    {blocked ? "BLOCKED" : "ALLOWED"}
                  </span>{" "}
                  | {scenario.explanation}
                </p>
                {scenario.safer && (
                  <p>
                    <span className="text-green">Safer:</span>{" "}
                    <span className="text-foreground">{scenario.safer}</span>
                  </p>
                )}
                {scenario.allowOnceCode && (
                  <p>
                    <span className="text-amber">Bypass:</span>{" "}
                    <span className="text-foreground">dcg allow-once {scenario.allowOnceCode}</span>
                  </p>
                )}
              </>
            )}
          </div>
        ) : (
          <p>Select a command above to see DCG in action</p>
        )}
      </div>

      {done && scenario && (
        <>
          <Analysis scenario={scenario} />
          {scenario.allowOnceCode && (
            <AllowOnce key={scenario.id} code={scenario.allowOnceCode} />
          )}
          {scenario.id === "dcg-doctor" && <DoctorOutput />}
        </>
      )}
    </>
  );
}

function Analysis({ scenario }: { scenario: DcgScenario }) {
  const threat = THREAT[scenario.threatLevel];
  return (
    <dl className="grid border-t border-border max-sm:divide-y max-sm:divide-border sm:grid-cols-[12rem_minmax(0,1fr)] sm:divide-x sm:divide-border">
      <div className="px-4 py-4 sm:px-5">
        <dt className={PANEL_TITLE}>Threat Level</dt>
        <dd className={cn("mt-1 text-lg font-semibold", threat.text)}>
          {threat.label}
          <span className="mt-2 block h-1.5 bg-muted" aria-hidden="true">
            <span className={cn("block h-full", threat.bar)} style={{ width: threat.width }} />
          </span>
        </dd>
      </div>
      <div className="px-4 py-4 sm:px-5">
        <dt className={PANEL_TITLE}>Analysis Detail</dt>
        <dd className="mt-1 text-[0.9375rem] leading-relaxed text-muted-foreground">
          {scenario.detail}
        </dd>
      </div>
    </dl>
  );
}

function AllowOnce({ code }: { code: string }) {
  const [open, setOpen] = useState(false);
  const [input, setInput] = useState("");
  const [result, setResult] = useState<"idle" | "success" | "fail">("idle");

  const submit = (event: FormEvent) => {
    event.preventDefault();
    setResult(input.trim() === code ? "success" : "fail");
  };

  return (
    <div className={PANEL}>
      <div className="flex items-center justify-between gap-3">
        <h4 className={PANEL_TITLE}>Allow-Once Bypass</h4>
        <button
          type="button"
          onClick={() => setOpen(!open)}
          aria-expanded={open}
          className={CONTROL_BUTTON}
        >
          {open ? "Hide" : "Try It"}
        </button>
      </div>
      {open && (
        <form onSubmit={submit} className="mt-3">
          <label htmlFor="dcg-allow-once-code" className="text-sm text-muted-foreground">
            Enter the bypass code to allow this command once:
          </label>
          <div className="mt-2 flex gap-2">
            <input
              id="dcg-allow-once-code"
              type="text"
              inputMode="numeric"
              autoComplete="off"
              value={input}
              onChange={(e) => {
                setInput(e.target.value);
                setResult("idle");
              }}
              placeholder="6-digit code"
              className="min-h-11 min-w-0 flex-1 rounded-md border border-border bg-background px-3 font-mono text-base text-foreground placeholder:text-muted-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:max-w-60 sm:text-sm"
            />
            <button
              type="submit"
              className={cn(
                CONTROL_BUTTON,
                "border-primary bg-primary text-primary-foreground hover:bg-primary/90",
              )}
            >
              Submit
            </button>
          </div>
          <p role="status" className="mt-2 min-h-5 text-sm">
            {result === "success" && (
              <span className="text-green">Bypass accepted. Command allowed once.</span>
            )}
            {result === "fail" && (
              <span className="text-destructive">
                Invalid code. Hint: check the terminal output above.
              </span>
            )}
          </p>
        </form>
      )}
    </div>
  );
}

function DoctorOutput() {
  return (
    <div className={PANEL}>
      <h4 className={PANEL_TITLE}>dcg doctor output</h4>
      <ul className="mt-2 space-y-1 text-sm text-muted-foreground">
        {DOCTOR_CHECKS.map((check) => (
          <li key={check} className="flex items-center gap-2">
            <CheckCircle className="size-3.5 shrink-0 text-green" aria-hidden="true" />
            {check}
          </li>
        ))}
      </ul>
      <p className="mt-2 text-sm font-medium text-green">All checks passed</p>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Packs
// ---------------------------------------------------------------------------

function PacksBrowser({ packs, onToggle }: { packs: Pack[]; onToggle: (name: string) => void }) {
  return (
    <>
      <div className={PANEL}>
        <div className="flex items-baseline justify-between gap-3">
          <h4 className={PANEL_TITLE}>Protection Packs</h4>
          <span className="font-mono text-xs text-muted-foreground">
            {packs.filter((p) => p.enabled).length}/{packs.length} enabled
          </span>
        </div>
        <ul className="mt-2 divide-y divide-border/50">
          {packs.map((p) => (
            <li key={p.name} className="flex items-center justify-between gap-4 py-1.5">
              <div className="min-w-0">
                <p
                  className={cn(
                    "font-mono text-xs [overflow-wrap:anywhere]",
                    p.enabled ? "text-foreground" : "text-muted-foreground",
                  )}
                >
                  {p.name}
                </p>
                <p className="mt-0.5 text-sm text-muted-foreground">
                  {p.desc}, {p.rules} rules
                </p>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={p.enabled}
                aria-label={p.name}
                onClick={() => onToggle(p.name)}
                className="flex h-11 w-12 shrink-0 items-center justify-center rounded-md focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
              >
                <span
                  className={cn(
                    "flex h-5 w-9 items-center rounded-full border p-px transition-colors",
                    p.enabled
                      ? "justify-end border-primary bg-primary"
                      : "justify-start border-muted-foreground bg-muted",
                  )}
                >
                  <span
                    className={cn(
                      "size-4 rounded-full",
                      p.enabled ? "bg-primary-foreground" : "bg-muted-foreground",
                    )}
                  />
                </span>
              </button>
            </li>
          ))}
        </ul>
      </div>

      <div className={TERMINAL}>
        <p className="mb-1">terminal</p>
        <p className="text-foreground">$ dcg packs</p>
        {packs.map((p) => (
          <p key={p.name} className="pl-[2ch] [overflow-wrap:anywhere]">
            <span className={cn(p.enabled && "text-green")}>{p.enabled ? "[on]" : "[--]"}</span>{" "}
            <span className={cn(p.enabled && "text-foreground")}>{p.name}</span> ({p.rules} rules)
          </p>
        ))}
      </div>
    </>
  );
}

// ---------------------------------------------------------------------------
// History
// ---------------------------------------------------------------------------

function BlockHistory({ entries }: { entries: LogEntry[] }) {
  if (entries.length === 0) {
    return (
      <div className={PANEL}>
        <h4 className={PANEL_TITLE}>No commands analyzed yet</h4>
        <p className="mt-1 text-sm text-muted-foreground">
          Run commands from the Pipeline tab to see history
        </p>
      </div>
    );
  }

  const blocked = entries.filter((entry) => entry.scenario.blocked).length;

  return (
    <div className={PANEL}>
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h4 className={PANEL_TITLE}>Block History</h4>
        <p className="font-mono text-xs text-muted-foreground">
          {entries.length} total, <span className="text-destructive">{blocked} blocked</span>,{" "}
          <span className="text-green">{entries.length - blocked} allowed</span>
        </p>
      </div>
      <ol className="mt-2 divide-y divide-border/50 font-mono text-xs">
        {entries.map(({ run, scenario }) => (
          <li
            key={run}
            className="grid grid-cols-[3rem_4rem_minmax(0,1fr)] items-baseline gap-x-2 py-2 sm:grid-cols-[3rem_4rem_minmax(0,1fr)_auto]"
          >
            <span className="text-muted-foreground">{formatTimestamp(run)}</span>
            <span className={scenario.blocked ? "text-destructive" : "text-green"}>
              {scenario.blocked ? "Blocked" : "Allowed"}
            </span>
            <span className="text-foreground [overflow-wrap:anywhere]">{scenario.command}</span>
            {scenario.rule && (
              <span className="text-muted-foreground max-sm:col-start-3">{scenario.rule}</span>
            )}
          </li>
        ))}
      </ol>
    </div>
  );
}
