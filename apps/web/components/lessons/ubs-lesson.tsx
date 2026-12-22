"use client";

import {
  AlertTriangle,
  Bug,
  Check,
  CheckCircle,
  ChevronRight,
  FileCode,
  GitCommit,
  Play,
  RotateCcw,
  Search,
  Shield,
  Terminal,
  Wrench,
  XCircle,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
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

const OUTPUT_PARTS = [
  ["file:line:col", "Exact location of the issue"],
  ["\ud83d\udca1", "Suggested fix"],
  ["Exit code 0/1", "Pass (safe) / Fail (needs fixes)"],
] as const;

const SEVERITY_GUIDE = [
  {
    level: "Critical",
    tone: "text-destructive",
    action: "Always fix immediately",
    examples: [
      "Null safety violations",
      "XSS/Injection vulnerabilities",
      "Async/await issues",
      "Memory leaks",
    ],
  },
  {
    level: "Important",
    tone: "text-amber",
    action: "Fix before production",
    examples: [
      "Type narrowing issues",
      "Division by zero risks",
      "Resource leaks",
      "Missing error handling",
    ],
  },
  {
    level: "Contextual",
    tone: "text-foreground",
    action: "Use judgment",
    examples: [
      "TODO/FIXME comments",
      "Console.log statements",
      "Unused variables",
      "Magic numbers",
    ],
  },
] as const;

export function UbsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Learn to catch bugs before they reach production with UBS.</GoalBanner>

      {/* What Is UBS */}
      <Section title="What Is UBS?" icon={<Bug className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>UBS (Ultimate Bug Scanner)</Highlight> is your safety net before every commit.
          It scans your code for common bugs, security issues, and anti-patterns that might slip
          through during development.
        </Paragraph>
        <Paragraph>
          Think of it as a code review bot that catches issues in seconds, not hours.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Shield className="h-5 w-5" />}
            title="Security Scanning"
            description="XSS, injection, and OWASP vulnerabilities"
          />
          <FeatureCard
            icon={<Bug className="h-5 w-5" />}
            title="Bug Detection"
            description="Null safety, async/await, type issues"
          />
          <FeatureCard
            icon={<Zap className="h-5 w-5" />}
            title="Fast Feedback"
            description="Scan a file in under 1 second"
          />
          <FeatureCard
            icon={<FileCode className="h-5 w-5" />}
            title="Multi-Language"
            description="TypeScript, Python, Rust, Go, and more"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* The Golden Rule */}
      <Section title="The Golden Rule" icon={<GitCommit className="h-5 w-5" />} delay={0.15}>
        <p className="text-lg font-semibold text-foreground">
          Run <InlineCode>ubs</InlineCode> before every commit.
        </p>
        <Paragraph>Exit 0 = safe to commit. Exit &gt;0 = fix issues first.</Paragraph>
      </Section>

      <Divider />

      {/* Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            {
              command: "ubs file.ts",
              description: "Scan a specific file (fastest)",
            },
            {
              command: "ubs src/",
              description: "Scan a directory",
            },
            {
              command: "ubs $(git diff --name-only --cached)",
              description: "Scan staged files before commit",
            },
            {
              command: "ubs --only=js,python src/",
              description: "Filter by language (3-5x faster)",
            },
            {
              command: "ubs .",
              description: "Scan whole project (ignores node_modules)",
            },
          ]}
        />

        <TipBox variant="tip">
          Always scope to changed files when possible. <InlineCode>ubs file.ts</InlineCode> runs in
          under 1 second, while <InlineCode>ubs .</InlineCode> may take 30+ seconds.
        </TipBox>
      </Section>

      <Divider />

      {/* Understanding Output */}
      <Section title="Understanding Output" icon={<Search className="h-5 w-5" />} delay={0.25}>
        <Paragraph>UBS output follows a consistent format:</Paragraph>

        <CodeBlock
          code={`\u26a0\ufe0f  Null Safety (3 errors)
    src/api/users.ts:42:5 \u2013 Possible null dereference
    \ud83d\udca1 Use optional chaining: user?.profile

    src/api/users.ts:87:12 \u2013 Unchecked array access
    \ud83d\udca1 Add bounds check before accessing array[i]

\u26a0\ufe0f  Security (1 error)
    src/api/auth.ts:23:8 \u2013 SQL injection risk
    \ud83d\udca1 Use parameterized queries instead of string concat

Exit code: 1`}
          language="text"
          filename="ubs output"
        />

        <dl className="divide-y divide-border border-y border-border">
          {OUTPUT_PARTS.map(([pattern, meaning]) => (
            <div
              key={pattern}
              className="grid grid-cols-[8.5rem_minmax(0,1fr)] items-baseline gap-x-4 py-3"
            >
              <dt className="font-mono text-sm text-foreground">{pattern}</dt>
              <dd className="text-[0.9375rem] text-muted-foreground">{meaning}</dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Bug Severity */}
      <Section title="Bug Severity Guide" icon={<AlertTriangle className="h-5 w-5" />} delay={0.3}>
        <dl className="divide-y divide-border border-y border-border">
          {SEVERITY_GUIDE.map((severity) => (
            <div
              key={severity.level}
              className="grid gap-x-6 gap-y-1 py-4 sm:grid-cols-[12rem_minmax(0,1fr)]"
            >
              <dt>
                <span className={cn("block font-semibold", severity.tone)}>{severity.level}</span>
                <span className="text-sm text-foreground">{severity.action}</span>
              </dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">
                {severity.examples.join(", ")}
              </dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* The Fix Workflow */}
      <Section title="The Fix Workflow" icon={<Zap className="h-5 w-5" />} delay={0.35}>
        <InteractiveBugScanner />
      </Section>

      <Divider />

      {/* Pre-Commit Hook */}
      <Section title="Pre-Commit Integration" icon={<GitCommit className="h-5 w-5" />} delay={0.4}>
        <Paragraph>Add UBS to your pre-commit workflow:</Paragraph>

        <CodeBlock
          code={`# In your workflow:
$ git add .
$ ubs $(git diff --name-only --cached)
# If exit 0: proceed with commit
# If exit 1: fix issues first

$ git commit -m "feat: add user auth"`}
          showLineNumbers
        />

        <TipBox variant="info">
          ACFS agents are trained to run <InlineCode>ubs</InlineCode> automatically before
          committing. You get this protection by default.
        </TipBox>
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now" icon={<Terminal className="h-5 w-5" />} delay={0.45}>
        <CodeBlock
          code={`# View session logs
$ ubs sessions --entries 1

# Scan your project
$ ubs .

# Get help
$ ubs --help`}
          showLineNumbers
        />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE BUG SCANNER
// =============================================================================

// --- Scenario Types ---

type SeverityLevel = "critical" | "important" | "contextual";

interface ScanFinding {
  id: number;
  title: string;
  severity: SeverityLevel;
  file: string;
  line: number;
  col: number;
  description: string;
  codeSnippet: string;
  fix: string;
}

interface ScanFile {
  name: string;
  linesScanned: number;
}

interface ScanScenario {
  id: string;
  label: string;
  description: string;
  command: string;
  files: ScanFile[];
  findings: ScanFinding[];
  exitCode: number;
  ciMode: boolean;
}

// --- Scenario Data ---

const SCENARIOS: ScanScenario[] = [
  {
    id: "clean",
    label: "Clean Code",
    description: "A well-written file passes with zero findings",
    command: "ubs src/utils/helpers.ts",
    files: [{ name: "src/utils/helpers.ts", linesScanned: 84 }],
    findings: [],
    exitCode: 0,
    ciMode: false,
  },
  {
    id: "injection",
    label: "SQL Injection",
    description: "Detects string interpolation in database queries",
    command: "ubs src/api/users.ts",
    files: [{ name: "src/api/users.ts", linesScanned: 127 }],
    findings: [
      {
        id: 0,
        title: "SQL Injection",
        severity: "critical",
        file: "src/api/users.ts",
        line: 23,
        col: 8,
        description: "String interpolation in SQL query allows injection attacks",
        codeSnippet: "db.query(`SELECT * FROM users WHERE id = ${id}`)",
        fix: 'db.query("SELECT * FROM users WHERE id = ?", [id])',
      },
      {
        id: 1,
        title: "Null Dereference",
        severity: "critical",
        file: "src/api/users.ts",
        line: 42,
        col: 5,
        description: "Accessing .profile on possibly null user object",
        codeSnippet: "const name = user.profile.name;",
        fix: 'const name = user?.profile?.name ?? "Unknown";',
      },
    ],
    exitCode: 1,
    ciMode: false,
  },
  {
    id: "unquoted",
    label: "Unquoted Variable",
    description: "Catches unquoted shell variable that can cause word splitting",
    command: "ubs scripts/deploy.sh",
    files: [{ name: "scripts/deploy.sh", linesScanned: 53 }],
    findings: [
      {
        id: 0,
        title: "Unquoted Variable",
        severity: "important",
        file: "scripts/deploy.sh",
        line: 17,
        col: 12,
        description: "Unquoted $DIR can cause word splitting on paths with spaces",
        codeSnippet: "cp -r $DIR/build /opt/app/",
        fix: 'cp -r "$DIR/build" /opt/app/',
      },
    ],
    exitCode: 1,
    ciMode: false,
  },
  {
    id: "resource-leak",
    label: "Resource Leak",
    description: "Finds unclosed file handles and connections",
    command: "ubs src/db/connection.ts",
    files: [{ name: "src/db/connection.ts", linesScanned: 98 }],
    findings: [
      {
        id: 0,
        title: "Resource Leak",
        severity: "critical",
        file: "src/db/connection.ts",
        line: 34,
        col: 3,
        description: "Database connection opened but never closed in error path",
        codeSnippet: "const conn = await pool.connect();\ntry { ... } catch { throw err; }",
        fix: "const conn = await pool.connect();\ntry { ... } finally { conn.release(); }",
      },
      {
        id: 1,
        title: "Missing Error Handling",
        severity: "important",
        file: "src/db/connection.ts",
        line: 56,
        col: 5,
        description: "Promise rejection not caught, may cause unhandled rejection",
        codeSnippet: "pool.query(sql);  // fire and forget",
        fix: "await pool.query(sql);  // or .catch(handleErr)",
      },
    ],
    exitCode: 1,
    ciMode: false,
  },
  {
    id: "ci-mode",
    label: "CI --fail-on-warning",
    description: "Strict mode that fails on contextual findings too",
    command: "ubs --fail-on-warning src/components/",
    files: [
      { name: "src/components/Header.tsx", linesScanned: 45 },
      { name: "src/components/Footer.tsx", linesScanned: 32 },
      { name: "src/components/Nav.tsx", linesScanned: 67 },
    ],
    findings: [
      {
        id: 0,
        title: "Console Statement",
        severity: "contextual",
        file: "src/components/Header.tsx",
        line: 12,
        col: 3,
        description: "console.log left in production code",
        codeSnippet: 'console.log("header rendered");',
        fix: "// Remove console.log or use a logger utility",
      },
      {
        id: 1,
        title: "Unused Import",
        severity: "contextual",
        file: "src/components/Nav.tsx",
        line: 2,
        col: 10,
        description: "Imported 'useEffect' is never used in this file",
        codeSnippet: "import { useState, useEffect } from 'react';",
        fix: "import { useState } from 'react';",
      },
    ],
    exitCode: 1,
    ciMode: true,
  },
  {
    id: "project-scan",
    label: "Whole Project",
    description: "Full project scan discovers issues across many files",
    command: "ubs .",
    files: [
      { name: "src/api/users.ts", linesScanned: 127 },
      { name: "src/api/auth.ts", linesScanned: 89 },
      { name: "src/db/connection.ts", linesScanned: 98 },
      { name: "src/utils/helpers.ts", linesScanned: 84 },
      { name: "src/components/App.tsx", linesScanned: 156 },
      { name: "scripts/deploy.sh", linesScanned: 53 },
    ],
    findings: [
      {
        id: 0,
        title: "SQL Injection",
        severity: "critical",
        file: "src/api/users.ts",
        line: 23,
        col: 8,
        description: "String interpolation in SQL query",
        codeSnippet: "db.query(`SELECT * FROM users WHERE id = ${id}`)",
        fix: 'db.query("SELECT * FROM users WHERE id = ?", [id])',
      },
      {
        id: 1,
        title: "Hardcoded Secret",
        severity: "critical",
        file: "src/api/auth.ts",
        line: 5,
        col: 14,
        description: "API key hardcoded in source file", // ubs:ignore[js.security.hardcoded-secrets] Descriptive lesson text contains no credential; the displayed finding teaches secret detection.
        codeSnippet: 'const API_KEY = "sk-live-abc123def456";', // ubs:ignore[js.security.hardcoded-secrets] Public fabricated low-entropy example rendered as React text, never sent to a provider or used for authentication.
        fix: "const API_KEY = process.env.API_KEY;",
      },
      {
        id: 2,
        title: "Resource Leak",
        severity: "critical",
        file: "src/db/connection.ts",
        line: 34,
        col: 3,
        description: "Connection opened but never closed on error",
        codeSnippet: "const conn = await pool.connect();",
        fix: "try { ... } finally { conn.release(); }",
      },
      {
        id: 3,
        title: "Unquoted Variable",
        severity: "important",
        file: "scripts/deploy.sh",
        line: 17,
        col: 12,
        description: "Unquoted $DIR may cause word splitting",
        codeSnippet: "cp -r $DIR/build /opt/app/",
        fix: 'cp -r "$DIR/build" /opt/app/',
      },
      {
        id: 4,
        title: "Magic Number",
        severity: "contextual",
        file: "src/components/App.tsx",
        line: 89,
        col: 22,
        description: "Magic number 86400 used without named constant",
        codeSnippet: "setTimeout(refresh, 86400 * 1000);",
        fix: "const DAY_IN_SEC = 86400;\nsetTimeout(refresh, DAY_IN_SEC * 1000);",
      },
    ],
    exitCode: 1,
    ciMode: false,
  },
];

const SEVERITIES = ["critical", "important", "contextual"] as const;

const SEVERITY_CONFIG: Record<SeverityLevel, { text: string; bar: string; label: string }> = {
  critical: { text: "text-destructive", bar: "bg-destructive", label: "Critical" },
  important: { text: "text-amber", bar: "bg-amber", label: "Important" },
  contextual: { text: "text-muted-foreground", bar: "bg-muted-foreground", label: "Contextual" },
};

type WarRoomPhase = "idle" | "scanning" | "results" | "inspect" | "fixing" | "rescan" | "done";

const FIX_WORKFLOW_STEPS = ["Read Finding", "Navigate", "Apply Fix", "Re-scan", "Pass"];

function terminalLineTone(line: string): string {
  if (line.includes("[!]")) return "text-destructive";
  if (line.includes("[ok]") || line.includes("Exit code: 0")) return "text-green";
  if (line.includes("Exit code:")) return "text-destructive";
  return "text-muted-foreground";
}

// --- Main Component ---

function InteractiveBugScanner() {
  const [scenarioIdx, setScenarioIdx] = useState(0);
  const [phase, setPhase] = useState<WarRoomPhase>("idle");
  const [fileProgress, setFileProgress] = useState<number[]>([]);
  const [currentFileIdx, setCurrentFileIdx] = useState(0);
  const [visibleFindings, setVisibleFindings] = useState<number[]>([]);
  const [selectedFinding, setSelectedFinding] = useState<number | null>(null);
  const [fixStep, setFixStep] = useState(0);
  const [terminalLines, setTerminalLines] = useState<string[]>([]);
  const scanIntervalRef = useRef<number | null>(null);
  const fixTimersRef = useRef<number[]>([]);
  const terminalRef = useRef<HTMLDivElement>(null);

  const scenario = SCENARIOS[scenarioIdx];

  // Scroll terminal to bottom when lines change
  useEffect(() => {
    if (terminalRef.current) {
      terminalRef.current.scrollTop = terminalRef.current.scrollHeight;
    }
  }, [terminalLines]);

  const addTerminalLine = useCallback((line: string) => {
    setTerminalLines((prev) => [...prev, line]);
  }, []);

  const clearAsyncWork = useCallback(() => {
    if (scanIntervalRef.current !== null) {
      clearInterval(scanIntervalRef.current);
      scanIntervalRef.current = null;
    }

    for (const timer of fixTimersRef.current) {
      clearTimeout(timer);
    }
    fixTimersRef.current.length = 0;
  }, []);

  const queueUiTimer = useCallback((callback: () => void, delay = 0) => {
    const timer = window.setTimeout(() => {
      fixTimersRef.current = fixTimersRef.current.filter((pendingTimer) => pendingTimer !== timer);
      callback();
    }, delay);

    fixTimersRef.current.push(timer);
    return timer;
  }, []);

  // Cleanup timers on unmount
  useEffect(() => clearAsyncWork, [clearAsyncWork]);

  const resetState = useCallback(() => {
    clearAsyncWork();
    setPhase("idle");
    setFileProgress([]);
    setCurrentFileIdx(0);
    setVisibleFindings([]);
    setSelectedFinding(null);
    setFixStep(0);
    setTerminalLines([]);
  }, [clearAsyncWork]);

  const selectScenario = useCallback(
    (idx: number) => {
      resetState();
      setScenarioIdx(idx);
    },
    [resetState],
  );

  const startScan = useCallback(() => {
    clearAsyncWork();

    const sc = SCENARIOS[scenarioIdx];
    setPhase("scanning");
    setFileProgress(sc.files.map(() => 0));
    setCurrentFileIdx(0);
    setVisibleFindings([]);
    setSelectedFinding(null);
    setFixStep(0);
    setTerminalLines([`$ ${sc.command}`, ""]);

    let fileIdx = 0;
    let progress = 0;

    scanIntervalRef.current = window.setInterval(() => {
      progress += 4;
      if (progress > 100) progress = 100;

      // React may run the updater after the counters below have moved on to the
      // next file, so it gets this tick's values, not the live variables.
      const tickFile = fileIdx;
      const tickProgress = progress;
      setFileProgress((prev) => {
        const next = [...prev];
        next[tickFile] = tickProgress;
        return next;
      });

      if (progress >= 100) {
        const fileName = sc.files[fileIdx].name;
        const fileFindings = sc.findings.filter((f) => f.file === fileName);
        const scanLine =
          fileFindings.length > 0
            ? `  [!] ${fileName} - ${fileFindings.length} issue${fileFindings.length > 1 ? "s" : ""} found`
            : `  [ok] ${fileName} - clean`;

        queueUiTimer(() => {
          addTerminalLine(scanLine);
        });

        fileIdx++;
        progress = 0;
        setCurrentFileIdx(fileIdx);

        if (fileIdx >= sc.files.length) {
          if (scanIntervalRef.current !== null) {
            clearInterval(scanIntervalRef.current);
            scanIntervalRef.current = null;
          }

          const exitLine =
            sc.findings.length > 0
              ? `\nExit code: ${sc.exitCode} (${sc.findings.length} finding${sc.findings.length !== 1 ? "s" : ""})`
              : "\nExit code: 0 - All clear!";

          queueUiTimer(() => {
            addTerminalLine(exitLine);
            setPhase(sc.findings.length > 0 ? "results" : "done");
            // Reveal findings one at a time
            sc.findings.forEach((_, i) => {
              queueUiTimer(
                () => {
                  setVisibleFindings((prev) => [...prev, i]);
                },
                (i + 1) * 300,
              );
            });
          }, 200);
        }
      }
    }, 35);
  }, [scenarioIdx, addTerminalLine, clearAsyncWork, queueUiTimer]);

  const inspectFinding = useCallback(
    (findingIdx: number) => {
      setSelectedFinding(findingIdx);
      if (phase === "results") {
        setPhase("inspect");
      }
    },
    [phase],
  );

  const startFixWorkflow = useCallback(() => {
    // Clear any previous fix timers
    clearAsyncWork();

    setPhase("fixing");
    setFixStep(0);

    // Animate through fix steps
    const stepTimings = [800, 1200, 1000, 1200, 800];
    let cumulativeDelay = 0;
    stepTimings.forEach((delay, i) => {
      cumulativeDelay += delay;
      queueUiTimer(() => {
        setFixStep(i + 1);
        if (i === 0) {
          queueUiTimer(() => {
            addTerminalLine("\n$ # Reading finding details...");
          });
        }
        if (i === 1) {
          queueUiTimer(() => {
            addTerminalLine(
              `$ vim ${scenario.findings[0]?.file ?? "file.ts"}:${scenario.findings[0]?.line ?? 1}`,
            );
          });
        }
        if (i === 2) {
          queueUiTimer(() => {
            addTerminalLine("$ # Applying fix...");
          });
        }
        if (i === 3) {
          queueUiTimer(() => {
            addTerminalLine(`$ ${scenario.command}`);
            addTerminalLine("  [ok] All files clean");
          });
        }
        if (i === 4) {
          queueUiTimer(() => {
            addTerminalLine("\nExit code: 0 - All clear!");
            setPhase("done");
          });
        }
      }, cumulativeDelay);
    });
  }, [scenario, addTerminalLine, clearAsyncWork, queueUiTimer]);

  // --- Severity heatmap data ---
  const heatmapData = scenario.files
    .map((file) => {
      const found = scenario.findings.filter((f) => f.file === file.name);
      const count = (severity: SeverityLevel) =>
        found.filter((f) => f.severity === severity).length;
      return {
        file: file.name,
        critical: count("critical"),
        important: count("important"),
        contextual: count("contextual"),
        total: found.length,
      };
    })
    .filter((row) => row.total > 0);
  const maxFindings = Math.max(...heatmapData.map((row) => row.total), 1);

  const hasFindings = scenario.findings.length > 0;
  const showHeatmap = (phase === "results" || phase === "inspect") && hasFindings;
  const scanPercent = Math.round(
    ((fileProgress.filter((p) => p >= 100).length + (fileProgress[currentFileIdx] ?? 0) / 100) /
      scenario.files.length) *
      100,
  );

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Scenario selector */}
      <div className="flex overflow-x-auto border-b border-border px-1 sm:px-2">
        {SCENARIOS.map((sc, i) => (
          <button
            key={sc.id}
            type="button"
            aria-pressed={i === scenarioIdx}
            onClick={() => selectScenario(i)}
            className={cn(
              "min-h-11 shrink-0 border-b-2 px-3 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              i === scenarioIdx
                ? "border-primary font-semibold text-foreground"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            {sc.label}
          </button>
        ))}
      </div>

      {/* What this scenario shows */}
      <div className="border-b border-border px-4 py-3.5 sm:px-5">
        <p className="text-sm leading-relaxed text-muted-foreground">
          {scenario.description}
          {scenario.ciMode && (
            <span className="block text-amber">CI strict mode: --fail-on-warning</span>
          )}
        </p>
      </div>

      <div className="grid lg:min-h-[360px] lg:grid-cols-2">
        {/* Files, where the findings are, and the terminal */}
        <div className="min-w-0 space-y-5 px-4 py-4 sm:px-5">
          <div>
            <p className="mb-1 text-sm font-semibold text-foreground">
              {phase === "scanning"
                ? "Scanning Files..."
                : phase === "idle"
                  ? "Files to Scan"
                  : `${scenario.files.length} File${scenario.files.length !== 1 ? "s" : ""} Scanned`}
            </p>
            <ul>
              {scenario.files.map((file, i) => {
                const prog = fileProgress[i] ?? 0;
                const isDone = prog >= 100;
                const issues = isDone
                  ? scenario.findings.filter((f) => f.file === file.name).length
                  : 0;

                return (
                  <li key={file.name} className="py-1.5">
                    <div className="flex items-center gap-2 text-xs">
                      <span className="min-w-0 flex-1 truncate font-mono text-secondary-foreground">
                        {file.name}
                      </span>
                      <span className="shrink-0 text-muted-foreground">
                        {file.linesScanned} lines
                      </span>
                      <span className="flex w-7 shrink-0 items-center justify-end gap-1">
                        {issues > 0 ? (
                          <>
                            <span className="text-destructive">{issues}</span>
                            <XCircle className="size-3.5 text-destructive" aria-hidden="true" />
                          </>
                        ) : (
                          isDone && <Check className="size-3.5 text-green" aria-hidden="true" />
                        )}
                      </span>
                    </div>
                    {(phase === "scanning" || isDone) && (
                      <div className="mt-1 h-0.5 bg-border">
                        <div
                          className={cn(
                            "h-full",
                            issues > 0 ? "bg-destructive" : isDone ? "bg-green" : "bg-primary",
                          )}
                          style={{ width: `${prog}%` }}
                        />
                      </div>
                    )}
                  </li>
                );
              })}
            </ul>
          </div>

          {showHeatmap && (
            <div>
              <p className="mb-2 text-sm font-semibold text-foreground">Severity Heatmap</p>
              <ul className="space-y-1.5 text-xs">
                {heatmapData.map((row) => (
                  <li key={row.file} className="flex items-center gap-2">
                    <span className="w-24 shrink-0 truncate font-mono text-muted-foreground">
                      {row.file.split("/").pop()}
                    </span>
                    <span className="flex h-2 flex-1">
                      {SEVERITIES.map((severity) => (
                        <span
                          key={severity}
                          className={SEVERITY_CONFIG[severity].bar}
                          style={{ width: `${(row[severity] / maxFindings) * 100}%` }}
                        />
                      ))}
                    </span>
                    <span className="shrink-0 font-mono text-foreground">{row.total}</span>
                  </li>
                ))}
              </ul>
              <p className="mt-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-muted-foreground">
                {SEVERITIES.map((severity) => (
                  <span key={severity} className="flex items-center gap-1.5">
                    <span
                      aria-hidden="true"
                      className={cn("size-2", SEVERITY_CONFIG[severity].bar)}
                    />
                    {SEVERITY_CONFIG[severity].label}
                  </span>
                ))}
              </p>
            </div>
          )}

          <div>
            <p className="mb-2 text-sm font-semibold text-foreground">Terminal</p>
            <div
              ref={terminalRef}
              className="h-28 overflow-y-auto rounded-md bg-background p-3 font-mono text-xs leading-relaxed [overflow-wrap:anywhere]"
            >
              {terminalLines.length === 0 ? (
                <p className="text-foreground">$ {scenario.command}</p>
              ) : (
                terminalLines.map((line, i) => (
                  <p key={i} className={terminalLineTone(line)}>
                    {line || "\u00A0"}
                  </p>
                ))
              )}
            </div>
          </div>
        </div>

        {/* The scan, its findings, and the fix. First on a phone, so what a
            button does appears where the button was. */}
        <div className="min-w-0 border-border px-4 py-4 max-lg:order-first max-lg:border-b sm:px-5 lg:border-l">
          {phase === "idle" && (
            <>
              <p className="mb-3 text-sm font-semibold text-foreground">{scenario.label} Scenario</p>
              <Button disableMotion className="max-sm:w-full" onClick={startScan}>
                <Play aria-hidden="true" />
                Run UBS Scan
              </Button>
            </>
          )}

          {phase === "scanning" && (
            <>
              <p className="text-sm font-semibold text-foreground">
                Scanning {scenario.files.length} file
                {scenario.files.length !== 1 ? "s" : ""}...
              </p>
              <div className="mt-3 h-1.5 overflow-hidden rounded-full bg-border">
                <div
                  className="h-full rounded-full bg-primary"
                  style={{ width: `${scanPercent}%` }}
                />
              </div>
              <p className="mt-2 font-mono text-xs text-muted-foreground">
                {currentFileIdx < scenario.files.length
                  ? scenario.files[currentFileIdx].name
                  : "Finalizing..."}
              </p>
            </>
          )}

          {(phase === "results" || phase === "inspect") && (
            <>
              <p className="flex items-baseline justify-between gap-3 text-sm">
                <span
                  className={cn(
                    "font-mono font-bold",
                    scenario.exitCode === 0 ? "text-green" : "text-destructive",
                  )}
                >
                  Exit {scenario.exitCode}
                </span>
                <span className="text-muted-foreground">
                  {scenario.findings.length} finding
                  {scenario.findings.length !== 1 ? "s" : ""}
                </span>
              </p>

              <ul className="mt-3 divide-y divide-border border-y border-border">
                {scenario.findings.map((finding, i) => {
                  if (!visibleFindings.includes(i)) return null;
                  const severity = SEVERITY_CONFIG[finding.severity];
                  const isSelected = selectedFinding === finding.id;

                  return (
                    <li key={finding.id}>
                      <button
                        type="button"
                        aria-expanded={isSelected}
                        onClick={() => inspectFinding(finding.id)}
                        className="block w-full py-2.5 text-left text-xs leading-relaxed transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
                      >
                        <span className="flex items-baseline justify-between gap-3">
                          <span className="text-sm font-semibold text-foreground">
                            {finding.title}
                          </span>
                          <span className={cn("shrink-0", severity.text)}>{severity.label}</span>
                        </span>
                        <span className="block text-muted-foreground">{finding.description}</span>
                        <span className="block font-mono text-muted-foreground">
                          {finding.file.split("/").pop()}:{finding.line}:{finding.col}
                        </span>
                      </button>
                      {isSelected && (
                        <dl className="space-y-2 pb-3 text-xs">
                          <div>
                            <dt className="text-destructive">Bug</dt>
                            <dd className="mt-1 whitespace-pre-wrap rounded-md bg-background p-2.5 font-mono leading-relaxed text-secondary-foreground [overflow-wrap:anywhere]">
                              {finding.codeSnippet}
                            </dd>
                          </div>
                          <div>
                            <dt className="text-green">Fix</dt>
                            <dd className="mt-1 whitespace-pre-wrap rounded-md bg-background p-2.5 font-mono leading-relaxed text-secondary-foreground [overflow-wrap:anywhere]">
                              {finding.fix}
                            </dd>
                          </div>
                        </dl>
                      )}
                    </li>
                  );
                })}
              </ul>

              {visibleFindings.length === scenario.findings.length && hasFindings && (
                <Button disableMotion className="mt-4 max-sm:w-full" onClick={startFixWorkflow}>
                  <Wrench aria-hidden="true" />
                  Fix All Issues
                </Button>
              )}
            </>
          )}

          {phase === "fixing" && (
            <>
              <p className="text-sm font-semibold text-foreground">Fix Workflow</p>
              <ol className="mt-2 text-sm">
                {FIX_WORKFLOW_STEPS.map((label, i) => {
                  const isComplete = fixStep > i;
                  const isCurrent = fixStep === i;

                  return (
                    <li
                      key={label}
                      className={cn(
                        "flex items-center gap-3 py-1.5",
                        isCurrent
                          ? "font-semibold text-primary"
                          : isComplete
                            ? "text-foreground"
                            : "text-muted-foreground",
                      )}
                    >
                      <span
                        aria-hidden="true"
                        className="flex w-4 shrink-0 justify-center font-mono text-xs"
                      >
                        {isComplete ? <Check className="size-4 text-green" /> : i + 1}
                      </span>
                      {label}
                      {isComplete && <span className="ml-auto text-xs text-green">Done</span>}
                    </li>
                  );
                })}
              </ol>

              {fixStep >= 3 && (
                <ul className="mt-3 space-y-1.5 border-t border-border pt-3 text-sm">
                  {scenario.findings.map((f) => (
                    <li key={f.id} className="flex justify-between gap-3 text-muted-foreground">
                      <span className="line-through">{f.title}</span>
                      <span className="text-xs text-green">Fixed</span>
                    </li>
                  ))}
                </ul>
              )}
            </>
          )}

          {phase === "done" && (
            <>
              <p className="flex items-center gap-2 font-mono text-xl font-bold text-green">
                <CheckCircle className="size-5" aria-hidden="true" />
                Exit 0
              </p>
              <p className="mt-2 text-sm text-foreground">
                {hasFindings ? "All issues fixed, safe to commit" : "No issues found, clean code"}
              </p>
              <p className="mt-1 font-mono text-xs text-muted-foreground">
                0 findings | safe to commit
              </p>
              <div className="mt-4 flex flex-wrap gap-2">
                <Button variant="outline" disableMotion onClick={resetState}>
                  <RotateCcw aria-hidden="true" />
                  Reset
                </Button>
                {scenarioIdx < SCENARIOS.length - 1 && (
                  <Button disableMotion onClick={() => selectScenario(scenarioIdx + 1)}>
                    Next Scenario
                    <ChevronRight aria-hidden="true" />
                  </Button>
                )}
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
