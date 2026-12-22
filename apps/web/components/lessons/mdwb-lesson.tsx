"use client";

import {
  Check,
  ChevronLeft,
  ChevronRight,
  Code,
  FileText,
  Globe,
  Play,
  RotateCcw,
  Settings,
  Shield,
  Terminal,
  Trash2,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { motion } from "@/components/motion";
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

const INTEGRATIONS = [
  ["MDWB + TRU", "Encode a job's JSON result as TOON to save tokens"],
  ["MDWB + FSFS", "Index downloaded pages for local semantic search"],
  ["MDWB + CSCTF", "Archive both web pages and AI conversations"],
  ["MDWB + Brenner", "Feed research papers into Brenner corpus"],
] as const;

export function MdwbLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Convert web pages into clean Markdown that AI agents can read and reason about.
      </GoalBanner>

      {/* Section 1: What Is MDWB */}
      <Section title="What Is MDWB?" icon={<Globe className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>MDWB (Markdown Web Browser)</Highlight> renders web pages in headless Chrome,
          OCRs the screenshots, and returns Markdown with per-tile provenance. The result is perfect
          for feeding into LLMs as context.
        </Paragraph>
        <Paragraph>
          When AI agents need information from the web, raw HTML is noisy and token-expensive, and
          JavaScript-heavy pages often hide their content from plain scrapers. MDWB captures what
          the page actually shows, preserving headings, code blocks, lists, and links in a format
          LLMs handle efficiently. The <InlineCode>mdwb</InlineCode> CLI is a Python client for a
          local MDWB server, which needs an OCR endpoint and API key configured.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Globe className="h-5 w-5" />}
            title="Any Web Page"
            description="Works with most websites"
          />
          <FeatureCard
            icon={<FileText className="h-5 w-5" />}
            title="Clean Output"
            description="Markdown with per-tile provenance"
          />
          <FeatureCard
            icon={<Code className="h-5 w-5" />}
            title="Code Blocks"
            description="Preserves code formatting"
          />
          <FeatureCard
            icon={<Zap className="h-5 w-5" />}
            title="Real Rendering"
            description="Headless Chrome + OCR pipeline (Python)"
          />
        </FeatureGrid>
      </Section>

      <InteractiveWebToMarkdown />

      <Divider />

      {/* Section 2: Quick Start */}
      <Section title="Quick Start" icon={<Play className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          Submit a URL as a capture job, then read the Markdown snapshot back by job id.
        </Paragraph>

        <CodeBlock
          code={`# Capture a web page (streams progress, prints the job id)
mdwb fetch "https://docs.example.com/api/reference" --watch

# Print the Markdown for that job
mdwb jobs result <job-id>

# Save it to a file
mdwb jobs result <job-id> > guide.md

# Pipe directly to an AI agent
mdwb jobs result <job-id> | claude "summarize this API"`}
          filename="Basic Usage"
        />

        <TipBox variant="tip">
          Pipe MDWB output directly into AI agents for instant web research.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            {
              command: 'mdwb fetch "<url>" --watch',
              description: "Capture a URL as a Markdown job",
            },
            { command: "mdwb jobs result <job-id>", description: "Print the job's Markdown" },
            { command: "mdwb show <job-id>", description: "Show the job's status and snapshot" },
            {
              command: "mdwb links <job-id>",
              description: "List the links found on the captured page",
            },
            {
              command: 'mdwb search "<query>"',
              description: "Full-text search across captured pages",
            },
            { command: "mdwb --help", description: "Show all available options" },
          ]}
        />

        <TipBox variant="info">
          MDWB handles JavaScript-rendered pages, documentation sites, and blog posts. It works best
          with content-focused pages.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Use Cases */}
      <Section title="Common Use Cases" icon={<Settings className="h-5 w-5" />} delay={0.25}>
        <Paragraph>MDWB shines when you need web content in LLM-friendly format.</Paragraph>

        <CodeBlock
          code={`# Research a library's docs before using it
mdwb fetch "https://docs.rs/tokio/latest" --watch
mdwb jobs result <job-id> > tokio-docs.md

# Get error context from StackOverflow
mdwb fetch "https://stackoverflow.com/questions/12345" --watch
mdwb jobs result <job-id> > context.md

# Crawl a docs site one level deep
mdwb crawl "https://blog.example.com/architecture-decisions"

# Capture several pages as one tagged batch, then search across them
mdwb batch --url "https://docs.example.com/a" --url "https://docs.example.com/b" --tag research
mdwb search "architecture" --tag research | claude "analyze these documents"`}
          filename="Use Cases"
        />
      </Section>

      <Divider />

      {/* Section 5: Integration */}
      <Section title="Flywheel Integration" icon={<Shield className="h-5 w-5" />} delay={0.3}>
        <Paragraph>MDWB connects web knowledge to the agent workflow.</Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          {INTEGRATIONS.map(([pair, use]) => (
            <div
              key={pair}
              className="grid gap-x-6 gap-y-0.5 py-3.5 sm:grid-cols-[10rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{pair}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{use}</dd>
            </div>
          ))}
        </dl>
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Interactive Web-to-Markdown Conversion Studio
// ---------------------------------------------------------------------------

interface HtmlElement {
  tag: string;
  content: string;
  isNoise: boolean;
  markdownOutput: string;
}

interface PageType {
  id: string;
  label: string;
  url: string;
  elements: HtmlElement[];
  htmlBytes: number;
  mdBytes: number;
  qualityScore: number;
}

const PAGE_TYPES: PageType[] = [
  {
    id: "blog",
    label: "Blog Post",
    url: "blog.example.com/rust-performance",
    elements: [
      { tag: "<nav>", content: "Home | About | Contact", isNoise: true, markdownOutput: "" },
      {
        tag: "<script>",
        content: 'analytics.track("page_view")',
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="ad">',
        content: "SPONSORED: Buy Now!",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: "<h1>",
        content: "Why Rust Is Fast",
        isNoise: false,
        markdownOutput: "# Why Rust Is Fast",
      },
      {
        tag: '<p class="meta">',
        content: "By Jane - 5 min read",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: "<p>",
        content: "Rust achieves C-level performance through zero-cost abstractions.",
        isNoise: false,
        markdownOutput: "Rust achieves C-level performance through zero-cost abstractions.",
      },
      { tag: "<h2>", content: "Key Features", isNoise: false, markdownOutput: "## Key Features" },
      {
        tag: "<ul>",
        content: "No GC | Move semantics | Compile-time checks",
        isNoise: false,
        markdownOutput: "- No GC\n- Move semantics\n- Compile-time checks",
      },
      { tag: "<footer>", content: "Copyright 2025 TechBlog", isNoise: true, markdownOutput: "" },
    ],
    htmlBytes: 2840,
    mdBytes: 312,
    qualityScore: 94,
  },
  {
    id: "api-docs",
    label: "API Docs",
    url: "docs.example.com/api/auth",
    elements: [
      { tag: "<link>", content: "stylesheet: docs-theme.css", isNoise: true, markdownOutput: "" },
      {
        tag: '<nav class="sidebar">',
        content: "API Reference | Guide | Auth",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="banner">',
        content: "New v3 API available!",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: "<h1>",
        content: "Authentication API",
        isNoise: false,
        markdownOutput: "# Authentication API",
      },
      {
        tag: "<p>",
        content: "Use Bearer tokens for all authenticated endpoints.",
        isNoise: false,
        markdownOutput: "Use Bearer tokens for all authenticated endpoints.",
      },
      {
        tag: "<pre><code>",
        content: 'curl -H "Authorization: Bearer TOKEN" /api/user',
        isNoise: false,
        markdownOutput: '```\ncurl -H "Authorization: Bearer TOKEN" /api/user\n```',
      },
      { tag: "<h2>", content: "Rate Limits", isNoise: false, markdownOutput: "## Rate Limits" },
      {
        tag: "<table>",
        content: "Free: 100/hr | Pro: 10K/hr | Enterprise: Unlimited",
        isNoise: false,
        markdownOutput: "| Plan | Limit |\n|---|---|\n| Free | 100/hr |\n| Pro | 10K/hr |",
      },
      { tag: "<script>", content: "initCodeHighlighting()", isNoise: true, markdownOutput: "" },
    ],
    htmlBytes: 3120,
    mdBytes: 389,
    qualityScore: 97,
  },
  {
    id: "github",
    label: "GitHub README",
    url: "github.com/example/fast-cli",
    elements: [
      {
        tag: '<div class="js-repo-nav">',
        content: "Code | Issues | Pull Requests",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="signup-prompt">',
        content: "Sign up for GitHub",
        isNoise: true,
        markdownOutput: "",
      },
      { tag: "<h1>", content: "fast-cli", isNoise: false, markdownOutput: "# fast-cli" },
      {
        tag: "<p>",
        content: "A blazing-fast command-line toolkit built in Rust.",
        isNoise: false,
        markdownOutput: "A blazing-fast command-line toolkit built in Rust.",
      },
      { tag: "<h2>", content: "Installation", isNoise: false, markdownOutput: "## Installation" },
      {
        tag: "<pre><code>",
        content: "cargo install fast-cli",
        isNoise: false,
        markdownOutput: "```sh\ncargo install fast-cli\n```",
      },
      { tag: "<h2>", content: "Usage", isNoise: false, markdownOutput: "## Usage" },
      {
        tag: "<pre><code>",
        content: "fast-cli run --config my.toml",
        isNoise: false,
        markdownOutput: "```sh\nfast-cli run --config my.toml\n```",
      },
      {
        tag: '<div class="footer-links">',
        content: "Terms | Privacy | Security",
        isNoise: true,
        markdownOutput: "",
      },
    ],
    htmlBytes: 4560,
    mdBytes: 284,
    qualityScore: 92,
  },
  {
    id: "stackoverflow",
    label: "Stack Overflow",
    url: "stackoverflow.com/questions/71234",
    elements: [
      {
        tag: '<div class="top-bar">',
        content: "Products | OverflowAI | Labs",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="sidebar">',
        content: "Related Questions | Hot Network",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: "<h1>",
        content: "How to handle async errors in Rust?",
        isNoise: false,
        markdownOutput: "# How to handle async errors in Rust?",
      },
      { tag: '<div class="vote-count">', content: "47 votes", isNoise: true, markdownOutput: "" },
      {
        tag: "<p>",
        content: "Use the ? operator with Result types for clean async error propagation.",
        isNoise: false,
        markdownOutput: "Use the ? operator with Result types for clean async error propagation.",
      },
      {
        tag: "<pre><code>",
        content:
          "async fn fetch() -> Result<Data, Error> {\n  let resp = client.get(url).await?;\n  Ok(resp.json().await?)\n}",
        isNoise: false,
        markdownOutput:
          "```rust\nasync fn fetch() -> Result<Data, Error> {\n  let resp = client.get(url).await?;\n  Ok(resp.json().await?)\n}\n```",
      },
      {
        tag: '<div class="comments">',
        content: "12 comments collapsed",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="ads">',
        content: "Sponsored: Cloud hosting...",
        isNoise: true,
        markdownOutput: "",
      },
    ],
    htmlBytes: 5890,
    mdBytes: 342,
    qualityScore: 88,
  },
  {
    id: "wikipedia",
    label: "Wikipedia",
    url: "en.wikipedia.org/wiki/Rust_(language)",
    elements: [
      {
        tag: '<div id="mw-navigation">',
        content: "Main page | Contents | Talk",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="infobox">',
        content: "Paradigm: multi-paradigm | Designed by: Graydon Hoare",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: "<h1>",
        content: "Rust (programming language)",
        isNoise: false,
        markdownOutput: "# Rust (programming language)",
      },
      {
        tag: "<p>",
        content:
          "Rust is a general-purpose programming language emphasizing performance, type safety, and concurrency.",
        isNoise: false,
        markdownOutput:
          "Rust is a general-purpose programming language emphasizing performance, type safety, and concurrency.",
      },
      { tag: "<h2>", content: "History", isNoise: false, markdownOutput: "## History" },
      {
        tag: "<p>",
        content: "Rust grew out of a personal project by Mozilla employee Graydon Hoare.",
        isNoise: false,
        markdownOutput: "Rust grew out of a personal project by Mozilla employee Graydon Hoare.",
      },
      {
        tag: '<div class="reflist">',
        content: "[1] [2] [3] ... 248 references",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div id="catlinks">',
        content: "Categories: Programming languages",
        isNoise: true,
        markdownOutput: "",
      },
    ],
    htmlBytes: 89400,
    mdBytes: 4120,
    qualityScore: 91,
  },
  {
    id: "news",
    label: "News Article",
    url: "news.example.com/tech/ai-coding",
    elements: [
      {
        tag: '<div class="masthead">',
        content: "TechNews | Subscribe | Sign In",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="cookie-wall">',
        content: "Accept cookies to continue",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="paywall">',
        content: "Subscribe for $9.99/mo",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: "<h1>",
        content: "AI-Powered Coding Tools Reshape Development",
        isNoise: false,
        markdownOutput: "# AI-Powered Coding Tools Reshape Development",
      },
      {
        tag: '<p class="byline">',
        content: "By Sarah Chen | March 2026",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: "<p>",
        content:
          "A new generation of AI coding assistants is transforming how software teams build and ship products.",
        isNoise: false,
        markdownOutput:
          "A new generation of AI coding assistants is transforming how software teams build and ship products.",
      },
      {
        tag: "<blockquote>",
        content: '"We ship 3x faster with AI pair programming" - CTO at Acme Corp',
        isNoise: false,
        markdownOutput: '> "We ship 3x faster with AI pair programming" - CTO at Acme Corp',
      },
      {
        tag: '<div class="newsletter">',
        content: "Sign up for our newsletter",
        isNoise: true,
        markdownOutput: "",
      },
      {
        tag: '<div class="related">',
        content: "More stories you might like...",
        isNoise: true,
        markdownOutput: "",
      },
    ],
    htmlBytes: 6720,
    mdBytes: 398,
    qualityScore: 85,
  },
];

const COMMANDS = [
  { cmd: 'mdwb fetch "<url>" --watch', desc: "Capture URL as a job" },
  { cmd: "mdwb jobs result <job-id> > file.md", desc: "Save Markdown to file" },
  { cmd: "mdwb links <job-id>", desc: "List captured links" },
  { cmd: "mdwb jobs result <job-id> | claude", desc: "Pipe to AI agent" },
];

type ConversionStage = "idle" | "fetching" | "scanning" | "stripping" | "converting" | "done";

const STAGES: { id: ConversionStage; label: string }[] = [
  { id: "fetching", label: "Fetch" },
  { id: "scanning", label: "Scan" },
  { id: "stripping", label: "Strip" },
  { id: "converting", label: "Convert" },
  { id: "done", label: "Done" },
];

const SPRING = { type: "spring" as const, stiffness: 200, damping: 25 };

const STEP_BUTTON =
  "flex size-11 shrink-0 items-center justify-center text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring";

const kilobytes = (bytes: number) => `${(bytes / 1024).toFixed(1)} KB`;

function InteractiveWebToMarkdown() {
  const [pageIndex, setPageIndex] = useState(0);
  const [stage, setStage] = useState<ConversionStage>("idle");
  const [highlightedElement, setHighlightedElement] = useState(-1);
  const [convertedTokens, setConvertedTokens] = useState<string[]>([]);
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const page = PAGE_TYPES[pageIndex];

  const clearTimers = useCallback(() => {
    timersRef.current.forEach(clearTimeout);
    timersRef.current = [];
  }, []);

  const handleReset = useCallback(() => {
    clearTimers();
    setStage("idle");
    setHighlightedElement(-1);
    setConvertedTokens([]);
  }, [clearTimers]);

  const handleSelectPage = useCallback(
    (idx: number) => {
      handleReset();
      setPageIndex(idx);
    },
    [handleReset],
  );

  const handleStepForward = useCallback(() => {
    const nextIdx = (pageIndex + 1) % PAGE_TYPES.length;
    handleSelectPage(nextIdx);
  }, [pageIndex, handleSelectPage]);

  const handleStepBack = useCallback(() => {
    const prevIdx = (pageIndex - 1 + PAGE_TYPES.length) % PAGE_TYPES.length;
    handleSelectPage(prevIdx);
  }, [pageIndex, handleSelectPage]);

  const handleConvert = useCallback(() => {
    if (stage !== "idle" && stage !== "done") return;
    clearTimers();
    setConvertedTokens([]);
    setHighlightedElement(-1);

    // Stage 1: Fetching
    setStage("fetching");

    // Stage 2: Scanning through elements
    const t1 = setTimeout(() => {
      setStage("scanning");
      // Highlight each element sequentially
      page.elements.forEach((_, i) => {
        const tH = setTimeout(() => {
          setHighlightedElement(i);
        }, i * 200);
        timersRef.current.push(tH);
      });
    }, 700);
    timersRef.current.push(t1);

    const scanDuration = page.elements.length * 200 + 200;

    // Stage 3: Stripping noise
    const t2 = setTimeout(() => {
      setStage("stripping");
      setHighlightedElement(-1);
    }, 700 + scanDuration);
    timersRef.current.push(t2);

    // Stage 4: Converting, one block at a time
    const t3 = setTimeout(
      () => {
        setStage("converting");
        const contentElements = page.elements.filter((el) => !el.isNoise);
        contentElements.forEach((el, i) => {
          const tF = setTimeout(() => {
            setConvertedTokens((prev) => [...prev, el.markdownOutput]);
          }, i * 350);
          timersRef.current.push(tF);
        });

        const convertDuration = contentElements.length * 350 + 300;
        const tDone = setTimeout(() => {
          setStage("done");
        }, convertDuration);
        timersRef.current.push(tDone);
      },
      700 + scanDuration + 600,
    );
    timersRef.current.push(t3);
  }, [stage, page, clearTimers]);

  // Cleanup on unmount
  useEffect(() => {
    return () => {
      timersRef.current.forEach(clearTimeout);
    };
  }, []);

  const noiseCount = page.elements.filter((el) => el.isNoise).length;
  const contentCount = page.elements.filter((el) => !el.isNoise).length;
  const reductionPct = Math.round((1 - page.mdBytes / page.htmlBytes) * 100);

  const isAnimating = stage !== "idle" && stage !== "done";
  const isSorted = stage === "stripping" || stage === "converting" || stage === "done";
  const stageIndex = STAGES.findIndex((s) => s.id === stage);

  const statusLine =
    stage === "fetching"
      ? "Fetching page..."
      : stage === "scanning"
        ? "Scanning elements..."
        : stage === "stripping"
          ? `Removing ${noiseCount} noise elements...`
          : stage === "converting" && convertedTokens.length < contentCount
            ? "Converting..."
            : null;

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">
          Web-to-Markdown Conversion Studio
        </h3>
        <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
          A simplified view of page content becoming clean Markdown (MDWB itself renders the page in
          headless Chrome and OCRs screenshot tiles)
        </p>
      </div>

      {/* Page types */}
      <div className="flex overflow-x-auto border-b border-border px-1 sm:px-2">
        {PAGE_TYPES.map((p, i) => (
          <button
            key={p.id}
            type="button"
            onClick={() => handleSelectPage(i)}
            aria-pressed={pageIndex === i}
            className={cn(
              "min-h-11 shrink-0 border-b-2 px-3 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              pageIndex === i
                ? "border-primary font-semibold text-foreground"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            {p.label}
          </button>
        ))}
      </div>

      {/* Address bar: the arrows step through the page types */}
      <div className="flex items-center border-b border-border pr-4 sm:pr-5">
        <button
          type="button"
          onClick={handleStepBack}
          aria-label="Previous page type"
          className={STEP_BUTTON}
        >
          <ChevronLeft className="size-4" aria-hidden="true" />
        </button>
        <button
          type="button"
          onClick={handleStepForward}
          aria-label="Next page type"
          className={STEP_BUTTON}
        >
          <ChevronRight className="size-4" aria-hidden="true" />
        </button>
        <span className="ml-1 min-w-0 flex-1 truncate font-mono text-xs text-foreground">
          {page.url}
        </span>
        <span className="ml-3 shrink-0 font-mono text-xs text-muted-foreground">
          {kilobytes(page.htmlBytes)}
        </span>
      </div>

      {/* Pipeline */}
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3 border-b border-border px-4 py-3 sm:px-5">
        <ol className="flex flex-wrap gap-x-4 gap-y-1 text-sm">
          {STAGES.map((s, i) => (
            <li
              key={s.id}
              aria-current={stage === s.id ? "step" : undefined}
              className={cn(
                stage === s.id
                  ? "font-semibold text-primary"
                  : stageIndex > i
                    ? "text-foreground"
                    : "text-muted-foreground",
              )}
            >
              {s.label}
            </li>
          ))}
        </ol>
        <div className="flex gap-2 max-sm:w-full">
          {stage === "done" && (
            <Button variant="outline" disableMotion className="max-sm:flex-1" onClick={handleReset}>
              <RotateCcw aria-hidden="true" />
              Reset
            </Button>
          )}
          <Button
            disableMotion
            className="max-sm:flex-1"
            onClick={handleConvert}
            disabled={isAnimating}
          >
            {isAnimating ? (
              "Processing..."
            ) : (
              <>
                <Play aria-hidden="true" />
                Convert
              </>
            )}
          </Button>
        </div>
      </div>

      <div className="grid lg:grid-cols-2">
        {/* HTML source */}
        <div className="min-w-0">
          <p className="flex items-baseline justify-between gap-3 px-4 pb-2 pt-3 text-sm sm:px-5">
            <span className="font-semibold text-foreground">HTML Source</span>
            <span className="text-xs text-muted-foreground">{page.elements.length} elements</span>
          </p>
          <div
            className="max-h-[300px] overflow-y-auto pb-3 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
            tabIndex={0}
            role="region"
            aria-label="HTML elements (scrollable)"
          >
            {page.elements.map((el, i) => {
              const isHighlighted = highlightedElement === i;
              const isStripped = isSorted && el.isNoise;

              return (
                <div
                  key={`${page.id}-${i}`}
                  className={cn(
                    "flex items-center gap-2 px-4 py-1.5 font-mono text-xs leading-5 sm:px-5",
                    isHighlighted && "bg-muted",
                    isStripped && "line-through",
                  )}
                >
                  <span
                    className={cn(
                      "shrink-0",
                      isStripped ? "text-muted-foreground" : "text-foreground",
                    )}
                  >
                    {el.tag}
                  </span>
                  <span className="min-w-0 flex-1 truncate text-muted-foreground">
                    {el.content}
                  </span>
                  {isHighlighted && (
                    <span
                      className={cn(
                        "shrink-0 font-bold",
                        el.isNoise ? "text-destructive" : "text-green",
                      )}
                    >
                      {el.isNoise ? "NOISE" : "KEEP"}
                    </span>
                  )}
                  {isSorted &&
                    (el.isNoise ? (
                      <Trash2 className="size-3.5 shrink-0 text-destructive" aria-hidden="true" />
                    ) : (
                      <Check className="size-3.5 shrink-0 text-green" aria-hidden="true" />
                    ))}
                </div>
              );
            })}
          </div>
        </div>

        {/* Markdown output */}
        <div className="min-w-0 border-border max-lg:border-t lg:border-l">
          <p className="flex items-baseline justify-between gap-3 px-4 pb-2 pt-3 text-sm sm:px-5">
            <span className="font-semibold text-foreground">Markdown Output</span>
            {convertedTokens.length > 0 && (
              <span className="text-xs text-green">
                {convertedTokens.length} / {contentCount} blocks
              </span>
            )}
          </p>
          <div
            className="max-h-[300px] space-y-2 overflow-y-auto px-4 pb-4 text-xs focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-5"
            tabIndex={0}
            role="region"
            aria-label="Markdown output (scrollable)"
          >
            {stage === "idle" && (
              <p className="text-sm text-muted-foreground">Click Convert to start the pipeline</p>
            )}
            {convertedTokens.map((token, i) => (
              <motion.pre
                key={`token-${i}`}
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                className="whitespace-pre-wrap font-mono leading-relaxed text-foreground [overflow-wrap:anywhere]"
              >
                {token}
              </motion.pre>
            ))}
            {statusLine && <p className="text-sm text-muted-foreground">{statusLine}</p>}
          </div>
        </div>
      </div>

      {/* What the conversion saved */}
      {(stage === "done" || stage === "converting") && (
        <div className="border-t border-border px-4 py-4 sm:px-5">
          <p className="flex flex-wrap items-baseline justify-between gap-x-3 text-sm">
            <span className="font-semibold text-foreground">Size Comparison</span>
            <span className="text-green">{reductionPct}% reduction</span>
          </p>
          <dl className="mt-3 space-y-2 font-mono text-xs">
            <SizeBar label="HTML" bytes={page.htmlBytes} percent={100} tone="bg-destructive" />
            <SizeBar
              label="MD"
              bytes={page.mdBytes}
              percent={(page.mdBytes / page.htmlBytes) * 100}
              tone="bg-green"
            />
          </dl>
          <dl className="mt-4 grid grid-cols-2 gap-x-6 gap-y-3 text-sm sm:grid-cols-4">
            {(
              [
                ["Noise removed", noiseCount],
                ["Content kept", contentCount],
                ["Token savings", `~${reductionPct}%`],
                ["Quality", `${page.qualityScore} / 100`],
              ] as const
            ).map(([label, value]) => (
              <div key={label}>
                <dt className="text-muted-foreground">{label}</dt>
                <dd className="font-mono font-bold text-foreground">{value}</dd>
              </div>
            ))}
          </dl>
        </div>
      )}

      {stage === "done" && (
        <div className="border-t border-border px-4 py-4 sm:px-5">
          <p className="text-sm font-semibold text-foreground">MDWB Commands</p>
          <dl className="mt-2 space-y-2 text-xs sm:space-y-1.5">
            {COMMANDS.map((c) => (
              <div key={c.cmd} className="grid gap-x-6 sm:grid-cols-[18rem_minmax(0,1fr)]">
                <dt className="font-mono text-foreground">{c.cmd}</dt>
                <dd className="text-muted-foreground">{c.desc}</dd>
              </div>
            ))}
          </dl>
        </div>
      )}
    </div>
  );
}

function SizeBar({
  label,
  bytes,
  percent,
  tone,
}: {
  label: string;
  bytes: number;
  percent: number;
  tone: string;
}) {
  return (
    <div className="grid grid-cols-[2.5rem_minmax(0,1fr)_4rem] items-center gap-3">
      <dt className="text-muted-foreground">{label}</dt>
      <dd className="contents">
        <span className="h-2">
          <motion.span
            initial={{ width: 0 }}
            animate={{ width: `${percent}%` }}
            transition={SPRING}
            className={cn("block h-full", tone)}
          />
        </span>
        <span className="text-right text-foreground">{kilobytes(bytes)}</span>
      </dd>
    </div>
  );
}
