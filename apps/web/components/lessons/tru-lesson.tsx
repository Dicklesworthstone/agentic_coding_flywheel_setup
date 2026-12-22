"use client";

import {
  BarChart3,
  Braces,
  Check,
  ChevronLeft,
  ChevronRight,
  Loader2,
  Minimize2,
  Play,
  RotateCcw,
  Settings,
  Shield,
  Terminal,
  Zap,
} from "lucide-react";
import { type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion, useInView } from "@/components/motion";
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

export function TruLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Hand agents structured data as TOON instead of JSON so the same records cost fewer tokens.
      </GoalBanner>

      {/* Section 1: What Is TRU */}
      <Section title="What Is TRU?" icon={<Minimize2 className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>TRU (toon_rust)</Highlight> is a fast Rust implementation of{" "}
          <Highlight>TOON</Highlight>, Token-Optimized Object Notation: a data format that carries
          the same information as JSON with far fewer of the quotes, braces, brackets and commas
          that LLM tokenizers charge you for. The <code>toon</code> binary encodes JSON to TOON and
          decodes TOON back to JSON.
        </Paragraph>
        <Paragraph>
          It is a serialization format, not a source-code minifier. Feed it API responses, search
          results, config files, session exports and other structured data. Uniform arrays of
          objects benefit most: TOON writes them as one header row plus one CSV-like line per
          record, which is where the 40-60% token savings come from.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Minimize2 className="h-5 w-5" />}
              title="Fewer Tokens"
              description="Tabular data shrinks 40-60%"
            />
            <FeatureCard
              icon={<Braces className="h-5 w-5" />}
              title="JSON In, JSON Out"
              description="Encode and decode, spec-first"
            />
            <FeatureCard
              icon={<BarChart3 className="h-5 w-5" />}
              title="Token Estimates"
              description="--stats shows before/after"
            />
            <FeatureCard
              icon={<Zap className="h-5 w-5" />}
              title="Rust Speed"
              description="Native binary, streaming decode"
            />
          </FeatureGrid>
        </div>
      </Section>

      <InteractiveTokenCompressor />

      <Divider />

      {/* Section 2: Quick Start */}
      <Section title="Quick Start" icon={<Play className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          Point <code>toon</code> at a file. A <code>.json</code> input is encoded, a{" "}
          <code>.toon</code> input is decoded, and stdin is encoded unless you pass{" "}
          <code>--decode</code>.
        </Paragraph>

        <CodeBlock
          code={`# Encode JSON to TOON (stdout)
toon users.json

# Decode TOON back to JSON
toon users.toon

# See the token estimate for the conversion
toon --stats users.json
# Token estimates: ~55 (JSON) → ~24 (TOON)
# Saved ~31 tokens (-56.4%)

# Pipe from a command that emits JSON
gh issue list --json number,title,state | toon --encode`}
          filename="Basic Usage"
        />

        <TipBox variant="tip">
          Use <code>--stats</code> before you commit to TOON for a given payload. Flat records and
          tables save the most; deeply nested objects with unique keys save the least.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "toon <file.json>", description: "Encode JSON to TOON (auto-detected)" },
            { command: "toon <file.toon>", description: "Decode TOON back to JSON" },
            { command: "toon --stats <file.json>", description: "Encode and print token estimates" },
            { command: "toon <in> -o <out>", description: "Write the result to a file" },
            {
              command: "toon --key-folding safe <file.json>",
              description: "Collapse chains of single-key objects (a.b.c:)",
            },
            {
              command: "toon --delimiter tab <file.json>",
              description: "Use tabs in tabular rows (often fewer tokens)",
            },
            { command: "toon --help", description: "Show all available options" },
          ]}
        />
      </Section>

      <Divider />

      {/* Section 4: How It Works */}
      <Section title="How It Works" icon={<Settings className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          TOON keeps JSON&apos;s data model and drops its punctuation. Objects become indented
          key-value lines, arrays declare their length up front, and arrays of uniform objects
          become a header row followed by one row per record.
        </Paragraph>

        <CodeBlock
          code={`# JSON (55 tokens)
{
  "users": [
    { "id": 1, "name": "Alice", "role": "admin", "active": true },
    { "id": 2, "name": "Bob", "role": "user", "active": false },
    { "id": 3, "name": "Carol", "role": "user", "active": true },
    { "id": 4, "name": "Dave", "role": "viewer", "active": true }
  ]
}

# TOON (24 tokens)
users[4]{id,name,role,active}:
  1,Alice,admin,true
  2,Bob,user,false
  3,Carol,user,true
  4,Dave,viewer,true`}
          filename="JSON vs TOON"
        />

        <TipBox variant="info">
          The array length and the field header let a model (or the decoder) know exactly how many
          records follow and what each column means, so nothing is lost even though every quote
          and brace is gone. Values that contain delimiters or colons are quoted automatically.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 5: Integration */}
      <Section title="Flywheel Integration" icon={<Shield className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          Anything in the flywheel that emits JSON can hand it to <code>toon</code> before it lands
          in an agent&apos;s context.
        </Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          <RuledRow term="TRU + CASS">
            Encode <code>cass search --json</code> results before quoting them to an agent
          </RuledRow>
          <RuledRow term="TRU + UBS">
            UBS can emit its findings as TOON directly (it uses <code>toon</code> under the hood)
          </RuledRow>
          <RuledRow term="TRU + ACFS doctor">
            <code>acfs doctor --toon</code> prints the health report in TOON for agents
          </RuledRow>
          <RuledRow term="TRU + gh / jq">
            Pipe issue lists, PR metadata and CI payloads through <code>toon</code> in scripts
          </RuledRow>
        </dl>
      </Section>
    </div>
  );
}

function RuledRow({ term, children }: { term: string; children: ReactNode }) {
  return (
    <div className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[11rem_minmax(0,1fr)]">
      <dt className="font-semibold text-foreground">{term}</dt>
      <dd className="text-muted-foreground">{children}</dd>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Interactive Token Compression Laboratory
// ---------------------------------------------------------------------------

interface CodeSample {
  id: string;
  lang: string;
  label: string;
  original: string;
  compressed: string;
  originalTokens: number;
  compressedTokens: number;
}

// Outputs and token estimates below come from `toon --stats` (toon_rust 0.2.4).
const CODE_SAMPLES: CodeSample[] = [
  {
    id: "users-table",
    lang: "JSON",
    label: "Array of records",
    original: `{
  "users": [
    { "id": 1, "name": "Alice", "role": "admin", "active": true },
    { "id": 2, "name": "Bob", "role": "user", "active": false },
    { "id": 3, "name": "Carol", "role": "user", "active": true },
    { "id": 4, "name": "Dave", "role": "viewer", "active": true }
  ]
}`,
    compressed: `users[4]{id,name,role,active}:
  1,Alice,admin,true
  2,Bob,user,false
  3,Carol,user,true
  4,Dave,viewer,true`,
    originalTokens: 55,
    compressedTokens: 24,
  },
  {
    id: "search-results",
    lang: "JSON",
    label: "Search results",
    original: `{
  "query": "flaky tests",
  "total": 3,
  "results": [
    { "file": "tests/api_test.rs", "line": 88, "score": 0.92, "snippet": "retry until the mock server answers" },
    { "file": "tests/db_test.rs", "line": 14, "score": 0.81, "snippet": "sleep(2) before assert" },
    { "file": "tests/ui_test.rs", "line": 203, "score": 0.77, "snippet": "flaky: depends on wall clock" }
  ]
}`,
    compressed: `query: flaky tests
total: 3
results[3]{file,line,score,snippet}:
  tests/api_test.rs,88,0.92,retry until the mock server answers
  tests/db_test.rs,14,0.81,sleep(2) before assert
  tests/ui_test.rs,203,0.77,"flaky: depends on wall clock"`,
    originalTokens: 78,
    compressedTokens: 53,
  },
  {
    id: "service-config",
    lang: "JSON",
    label: "Nested config",
    original: `{
  "service": "billing-api",
  "env": "production",
  "database": {
    "host": "db.internal",
    "port": 5432,
    "pool": { "min": 2, "max": 16 }
  },
  "cache": {
    "host": "redis.internal",
    "ttlSeconds": 3600
  },
  "features": ["invoices", "refunds", "webhooks"]
}`,
    compressed: `service: billing-api
env: production
database:
  host: db.internal
  port: 5432
  pool:
    min: 2
    max: 16
cache:
  host: redis.internal
  ttlSeconds: 3600
features[3]: invoices,refunds,webhooks`,
    originalTokens: 53,
    compressedTokens: 40,
  },
];

// ---------------------------------------------------------------------------
// Animated token counter display
// ---------------------------------------------------------------------------
function AnimatedCounter({
  value,
  duration = 1.2,
  className,
}: {
  value: number;
  duration?: number;
  className?: string;
}) {
  const [display, setDisplay] = useState(value);
  const prevRef = useRef(value);
  const rafRef = useRef<number | null>(null);

  useEffect(() => {
    const from = prevRef.current;
    const to = value;
    prevRef.current = value;
    if (from === to) return;

    const start = performance.now();
    const ms = duration * 1000;

    function tick(now: number) {
      const elapsed = now - start;
      const progress = Math.min(elapsed / ms, 1);
      // Ease-out cubic
      const eased = 1 - (1 - progress) ** 3;
      const current = Math.round(from + (to - from) * eased);
      setDisplay(current);
      if (progress < 1) {
        rafRef.current = requestAnimationFrame(tick);
      }
    }

    rafRef.current = requestAnimationFrame(tick);
    return () => {
      if (rafRef.current !== null) cancelAnimationFrame(rafRef.current);
    };
  }, [value, duration]);

  return <span className={className}>{display.toLocaleString()}</span>;
}

// ---------------------------------------------------------------------------
// Token comparison: before and after, drawn to the same scale
// ---------------------------------------------------------------------------
function TokenBar({
  label,
  tokens,
  percent,
  tone,
}: {
  label: string;
  tokens: number;
  percent: number;
  tone: string;
}) {
  return (
    <div className="grid grid-cols-[3.5rem_minmax(0,1fr)_5rem] items-center gap-3 text-sm">
      <span className="text-muted-foreground">{label}</span>
      <span className="h-3 overflow-hidden rounded-sm bg-muted">
        <motion.span
          className={cn("block h-full", tone)}
          initial={{ width: "0%" }}
          animate={{ width: `${percent}%` }}
          transition={{ type: "spring", stiffness: 100, damping: 20 }}
        />
      </span>
      <span className="text-right font-mono text-xs text-foreground">
        {tokens.toLocaleString()} tokens
      </span>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Context window savings bar
// ---------------------------------------------------------------------------
function ContextWindowBar({
  originalTokens,
  savedTokens,
}: {
  originalTokens: number;
  savedTokens: number;
}) {
  const contextWindowSize = 128000;
  const recoveredPct = (savedTokens / contextWindowSize) * 100;
  const usedPct = (originalTokens / contextWindowSize) * 100;

  return (
    <div className="space-y-2">
      <p className="flex flex-wrap items-baseline justify-between gap-x-3 text-sm">
        <span className="font-semibold text-foreground">128k Context Window</span>
        <span className="font-mono text-xs text-green">
          +{savedTokens.toLocaleString()} tokens recovered
        </span>
      </p>
      <div className="relative h-3 overflow-hidden rounded-sm bg-muted">
        {/* Used portion */}
        <div
          className="absolute inset-y-0 left-0 bg-muted-foreground"
          style={{ width: `${usedPct}%` }}
        />
        {/* Recovered portion */}
        <motion.div
          className="absolute inset-y-0 bg-green"
          style={{ left: `${usedPct - recoveredPct}%` }}
          initial={{ width: 0 }}
          animate={{ width: `${recoveredPct}%` }}
          transition={{ type: "spring", stiffness: 60, damping: 18, delay: 0.5 }}
        />
      </div>
      <div className="flex justify-between font-mono text-xs text-muted-foreground">
        <span>0</span>
        <span>32k</span>
        <span>64k</span>
        <span>96k</span>
        <span>128k</span>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Compression phase indicator
// ---------------------------------------------------------------------------
type CompressionPhase = "idle" | "scanning" | "tokenizing" | "compressing" | "optimizing" | "done";

const PHASE_LABEL: Record<CompressionPhase, string> = {
  idle: "Ready",
  scanning: "Parsing JSON...",
  tokenizing: "Detecting uniform arrays...",
  compressing: "Dropping quotes and braces...",
  optimizing: "Writing tabular rows...",
  done: "Encoded to TOON",
};

function PhaseIndicator({ phase, active }: { phase: CompressionPhase; active: boolean }) {
  const isRunning = phase !== "idle" && phase !== "done";
  return (
    <span
      className={cn(
        "flex items-center gap-2 text-sm",
        phase === "done" ? "text-green" : isRunning ? "text-primary" : "text-muted-foreground",
      )}
    >
      {isRunning && (
        <Loader2
          className={cn("size-4 shrink-0", active && "motion-safe:animate-spin")}
          aria-hidden="true"
        />
      )}
      {phase === "done" && <Check className="size-4 shrink-0" aria-hidden="true" />}
      {PHASE_LABEL[phase]}
    </span>
  );
}

// ---------------------------------------------------------------------------
// Source sample: dims while its punctuation is being dropped
// ---------------------------------------------------------------------------
function SourceCode({ code, phase }: { code: string; phase: CompressionPhase }) {
  const isCompressing = phase === "compressing" || phase === "optimizing";

  return (
    <pre
      className={cn(
        "max-h-72 overflow-auto p-4 font-mono text-xs leading-relaxed transition-colors duration-300 focus-visible:-outline-offset-2 sm:px-5",
        isCompressing ? "text-muted-foreground" : "text-foreground",
      )}
      tabIndex={0}
      role="region"
      aria-label="Source sample (scrollable)"
    >
      {code}
    </pre>
  );
}

// ---------------------------------------------------------------------------
// Main Interactive Token Compressor
// ---------------------------------------------------------------------------
function InteractiveTokenCompressor() {
  const [selectedSample, setSelectedSample] = useState(0);
  const [phase, setPhase] = useState<CompressionPhase>("idle");
  const [displayedTokens, setDisplayedTokens] = useState(0);
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });

  const sample = CODE_SAMPLES[selectedSample];
  const isCompressed = phase === "done";
  const isRunning = phase !== "idle" && phase !== "done";

  const reductionPct = useMemo(
    () => Math.round((1 - sample.compressedTokens / sample.originalTokens) * 100),
    [sample],
  );

  const savedTokens = useMemo(() => sample.originalTokens - sample.compressedTokens, [sample]);

  const clearTimers = useCallback(() => {
    for (const t of timersRef.current) clearTimeout(t);
    timersRef.current = [];
  }, []);

  const handleCompress = useCallback(() => {
    if (isRunning) return;
    clearTimers();
    setPhase("idle");
    setDisplayedTokens(sample.originalTokens);

    // Phase sequence with delays
    const schedule = (fn: () => void, ms: number) => {
      const t = setTimeout(fn, ms);
      timersRef.current.push(t);
    };

    schedule(() => setPhase("scanning"), 50);
    schedule(() => setPhase("tokenizing"), 600);
    schedule(() => {
      setPhase("compressing");
      setDisplayedTokens(Math.round(sample.originalTokens * 0.7));
    }, 1200);
    schedule(() => {
      setPhase("optimizing");
      setDisplayedTokens(Math.round(sample.originalTokens * 0.4));
    }, 1900);
    schedule(() => {
      setPhase("done");
      setDisplayedTokens(sample.compressedTokens);
    }, 2500);
  }, [clearTimers, isRunning, sample]);

  const handleReset = useCallback(() => {
    clearTimers();
    setPhase("idle");
    setDisplayedTokens(0);
  }, [clearTimers]);

  const handleSelectSample = useCallback(
    (idx: number) => {
      clearTimers();
      setSelectedSample(idx);
      setPhase("idle");
      setDisplayedTokens(0);
    },
    [clearTimers],
  );

  const handlePrev = useCallback(() => {
    const next = selectedSample === 0 ? CODE_SAMPLES.length - 1 : selectedSample - 1;
    handleSelectSample(next);
  }, [selectedSample, handleSelectSample]);

  const handleNext = useCallback(() => {
    const next = selectedSample === CODE_SAMPLES.length - 1 ? 0 : selectedSample + 1;
    handleSelectSample(next);
  }, [selectedSample, handleSelectSample]);

  useEffect(() => clearTimers, [clearTimers]);

  return (
    <div ref={rootRef} className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="p-4 sm:p-5">
        <p className="font-semibold text-foreground">JSON to TOON Laboratory</p>
        <p className="mt-1 max-w-[65ch] text-sm text-muted-foreground">
          Pick a JSON payload, encode it, and watch the token estimate drop. Outputs and counts are
          real <code>toon --stats</code> results.
        </p>

        {/* Sample stepper */}
        <div className="mt-4 grid gap-2 sm:flex sm:flex-wrap">
          {CODE_SAMPLES.map((s, i) => (
            <button
              key={s.id}
              type="button"
              onClick={() => handleSelectSample(i)}
              aria-pressed={selectedSample === i}
              className={cn(
                "min-h-11 rounded-md border px-3 text-sm font-medium transition-colors",
                selectedSample === i
                  ? "border-primary text-primary"
                  : "border-border text-muted-foreground hover:text-foreground",
              )}
            >
              {s.label}
            </button>
          ))}
        </div>
      </div>

      {/* Split panel: original and compressed */}
      <div className="grid divide-border border-y border-border bg-background max-lg:divide-y lg:grid-cols-2 lg:divide-x">
        {/* Original code panel */}
        <div className="min-w-0">
          <p className="flex items-baseline justify-between gap-3 border-b border-border px-4 py-2 text-sm sm:px-5">
            <span className="text-foreground">JSON Input</span>
            <span className="font-mono text-xs text-muted-foreground">
              {sample.originalTokens.toLocaleString()} tokens
            </span>
          </p>
          <SourceCode code={sample.original} phase={phase} />
        </div>

        {/* Compressed output panel */}
        <div className="min-w-0">
          <p className="flex items-baseline justify-between gap-3 border-b border-border px-4 py-2 text-sm sm:px-5">
            <span className="text-foreground">TOON Output</span>
            {isCompressed && (
              <span className="font-mono text-xs text-green">
                {sample.compressedTokens.toLocaleString()} tokens
              </span>
            )}
          </p>
          <div className="lg:min-h-[200px]">
            {isRunning && (
              <p className="flex items-baseline gap-2 p-4 text-sm text-muted-foreground sm:px-5">
                Token Count
                <AnimatedCounter
                  value={displayedTokens}
                  duration={0.6}
                  className="font-mono text-2xl font-bold text-foreground"
                />
              </p>
            )}
            {isCompressed && (
              <motion.pre
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                transition={{ duration: 0.2 }}
                className="max-h-72 overflow-auto p-4 font-mono text-xs leading-relaxed text-foreground focus-visible:-outline-offset-2 sm:px-5"
                tabIndex={0}
                role="region"
                aria-label="Compressed output (scrollable)"
              >
                {sample.compressed}
              </motion.pre>
            )}
            {phase === "idle" && (
              <p className="p-4 text-sm text-muted-foreground sm:px-5">
                Click &ldquo;Encode&rdquo; to see the result
              </p>
            )}
          </div>
        </div>
      </div>

      {/* Stats dashboard - appears after compression */}
      <AnimatePresence initial={false}>
        {isCompressed && (
          <motion.div
            initial={{ opacity: 0, height: 0 }}
            animate={{ opacity: 1, height: "auto" }}
            exit={{ opacity: 0, height: 0 }}
            transition={{ duration: 0.25 }}
            className="overflow-hidden"
          >
            <div className="space-y-6 border-b border-border p-4 sm:p-5">
              <div className="space-y-2">
                <p className="text-sm font-semibold text-green">
                  {savedTokens.toLocaleString()} tokens saved, {reductionPct}% reduced
                </p>
                <TokenBar
                  label="Before"
                  tokens={sample.originalTokens}
                  percent={100}
                  tone="bg-muted-foreground"
                />
                <TokenBar
                  label="After"
                  tokens={sample.compressedTokens}
                  percent={100 - reductionPct}
                  tone="bg-green"
                />
              </div>

              <ContextWindowBar originalTokens={sample.originalTokens} savedTokens={savedTokens} />

              {/* Compression breakdown */}
              <div>
                <p className="text-sm font-semibold text-foreground">Where The Savings Come From</p>
                <ul className="mt-2 grid gap-x-8 text-sm sm:grid-cols-2">
                  {[
                    { label: "Unquoted keys and strings", mark: "\u201c\u201d" },
                    { label: "No braces or brackets", mark: "{ }" },
                    { label: "One header row per array", mark: "[n]{…}" },
                    { label: "One CSV-like line per record", mark: "a,b,c" },
                  ].map((technique) => (
                    <li
                      key={technique.label}
                      className="flex items-baseline justify-between gap-3 border-t border-border py-2"
                    >
                      <span className="text-muted-foreground">{technique.label}</span>
                      <span className="font-mono text-foreground">{technique.mark}</span>
                    </li>
                  ))}
                </ul>
              </div>
            </div>
          </motion.div>
        )}
      </AnimatePresence>

      {/* Controls */}
      <div className="flex flex-wrap items-center gap-2 px-4 py-3 sm:px-5">
        <button
          type="button"
          onClick={handleCompress}
          disabled={isRunning}
          className="flex min-h-11 items-center gap-2 rounded-md bg-primary px-4 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 disabled:cursor-wait disabled:opacity-60"
        >
          {isRunning ? "Encoding..." : isCompressed ? "Re-Encode" : "Encode"}
        </button>
        {isCompressed && (
          <button
            type="button"
            onClick={handleReset}
            className="flex min-h-11 items-center gap-2 rounded-md border border-border px-4 text-sm font-semibold text-foreground transition-colors hover:bg-muted"
          >
            <RotateCcw className="size-4" aria-hidden="true" />
            Reset
          </button>
        )}
        <div className="ml-auto flex">
          <button
            type="button"
            onClick={handlePrev}
            aria-label="Previous sample"
            className="flex size-11 items-center justify-center rounded-md text-muted-foreground transition-colors hover:text-foreground"
          >
            <ChevronLeft className="size-5" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={handleNext}
            aria-label="Next sample"
            className="flex size-11 items-center justify-center rounded-md text-muted-foreground transition-colors hover:text-foreground"
          >
            <ChevronRight className="size-5" aria-hidden="true" />
          </button>
        </div>
        <div className="basis-full sm:order-first sm:mr-2 sm:basis-auto">
          <PhaseIndicator phase={phase} active={inView} />
        </div>
      </div>
    </div>
  );
}
