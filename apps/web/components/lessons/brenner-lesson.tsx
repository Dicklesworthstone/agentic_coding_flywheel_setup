"use client";

import {
  BookOpen,
  Check,
  FlaskConical,
  Lightbulb,
  Pause,
  Play,
  Search,
  Settings,
  Terminal,
  ThumbsDown,
  ThumbsUp,
  Users,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { useInView } from "@/components/motion";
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

export function BrennerLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Coordinate multi-agent AI research sessions with structured scientific methodology.
      </GoalBanner>

      {/* Section 1: What Is Brenner Bot */}
      <Section title="What Is Brenner Bot?" icon={<FlaskConical className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>Brenner Bot</Highlight> is a research orchestration platform inspired by Nobel
          laureate Sydney Brenner&apos;s scientific methodology. It coordinates multi-agent AI
          research sessions with systematic problem formulation and rigorous constraint-based
          reasoning.
        </Paragraph>
        <Paragraph>
          The system combines a curated corpus of 236 transcript sections with multi-model AI
          syntheses from Claude, GPT, and Gemini to enable collaborative scientific research
          conversations.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<BookOpen className="h-5 w-5" />}
              title="Primary Corpus"
              description="236 sections with &sect;n citations"
              gradient="from-rose-500/20 to-pink-500/20"
            />
            <FeatureCard
              icon={<Users className="h-5 w-5" />}
              title="Multi-Model"
              description="Claude, GPT, Gemini syntheses"
              gradient="from-violet-500/20 to-purple-500/20"
            />
            <FeatureCard
              icon={<Lightbulb className="h-5 w-5" />}
              title="Hypothesis Slates"
              description="Always includes third alternative"
              gradient="from-amber-500/20 to-orange-500/20"
            />
            <FeatureCard
              icon={<Search className="h-5 w-5" />}
              title="Quote Bank"
              description="Searchable verbatim primitives"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Section 2: Scientific Methodology */}
      <Section title="Scientific Methodology" icon={<Lightbulb className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          Brenner Bot emphasizes rigorous scientific reasoning with these principles.
        </Paragraph>

        <InteractiveResearchPipeline />

        <RuledTerms
          items={[
            ["Problem Formulation", "Clear statement of what you're trying to understand"],
            ["Discriminative Design", "Experiments that distinguish hypotheses"],
            ["Third Alternative", 'Always consider "both hypotheses are wrong"'],
            ["Constraint Reasoning", "What data rules out, not just suggests"],
          ]}
        />
      </Section>

      <Divider />

      {/* Section 3: Quick Start */}
      <Section title="Quick Start" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <Paragraph>Get started with these essential commands.</Paragraph>

        <CommandList
          commands={[
            { command: "brenner --version", description: "Check installation" },
            { command: "brenner doctor", description: "Run diagnostics" },
            { command: 'brenner corpus search "query"', description: "Search transcripts" },
            {
              command:
                'brenner session start --thread-id <id> --to <A,B> --excerpt-file <path> --question "<topic>"',
              description: "Start research session",
            },
          ]}
        />

        <TipBox variant="tip">
          Research sessions coordinate via Agent Mail. Make sure Agent Mail is running first.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Corpus Search */}
      <Section title="Corpus Search" icon={<Search className="h-5 w-5" />} delay={0.25}>
        <Paragraph>Search the primary source corpus for relevant passages.</Paragraph>

        <CodeBlock
          code={`# Search the transcript corpus
brenner corpus search "experimental design"

# Cap the hits, or get JSON for tooling
brenner corpus search "experimental design" --limit 10 --json

# Build excerpts from specific sections
brenner excerpt build --sections 42,43,44

# Export in transcript order, or as JSON for tooling
brenner excerpt build --sections 42-50 --ordering chronological
brenner excerpt build --sections 42-50 --json`}
          filename="Corpus Commands"
        />

        <TipBox variant="info">
          Citations use stable &sect;n format (e.g., &sect;42) for reliable referencing.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 5: Research Sessions */}
      <Section title="Research Sessions" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <Paragraph>Launch multi-agent research workflows.</Paragraph>

        <CommandList
          commands={[
            {
              command:
                'brenner session start --thread-id <id> --to <A,B> --excerpt-file <path> --question "<q>"',
              description: "Start new session",
            },
            {
              command: "brenner session status --thread-id <id> --watch",
              description: "Follow an existing session",
            },
            {
              command: "brenner session compile --thread-id <id>",
              description: "Compile the session artifact",
            },
          ]}
        />

        <Paragraph>Sessions produce structured artifacts:</Paragraph>

        <RuledTerms
          items={[
            ["Hypothesis Slates", "Multiple competing explanations"],
            ["Discriminative Tests", "Experiments that distinguish hypotheses"],
            ["Assumption Ledgers", "Explicit premises with verification"],
            ["Adversarial Critiques", "Challenges to the framing itself"],
          ]}
        />
      </Section>

      <Divider />

      {/* Section 6: Tool Integration */}
      <Section title="Tool Integration" icon={<Zap className="h-5 w-5" />} delay={0.35}>
        <Paragraph>Brenner Bot integrates with other flywheel tools.</Paragraph>

        <RuledTerms
          items={[
            [
              "Brenner + Agent Mail",
              "Research sessions use Agent Mail for durable threads between agents. Each agent has an inbox/outbox with acknowledgment tracking.",
            ],
            [
              "Brenner + NTM",
              "NTM spawns parallel agent sessions for research. Use NTM to manage the tmux layout while Brenner coordinates the research flow.",
            ],
            [
              "Brenner + CASS",
              "Research session history is indexed by CASS. Search past sessions to build on previous research findings.",
            ],
          ]}
        />
      </Section>

      <Divider />

      {/* Section 7: Web Interface */}
      <Section title="Web Interface" icon={<Settings className="h-5 w-5" />} delay={0.4}>
        <Paragraph>The web app at brennerbot.org provides additional features.</Paragraph>

        <RuledTerms
          items={[
            ["Corpus Browsing", "Full-text search with section navigation"],
            ["Excerpt Composition", "Build cited passages from selections"],
            ["Session Visualization", "View research session structure"],
          ]}
        />

        <TipBox variant="info">
          The CLI and web app complement each other: use CLI for automation and web for browsing.
        </TipBox>
      </Section>
    </div>
  );
}

function RuledTerms({ items }: { items: [term: string, detail: string][] }) {
  return (
    <dl className="divide-y divide-border border-y border-border">
      {items.map(([term, detail]) => (
        <div key={term} className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[13rem_minmax(0,1fr)]">
          <dt className="font-semibold text-foreground">{term}</dt>
          <dd className="text-muted-foreground">{detail}</dd>
        </div>
      ))}
    </dl>
  );
}

// =============================================================================
// INTERACTIVE RESEARCH SESSION COCKPIT
// =============================================================================

interface ResearchPhase {
  id: number;
  key: string;
  label: string;
  description: string;
  terminalLines: string[];
}

const RESEARCH_PHASES: ResearchPhase[] = [
  {
    id: 0,
    key: "hypothesis",
    label: "Hypothesis Formulation",
    description: "Define competing hypotheses with explicit assumptions",
    terminalLines: [
      '$ brenner session start --thread-id BR-0847 --to Claude,Codex,Gemini --excerpt-file excerpt.md --question "gene regulation"',
      "Session #BR-0847 initialized",
      "Loading corpus sections 42-58...",
      "Generating hypothesis slate...",
      "H1: Transcriptional control dominates",
      "H2: Post-translational modification key",
      "H3: Neither -- combinatorial regulation",
    ],
  },
  {
    id: 1,
    key: "corpus",
    label: "Corpus Search",
    description: "Query the 236-section transcript corpus for evidence",
    terminalLines: [
      '$ brenner corpus search "transcriptional control"',
      "Searching 236 sections...",
      "Found 14 matches across 8 sections",
      '\u00a742: "...the key insight was control..."',
      '\u00a745: "...not just transcription but..."',
      '\u00a751: "...you have to think about..."',
      "Indexing quote bank...",
    ],
  },
  {
    id: 2,
    key: "evidence",
    label: "Evidence Extraction",
    description: "Extract and tag evidence for each hypothesis",
    terminalLines: [
      "$ brenner excerpt build --sections 42,45,51",
      "Extracting verbatim primitives...",
      "Tagged 6 excerpts supporting H1",
      "Tagged 4 excerpts supporting H2",
      "Tagged 3 excerpts contradicting H1",
      "Building citation graph...",
      "Evidence matrix updated",
    ],
  },
  {
    id: 3,
    key: "crossref",
    label: "Cross-Referencing",
    description: "Cross-reference the evidence ledger against every hypothesis",
    terminalLines: [
      "$ brenner evidence list --thread-id BR-0847",
      "EV-001  \u00a742 transcript   supports H1",
      "EV-002  \u00a745 transcript   supports H2, refutes H1",
      "EV-003  \u00a751 experiment   informs T1",
      "3 evidence items, 2 hypotheses covered",
      "$ brenner session status --thread-id BR-0847",
      "Conflict detected: H1 vs H3 on \u00a745",
    ],
  },
  {
    id: 4,
    key: "synthesis",
    label: "Synthesis",
    description: "Merge findings and score hypotheses against evidence",
    terminalLines: [
      "$ brenner session compile --thread-id BR-0847",
      "Scoring hypotheses against tests...",
      "H1: 0.62 confidence (weakened)",
      "H2: 0.78 confidence (strengthened)",
      "H3: 0.85 confidence (strongest)",
      "Updating assumption ledger...",
      "Synthesis report generated",
    ],
  },
  {
    id: 5,
    key: "publication",
    label: "Publication",
    description: "Export structured findings with full citations",
    terminalLines: [
      "$ brenner session publish --thread-id BR-0847 --to Claude,Codex,Gemini",
      "Compiling research report...",
      "Embedding 23 citations (\u00a7 format)",
      "Attaching assumption ledger (14 items)",
      "Exporting to markdown...",
      "Published: BR-0847-synthesis.md",
      "Session archived to CASS index",
    ],
  },
];

interface HypothesisData {
  id: string;
  label: string;
  shortLabel: string;
  bar: string;
  initialConfidence: number;
}

const HYPOTHESES: HypothesisData[] = [
  {
    id: "h1",
    label: "Transcriptional control dominates regulation",
    shortLabel: "H1: Transcriptional",
    bar: "bg-muted-foreground/60",
    initialConfidence: 50,
  },
  {
    id: "h2",
    label: "Post-translational modification is the key driver",
    shortLabel: "H2: Post-translational",
    bar: "bg-foreground",
    initialConfidence: 50,
  },
  {
    id: "h3",
    label: "Combinatorial regulation (third alternative)",
    shortLabel: "H3: Combinatorial",
    bar: "bg-primary",
    initialConfidence: 50,
  },
];

// Confidence values at each research phase
const CONFIDENCE_BY_PHASE: Record<string, number[]> = {
  h1: [50, 55, 60, 52, 42, 35],
  h2: [50, 48, 55, 65, 72, 78],
  h3: [50, 52, 58, 70, 82, 88],
};

interface EvidenceItem {
  id: string;
  text: string;
  section: string;
  supports: string;
  stance: "supports" | "contradicts";
  appearsAtPhase: number;
}

const EVIDENCE_ITEMS: EvidenceItem[] = [
  {
    id: "e1",
    text: "Control at transcription level observed",
    section: "\u00a742",
    supports: "h1",
    stance: "supports",
    appearsAtPhase: 1,
  },
  {
    id: "e2",
    text: "Post-translational effects are secondary",
    section: "\u00a745",
    supports: "h1",
    stance: "supports",
    appearsAtPhase: 1,
  },
  {
    id: "e3",
    text: "Protein modification drives phenotype shift",
    section: "\u00a748",
    supports: "h2",
    stance: "supports",
    appearsAtPhase: 2,
  },
  {
    id: "e4",
    text: "Transcription alone insufficient",
    section: "\u00a751",
    supports: "h1",
    stance: "contradicts",
    appearsAtPhase: 2,
  },
  {
    id: "e5",
    text: "Multiple layers interact synergistically",
    section: "\u00a754",
    supports: "h3",
    stance: "supports",
    appearsAtPhase: 3,
  },
  {
    id: "e6",
    text: "Combinatorial model explains outliers",
    section: "\u00a758",
    supports: "h3",
    stance: "supports",
    appearsAtPhase: 3,
  },
  {
    id: "e7",
    text: "Single-mechanism models consistently fail",
    section: "\u00a761",
    supports: "h3",
    stance: "supports",
    appearsAtPhase: 4,
  },
  {
    id: "e8",
    text: "Cross-model consensus on multi-layer regulation",
    section: "\u00a764",
    supports: "h3",
    stance: "supports",
    appearsAtPhase: 4,
  },
];

interface CorpusSource {
  label: string;
  sections: string;
  hitCount: number;
}

const CORPUS_SOURCES: CorpusSource[] = [
  { label: "Transcription Studies", sections: "\u00a742-48", hitCount: 14 },
  { label: "Protein Modification", sections: "\u00a749-55", hitCount: 9 },
  { label: "Regulatory Networks", sections: "\u00a756-62", hitCount: 11 },
  { label: "Model Comparisons", sections: "\u00a763-70", hitCount: 7 },
  { label: "Historical Context", sections: "\u00a771-80", hitCount: 5 },
];

interface KnowledgeNode {
  id: string;
  label: string;
  /** Centre, in percent of the drawing's width. */
  x: number;
  /** Centre, in pixels from the top. */
  y: number;
  appearsAtPhase: number;
}

interface KnowledgeEdge {
  from: string;
  to: string;
  appearsAtPhase: number;
}

const KNOWLEDGE_NODES: KnowledgeNode[] = [
  { id: "k1", label: "Transcription", x: 16, y: 20, appearsAtPhase: 0 },
  { id: "k2", label: "Translation", x: 50, y: 20, appearsAtPhase: 1 },
  { id: "k3", label: "Modification", x: 84, y: 20, appearsAtPhase: 1 },
  { id: "k4", label: "Regulation", x: 44, y: 150, appearsAtPhase: 2 },
  { id: "k5", label: "Phenotype", x: 82, y: 150, appearsAtPhase: 3 },
  { id: "k6", label: "Feedback", x: 12, y: 150, appearsAtPhase: 3 },
  { id: "k7", label: "Combinatorial", x: 47, y: 85, appearsAtPhase: 4 },
];

const KNOWLEDGE_EDGES: KnowledgeEdge[] = [
  { from: "k1", to: "k2", appearsAtPhase: 1 },
  { from: "k2", to: "k3", appearsAtPhase: 1 },
  { from: "k1", to: "k4", appearsAtPhase: 2 },
  { from: "k3", to: "k4", appearsAtPhase: 2 },
  { from: "k4", to: "k5", appearsAtPhase: 3 },
  { from: "k6", to: "k1", appearsAtPhase: 3 },
  { from: "k4", to: "k7", appearsAtPhase: 4 },
  { from: "k7", to: "k5", appearsAtPhase: 4 },
  { from: "k3", to: "k7", appearsAtPhase: 4 },
  { from: "k6", to: "k4", appearsAtPhase: 4 },
];

// =============================================================================
// MAIN COCKPIT COMPONENT
// =============================================================================

function InteractiveResearchPipeline() {
  const [activePhase, setActivePhase] = useState(0);
  const [autoPlay, setAutoPlay] = useState(false);
  const [terminalLineCount, setTerminalLineCount] = useState(0);
  const [showEvidenceBoard, setShowEvidenceBoard] = useState(false);
  const terminalTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });

  const terminalTimersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  // Animate terminal lines when phase changes
  const animateTerminal = useCallback((phase: number) => {
    // Clear previous terminal animation timers
    for (const t of terminalTimersRef.current) clearTimeout(t);
    terminalTimersRef.current = [];
    if (terminalTimerRef.current) clearTimeout(terminalTimerRef.current);

    setTerminalLineCount(0);
    const lines = RESEARCH_PHASES[phase].terminalLines;
    let count = 0;
    function showNextLine() {
      count += 1;
      if (count <= lines.length) {
        setTerminalLineCount(count);
        const t = setTimeout(showNextLine, 180);
        terminalTimersRef.current.push(t);
        terminalTimerRef.current = t;
      }
    }
    const initial = setTimeout(showNextLine, 300);
    terminalTimersRef.current.push(initial);
    terminalTimerRef.current = initial;
  }, []);

  const goToPhase = useCallback(
    (phase: number) => {
      setActivePhase(phase);
      animateTerminal(phase);
    },
    [animateTerminal],
  );

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- start the mount-time terminal animation
    animateTerminal(0);
    return () => {
      if (terminalTimerRef.current) clearTimeout(terminalTimerRef.current);
      for (const t of terminalTimersRef.current) clearTimeout(t);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Auto-play through the phases, and stop at the last one
  const isLastPhase = activePhase === RESEARCH_PHASES.length - 1;
  const isAutoPlaying = autoPlay && !isLastPhase;
  useEffect(() => {
    if (!isAutoPlaying || !inView) return;
    const timer = setTimeout(() => goToPhase(activePhase + 1), 3500);
    return () => clearTimeout(timer);
  }, [isAutoPlaying, inView, activePhase, goToPhase]);

  const currentPhase = RESEARCH_PHASES[activePhase];
  const visibleEvidence = EVIDENCE_ITEMS.filter((e) => e.appearsAtPhase <= activePhase);
  const visibleKnowledgeNodes = KNOWLEDGE_NODES.filter((n) => n.appearsAtPhase <= activePhase);
  const visibleKnowledgeEdges = KNOWLEDGE_EDGES.filter((e) => e.appearsAtPhase <= activePhase);

  return (
    <div ref={rootRef} className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="p-4 sm:p-5">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <h3 className="font-semibold text-foreground">Research Session Cockpit</h3>
            <p className="font-mono text-xs leading-5 text-muted-foreground">BR-0847</p>
          </div>
          <div className="flex gap-2">
            <button
              type="button"
              aria-pressed={showEvidenceBoard}
              onClick={() => setShowEvidenceBoard(!showEvidenceBoard)}
              className={cn(
                "min-h-11 rounded-md border px-3 text-sm font-medium transition-colors",
                showEvidenceBoard
                  ? "border-primary text-primary"
                  : "border-border text-muted-foreground hover:text-foreground",
              )}
            >
              Evidence Board
            </button>
            <button
              type="button"
              onClick={() => {
                if (isLastPhase) goToPhase(0);
                setAutoPlay(!isAutoPlaying);
              }}
              className="flex min-h-11 w-28 items-center justify-center gap-2 rounded-md border border-border text-sm font-semibold text-foreground transition-colors hover:bg-muted"
            >
              {isAutoPlaying ? <Pause className="h-4 w-4" /> : <Play className="h-4 w-4" />}
              {isAutoPlaying ? "Pause" : "Auto-play"}
            </button>
          </div>
        </div>

        <div className="mt-4 grid grid-cols-2 gap-2 sm:grid-cols-3">
          {RESEARCH_PHASES.map((phase, i) => (
            <button
              key={phase.key}
              type="button"
              aria-pressed={i === activePhase}
              onClick={() => {
                // A phase picked by hand stays put to be read.
                goToPhase(i);
                setAutoPlay(false);
              }}
              className={cn(
                "flex min-h-11 items-center justify-between gap-2 rounded-md border px-3 py-2 text-left text-sm font-medium transition-colors",
                i === activePhase
                  ? "border-primary text-primary"
                  : i < activePhase
                    ? "border-border text-foreground"
                    : "border-border text-muted-foreground hover:text-foreground",
              )}
            >
              {phase.label}
              {i < activePhase && <Check className="h-4 w-4 shrink-0 text-green" />}
            </button>
          ))}
        </div>

        <p className="mt-4 flex justify-between gap-3 text-sm text-muted-foreground">
          <span>
            Phase {activePhase + 1} of {RESEARCH_PHASES.length}: {currentPhase.label}
          </span>
          <span className="font-mono text-foreground">
            {Math.round(((activePhase + 1) / RESEARCH_PHASES.length) * 100)}%
          </span>
        </p>
        <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-muted">
          <div
            className="h-full bg-primary transition-[width] duration-300"
            style={{ width: `${((activePhase + 1) / RESEARCH_PHASES.length) * 100}%` }}
          />
        </div>
      </div>

      <MiniTerminal phase={currentPhase} lineCount={terminalLineCount} />

      <div className="grid max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
        <ConfidencePanel hypotheses={HYPOTHESES} activePhase={activePhase} />
        <CorpusSearchViz activePhase={activePhase} sources={CORPUS_SOURCES} />
      </div>

      <KnowledgeGraph
        nodes={visibleKnowledgeNodes}
        edges={visibleKnowledgeEdges}
        allNodes={KNOWLEDGE_NODES}
        activePhase={activePhase}
      />

      {showEvidenceBoard && (
        <EvidenceBoard
          evidence={visibleEvidence}
          hypotheses={HYPOTHESES}
          activePhase={activePhase}
        />
      )}
    </div>
  );
}

function PanelTitle({ title, detail }: { title: string; detail: string }) {
  return (
    <p className="mb-3 flex justify-between gap-3 text-sm font-semibold text-foreground">
      {title}
      <span className="font-normal text-muted-foreground">{detail}</span>
    </p>
  );
}

// =============================================================================
// MINI TERMINAL
// =============================================================================

function MiniTerminal({ phase, lineCount }: { phase: ResearchPhase; lineCount: number }) {
  const terminalRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (terminalRef.current) {
      const el = terminalRef.current;
      setTimeout(() => {
        el.scrollTop = el.scrollHeight;
      }, 0);
    }
  }, [lineCount]);

  const visibleLines = phase.terminalLines.slice(0, lineCount);
  const isTyping = lineCount < phase.terminalLines.length;

  return (
    <div
      ref={terminalRef}
      className="h-52 overflow-y-auto border-y border-border bg-background px-4 py-3 font-mono text-xs leading-5 text-muted-foreground focus-visible:-outline-offset-2 sm:h-48 sm:px-5"
      tabIndex={0}
      role="region"
      aria-label="Terminal output (scrollable)"
    >
      {visibleLines.map((line, i) => (
        <p
          key={i}
          className={cn(
            "whitespace-pre-wrap break-words",
            line.startsWith("$") && "text-foreground",
          )}
        >
          {line}
        </p>
      ))}
      {isTyping && <span className="text-primary">_</span>}
    </div>
  );
}

// =============================================================================
// CORPUS SEARCH VISUALIZATION
// =============================================================================

function CorpusSearchViz({
  activePhase,
  sources,
}: {
  activePhase: number;
  sources: CorpusSource[];
}) {
  const visibleCount = Math.min(sources.length, activePhase + 2);
  const visibleSources = sources.slice(0, visibleCount);

  return (
    <div className="min-w-0 p-4 sm:p-5">
      <PanelTitle title="Corpus Query Fan-out" detail={`${visibleCount} sources`} />
      <p className="font-mono text-xs text-primary">query</p>
      <ul className="ml-1.5 border-l border-border pl-4 text-sm">
        {visibleSources.map((source) => (
          <li
            key={source.label}
            className="flex flex-wrap justify-between gap-x-3 border-b border-border py-2.5"
          >
            <span className="text-foreground">{source.label}</span>
            <span className="font-mono text-xs leading-5 text-muted-foreground">
              {source.sections}
              <span className="ml-3 inline-block w-14 text-right text-foreground">
                {source.hitCount} hits
              </span>
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}

// =============================================================================
// CONFIDENCE PANEL
// =============================================================================

function ConfidencePanel({
  hypotheses,
  activePhase,
}: {
  hypotheses: HypothesisData[];
  activePhase: number;
}) {
  return (
    <div className="min-w-0 p-4 sm:p-5">
      <PanelTitle title="Hypothesis Confidence" detail={`Phase ${activePhase + 1}`} />
      <div className="space-y-4">
        {hypotheses.map((hyp) => {
          const confidence = CONFIDENCE_BY_PHASE[hyp.id][activePhase];
          const prevConfidence =
            activePhase > 0 ? CONFIDENCE_BY_PHASE[hyp.id][activePhase - 1] : hyp.initialConfidence;
          const delta = confidence - prevConfidence;
          // A tie has no leader
          const isLeading = hypotheses.every(
            (h) => h.id === hyp.id || confidence > CONFIDENCE_BY_PHASE[h.id][activePhase],
          );

          return (
            <div key={hyp.id}>
              <p className="flex flex-wrap justify-between gap-x-3 text-sm">
                <span className="text-foreground">
                  {hyp.shortLabel}
                  {isLeading && <span className="ml-2 text-xs text-green">leading</span>}
                </span>
                <span className="font-mono text-xs leading-5">
                  {delta !== 0 && (
                    <span className={delta > 0 ? "text-green" : "text-destructive"}>
                      {delta > 0 ? "+" : ""}
                      {delta}%
                    </span>
                  )}
                  <span className="ml-3 text-foreground">{confidence}%</span>
                </span>
              </p>
              <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-muted">
                <div
                  className={cn("h-full transition-[width] duration-300", hyp.bar)}
                  style={{ width: `${confidence}%` }}
                />
              </div>
            </div>
          );
        })}

        <div>
          <p className="mb-2 text-sm text-muted-foreground">Confidence trajectory</p>
          <div className="flex h-20 items-end gap-2 border-b border-border">
            {RESEARCH_PHASES.map((_, phaseIdx) => (
              <div
                key={phaseIdx}
                className={cn(
                  "flex h-full flex-1 items-end gap-0.5",
                  phaseIdx > activePhase && "opacity-25",
                )}
              >
                {hypotheses.map((hyp) => (
                  <div
                    key={hyp.id}
                    className={cn("flex-1", hyp.bar)}
                    style={{ height: `${CONFIDENCE_BY_PHASE[hyp.id][phaseIdx]}%` }}
                  />
                ))}
              </div>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
}

// =============================================================================
// KNOWLEDGE GRAPH
// =============================================================================

function KnowledgeGraph({
  nodes,
  edges,
  allNodes,
  activePhase,
}: {
  nodes: KnowledgeNode[];
  edges: KnowledgeEdge[];
  allNodes: KnowledgeNode[];
  activePhase: number;
}) {
  const nodeMap = new Map(allNodes.map((n) => [n.id, n]));

  return (
    <div className="border-t border-border p-4 sm:p-5">
      <PanelTitle title="Knowledge Graph" detail={`${nodes.length} ${nodes.length === 1 ? "concept" : "concepts"}, t=${activePhase}`} />
      {/* x is a share of the width and y is in pixels, so the labels keep their size
          while the drawing narrows. */}
      <div className="relative h-[170px]">
        <svg className="absolute inset-0 h-full w-full" aria-hidden="true">
          {edges.map((edge) => {
            const fromNode = nodeMap.get(edge.from);
            const toNode = nodeMap.get(edge.to);
            if (!fromNode || !toNode) return null;
            return (
              <line
                key={`${edge.from}-${edge.to}`}
                x1={`${fromNode.x}%`}
                y1={fromNode.y}
                x2={`${toNode.x}%`}
                y2={toNode.y}
                stroke="var(--muted-foreground)"
                strokeOpacity={0.5}
              />
            );
          })}
        </svg>

        {nodes.map((node) => (
          <span
            key={node.id}
            className={cn(
              "absolute -translate-x-1/2 -translate-y-1/2 whitespace-nowrap rounded-md border bg-card px-1 py-1 text-xs font-medium sm:px-2.5 sm:text-sm",
              node.appearsAtPhase === activePhase
                ? "border-primary text-primary"
                : "border-border text-foreground",
            )}
            style={{ left: `${node.x}%`, top: node.y }}
          >
            {node.label}
          </span>
        ))}
      </div>
    </div>
  );
}

// =============================================================================
// EVIDENCE BOARD
// =============================================================================

function EvidenceBoard({
  evidence,
  hypotheses,
  activePhase,
}: {
  evidence: EvidenceItem[];
  hypotheses: HypothesisData[];
  activePhase: number;
}) {
  return (
    <div className="border-t border-border p-4 sm:p-5">
      <PanelTitle title="Evidence Board" detail={`${evidence.length} items`} />
      {evidence.length === 0 && (
        <p className="mb-3 text-sm text-muted-foreground">
          No evidence collected yet. Advance through phases.
        </p>
      )}
      <ul className="divide-y divide-border border-y border-border text-sm">
        {hypotheses.map((hyp) => (
          <li
            key={hyp.id}
            className="grid gap-x-6 gap-y-3 py-4 sm:grid-cols-[13rem_minmax(0,1fr)]"
          >
            <p className="flex justify-between gap-3 font-medium text-foreground">
              {hyp.shortLabel}
              <span className="font-mono text-xs leading-5 text-muted-foreground">
                {CONFIDENCE_BY_PHASE[hyp.id][activePhase]}%
              </span>
            </p>
            <ul className="space-y-2.5">
              {evidence
                .filter((ev) => ev.supports === hyp.id)
                .map((ev) => (
                  <li key={ev.id} className="flex gap-2.5">
                    {ev.stance === "supports" ? (
                      <ThumbsUp className="mt-0.5 h-4 w-4 shrink-0 text-green" />
                    ) : (
                      <ThumbsDown className="mt-0.5 h-4 w-4 shrink-0 text-destructive" />
                    )}
                    <span className="sr-only">{ev.stance}:</span>
                    <span className="min-w-0 flex-1 text-muted-foreground">{ev.text}</span>
                    <span className="shrink-0 font-mono text-xs leading-5 text-muted-foreground">
                      {ev.section} P{ev.appearsAtPhase + 1}
                    </span>
                  </li>
                ))}
            </ul>
          </li>
        ))}
      </ul>
    </div>
  );
}
