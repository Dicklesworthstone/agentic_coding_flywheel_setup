"use client";

import {
  Archive,
  Check,
  Clock,
  Database,
  Eye,
  FileText,
  Heart,
  Loader2,
  Play,
  Repeat2,
  Search,
  Terminal,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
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

export function XfLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Search your X/Twitter archive with sub-millisecond queries using xf.</GoalBanner>

      {/* Section 1: What Is XF */}
      <Section title="What Is XF?" icon={<Archive className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>XF</Highlight> provides full-text search across your personal
          X/Twitter archive: tweets, likes, DMs, bookmarks, and Grok conversations. Built with
          Tantivy, it delivers sub-millisecond queries with hybrid BM25 and semantic search.
        </Paragraph>
        <Paragraph>
          All indexing happens locally on your machine. No data leaves your system. Index once at
          ~10,000 docs/second, then search instantly across years of content.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Zap className="h-5 w-5" />}
              title="Fast"
              description="Sub-millisecond query times"
              gradient="from-slate-500/20 to-gray-500/20"
            />
            <FeatureCard
              icon={<Database className="h-5 w-5" />}
              title="Tantivy + SQLite"
              description="Full-text search with metadata"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<Clock className="h-5 w-5" />}
              title="Date Ranges"
              description="Filter by time periods"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<FileText className="h-5 w-5" />}
              title="Export"
              description="Export to JSON, JSONL, CSV, or TOON"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "xf index <archive-path>", description: "Index your Twitter archive" },
            { command: "xf search <query>", description: "Search your tweets" },
            {
              command: "xf search <query> --since 2023-01-01",
              description: "Search with a date filter (--since/--until)",
            },
            { command: "xf --help", description: "Show all options" },
          ]}
        />

        <TipBox variant="info">
          Download your archive from X/Twitter settings, then run <code>xf index</code> once.
        </TipBox>
      </Section>

      <Divider />

      {/* Interactive Archive Search Demo */}
      <Section title="Archive Mining Lab" icon={<Search className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          Six searches you can run with <Highlight>xf</Highlight>. Each one shows the steps it goes
          through, then sample results with their relevance and engagement.
        </Paragraph>
        <InteractiveArchiveSearch />
      </Section>

      <Divider />

      {/* Section 3: Example Searches */}
      <Section title="Example Searches" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <CodeBlock
          code={`# Index your archive (one-time)
xf index ~/Downloads/twitter-archive

# Search for a topic
xf search "machine learning"

# Search within a date range
xf search "rust" --since 2024-01-01 --until 2024-06-30

# Export results to JSON
xf search "AI" --format json > results.json`}
        />
      </Section>
    </div>
  );
}

// =============================================================================
// TYPES
// =============================================================================

interface TweetResult {
  id: string;
  date: string;
  content: string;
  likes: number;
  retweets: number;
  views: number;
  relevance: number;
  hashtags: string[];
  type: "tweet" | "dm" | "grok" | "like" | "thread";
}

interface Scenario {
  id: string;
  label: string;
  description: string;
  command: string;
  totalResults: number;
  searchTimeMs: number;
  indexStats: {
    totalDocs: number;
    dateRange: string;
    topHashtags: string[];
  };
  pipelineSteps: string[];
  results: TweetResult[];
}

// =============================================================================
// SCENARIO DATA
// =============================================================================

const SCENARIOS: Scenario[] = [
  {
    id: "keyword",
    label: "Keyword Search",
    description: "Full-text BM25 search across all tweets",
    command: 'xf search "machine learning"',
    totalResults: 847,
    searchTimeMs: 0.42,
    indexStats: {
      totalDocs: 23847,
      dateRange: "2019-03-14 to 2024-12-28",
      topHashtags: ["#ML", "#AI", "#DeepLearning", "#NLP", "#Transformers"],
    },
    pipelineSteps: ["Parse query", "BM25 index scan", "Relevance rank", "Top-K extract"],
    results: [
      {
        id: "kw-1",
        date: "2024-11-15",
        content:
          "Just finished a deep dive into transformer architectures. The attention mechanism is pure elegance -- machine learning keeps surprising me with how far we have come from simple perceptrons.",
        likes: 234,
        retweets: 67,
        views: 18200,
        relevance: 0.97,
        hashtags: ["#ML", "#Transformers"],
        type: "tweet",
      },
      {
        id: "kw-2",
        date: "2024-09-03",
        content:
          "Hot take: most machine learning papers would benefit from 50% less math notation and 50% more intuitive diagrams. Communication matters.",
        likes: 1823,
        retweets: 412,
        views: 89400,
        relevance: 0.91,
        hashtags: ["#ML", "#Academia"],
        type: "tweet",
      },
      {
        id: "kw-3",
        date: "2024-06-22",
        content:
          "Shipped a new feature using gradient boosted trees instead of a neural net. Sometimes classical machine learning is all you need. 10x faster inference too.",
        likes: 89,
        retweets: 23,
        views: 4200,
        relevance: 0.85,
        hashtags: ["#ML", "#Engineering"],
        type: "tweet",
      },
      {
        id: "kw-4",
        date: "2024-03-10",
        content:
          "The machine learning community needs to talk more about failure cases. We learn more from what does not work than from another SOTA benchmark.",
        likes: 567,
        retweets: 145,
        views: 31200,
        relevance: 0.78,
        hashtags: ["#ML", "#Research"],
        type: "tweet",
      },
    ],
  },
  {
    id: "dm-archive",
    label: "DM Archive",
    description: "Search your private direct messages",
    command: 'xf search --types dm "project deadline"',
    totalResults: 156,
    searchTimeMs: 0.28,
    indexStats: {
      totalDocs: 8432,
      dateRange: "2020-01-05 to 2024-12-15",
      topHashtags: [],
    },
    pipelineSteps: ["Parse query", "DM filter", "Phrase match", "Chronological sort"],
    results: [
      {
        id: "dm-1",
        date: "2024-12-02",
        content:
          "Hey, the project deadline got moved to Friday. Can you push the API changes by Thursday EOD? The staging env is ready.",
        likes: 0,
        retweets: 0,
        views: 0,
        relevance: 0.94,
        hashtags: [],
        type: "dm",
      },
      {
        id: "dm-2",
        date: "2024-10-19",
        content:
          "Project deadline extended by 2 weeks! The client loved the demo but wants us to add the analytics dashboard before launch.",
        likes: 0,
        retweets: 0,
        views: 0,
        relevance: 0.89,
        hashtags: [],
        type: "dm",
      },
      {
        id: "dm-3",
        date: "2024-08-05",
        content:
          "Missed the project deadline by one day, but the extra polish was worth it. Ship quality over speed every time.",
        likes: 0,
        retweets: 0,
        views: 0,
        relevance: 0.82,
        hashtags: [],
        type: "dm",
      },
    ],
  },
  {
    id: "grok-chat",
    label: "Grok Chats",
    description: "Extract and search Grok conversation history",
    command: 'xf search --types grok "explain recursion"',
    totalResults: 42,
    searchTimeMs: 0.19,
    indexStats: {
      totalDocs: 1247,
      dateRange: "2024-02-10 to 2024-12-20",
      topHashtags: [],
    },
    pipelineSteps: ["Parse query", "Grok filter", "Semantic match", "Context extract"],
    results: [
      {
        id: "grok-1",
        date: "2024-11-30",
        content:
          "[Grok] Recursion in programming is when a function calls itself to solve smaller subproblems. Think of it like Russian nesting dolls -- each doll contains a smaller version of itself.",
        likes: 0,
        retweets: 0,
        views: 0,
        relevance: 0.96,
        hashtags: [],
        type: "grok",
      },
      {
        id: "grok-2",
        date: "2024-09-12",
        content:
          "[You] Can you explain recursion with a Rust example? I keep getting stack overflows. [Grok] Sure! You need a base case. Here is a factorial function: fn factorial(n: u64) -> u64 { if n <= 1 { 1 } else { n * factorial(n-1) } }",
        likes: 0,
        retweets: 0,
        views: 0,
        relevance: 0.91,
        hashtags: [],
        type: "grok",
      },
    ],
  },
  {
    id: "likes-export",
    label: "Likes Export",
    description: "Search through your liked tweets archive",
    command: 'xf search --types like "startup advice"',
    totalResults: 1289,
    searchTimeMs: 0.55,
    indexStats: {
      totalDocs: 34521,
      dateRange: "2019-06-01 to 2024-12-28",
      topHashtags: ["#Startup", "#Founder", "#SaaS", "#Growth", "#VC"],
    },
    pipelineSteps: ["Parse query", "Likes filter", "BM25 rank", "Engagement sort"],
    results: [
      {
        id: "like-1",
        date: "2024-12-10",
        content:
          "The best startup advice I ever got: charge more. Seriously. If customers are not pushing back on price at all, you are leaving money on the table.",
        likes: 12400,
        retweets: 3200,
        views: 2100000,
        relevance: 0.93,
        hashtags: ["#Startup"],
        type: "like",
      },
      {
        id: "like-2",
        date: "2024-08-22",
        content:
          "Startup advice thread: 1. Ship weekly. 2. Talk to users daily. 3. Measure everything. 4. Fire yourself from tasks. 5. Hire slow. 6. Never run out of cash.",
        likes: 8900,
        retweets: 2100,
        views: 1400000,
        relevance: 0.88,
        hashtags: ["#Startup", "#Founder"],
        type: "like",
      },
      {
        id: "like-3",
        date: "2024-05-14",
        content:
          "Contrarian startup advice: do not optimize for growth. Optimize for learning speed. Growth follows understanding, not the other way around.",
        likes: 4500,
        retweets: 890,
        views: 560000,
        relevance: 0.81,
        hashtags: ["#Startup", "#Growth"],
        type: "like",
      },
    ],
  },
  {
    id: "thread-recon",
    label: "Thread Rebuild",
    description: "Rebuild the reply chain of one of your own threads from the archive",
    command: "xf tweet 1842391045738271744 --thread",
    totalResults: 23,
    searchTimeMs: 0.67,
    indexStats: {
      totalDocs: 23847,
      dateRange: "2019-03-14 to 2024-12-28",
      topHashtags: ["#Rust", "#ErrorHandling", "#Programming"],
    },
    pipelineSteps: [
      "Look up tweet",
      "Walk in_reply_to up",
      "Collect your replies",
      "Order by date",
    ],
    results: [
      {
        id: "thread-1",
        date: "2024-10-05",
        content:
          "[1/4] Thread on Rust error handling patterns. After 3 years of production Rust, here is what actually works vs. what the tutorials tell you...",
        likes: 2340,
        retweets: 678,
        views: 145000,
        relevance: 0.95,
        hashtags: ["#Rust"],
        type: "thread",
      },
      {
        id: "thread-2",
        date: "2024-10-05",
        content:
          "[2/4] Pattern 1: Use thiserror for library crates, anyhow for applications. Do NOT mix them. Your callers will thank you when they can match on specific errors.",
        likes: 1890,
        retweets: 534,
        views: 98000,
        relevance: 0.93,
        hashtags: ["#Rust", "#ErrorHandling"],
        type: "thread",
      },
      {
        id: "thread-3",
        date: "2024-10-05",
        content:
          "[3/4] Pattern 2: The ? operator is beautiful but do not let it propagate errors you should handle locally. Context matters -- use .context() from anyhow liberally.",
        likes: 1560,
        retweets: 412,
        views: 82000,
        relevance: 0.9,
        hashtags: ["#Rust", "#ErrorHandling"],
        type: "thread",
      },
    ],
  },
  {
    id: "engagement",
    label: "Engagement Ranking",
    description: "Rank matching tweets by likes and retweets instead of relevance",
    command: 'xf search "AI" --sort engagement',
    totalResults: 523,
    searchTimeMs: 1.24,
    indexStats: {
      totalDocs: 23847,
      dateRange: "2019-03-14 to 2024-12-28",
      topHashtags: ["#AI", "#AGI", "#LLM", "#Safety", "#OpenAI"],
    },
    pipelineSteps: ["Parse query", "Hybrid search", "Sort by engagement", "Render results"],
    results: [
      {
        id: "sent-1",
        date: "2024-11-28",
        content:
          "AI safety is not just about alignment. It is about building systems where humans maintain meaningful oversight at every layer. Defense in depth.",
        likes: 1567,
        retweets: 389,
        views: 87000,
        relevance: 0.96,
        hashtags: ["#AI", "#Safety"],
        type: "tweet",
      },
      {
        id: "sent-3",
        date: "2024-05-30",
        content:
          "Unpopular opinion: the best AI safety work right now is happening in engineering, not philosophy. Concrete evals beat abstract debates.",
        likes: 892,
        retweets: 234,
        views: 45000,
        relevance: 0.81,
        hashtags: ["#AI", "#Safety"],
        type: "tweet",
      },
      {
        id: "sent-4",
        date: "2024-02-12",
        content:
          "Frustrated with how many AI tools ship without basic guardrails. If you are building with LLMs and not thinking about safety, you are building tech debt that compounds.",
        likes: 678,
        retweets: 178,
        views: 38000,
        relevance: 0.73,
        hashtags: ["#AI", "#LLM"],
        type: "tweet",
      },
      {
        id: "sent-2",
        date: "2024-08-19",
        content:
          "Read three AI safety papers today. The interpretability research coming out of Anthropic is genuinely exciting -- we are starting to see inside the black box.",
        likes: 423,
        retweets: 112,
        views: 24500,
        relevance: 0.88,
        hashtags: ["#AI", "#Interpretability"],
        type: "tweet",
      },
    ],
  },
];

// =============================================================================
// PIPELINE STEP TIMING
// =============================================================================

const PIPELINE_STEP_DURATION = 400;

// =============================================================================
// FORMAT HELPERS
// =============================================================================

function formatNumber(n: number): string {
  if (n >= 1000000) {
    return (n / 1000000).toFixed(1) + "M";
  }
  if (n >= 1000) {
    return (n / 1000).toFixed(1) + "k";
  }
  return String(n);
}

// =============================================================================
// INTERACTIVE ARCHIVE SEARCH
// =============================================================================

function InteractiveArchiveSearch() {
  const [activeScenario, setActiveScenario] = useState<string | null>(null);
  // Index of the running step; equal to the number of steps once it is done.
  const [pipelineStep, setPipelineStep] = useState(-1);
  const pipelineTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const scenario = activeScenario ? (SCENARIOS.find((s) => s.id === activeScenario) ?? null) : null;
  const isDone = scenario !== null && pipelineStep >= scenario.pipelineSteps.length;

  const clearTimers = useCallback(() => {
    if (pipelineTimerRef.current) {
      clearTimeout(pipelineTimerRef.current);
      pipelineTimerRef.current = null;
    }
  }, []);

  useEffect(() => {
    return () => {
      clearTimers();
    };
  }, [clearTimers]);

  const runScenario = useCallback(
    (id: string) => {
      clearTimers();

      const sc = SCENARIOS.find((s) => s.id === id);
      if (!sc) return;

      setActiveScenario(id);
      setPipelineStep(-1);

      // Run the pipeline steps one after another
      const stepCount = sc.pipelineSteps.length;
      let currentStep = 0;

      function advancePipeline() {
        setPipelineStep(currentStep);
        if (currentStep < stepCount) {
          currentStep++;
          pipelineTimerRef.current = setTimeout(advancePipeline, PIPELINE_STEP_DURATION);
        }
      }

      pipelineTimerRef.current = setTimeout(advancePipeline, 300);
    },
    [clearTimers],
  );

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 border-b border-border px-4 py-3">
        <p className="font-mono text-sm font-bold text-foreground">X/Twitter Archive Mining Lab</p>
        <p className="text-sm text-muted-foreground">23,847 documents indexed</p>
      </div>

      <div className="grid grid-cols-2 gap-px border-b border-border bg-border sm:grid-cols-3">
        {SCENARIOS.map((sc) => {
          const isActive = activeScenario === sc.id;
          return (
            <button
              key={sc.id}
              type="button"
              aria-pressed={isActive}
              onClick={() => runScenario(sc.id)}
              className={`flex min-h-11 flex-col px-4 py-2.5 text-left text-sm max-sm:justify-center transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring ${
                isActive ? "bg-muted" : "bg-card hover:bg-muted"
              }`}
            >
              <span
                className={`block font-semibold ${isActive ? "text-primary" : "text-foreground"}`}
              >
                {sc.label}
              </span>
              <span className="block leading-snug text-muted-foreground max-sm:hidden">
                {sc.description}
              </span>
            </button>
          );
        })}
      </div>

      {/* The search as xf runs it. The steps are all printed from the start and
          tick off in place, so the pane keeps one height during a run. */}
      <div className="border-b border-border bg-background px-4 py-4 font-mono text-[0.8125rem] leading-relaxed last:border-b-0">
        {scenario ? (
          <>
            <p className="mb-2 font-sans text-sm text-muted-foreground sm:hidden">
              {scenario.description}
            </p>
            <p className="text-foreground [overflow-wrap:anywhere]">
              <span className="text-green">$ </span>
              {scenario.command}
            </p>
            <ol>
              {scenario.pipelineSteps.map((step, i) => (
                <li
                  key={step}
                  className={`flex items-center gap-2 ${
                    i <= pipelineStep ? "text-foreground" : "text-muted-foreground"
                  }`}
                >
                  <span className="flex size-3.5 shrink-0 items-center justify-center">
                    {i < pipelineStep ? (
                      <Check className="size-3.5 text-green" aria-hidden="true" />
                    ) : i === pipelineStep ? (
                      <Loader2
                        className="size-3.5 animate-spin text-primary motion-reduce:animate-none"
                        aria-hidden="true"
                      />
                    ) : null}
                  </span>
                  [{i + 1}/{scenario.pipelineSteps.length}] {step}
                </li>
              ))}
            </ol>
            <p className={isDone ? "text-green" : "invisible"}>
              Found {scenario.totalResults.toLocaleString()} results in {scenario.searchTimeMs}ms
            </p>
          </>
        ) : (
          <p className="text-muted-foreground">
            <span className="text-green">$ </span>
            Choose a search above to run it
          </p>
        )}
      </div>

      {scenario && isDone && (
        <div>
          <dl className="grid grid-cols-2 gap-x-6 gap-y-3 border-b border-border px-4 py-4 text-sm sm:grid-cols-[auto_auto_auto_1fr]">
            {[
              ["Indexed", formatNumber(scenario.indexStats.totalDocs)],
              ["Matched", scenario.totalResults.toLocaleString()],
              ["Latency", `${String(scenario.searchTimeMs)}ms`],
              ["Date range", scenario.indexStats.dateRange],
              ["Top hashtags", scenario.indexStats.topHashtags.join(" ")],
            ].map(
              ([label, value]) =>
                value && (
                  <div key={label} className="min-w-0 last:col-span-full">
                    <dt className="text-muted-foreground">{label}</dt>
                    <dd className="font-mono text-foreground">{value}</dd>
                  </div>
                ),
            )}
          </dl>

          <p className="px-4 pt-4 text-sm font-semibold text-foreground">
            Showing {scenario.results.length} of {scenario.totalResults.toLocaleString()} results
          </p>
          <ol className="divide-y divide-border px-4">
            {scenario.results.map((result) => (
              <li key={result.id} className="py-4">
                <p className="flex flex-wrap items-center gap-x-4 gap-y-1 font-mono text-xs text-muted-foreground">
                  <span>{result.date}</span>
                  <span>{result.type}</span>
                  <span>{(result.relevance * 100).toFixed(0)}% match</span>
                  <span className="flex items-center gap-4 sm:ml-auto">
                    {result.views > 0 && (
                      <Count icon={<Eye />} name="views" value={result.views} />
                    )}
                    {result.likes > 0 && (
                      <Count icon={<Heart />} name="likes" value={result.likes} />
                    )}
                    {result.retweets > 0 && (
                      <Count icon={<Repeat2 />} name="retweets" value={result.retweets} />
                    )}
                  </span>
                </p>
                <p className="mt-1.5 text-[0.9375rem] leading-relaxed text-secondary-foreground">
                  {result.content}
                </p>
                {result.hashtags.length > 0 && (
                  <p className="mt-1.5 font-mono text-xs text-muted-foreground">
                    {result.hashtags.join(" ")}
                  </p>
                )}
              </li>
            ))}
          </ol>

          <p className="border-t border-border px-4 py-3 font-mono text-xs leading-relaxed text-muted-foreground">
            xf search &quot;{scenario.id === "keyword" ? "machine learning" : "..."}&quot; --format
            json &gt; results.json
          </p>
        </div>
      )}
    </div>
  );
}

function Count({ icon, name, value }: { icon: React.ReactNode; name: string; value: number }) {
  return (
    <span className="flex items-center gap-1 [&_svg]:size-3">
      <span aria-hidden="true">{icon}</span>
      {formatNumber(value)}
      <span className="sr-only"> {name}</span>
    </span>
  );
}
