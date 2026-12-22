"use client";

import {
  AlignLeft,
  CheckCircle2,
  Circle,
  Copy,
  Eye,
  Play,
  RotateCcw,
  Settings,
  Shield,
  Terminal,
  Wand2,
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
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

const InteractiveDiagramFixer = InteractiveDiagramFixerImpl;

export function AadcLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Fix the ragged right borders that AI agents (and your own edits) leave in ASCII
        diagrams.
      </GoalBanner>

      {/* Section 1: What Is AADC */}
      <Section title="What Is AADC?" icon={<AlignLeft className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>AADC (ASCII Art Diagram Corrector)</Highlight> automatically fixes misaligned
          right borders in ASCII diagrams by adding padding, never deleting content. It handles
          ASCII boxes (<code>+ - |</code>) and Unicode box-drawing characters alike.
        </Paragraph>
        <Paragraph>
          When agents write boxed diagrams, or you edit the text inside a box, the closing borders
          drift out of line. AADC finds diagram blocks on its own (no markers needed) and pads
          each line so its right border lands in the same column. A line that opens with a border
          but lost its closing one gets the border back.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Wand2 className="h-5 w-5" />}
              title="Auto-Repair"
              description="Pads right borders into line"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<AlignLeft className="h-5 w-5" />}
              title="Box Detection"
              description="Finds ASCII and Unicode boxes"
              gradient="from-violet-500/20 to-purple-500/20"
            />
            <FeatureCard
              icon={<Eye className="h-5 w-5" />}
              title="Preview"
              description="See before/after diff"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Copy className="h-5 w-5" />}
              title="Stdin/Stdout"
              description="Pipe from and to the clipboard"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Section 2: Quick Start */}
      <Section title="Quick Start" icon={<Play className="h-5 w-5" />} delay={0.15}>
        <Paragraph>Fix a diagram from a file or stdin.</Paragraph>

        <CodeBlock
          code={`# Fix a diagram file (result goes to stdout)
aadc diagram.txt

# Pipe from clipboard
pbpaste | aadc

# Fix and copy result
aadc diagram.txt | pbcopy

# Show what changed
aadc --diff diagram.txt`}
          filename="Basic Usage"
        />

        <TipBox variant="tip">
          Use <code>--diff</code> to see exactly what AADC changed before accepting the output.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "aadc <file>", description: "Fix right-border alignment (to stdout)" },
            { command: "aadc -i <file>", description: "Fix in place (add --backup for a .bak)" },
            { command: "aadc --diff <file>", description: "Show changes as a diff" },
            {
              command: "aadc --dry-run <file>",
              description: "Check only; exit 3 if fixes are needed",
            },
            { command: "aadc -r docs/", description: "Process .txt and .md files recursively" },
            { command: "aadc --help", description: "Show all available options" },
          ]}
        />
      </Section>

      <Divider />

      {/* Section 4: Example */}
      <Section title="Before and After" icon={<Settings className="h-5 w-5" />} delay={0.25}>
        <Paragraph>AADC pads short lines until every right border lines up.</Paragraph>

        <CodeBlock
          code={`# Before (ragged right border):
+------------------+
| Short|
| Much longer text |
| Medium|
+------------------+

# After (aadc diagram.txt):
+------------------+
| Short            |
| Much longer text |
| Medium           |
+------------------+`}
          filename="Correction Example"
        />

        <TipBox variant="info">
          AADC only adds characters (whitespace padding, or a missing closing border) to align
          right borders, iterating until each block converges. It leaves GFM tables and
          language-tagged code fences alone.
        </TipBox>

        <InteractiveDiagramFixer />
      </Section>

      <Divider />

      {/* Section 5: Integration */}
      <Section title="Flywheel Integration" icon={<Shield className="h-5 w-5" />} delay={0.3}>
        <FeatureGrid>
          <FeatureCard
            icon={null}
            title="AADC + Agents"
            description="Post-process agent diagram output"
          />
          <FeatureCard
            icon={null}
            title="AADC + S2P"
            description="Clean diagrams before including in prompts"
          />
          <FeatureCard
            icon={null}
            title="AADC + CSCTF"
            description="Fix diagrams in archived conversations"
          />
          <FeatureCard
            icon={null}
            title="AADC + CM"
            description="Clean architecture diagrams in memory files"
          />
        </FeatureGrid>
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE DIAGRAM FIXER - ASCII Art Repair Studio
// =============================================================================

interface DiagramScenario {
  id: string;
  label: string;
  broken: string[];
  fixed: string[];
  issues: string[];
  /** File name passed to `aadc -v` in the simulated terminal */
  file: string;
  /** Diagram blocks aadc detects (0 for content it leaves alone) */
  blocks: number;
  /** Block confidence `aadc -v` reports, in percent (only when blocks > 0) */
  confidence?: number;
}

// Every "fixed" diagram below is what aadc's monotone padding produces: spaces
// are inserted before a short right border (or a missing border is added at the
// target column). Nothing is ever deleted, and left edges are never touched.
const DIAGRAM_SCENARIOS: DiagramScenario[] = [
  {
    id: "ascii-box",
    label: "ASCII Box",
    file: "diagram.txt",
    blocks: 1,
    confidence: 100,
    broken: [
      "+------------------+",
      "| Short|",
      "| Much longer text |",
      "| Medium|",
      "+------------------+",
    ],
    fixed: [
      "+------------------+",
      "| Short            |",
      "| Much longer text |",
      "| Medium           |",
      "+------------------+",
    ],
    issues: ["Line 2: right border 12 cols short", "Line 4: right border 11 cols short"],
  },
  {
    id: "unicode-box",
    label: "Unicode Box",
    file: "architecture.md",
    blocks: 1,
    confidence: 100,
    broken: [
      "┌────────────────┐",
      "│ API Gateway│",
      "│ Authentication │",
      "│ Rate Limiting│",
      "└────────────────┘",
    ],
    fixed: [
      "┌────────────────┐",
      "│ API Gateway    │",
      "│ Authentication │",
      "│ Rate Limiting  │",
      "└────────────────┘",
    ],
    issues: ["Line 2: right border 4 cols short", "Line 4: right border 2 cols short"],
  },
  {
    id: "missing-border",
    label: "Missing Border",
    file: "services.txt",
    blocks: 1,
    confidence: 84,
    broken: [
      "+----------------------+",
      "| Agent Mail           |",
      "| File reservations",
      "| Threaded messages|",
      "+----------------------+",
    ],
    fixed: [
      "+----------------------+",
      "| Agent Mail           |",
      "| File reservations    |",
      "| Threaded messages    |",
      "+----------------------+",
    ],
    issues: ["Line 3: right border missing", "Line 4: right border 4 cols short"],
  },
  {
    id: "edited-box",
    label: "After an Edit",
    file: "CHECKLIST.md",
    blocks: 1,
    confidence: 100,
    broken: [
      "╔══════════════════════════╗",
      "║ Deploy checklist         ║",
      "║ 1. Run tests║",
      "║ 2. Bump version and tag  ║",
      "║ 3. Publish release║",
      "╚══════════════════════════╝",
    ],
    fixed: [
      "╔══════════════════════════╗",
      "║ Deploy checklist         ║",
      "║ 1. Run tests             ║",
      "║ 2. Bump version and tag  ║",
      "║ 3. Publish release       ║",
      "╚══════════════════════════╝",
    ],
    issues: ["Line 3: right border 13 cols short", "Line 5: right border 7 cols short"],
  },
  {
    id: "gfm-table",
    label: "Markdown Table",
    file: "README.md",
    blocks: 0,
    broken: [
      "| Tool | Job |",
      "|------|-----|",
      "| aadc | Align right borders |",
      "| s2p | Build prompts |",
    ],
    fixed: [
      "| Tool | Job |",
      "|------|-----|",
      "| aadc | Align right borders |",
      "| s2p | Build prompts |",
    ],
    issues: ["GFM table: left untouched by design"],
  },
];

/** Character-level diff between two strings for highlighting */
function computeCharDiffs(
  broken: string,
  fixed: string,
): { char: string; status: "same" | "added" | "removed" }[] {
  const result: { char: string; status: "same" | "added" | "removed" }[] = [];
  const maxLen = Math.max(broken.length, fixed.length);
  for (let i = 0; i < maxLen; i++) {
    const bc = i < broken.length ? broken[i] : "";
    const fc = i < fixed.length ? fixed[i] : "";
    if (bc === fc) {
      result.push({ char: fc, status: "same" });
    } else if (fc) {
      result.push({ char: fc, status: "added" });
    }
  }
  return result;
}

const CHAR_DELAY_MS = 18;
const LINE_PAUSE_MS = 120;

const PANE =
  "min-h-[180px] overflow-x-auto rounded-md bg-background p-3 font-mono text-xs leading-relaxed";

function InteractiveDiagramFixerImpl() {
  const [scenarioIndex, setScenarioIndex] = useState(0);
  const [phase, setPhase] = useState<"idle" | "scanning" | "repairing" | "done">("idle");
  const [repairedLineCount, setRepairedLineCount] = useState(0);
  const [repairedCharCount, setRepairedCharCount] = useState(0);
  const [terminalLines, setTerminalLines] = useState<string[]>([]);
  const [healthScore, setHealthScore] = useState(0);
  const [showDiff, setShowDiff] = useState(false);
  const timerIdsRef = useRef<ReturnType<typeof setTimeout>[]>([]);
  const terminalRef = useRef<HTMLDivElement>(null);

  const scenario = DIAGRAM_SCENARIOS[scenarioIndex];

  const clearTimers = useCallback(() => {
    timerIdsRef.current.forEach(clearTimeout);
    timerIdsRef.current = [];
  }, []);

  // Cleanup on unmount
  useEffect(() => clearTimers, [clearTimers]);

  // Auto-scroll terminal
  useEffect(() => {
    if (terminalRef.current) {
      terminalRef.current.scrollTop = terminalRef.current.scrollHeight;
    }
  }, [terminalLines]);

  const addTerminalLine = useCallback((line: string) => {
    setTerminalLines((prev) => [...prev, line]);
  }, []);

  const pushTimer = useCallback((id: ReturnType<typeof setTimeout>) => {
    timerIdsRef.current.push(id);
  }, []);

  const handleReset = useCallback(() => {
    clearTimers();
    setPhase("idle");
    setRepairedLineCount(0);
    setRepairedCharCount(0);
    setTerminalLines([]);
    setHealthScore(0);
    setShowDiff(false);
  }, [clearTimers]);

  const handleSelectScenario = useCallback(
    (index: number) => {
      if (phase === "scanning" || phase === "repairing") return;
      handleReset();
      setScenarioIndex(index);
    },
    [phase, handleReset],
  );

  const handleRunFix = useCallback(() => {
    if (phase === "scanning" || phase === "repairing") return;
    if (phase === "done") {
      handleReset();
      return;
    }

    handleReset();

    // Phase 1: Scanning (mirrors `aadc -v` verbose output, minus the timing line)
    setPhase("scanning");
    const totalLines = scenario.broken.length;
    const revisions = scenario.broken.filter((line, i) => line !== scenario.fixed[i]).length;
    const scanLines = [
      `$ aadc -v ${scenario.file}`,
      `Processing ${scenario.file} (${totalLines} lines)...`,
      `Found ${scenario.blocks} diagram block(s)`,
      ...(scenario.blocks > 0
        ? [`  Block 1: lines 1-${totalLines} (confidence: ${scenario.confidence ?? 100}%)`]
        : []),
    ];
    const summaryLines = [
      "─── Summary ───",
      `  Blocks: ${scenario.blocks} found, ${scenario.blocks} processed, 0 skipped`,
      `  Revisions: ${revisions} applied, 0 skipped`,
    ];

    let delay = 0;
    for (const line of scanLines) {
      const captured = line;
      delay += 250;
      pushTimer(setTimeout(() => addTerminalLine(captured), delay));
    }

    // Nothing to fix (e.g. a GFM table): aadc passes the input through unchanged
    if (scenario.blocks === 0 || revisions === 0) {
      delay += 400;
      pushTimer(
        setTimeout(() => {
          summaryLines.forEach(addTerminalLine);
          setPhase("done");
          setShowDiff(true);
          setHealthScore(100);
        }, delay),
      );
      return;
    }

    delay += 400;
    pushTimer(
      setTimeout(() => {
        setPhase("repairing");
      }, delay),
    );

    // Phase 2: Padding line by line, char by char
    for (let lineIdx = 0; lineIdx < totalLines; lineIdx++) {
      const fixedLine = scenario.fixed[lineIdx];
      const charCount = fixedLine.length;

      for (let charIdx = 0; charIdx <= charCount; charIdx++) {
        delay += CHAR_DELAY_MS;
        const capturedLine = lineIdx;
        const capturedChar = charIdx;
        pushTimer(
          setTimeout(() => {
            setRepairedLineCount(capturedLine);
            setRepairedCharCount(capturedChar);
          }, delay),
        );
      }

      delay += LINE_PAUSE_MS;
      const capturedLineIdx = lineIdx;
      pushTimer(
        setTimeout(() => {
          setRepairedLineCount(capturedLineIdx + 1);
          setRepairedCharCount(0);
          // Update health score progressively
          const progress = Math.round(((capturedLineIdx + 1) / totalLines) * 100);
          setHealthScore(progress);
        }, delay),
      );
    }

    // Phase 3: Done (one pass applies every revision; the second finds none)
    delay += 300;
    pushTimer(
      setTimeout(() => {
        addTerminalLine(`    Iteration 1: applied ${revisions} revision(s)`);
        addTerminalLine("    Converged after 1 iteration(s)");
        summaryLines.forEach(addTerminalLine);
        setPhase("done");
        setShowDiff(true);
        setHealthScore(100);
      }, delay),
    );
  }, [phase, handleReset, scenario, addTerminalLine, pushTimer]);

  // Build the "currently displayed" lines for the left (broken+repairing) panel
  const buildLiveLines = useCallback((): string[] => {
    if (phase === "idle" || phase === "scanning") {
      return scenario.broken;
    }
    if (phase === "done") {
      return scenario.fixed;
    }
    // Repairing: lines before repairedLineCount are fully fixed,
    // the line at repairedLineCount is partially fixed (char by char),
    // lines after are still broken
    return scenario.broken.map((brokenLine, i) => {
      if (i < repairedLineCount) return scenario.fixed[i];
      if (i === repairedLineCount) {
        const fixedLine = scenario.fixed[i];
        const partial =
          fixedLine.substring(0, repairedCharCount) + brokenLine.substring(repairedCharCount);
        return partial;
      }
      return brokenLine;
    });
  }, [phase, scenario, repairedLineCount, repairedCharCount]);

  const liveLines = buildLiveLines();
  const isRunning = phase === "scanning" || phase === "repairing";

  // Compute overall repair progress (0..1)
  const totalChars = scenario.fixed.reduce((sum, l) => sum + l.length, 0);
  const repairedCharsTotal =
    scenario.fixed.slice(0, repairedLineCount).reduce((sum, l) => sum + l.length, 0) +
    repairedCharCount;
  const repairProgress =
    phase === "done"
      ? 1
      : phase === "idle" || phase === "scanning"
        ? 0
        : Math.min(repairedCharsTotal / Math.max(totalChars, 1), 1);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header: what this is, and the action */}
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">ASCII Art Repair Studio</h3>
        <Button
          disableMotion
          variant={phase === "done" ? "outline" : "default"}
          onClick={handleRunFix}
          disabled={isRunning}
        >
          {phase === "scanning" ? (
            "Scanning diagram..."
          ) : phase === "repairing" ? (
            "Padding right borders..."
          ) : phase === "done" ? (
            <>
              <RotateCcw aria-hidden="true" />
              Reset &amp; Try Again
            </>
          ) : (
            <>
              <Play aria-hidden="true" />
              Run aadc
            </>
          )}
        </Button>
      </div>

      {/* Scenario selector */}
      <div className="flex overflow-x-auto border-b border-border px-1 sm:px-2">
        {DIAGRAM_SCENARIOS.map((sc, i) => (
          <button
            key={sc.id}
            type="button"
            aria-pressed={scenarioIndex === i}
            onClick={() => handleSelectScenario(i)}
            className={cn(
              "min-h-11 shrink-0 border-b-2 px-3 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              scenarioIndex === i
                ? "border-primary font-semibold text-foreground"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            {sc.label}
          </button>
        ))}
      </div>

      <div className="space-y-5 px-4 py-4 sm:px-5 sm:py-5">
        {/* Diagram health */}
        <div className="space-y-2">
          <div className="flex items-baseline justify-between gap-3 text-sm">
            <span className="text-muted-foreground">
              Diagram Health <span className="font-mono text-foreground">{healthScore}%</span>
            </span>
            <span
              className={
                phase === "done"
                  ? "text-green"
                  : isRunning
                    ? "text-amber"
                    : scenario.blocks === 0
                      ? "text-muted-foreground"
                      : "text-destructive"
              }
            >
              {phase === "done"
                ? scenario.blocks === 0
                  ? "Left Untouched"
                  : "Repaired"
                : phase === "repairing"
                  ? "Repairing..."
                  : phase === "scanning"
                    ? "Scanning..."
                    : scenario.blocks === 0
                      ? "Not a Diagram"
                      : "Broken"}
            </span>
          </div>
          <div className="h-1.5 overflow-hidden rounded-full bg-border">
            <motion.div
              className={cn("h-full rounded-full", healthScore >= 100 ? "bg-green" : "bg-amber")}
              initial={{ width: "0%" }}
              animate={{ width: `${healthScore}%` }}
              transition={{ type: "spring", stiffness: 200, damping: 25 }}
            />
          </div>
        </div>

        {/* Main content: split panes */}
        <div className="grid gap-5 lg:grid-cols-2">
          {/* Left pane: live repair view */}
          <div className="min-w-0">
            <p className="mb-2 text-sm font-semibold text-foreground">Live Repair View</p>
            <div className={PANE}>
              <AnimatePresence mode="wait">
                <motion.div
                  key={`live-${scenarioIndex}`}
                  initial={{ opacity: 0 }}
                  animate={{ opacity: 1 }}
                  exit={{ opacity: 0 }}
                  transition={{ duration: 0.15 }}
                >
                  {liveLines.map((line, i) => {
                    const isFullyRepaired =
                      i < repairedLineCount && phase !== "idle" && phase !== "scanning";
                    const isCurrentLine = i === repairedLineCount && phase === "repairing";

                    return (
                      <div key={`live-line-${scenarioIndex}-${i}`} className="whitespace-pre">
                        {/* Line number gutter */}
                        <span className="mr-2 inline-block w-5 select-none text-right text-muted-foreground">
                          {i + 1}
                        </span>
                        {isCurrentLine ? (
                          // Character-by-character repair highlighting
                          <>
                            <span className="text-green">{line.substring(0, repairedCharCount)}</span>
                            <span className="bg-green/20 text-green">
                              {line[repairedCharCount] ?? ""}
                            </span>
                            <span className="text-foreground">
                              {line.substring(repairedCharCount + 1)}
                            </span>
                          </>
                        ) : (
                          <span className={isFullyRepaired ? "text-green" : "text-foreground"}>
                            {line}
                          </span>
                        )}
                      </div>
                    );
                  })}
                </motion.div>
              </AnimatePresence>
            </div>
          </div>

          {/* Right pane: diff view */}
          <div className="min-w-0">
            <p className="mb-2 text-sm font-semibold text-foreground">
              {showDiff ? "Diff View" : "Original Input"}
            </p>
            <div className={PANE}>
              <AnimatePresence mode="wait">
                {showDiff ? (
                  <motion.div
                    key={`diff-${scenarioIndex}`}
                    initial={{ opacity: 0 }}
                    animate={{ opacity: 1 }}
                    exit={{ opacity: 0 }}
                    transition={{ duration: 0.2 }}
                  >
                    {scenario.broken.map((brokenLine, i) => {
                      const fixedLine = scenario.fixed[i];
                      const hasChanges = brokenLine !== fixedLine;

                      if (!hasChanges) {
                        return (
                          <div key={`diff-same-${i}`} className="whitespace-pre text-muted-foreground">
                            <span className="mr-1 inline-block w-4 select-none"> </span>
                            {fixedLine}
                          </div>
                        );
                      }

                      const charDiffs = computeCharDiffs(brokenLine, fixedLine);

                      return (
                        <div key={`diff-changed-${i}`}>
                          {/* Removed line */}
                          <div className="whitespace-pre text-destructive">
                            <span className="mr-1 inline-block w-4 select-none text-right">-</span>
                            {brokenLine}
                          </div>
                          {/* Added line with char-level highlighting */}
                          <div className="whitespace-pre text-green">
                            <span className="mr-1 inline-block w-4 select-none text-right">+</span>
                            {charDiffs.map((cd, ci) => (
                              <span
                                key={`cd-${i}-${ci}`}
                                className={cd.status === "added" ? "bg-green/20" : undefined}
                              >
                                {cd.char}
                              </span>
                            ))}
                          </div>
                        </div>
                      );
                    })}
                  </motion.div>
                ) : (
                  <motion.div
                    key={`broken-${scenarioIndex}`}
                    initial={{ opacity: 0 }}
                    animate={{ opacity: 1 }}
                    exit={{ opacity: 0 }}
                    transition={{ duration: 0.15 }}
                  >
                    {scenario.broken.map((line, i) => (
                      <div key={`broken-line-${i}`} className="whitespace-pre text-foreground">
                        <span className="mr-2 inline-block w-5 select-none text-right text-muted-foreground">
                          {i + 1}
                        </span>
                        {line}
                      </div>
                    ))}
                  </motion.div>
                )}
              </AnimatePresence>
            </div>
          </div>
        </div>

        {/* Issues detected */}
        <div>
          <p className="mb-1 text-sm font-semibold text-foreground">Issues Detected</p>
          <ul className="space-y-1 text-sm">
            {scenario.issues.map((issue, i) => {
              // A scenario aadc leaves alone (blocks === 0) has nothing to resolve
              const issueResolved =
                scenario.blocks > 0 &&
                (phase === "done" ||
                  (phase === "repairing" && repairProgress > (i + 1) / scenario.issues.length));

              return (
                <li
                  key={`${scenarioIndex}-issue-${i}`}
                  className={cn(
                    "flex items-center gap-2 text-muted-foreground",
                    issueResolved && "line-through",
                  )}
                >
                  {issueResolved ? (
                    <CheckCircle2 className="size-4 shrink-0 text-green" aria-hidden="true" />
                  ) : (
                    <Circle className="size-4 shrink-0" aria-hidden="true" />
                  )}
                  {issue}
                </li>
              );
            })}
          </ul>
        </div>

        {/* Mini terminal */}
        <div>
          <p className="mb-2 text-sm font-semibold text-foreground">Terminal Output</p>
          <div
            ref={terminalRef}
            className="max-h-[140px] overflow-auto rounded-md bg-background p-3 font-mono text-xs leading-relaxed"
          >
            {terminalLines.length === 0 ? (
              <span className="text-muted-foreground">$ waiting for command...</span>
            ) : (
              terminalLines.map((line, i) => {
                const isCommand = line.startsWith("$");
                const isError = line.includes("Found 0 diagram");
                const isSuccess = line.includes("applied") || line.includes("Converged");

                return (
                  <div
                    key={`term-${i}`}
                    className={cn(
                      "whitespace-pre",
                      isCommand
                        ? "text-foreground"
                        : isError
                          ? "text-amber"
                          : isSuccess
                            ? "text-green"
                            : "text-muted-foreground",
                    )}
                  >
                    {line}
                  </div>
                );
              })
            )}
          </div>
        </div>

        {/* Repair progress (only while running) */}
        {isRunning && (
          <div className="space-y-1.5">
            <div className="flex items-baseline justify-between gap-3 text-sm text-muted-foreground">
              <span>Repair progress</span>
              <span className="font-mono">{Math.round(repairProgress * 100)}%</span>
            </div>
            <div className="h-1 overflow-hidden rounded-full bg-border">
              <div
                className="h-full rounded-full bg-primary"
                style={{ width: `${repairProgress * 100}%` }}
              />
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
