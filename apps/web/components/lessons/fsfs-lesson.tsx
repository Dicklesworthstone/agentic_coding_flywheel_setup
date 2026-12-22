"use client";

import {
  CheckCircle,
  ChevronLeft,
  ChevronRight,
  Database,
  Layers,
  Loader2,
  Play,
  RotateCcw,
  Search,
  Zap,
} from "lucide-react";
import { type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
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

export function FsfsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Search your local files in milliseconds with FrankenSearch&apos;s hybrid retrieval engine.
      </GoalBanner>

      {/* Section 1: What Is FSFS */}
      <Section title="What Is FrankenSearch?">
        <Paragraph>
          <Highlight>FSFS (FrankenSearch)</Highlight> is a two-tier hybrid local search engine
          combining lexical (BM25) and semantic retrieval with progressive delivery. It indexes your
          local files and returns results ranked by both keyword relevance and meaning.
        </Paragraph>
        <Paragraph>
          FSFS builds an index once, then serves queries in milliseconds. It supports incremental
          updates so new files are searchable without a full re-index.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Search className="h-5 w-5" />}
            title="BM25 Lexical Search"
            description="Fast keyword matching with TF-IDF scoring"
          />
          <FeatureCard
            icon={<Layers className="h-5 w-5" />}
            title="Semantic Retrieval"
            description="Embedding-based similarity for meaning-aware results"
          />
          <FeatureCard
            icon={<Zap className="h-5 w-5" />}
            title="Progressive Delivery"
            description="Results stream as they're found, fast first results"
          />
          <FeatureCard
            icon={<Database className="h-5 w-5" />}
            title="Incremental Index"
            description="Only re-indexes changed files for fast updates"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands">
        <CommandList
          commands={[
            { command: "fsfs index .", description: "Index the current directory" },
            { command: 'fsfs search "query"', description: "Search indexed files" },
            {
              command: 'fsfs search --quality-only "concept"',
              description: "Semantic (quality tier) only, no BM25",
            },
            { command: "fsfs status", description: "Show index statistics" },
          ]}
        />

        <TipBox>
          Use FSFS when you need to search across large codebases or documentation sets where simple
          grep isn&apos;t enough.
        </TipBox>
      </Section>

      <Divider />

      {/* Interactive Hybrid Search Visualization */}
      <Section title="Try It: Hybrid Search Laboratory">
        <Paragraph>
          Explore how <Highlight>FSFS</Highlight> combines keyword matching (BM25) with semantic
          vector search to deliver results that neither approach can achieve alone. Step through
          different query scenarios and watch each one move through the search pipeline.
        </Paragraph>
        <InteractiveHybridSearch />
      </Section>

      <Divider />

      {/* Section 3: Common Scenarios */}
      <Section title="Common Scenarios">
        <CodeBlock
          code={`# Index a project
fsfs index ~/projects/my-app

# Search for error handling patterns
fsfs search "error handling retry"

# Find conceptually similar code
fsfs search --quality-only "authentication middleware"`}
        />
      </Section>
    </div>
  );
}

/* =========================================================================
   DATA TYPES & SCENARIO DATA
   ========================================================================= */

interface HybridResult {
  id: string;
  title: string;
  file: string;
  snippet: string;
  bm25Score: number;
  cosineScore: number;
  fusedScore: number;
  keywordMatches: string[];
  semanticLinks: string[];
}

interface PipelineToken {
  text: string;
  isHighlighted: boolean;
}

interface QueryScenario {
  id: string;
  label: string;
  query: string;
  description: string;
  tokens: PipelineToken[];
  results: HybridResult[];
  bm25TimeMs: number;
  vectorTimeMs: number;
  fusionTimeMs: number;
  insight: string;
  command: string;
}

const SCENARIOS: QueryScenario[] = [
  {
    id: "exact",
    label: "Exact Match",
    query: "retryWithBackoff",
    description: "Exact function name lookup. BM25 dominates because tokens match perfectly.",
    tokens: [{ text: "retryWithBackoff", isHighlighted: true }],
    results: [
      {
        id: "e1",
        title: "retryWithBackoff()",
        file: "src/utils/retry.ts",
        snippet: "export function retryWithBackoff(fn, maxRetries = 3) { ... }",
        bm25Score: 0.98,
        cosineScore: 0.72,
        fusedScore: 0.96,
        keywordMatches: ["retryWithBackoff"],
        semanticLinks: ["retry logic"],
      },
      {
        id: "e2",
        title: "fetchWithRetry()",
        file: "src/api/client.ts",
        snippet: "const result = await retryWithBackoff(() => fetch(url));",
        bm25Score: 0.85,
        cosineScore: 0.68,
        fusedScore: 0.82,
        keywordMatches: ["retryWithBackoff"],
        semanticLinks: ["HTTP retry"],
      },
      {
        id: "e3",
        title: "CircuitBreaker",
        file: "src/resilience/circuit.ts",
        snippet: "Falls back to retryWithBackoff when circuit is half-open",
        bm25Score: 0.61,
        cosineScore: 0.79,
        fusedScore: 0.73,
        keywordMatches: ["retryWithBackoff"],
        semanticLinks: ["fault tolerance"],
      },
    ],
    bm25TimeMs: 8,
    vectorTimeMs: 310,
    fusionTimeMs: 4,
    insight:
      "BM25 finds the exact token instantly. Semantic search still adds the CircuitBreaker result which is conceptually related.",
    command: 'fsfs search "retryWithBackoff"',
  },
  {
    id: "semantic",
    label: "Semantic Similarity",
    query: "prevent cascading failures",
    description: "No code uses this exact phrase. Semantic embeddings find related concepts.",
    tokens: [
      { text: "prevent", isHighlighted: false },
      { text: "cascading", isHighlighted: true },
      { text: "failures", isHighlighted: true },
    ],
    results: [
      {
        id: "s1",
        title: "CircuitBreaker",
        file: "src/resilience/circuit.ts",
        snippet: "Implements circuit-breaker pattern to stop cascading failures",
        bm25Score: 0.31,
        cosineScore: 0.95,
        fusedScore: 0.88,
        keywordMatches: ["failures"],
        semanticLinks: ["cascading failure prevention", "circuit breaker"],
      },
      {
        id: "s2",
        title: "BulkheadIsolation",
        file: "src/resilience/bulkhead.ts",
        snippet: "Isolates failures in one service from propagating to others",
        bm25Score: 0.12,
        cosineScore: 0.91,
        fusedScore: 0.78,
        keywordMatches: [],
        semanticLinks: ["fault isolation", "resilience"],
      },
      {
        id: "s3",
        title: "retryWithBackoff()",
        file: "src/utils/retry.ts",
        snippet: "Prevents transient errors from becoming permanent failures",
        bm25Score: 0.25,
        cosineScore: 0.82,
        fusedScore: 0.7,
        keywordMatches: ["failures"],
        semanticLinks: ["transient fault handling"],
      },
      {
        id: "s4",
        title: "HealthCheck",
        file: "src/monitoring/health.ts",
        snippet: "Monitors upstream dependencies and triggers alerts on degradation",
        bm25Score: 0.05,
        cosineScore: 0.76,
        fusedScore: 0.58,
        keywordMatches: [],
        semanticLinks: ["system health", "degradation detection"],
      },
    ],
    bm25TimeMs: 6,
    vectorTimeMs: 380,
    fusionTimeMs: 5,
    insight:
      "BM25 barely matches (no exact terms in code). Semantic search finds 4 highly relevant results by understanding the intent.",
    command: 'fsfs search --quality-only "prevent cascading failures"',
  },
  {
    id: "typo",
    label: "Typo-Tolerant",
    query: "authenication middlewar",
    description:
      "Misspelled query. BM25 fails on typos but semantic embeddings handle fuzzy meaning.",
    tokens: [
      { text: "authenication", isHighlighted: true },
      { text: "middlewar", isHighlighted: true },
    ],
    results: [
      {
        id: "t1",
        title: "authMiddleware()",
        file: "src/middleware/auth.ts",
        snippet: "export const authMiddleware = (req, res, next) => { verifyToken(req)... }",
        bm25Score: 0.15,
        cosineScore: 0.92,
        fusedScore: 0.8,
        keywordMatches: [],
        semanticLinks: ["authentication", "middleware pattern"],
      },
      {
        id: "t2",
        title: "sessionValidator()",
        file: "src/middleware/session.ts",
        snippet: "Validates JWT tokens and refreshes expired sessions automatically",
        bm25Score: 0.03,
        cosineScore: 0.87,
        fusedScore: 0.68,
        keywordMatches: [],
        semanticLinks: ["session auth", "JWT validation"],
      },
      {
        id: "t3",
        title: "requireAuth",
        file: "src/decorators/auth.ts",
        snippet: '@requireAuth({ roles: ["admin"] }) async handleRequest() { ... }',
        bm25Score: 0.08,
        cosineScore: 0.81,
        fusedScore: 0.63,
        keywordMatches: [],
        semanticLinks: ["role-based access", "auth decorator"],
      },
    ],
    bm25TimeMs: 5,
    vectorTimeMs: 295,
    fusionTimeMs: 3,
    insight:
      "BM25 scores near zero because the typos mismatch exact tokens. Semantic search recovers perfectly because the embedding captures intent.",
    command: 'fsfs search "authenication middlewar"',
  },
  {
    id: "code",
    label: "Code Search",
    query: "async function* yield",
    description:
      "Searching for a code pattern. BM25 matches syntax tokens, semantics finds generators.",
    tokens: [
      { text: "async", isHighlighted: true },
      { text: "function*", isHighlighted: true },
      { text: "yield", isHighlighted: true },
    ],
    results: [
      {
        id: "c1",
        title: "streamResults()",
        file: "src/search/streamer.ts",
        snippet:
          "async function* streamResults(query) { for await (const batch of ...) yield batch; }",
        bm25Score: 0.93,
        cosineScore: 0.88,
        fusedScore: 0.95,
        keywordMatches: ["async", "function*", "yield"],
        semanticLinks: ["async generator", "streaming"],
      },
      {
        id: "c2",
        title: "paginateQuery()",
        file: "src/db/paginator.ts",
        snippet: "async function* paginateQuery(sql, pageSize = 100) { yield* chunks; }",
        bm25Score: 0.87,
        cosineScore: 0.82,
        fusedScore: 0.89,
        keywordMatches: ["async", "function*", "yield"],
        semanticLinks: ["pagination", "lazy evaluation"],
      },
      {
        id: "c3",
        title: "EventEmitter",
        file: "src/events/emitter.ts",
        snippet: "Async iterable that yields events as they arrive from the bus",
        bm25Score: 0.42,
        cosineScore: 0.85,
        fusedScore: 0.74,
        keywordMatches: ["yield"],
        semanticLinks: ["async iteration", "event stream"],
      },
    ],
    bm25TimeMs: 11,
    vectorTimeMs: 340,
    fusionTimeMs: 4,
    insight:
      "Both engines contribute strongly. BM25 catches exact syntax matches while semantic search finds the conceptually related EventEmitter.",
    command: 'fsfs search "async function* yield"',
  },
  {
    id: "multilang",
    label: "Multi-Language",
    query: "Fehlerbehandlung Wiederholung",
    description:
      'German query for "error handling retry". BM25 cannot match, semantic embeddings bridge languages.',
    tokens: [
      { text: "Fehlerbehandlung", isHighlighted: true },
      { text: "Wiederholung", isHighlighted: true },
    ],
    results: [
      {
        id: "m1",
        title: "retryWithBackoff()",
        file: "src/utils/retry.ts",
        snippet: "export function retryWithBackoff(fn, maxRetries = 3) { ... }",
        bm25Score: 0.0,
        cosineScore: 0.89,
        fusedScore: 0.68,
        keywordMatches: [],
        semanticLinks: ["retry = Wiederholung", "error handling"],
      },
      {
        id: "m2",
        title: "ErrorBoundary",
        file: "src/components/ErrorBoundary.tsx",
        snippet: "class ErrorBoundary extends React.Component { handleError() ... }",
        bm25Score: 0.0,
        cosineScore: 0.84,
        fusedScore: 0.63,
        keywordMatches: [],
        semanticLinks: ["Fehlerbehandlung = error handling"],
      },
      {
        id: "m3",
        title: "gracefulDegradation()",
        file: "src/utils/fallback.ts",
        snippet: "Returns cached result when upstream service is unavailable",
        bm25Score: 0.0,
        cosineScore: 0.77,
        fusedScore: 0.56,
        keywordMatches: [],
        semanticLinks: ["fault tolerance", "graceful fallback"],
      },
    ],
    bm25TimeMs: 3,
    vectorTimeMs: 420,
    fusionTimeMs: 3,
    insight:
      "BM25 returns zero results (no German tokens in codebase). Semantic search bridges the language gap via multilingual embeddings.",
    command: 'fsfs search "Fehlerbehandlung Wiederholung"',
  },
  {
    id: "rerank",
    label: "Re-Ranking",
    query: "database connection pool",
    description:
      "Classic hybrid query. Watch how fusion re-ranks results from both engines for optimal ordering.",
    tokens: [
      { text: "database", isHighlighted: false },
      { text: "connection", isHighlighted: true },
      { text: "pool", isHighlighted: true },
    ],
    results: [
      {
        id: "r1",
        title: "createPool()",
        file: "src/db/pool.ts",
        snippet: "export function createPool(config: PoolConfig) { return new Pool(config) }",
        bm25Score: 0.95,
        cosineScore: 0.88,
        fusedScore: 0.96,
        keywordMatches: ["database", "connection", "pool"],
        semanticLinks: ["connection pooling"],
      },
      {
        id: "r2",
        title: "ConnectionManager",
        file: "src/db/manager.ts",
        snippet: "Manages lifecycle of database connections with health checks and eviction",
        bm25Score: 0.72,
        cosineScore: 0.92,
        fusedScore: 0.89,
        keywordMatches: ["database", "connection"],
        semanticLinks: ["connection lifecycle", "resource management"],
      },
      {
        id: "r3",
        title: "DatabaseConfig",
        file: "src/config/database.ts",
        snippet: "interface DatabaseConfig { host, port, pool: { min: 2, max: 10 } }",
        bm25Score: 0.88,
        cosineScore: 0.65,
        fusedScore: 0.83,
        keywordMatches: ["database", "pool"],
        semanticLinks: ["configuration"],
      },
      {
        id: "r4",
        title: "migrationRunner()",
        file: "src/db/migrate.ts",
        snippet: "Runs pending schema migrations using pooled connections",
        bm25Score: 0.35,
        cosineScore: 0.69,
        fusedScore: 0.6,
        keywordMatches: ["pool"],
        semanticLinks: ["schema migration", "pooled connections"],
      },
    ],
    bm25TimeMs: 10,
    vectorTimeMs: 410,
    fusionTimeMs: 6,
    insight:
      "ConnectionManager jumps from #3 (BM25) to #2 (fused) because its high semantic score boosts it above DatabaseConfig.",
    command: 'fsfs search "database connection pool"',
  },
];

/* =========================================================================
   PIPELINE STAGES
   ========================================================================= */

type PipelineStage =
  | "idle"
  | "tokenize"
  | "keyword-index"
  | "vector-embed"
  | "score-fusion"
  | "ranked"
  | "done";

const PIPELINE_STAGES: { key: PipelineStage; label: string }[] = [
  { key: "tokenize", label: "Tokenize" },
  { key: "keyword-index", label: "BM25 Index" },
  { key: "vector-embed", label: "Embed" },
  { key: "score-fusion", label: "Fuse Scores" },
  { key: "ranked", label: "Rank" },
];

function stageIndex(stage: PipelineStage): number {
  if (stage === "idle") return -1;
  if (stage === "done") return PIPELINE_STAGES.length;
  return PIPELINE_STAGES.findIndex((s) => s.key === stage);
}

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

/* =========================================================================
   PIECES
   ========================================================================= */

function ScoreBar({ value, strong }: { value: number; strong?: boolean }) {
  return (
    <span className="block h-1 overflow-hidden rounded-full bg-muted" aria-hidden="true">
      <span
        className={cn("block h-full rounded-full", strong ? "bg-primary" : "bg-muted-foreground")}
        style={{ width: `${Math.round(value * 100)}%` }}
      />
    </span>
  );
}

/** One engine's own ordering of the results, so the re-ranking is visible. */
function EngineColumn({
  name,
  time,
  waiting,
  results,
  score,
  strong,
}: {
  name: string;
  time: string;
  waiting: string | null;
  results: HybridResult[];
  score: (result: HybridResult) => number;
  strong?: boolean;
}) {
  const ranked = [...results].sort((a, b) => score(b) - score(a));
  return (
    <div className="min-w-0 px-4 py-4 sm:px-5">
      <p className="flex items-baseline justify-between gap-2 text-sm">
        <span className={cn("font-semibold", strong ? "text-primary" : "text-foreground")}>
          {name}
        </span>
        <span className="font-mono text-xs text-muted-foreground">{time}</span>
      </p>
      {ranked.length === 0 && waiting ? (
        <p className="mt-3 flex items-center gap-1.5 text-sm text-muted-foreground">
          <Loader2 className="size-3.5 animate-spin motion-reduce:animate-none" aria-hidden="true" />
          {waiting}
        </p>
      ) : (
        <ol className="mt-3 space-y-2.5">
          {ranked.map((result) => (
            <li key={result.id}>
              <p className="mb-1 flex items-baseline justify-between gap-2 font-mono text-xs">
                <span className="truncate text-secondary-foreground">{result.title}</span>
                <span className="text-muted-foreground">{Math.round(score(result) * 100)}%</span>
              </p>
              <ScoreBar value={score(result)} strong={strong} />
            </li>
          ))}
        </ol>
      )}
    </div>
  );
}

function ResultRow({ result, showScores }: { result: HybridResult; showScores: boolean }) {
  const scores = [
    { label: "BM25", value: result.bm25Score },
    { label: "Cos", value: result.cosineScore },
    { label: "Fused", value: result.fusedScore, strong: true },
  ];
  return (
    <li className="py-3.5">
      <p className="flex items-baseline justify-between gap-3">
        <span className="flex min-w-0 flex-wrap items-baseline gap-x-3">
          <span className="font-mono text-sm font-bold text-foreground">{result.title}</span>
          <span className="font-mono text-xs text-muted-foreground [overflow-wrap:anywhere]">
            {result.file}
          </span>
        </span>
        <span className="font-mono text-sm text-primary">
          {(result.fusedScore * 100).toFixed(0)}%
        </span>
      </p>
      <p className="mt-1.5 font-mono text-xs leading-relaxed text-secondary-foreground [overflow-wrap:anywhere]">
        {highlightSnippet(result.snippet, result.keywordMatches)}
      </p>
      {result.semanticLinks.length > 0 && (
        <p className="mt-1 text-sm text-muted-foreground">
          Related by meaning: {result.semanticLinks.join(", ")}
        </p>
      )}
      {showScores && (
        <dl className="mt-2.5 grid grid-cols-3 gap-x-4">
          {scores.map((score) => (
            <div key={score.label}>
              <dt className="sr-only">{score.label}</dt>
              <dd className="mb-1 flex justify-between gap-1 font-mono text-xs text-muted-foreground">
                <span aria-hidden="true">{score.label}</span>
                {Math.round(score.value * 100)}%
              </dd>
              <ScoreBar value={score.value} strong={score.strong} />
            </div>
          ))}
        </dl>
      )}
    </li>
  );
}

function highlightSnippet(text: string, keywords: string[]): ReactNode {
  if (keywords.length === 0) return text;
  const escapedKeywords = keywords.map((k) => k.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
  const pattern = new RegExp(`(${escapedKeywords.join("|")})`, "gi");
  const parts = text.split(pattern);
  return parts.map((part, i) => {
    const isMatch = keywords.some((k) => k.toLowerCase() === part.toLowerCase());
    if (isMatch) {
      return (
        <span key={i} className="font-bold text-primary">
          {part}
        </span>
      );
    }
    return part;
  });
}

/* =========================================================================
   MAIN INTERACTIVE COMPONENT
   ========================================================================= */

function InteractiveHybridSearch() {
  const [scenarioIdx, setScenarioIdx] = useState(0);
  const [stage, setStage] = useState<PipelineStage>("idle");
  const [visibleResults, setVisibleResults] = useState<HybridResult[]>([]);
  const [showScores, setShowScores] = useState(false);

  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const scenario = SCENARIOS[scenarioIdx];

  const cleanup = useCallback(() => {
    for (const t of timersRef.current) clearTimeout(t);
    timersRef.current = [];
  }, []);

  useEffect(() => {
    return cleanup;
  }, [cleanup]);

  // Average scores across the results found so far
  const scoreAverages = useMemo(() => {
    if (visibleResults.length === 0) return { bm25: 0, cosine: 0, fused: 0 };
    const n = visibleResults.length;
    return {
      bm25: visibleResults.reduce((s, r) => s + r.bm25Score, 0) / n,
      cosine: visibleResults.reduce((s, r) => s + r.cosineScore, 0) / n,
      fused: visibleResults.reduce((s, r) => s + r.fusedScore, 0) / n,
    };
  }, [visibleResults]);

  const bestSingleEngine = Math.max(scoreAverages.bm25, scoreAverages.cosine);
  const improvement =
    scoreAverages.fused > 0
      ? Math.round(
          ((scoreAverages.fused - bestSingleEngine) / Math.max(bestSingleEngine, 0.01)) * 100,
        )
      : 0;

  const runPipeline = useCallback(
    (idx: number) => {
      cleanup();
      setScenarioIdx(idx);
      setVisibleResults([]);
      setShowScores(false);

      const sc = SCENARIOS[idx];
      let elapsed = 0;

      // Stage 1: tokenize
      const t1 = setTimeout(() => setStage("tokenize"), 50);
      elapsed += 350;
      timersRef.current.push(t1);

      // Stage 2: keyword index
      const t2 = setTimeout(() => setStage("keyword-index"), elapsed);
      elapsed += 400;
      timersRef.current.push(t2);

      // Stage 3: vector embed
      const t3 = setTimeout(() => setStage("vector-embed"), elapsed);
      elapsed += 500;
      timersRef.current.push(t3);

      // Stage 4: score fusion
      const t4 = setTimeout(() => setStage("score-fusion"), elapsed);
      elapsed += 400;
      timersRef.current.push(t4);

      // Stage 5: ranked -> stream results
      const t5 = setTimeout(() => setStage("ranked"), elapsed);
      timersRef.current.push(t5);

      // Stream in results one by one
      sc.results.forEach((result, i) => {
        const rt = setTimeout(
          () => {
            setVisibleResults((prev) => [...prev, result]);
          },
          elapsed + 120 * (i + 1),
        );
        timersRef.current.push(rt);
      });

      // Done
      const doneTime = elapsed + 120 * (sc.results.length + 1) + 200;
      const t6 = setTimeout(() => {
        setStage("done");
        const scoreTimer = setTimeout(() => setShowScores(true), 300);
        timersRef.current.push(scoreTimer);
      }, doneTime);
      timersRef.current.push(t6);
    },
    [cleanup],
  );

  const handlePrev = useCallback(() => {
    const next = scenarioIdx <= 0 ? SCENARIOS.length - 1 : scenarioIdx - 1;
    runPipeline(next);
  }, [scenarioIdx, runPipeline]);

  const handleNext = useCallback(() => {
    const next = scenarioIdx >= SCENARIOS.length - 1 ? 0 : scenarioIdx + 1;
    runPipeline(next);
  }, [scenarioIdx, runPipeline]);

  const handleReset = useCallback(() => {
    cleanup();
    setStage("idle");
    setVisibleResults([]);
    setShowScores(false);
  }, [cleanup]);

  const isRunning = stage !== "idle" && stage !== "done";
  const currentStage = stageIndex(stage);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="flex items-baseline justify-between gap-4 border-b border-border px-4 py-3 sm:px-5">
        <div>
          <h3 className="font-mono text-sm font-bold text-foreground">Hybrid Search Laboratory</h3>
          <p className="mt-0.5 text-sm text-muted-foreground">
            Compare BM25 vs semantic vs hybrid fusion across 6 scenarios
          </p>
        </div>
        <span className="font-mono text-sm text-muted-foreground">
          {scenarioIdx + 1}/{SCENARIOS.length}
        </span>
      </div>

      {/* Scenarios */}
      <div className="grid grid-cols-2 border-b border-border px-2 py-1 sm:grid-cols-3 sm:px-3">
        {SCENARIOS.map((s, idx) => (
          <button
            key={s.id}
            type="button"
            onClick={() => runPipeline(idx)}
            aria-label={`Scenario ${idx + 1}: ${s.label}`}
            aria-current={idx === scenarioIdx ? "step" : undefined}
            disabled={isRunning}
            className={cn(
              "min-h-11 rounded-sm px-2 text-left text-sm transition-colors disabled:cursor-not-allowed focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              idx === scenarioIdx
                ? "font-semibold text-primary"
                : "text-muted-foreground enabled:hover:text-foreground",
            )}
          >
            {s.label}
          </button>
        ))}
      </div>

      {/* Query + controls */}
      <div className="flex flex-col gap-4 px-4 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-5">
        <p className="text-[0.9375rem] leading-relaxed text-muted-foreground max-sm:min-h-[4.5rem]">
          {scenario.description}
        </p>
        <div className="grid shrink-0 grid-cols-[auto_minmax(0,1fr)_auto] gap-2">
          <button
            type="button"
            onClick={handlePrev}
            aria-label="Previous scenario"
            disabled={isRunning}
            className={CONTROL_BUTTON}
          >
            <ChevronLeft className="size-4" aria-hidden="true" />
          </button>
          {stage === "idle" ? (
            <button
              type="button"
              onClick={() => runPipeline(scenarioIdx)}
              className={cn(
                CONTROL_BUTTON,
                "border-primary bg-primary text-primary-foreground hover:bg-primary/90 sm:min-w-[12.5rem]",
              )}
            >
              <Play className="size-4" aria-hidden="true" />
              Run Search Pipeline
            </button>
          ) : (
            <button
              type="button"
              onClick={handleReset}
              className={cn(CONTROL_BUTTON, "sm:min-w-[12.5rem]")}
            >
              <RotateCcw className="size-4" aria-hidden="true" />
              Reset
            </button>
          )}
          <button
            type="button"
            onClick={handleNext}
            aria-label="Next scenario"
            disabled={isRunning}
            className={CONTROL_BUTTON}
          >
            <ChevronRight className="size-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      {/* Command + tokens */}
      <div className="border-t border-border bg-background px-4 py-3 font-mono text-xs leading-6 sm:px-5">
        <p className="text-foreground [overflow-wrap:anywhere]">
          <span className="text-green">$ </span>
          {scenario.command}
        </p>
        <p className="text-muted-foreground">
          Query Tokens:{" "}
          {scenario.tokens.map((tok) => (
            <span key={tok.text} className={cn("mr-2", tok.isHighlighted && "text-primary")}>
              {tok.text}
            </span>
          ))}
        </p>
      </div>

      {/* Pipeline progress */}
      <ol className="grid border-t border-border px-4 py-3 text-sm max-sm:gap-y-1 sm:grid-cols-5 sm:px-5">
        {PIPELINE_STAGES.map((s, idx) => {
          const isComplete = currentStage > idx;
          const isActive = currentStage === idx;
          return (
            <li
              key={s.key}
              className={cn(
                "flex items-center gap-1.5",
                isComplete ? "text-foreground" : isActive ? "text-primary" : "text-muted-foreground",
              )}
            >
              <span className="flex w-4 justify-center font-mono" aria-hidden="true">
                {isComplete ? (
                  <CheckCircle className="size-3.5 text-green" />
                ) : isActive ? (
                  <Loader2 className="size-3.5 animate-spin motion-reduce:animate-none" />
                ) : (
                  idx + 1
                )}
              </span>
              {s.label}
            </li>
          );
        })}
      </ol>

      {stage === "idle" && (
        <p className="border-t border-border px-4 py-4 text-sm text-muted-foreground sm:px-5">
          Select a scenario and click Run to see the hybrid pipeline in action
        </p>
      )}

      {/* Each engine's own ranking */}
      {currentStage >= 1 && (
        <div className="grid divide-y divide-border border-t border-border md:grid-cols-3 md:divide-x md:divide-y-0">
          <EngineColumn
            name="BM25"
            time={currentStage >= 2 ? `${scenario.bm25TimeMs}ms` : "..."}
            waiting={isRunning ? "Scanning..." : null}
            results={visibleResults}
            score={(r) => r.bm25Score}
          />
          <EngineColumn
            name="Semantic"
            time={currentStage >= 3 ? `${scenario.vectorTimeMs}ms` : "..."}
            waiting={isRunning ? "Embedding..." : null}
            results={visibleResults}
            score={(r) => r.cosineScore}
          />
          <EngineColumn
            name="Hybrid Fused"
            time={stage === "done" ? `${scenario.fusionTimeMs}ms` : "..."}
            waiting={isRunning ? "Fusing..." : null}
            results={visibleResults}
            score={(r) => r.fusedScore}
            strong
          />
        </div>
      )}

      {/* Results */}
      {visibleResults.length > 0 && (
        <div className="border-t border-border px-4 pt-2 sm:px-5">
          <div className="flex min-h-11 items-center justify-between gap-3">
            <p className="text-sm font-semibold text-foreground">
              Ranked Results ({visibleResults.length})
            </p>
            {stage === "done" && (
              <button
                type="button"
                onClick={() => setShowScores((p) => !p)}
                aria-expanded={showScores}
                className="min-h-11 rounded-sm text-sm text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
              >
                {showScores ? "Hide Scores" : "Show Scores"}
              </button>
            )}
          </div>
          <ol className="divide-y divide-border/50">
            {visibleResults.map((r) => (
              <ResultRow key={r.id} result={r} showScores={showScores} />
            ))}
          </ol>
        </div>
      )}

      {/* Relevance + insight */}
      {stage === "done" && (
        <div className="grid gap-x-8 gap-y-4 border-t border-border px-4 py-4 sm:grid-cols-[auto_minmax(0,1fr)] sm:px-5">
          <div>
            <p className="text-sm text-muted-foreground">Hybrid Relevance</p>
            <p className="font-mono text-2xl font-bold text-foreground">
              {Math.round(scoreAverages.fused * 100)}%
            </p>
            {improvement > 0 && (
              <p className="text-sm text-green">+{improvement}% vs best single engine</p>
            )}
          </div>
          <div>
            <p className="text-sm font-semibold text-foreground">Insight</p>
            <p className="mt-1 text-[0.9375rem] leading-relaxed text-muted-foreground">
              {scenario.insight}
            </p>
            <p className="mt-3 flex flex-wrap gap-x-5 gap-y-1 font-mono text-xs text-muted-foreground">
              <span>BM25: {scenario.bm25TimeMs}ms</span>
              <span>Vector: {scenario.vectorTimeMs}ms</span>
              <span>Fusion: {scenario.fusionTimeMs}ms</span>
              <span className="text-foreground">
                Total: {scenario.bm25TimeMs + scenario.vectorTimeMs + scenario.fusionTimeMs}ms
              </span>
            </p>
          </div>
        </div>
      )}
    </div>
  );
}
