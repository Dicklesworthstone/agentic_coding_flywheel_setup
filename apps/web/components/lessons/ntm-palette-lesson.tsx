"use client";

import {
  Check,
  Copy,
  FolderOpen,
  Layers,
  Lightbulb,
  Palette,
  Play,
  Search,
  Send,
  Star,
  X,
} from "lucide-react";
import { useEffect, useMemo, useRef, useState } from "react";
import { cn, copyTextToClipboard } from "@/lib/utils";
import {
  BulletList,
  CodeBlock,
  Divider,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
} from "./lesson-components";

export function NtmPaletteLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Discover the pre-built prompts that supercharge your agents.</GoalBanner>

      {/* What Is The Command Palette */}
      <Section
        title="What Is The Command Palette?"
        icon={<Palette className="h-5 w-5" />}
        delay={0.1}
      >
        <Paragraph>
          NTM ships with a <Highlight>command palette</Highlight> - a collection of battle-tested
          prompts for common development tasks.
        </Paragraph>
        <Paragraph>
          These aren&apos;t just prompts. They&apos;re carefully crafted instructions that get the
          best results from coding agents.
        </Paragraph>

        <div className="mt-6">
          <CodeBlock code="ntm palette" />
        </div>
        <Paragraph>This opens an interactive browser of all available prompts.</Paragraph>
        <div className="mt-8">
          <InteractivePaletteBrowser />
        </div>
      </Section>

      <Divider />

      {/* Palette Categories */}
      <Section title="Palette Categories" icon={<Layers className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          The palette ACFS ships groups its prompts into categories. Some of the main ones:
        </Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          {[
            {
              title: "Analysis & Review",
              items: ["Fresh review", "Check other agents' work", "Apply UBS"],
            },
            {
              title: "Coding & Development",
              items: ["Fix bug", "Create tests", "Build UI/UX"],
            },
            {
              title: "Planning & Workflow",
              items: ["Turn plan into beads", "Use BV", "Next bead"],
            },
            {
              title: "Documentation",
              items: ["Improve README", "Revise README", "Add missing features to README"],
            },
            {
              title: "Agent Coordination",
              items: [
                "Default new agent",
                "Check and respond to mail",
                "Introduce to fellow agents",
              ],
            },
          ].map((category) => (
            <div
              key={category.title}
              className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[13rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{category.title}</dt>
              <dd className="text-muted-foreground">{category.items.join(", ")}</dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Using Palette Prompts */}
      <Section title="Using Palette Prompts" icon={<Send className="h-5 w-5" />} delay={0.2}>
        <div className="space-y-8">
          <UsageOption
            number={1}
            title="Pick and Send"
            steps={[
              <>
                Open the palette: <InlineCode>ntm palette</InlineCode>
              </>,
              "Type to filter, then press Enter on a prompt",
              <>
                Choose the targets (<InlineCode>1</InlineCode> = all agents, or one agent type)
              </>,
              "The prompt is sent straight into those panes",
            ]}
          />

          <UsageOption number={2} title="Send Without The TUI (Power Move)" steps={[]}>
            <div className="mt-4">
              <CodeBlock
                code={`# One-off prompt to every agent in the session
ntm send myproject "Review the changes in src/ for edge cases"

# A built-in prompt template (see \`ntm template list\`)
ntm send myproject -t code_review --file src/main.go`}
              />
            </div>
            <p className="mt-3 max-w-[65ch] text-muted-foreground">
              The palette itself is interactive-only (no <InlineCode>--send</InlineCode> flag).{" "}
              <InlineCode>ntm send</InlineCode> is the non-interactive sender: it targets all agents
              by default, or use <InlineCode>--cc</InlineCode>, <InlineCode>--cod</InlineCode>,{" "}
              <InlineCode>--agy</InlineCode>, or <InlineCode>--pane=N</InlineCode> to pick
              recipients.
            </p>
          </UsageOption>
        </div>
      </Section>

      <Divider />

      {/* Example Prompts */}
      <Section title="Example Prompts">
        <Paragraph>Here are two examples of the kind of prompt the palette holds:</Paragraph>

        <div className="mt-8 space-y-6">
          <ExamplePrompt
            title="Code Review"
            prompt={`Review this code with an emphasis on:
1. Security vulnerabilities
2. Performance issues
3. Code readability
4. Edge cases not handled

For each issue, provide:
- The specific problem
- Why it matters
- A suggested fix`}
          />

          <ExamplePrompt
            title="Architecture Analysis"
            prompt={`Analyze the architecture of this codebase:
1. Identify the main components
2. Map the data flow
3. Note any anti-patterns
4. Suggest improvements

Create a simple diagram if helpful.`}
          />
        </div>
      </Section>

      <Divider />

      {/* Customizing The Palette */}
      <Section
        title="Customizing The Palette"
        icon={<FolderOpen className="h-5 w-5" />}
        delay={0.3}
      >
        <Paragraph>You can add your own prompts:</Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# The palette file (ACFS installs it next to ntm's config)
~/.config/ntm/command_palette.md

# Fallback when that file doesn't exist: the current directory
./command_palette.md`}
          />
        </div>

        <Paragraph>
          Add a <InlineCode>## Category</InlineCode> heading and a{" "}
          <InlineCode>### key | Label</InlineCode> entry followed by your prompt text, and it&apos;ll
          appear in the palette.
        </Paragraph>
      </Section>

      <Divider />

      {/* Pro Tips */}
      <Section title="Pro Tips" icon={<Lightbulb className="h-5 w-5" />} delay={0.35}>
        <div className="mt-4">
          <BulletList
            items={[
              <span key="1">
                <strong>Start broad, then narrow</strong> - Use high-level prompts first
              </span>,
              <span key="2">
                <strong>Combine agents</strong> - Send different prompts to different agents
              </span>,
              <span key="3">
                <strong>Build on responses</strong> - Use agent output in follow-up prompts
              </span>,
              <span key="4">
                <strong>Save good prompts</strong> - Add working prompts to your custom palette
              </span>,
            ]}
          />
        </div>
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now" icon={<Play className="h-5 w-5" />} delay={0.4}>
        <CodeBlock
          code={`# Open the palette
$ ntm palette

# Browse the categories
# Select something interesting
# Try sending it to your test session`}
          showLineNumbers
        />
      </Section>
    </div>
  );
}

// =============================================================================
// USAGE OPTION - How to use the palette
// =============================================================================
function UsageOption({
  number,
  title,
  steps,
  children,
}: {
  number: number;
  title: string;
  steps: React.ReactNode[];
  children?: React.ReactNode;
}) {
  return (
    <div className="min-w-0">
      <h3 className="font-semibold text-foreground">
        {number}. {title}
      </h3>

      {steps.length > 0 && (
        <ol className="mt-3 space-y-2">
          {steps.map((step, i) => (
            <li key={i} className="grid grid-cols-[2rem_minmax(0,1fr)] leading-relaxed">
              <span aria-hidden="true" className="font-mono text-sm leading-[inherit] text-primary">
                {i + 1}
              </span>
              <span className="text-secondary-foreground [overflow-wrap:anywhere]">{step}</span>
            </li>
          ))}
        </ol>
      )}

      {children}
    </div>
  );
}

// =============================================================================
// EXAMPLE PROMPT - Display an example prompt
// =============================================================================
function ExamplePrompt({ title, prompt }: { title: string; prompt: string }) {
  return (
    <div>
      <h3 className="mb-3 font-semibold text-foreground">{title}</h3>
      <CodeBlock code={prompt} />
    </div>
  );
}

// =============================================================================
// INTERACTIVE PALETTE BROWSER - VS Code / Spotlight-style command palette
// =============================================================================

interface PaletteCommand {
  id: string;
  title: string;
  description: string;
  category: string;
  shortcut: string[];
  params?: string;
  fullText: string;
  starred?: boolean;
}

/** In the order the list shows them. */
const PALETTE_GROUPS = [
  "Session Management",
  "Agent Control",
  "Window Layout",
  "Monitoring",
  "Configuration",
  "Quick Actions",
];

const PALETTE_COMMANDS: PaletteCommand[] = [
  // Session Management
  {
    id: "new-session",
    title: "New Session",
    description: "Scaffold a brand-new project and start a tmux session for it",
    category: "Session Management",
    shortcut: ["Ctrl", "B", "N"],
    params: "<project>",
    fullText:
      "ntm new <project>\nAlias of ntm quick: scaffold a brand-new project under projects_base\n(git init, VSCode settings, Claude config) and start a detached tmux\nsession for it. Fails if the directory already exists.\n\nOptions:\n  --no-git       Skip git initialization\n  --no-session   Scaffold only, no tmux session\n  -t <template>  Project template: go, python, node, rust",
  },
  {
    id: "attach-session",
    title: "Attach Session",
    description: "Reconnect to an existing NTM session by name",
    category: "Session Management",
    shortcut: ["Ctrl", "B", "A"],
    fullText:
      "ntm attach <session>\nRe-attach to a running NTM session (alias: ntm a). Inside tmux it\nswitches to that session instead. Agents keep working while you\nare detached.",
  },
  {
    id: "kill-session",
    title: "Kill Session",
    description: "Terminate a session and all its agents",
    category: "Session Management",
    shortcut: ["Ctrl", "B", "K"],
    fullText:
      "ntm kill <session>\nKill a tmux session and all its panes (asks for confirmation).\n\nOptions:\n  --force        Skip confirmation\n  --summarize    Generate a session summary before killing\n  --pane <n>     Remove only one pane; the session survives",
  },
  {
    id: "list-sessions",
    title: "List Sessions",
    description: "Show all active NTM sessions and their status",
    category: "Session Management",
    shortcut: ["Ctrl", "B", "L"],
    fullText:
      "ntm ls\nDisplay all running tmux sessions with:\n- Session name (plus project and label for labeled sessions)\n- Window count\n- Attached or detached state\n- Agent counts by type (e.g. 2 CC, 1 COD, 1 AGY)",
  },
  // Agent Control
  {
    id: "send-prompt",
    title: "Send to Agents",
    description: "Broadcast a prompt to all agents in the session",
    category: "Agent Control",
    shortcut: ["Ctrl", "B", "S"],
    params: "<session> <prompt>",
    fullText:
      "ntm send <session> <prompt>\nBroadcast a prompt to all active agent panes simultaneously.\nAgents receive the prompt and begin processing in parallel.\n\nOptions:\n  --pane <n>     Send to one specific pane\n  --file <path>  Send contents of a file as prompt\n  --batch <file> Send several prompts from a file, in order\n  --delay <dur>  Wait between batch prompts (e.g. 5s)",
    starred: true,
  },
  {
    id: "pause-agents",
    title: "Interrupt All Agents",
    description: "Send Ctrl+C to every agent pane so you can review before they continue",
    category: "Agent Control",
    shortcut: ["Ctrl", "B", "P"],
    fullText:
      "ntm interrupt <session>\nSend an interrupt signal (Ctrl+C) to all agent panes in a session.\nUser panes are not affected. Useful for reviewing output before\nagents proceed.\n\nOptions:\n  --tag <tag>    Only interrupt panes with this tag",
  },
  {
    id: "resume-agents",
    title: "Resume From Handoff",
    description: "Pick up a session from its latest handoff notes",
    category: "Agent Control",
    shortcut: ["Ctrl", "B", "R"],
    fullText:
      "ntm resume <session>\nResume work from the most recent handoff for a session\n(goal, decisions, blockers, next steps).\n\nOptions:\n  --inject       Inject the context into the existing session\n  --spawn --cc=2 Resume and spawn fresh agents with the context",
  },
  // Window Layout
  {
    id: "layout-wide",
    title: "Dashboard Overlay",
    description: "Float the NTM dashboard over your agent panes",
    category: "Window Layout",
    shortcut: ["Ctrl", "B", "W"],
    fullText:
      "ntm overlay <session>\nOpen the NTM dashboard in a tmux popup that floats over your\nagent panes. Press Escape to dismiss, or Enter on a pane to\ndismiss and zoom into it.\n\nOptions:\n  --bind-key F12  Also set F12 as a toggle key",
  },
  {
    id: "layout-tiled",
    title: "Tiled View",
    description: "Unzoom and tile every pane for equal visibility",
    category: "Window Layout",
    shortcut: ["Ctrl", "B", "T"],
    fullText:
      "ntm view <session>\nUnzoom any zoomed panes, apply the tiled layout to all windows,\nand attach to the session (alias: ntm tile).\n\nBest for 4+ agents when you want equal visibility.",
  },
  {
    id: "layout-focus",
    title: "Zoom Pane",
    description: "Maximize one agent pane; run again to pick another",
    category: "Window Layout",
    shortcut: ["Ctrl", "B", "F"],
    fullText:
      "ntm zoom <session> [pane]\nZoom a single pane and attach to it. Give a pane index (0), an\nagent type (cc) or omit it for a pane selector.\n\nExamples:\n  ntm zoom myproject 0\n  ntm zoom myproject cc",
    starred: true,
  },
  // Monitoring
  {
    id: "status-overview",
    title: "Status Overview",
    description: "Detailed view of a session's panes, agents, and bead assignments",
    category: "Monitoring",
    shortcut: ["Ctrl", "B", "D"],
    fullText:
      "ntm status <session>\nShow detailed information about a session:\n- All panes with their titles and current commands\n- Agent type counts\n- Session directory\n- Bead assignments (with --assignments)\n\nOptions:\n  --watch        Refresh continuously",
    starred: true,
  },
  {
    id: "tail-logs",
    title: "Tail Logs",
    description: "Aggregate recent agent output with filtering",
    category: "Monitoring",
    shortcut: ["Ctrl", "B", "G"],
    params: "--filter <pattern>",
    fullText:
      "ntm logs <session>\nAggregate recent output from all agent panes.\n\nOptions:\n  --panes <list>  Only these pane indices (e.g. 1,2)\n  --filter <re>   Filter lines by regex\n  --follow        Stream new lines continuously\n  --aggregate     Interleaved view with [type:pane] prefixes",
  },
  {
    id: "agent-diff",
    title: "Agent Diff",
    description: "Compare the output of two agent panes",
    category: "Monitoring",
    shortcut: ["Ctrl", "B", "I"],
    fullText:
      "ntm diff [session] <pane1> <pane2>\nCompare two agent panes' output to see how their approaches differ.\nPanes can be given by index (1) or title (cc_1). For files agents\nchanged, use ntm changes.\n\nOptions:\n  --unified      Show a unified diff\n  --code-only    Compare only extracted code blocks",
  },
  // Configuration
  {
    id: "config-agents",
    title: "Edit Config",
    description: "Open ntm's config.toml to change defaults like pane count",
    category: "Configuration",
    shortcut: ["Ctrl", "Shift", "A"],
    fullText:
      "ntm config edit\nOpen ~/.config/ntm/config.toml in $EDITOR. The default pane count\nfor ntm create is [tmux] default_panes; spawn counts are set per\ncommand (--cc=2 --cod=1) or with recipes (ntm spawn myproject -r full-stack).\n\nRelated:\n  ntm config show   Print the effective configuration\n  ntm config path   Print the config file path",
  },
  {
    id: "config-theme",
    title: "Set Theme",
    description: "Switch the NTM color theme and pane styling",
    category: "Configuration",
    shortcut: ["Ctrl", "Shift", "T"],
    fullText:
      'theme = "<name>" in ~/.config/ntm/config.toml\nSwitch the NTM visual theme (or set NTM_THEME for one shell).\n\nAvailable themes:\n  auto       Match the terminal background (default)\n  mocha      Catppuccin Mocha (dark)\n  macchiato  Catppuccin Macchiato\n  latte      Catppuccin Latte (light)\n  nord       Nord\n  plain      No colors',
  },
  {
    id: "config-model",
    title: "Set Default Model",
    description: "Choose the default AI model for agent panes",
    category: "Configuration",
    shortcut: ["Ctrl", "Shift", "M"],
    fullText:
      "[models] in ~/.config/ntm/config.toml\nDefault models per agent type: default_claude, default_codex,\ndefault_antigravity, default_pi, and more.\n\nOverride per spawn with N:model:\n  ntm spawn myproject --cc=2:opus --cc=1:sonnet\n  ntm add myproject --cc=1:opus",
  },
  // Quick Actions
  {
    id: "quick-review",
    title: "Quick Code Review",
    description: "Send a code review prompt to the focused agent",
    category: "Quick Actions",
    shortcut: ["Ctrl", "B", "1"],
    fullText:
      'ntm send <session> -t code_review --file <path>\nSend the built-in code_review prompt template to the agents.\nThe prompt covers security, performance, readability, and edge cases.\n\nPalette alternative: open `ntm palette` and pick "Fresh Review"',
    starred: true,
  },
  {
    id: "quick-test",
    title: "Quick Test Gen",
    description: "Generate tests for the current file in focus",
    category: "Quick Actions",
    shortcut: ["Ctrl", "B", "2"],
    fullText:
      'ntm send <session> -t test --file <path>\nSend the built-in test prompt template so the agents write\ncomprehensive tests using the project\'s testing framework conventions.\n\nPalette alternative: open `ntm palette` and pick "Create Tests"',
  },
  {
    id: "quick-fix",
    title: "Quick Bug Fix",
    description: "Analyze and fix the most recent error in the terminal",
    category: "Quick Actions",
    shortcut: ["Ctrl", "B", "3"],
    fullText:
      'ntm send <session> -t fix --var issue="<error>" --file <path>\nSend the built-in fix template with the error text. The agent will\ntrace the error, identify root cause, and suggest a fix.\n(Pipe a log in instead: cat error.log | ntm send <session> --cc)\n\nPalette alternative: open `ntm palette` and pick "Fix Bug"',
  },
  {
    id: "quick-docs",
    title: "Quick Documentation",
    description: "Generate docs for the current module or function",
    category: "Quick Actions",
    shortcut: ["Ctrl", "B", "4"],
    fullText:
      'ntm send <session> -t document --file <path>\nSend the built-in document template so the agents add\ndoc comments, function descriptions, and usage examples.\n\nThe shipped palette has no inline-docs prompt; add your own to\ncommand_palette.md if you use this often.',
  },
];

// ---------------------------------------------------------------------------
// Fuzzy-search helpers
// ---------------------------------------------------------------------------

interface FuzzyMatch {
  command: PaletteCommand;
  score: number;
  matchedIndices: number[];
}

function fuzzyMatch(query: string, text: string): { score: number; indices: number[] } {
  const lowerQuery = query.toLowerCase();
  const lowerText = text.toLowerCase();
  let qi = 0;
  let score = 0;
  const indices: number[] = [];
  let prevMatchIdx = -2;

  for (let ti = 0; ti < lowerText.length && qi < lowerQuery.length; ti++) {
    if (lowerText[ti] === lowerQuery[qi]) {
      indices.push(ti);
      score += 1;
      // Bonus for consecutive characters
      if (ti === prevMatchIdx + 1) {
        score += 2;
      }
      // Bonus for matching at word boundaries
      if (ti === 0 || lowerText[ti - 1] === " " || lowerText[ti - 1] === "-") {
        score += 3;
      }
      prevMatchIdx = ti;
      qi++;
    }
  }

  if (qi < lowerQuery.length) {
    return { score: 0, indices: [] };
  }

  return { score, indices };
}

function searchCommands(query: string, commands: PaletteCommand[]): FuzzyMatch[] {
  if (!query.trim()) return commands.map((c) => ({ command: c, score: 1, matchedIndices: [] }));

  const results: FuzzyMatch[] = [];
  for (const cmd of commands) {
    const titleMatch = fuzzyMatch(query, cmd.title);
    const descMatch = fuzzyMatch(query, cmd.description);
    const catMatch = fuzzyMatch(query, cmd.category);
    const bestScore = Math.max(titleMatch.score * 2, descMatch.score, catMatch.score);
    if (bestScore > 0) {
      const bestIndices =
        titleMatch.score * 2 >= descMatch.score && titleMatch.score * 2 >= catMatch.score
          ? titleMatch.indices
          : descMatch.score >= catMatch.score
            ? descMatch.indices
            : catMatch.indices;
      results.push({ command: cmd, score: bestScore, matchedIndices: bestIndices });
    }
  }
  results.sort((a, b) => b.score - a.score);
  return results;
}

// ---------------------------------------------------------------------------
// Highlighted text renderer
// ---------------------------------------------------------------------------
function HighlightedText({ text, indices }: { text: string; indices: number[] }) {
  if (indices.length === 0) return <>{text}</>;
  const indexSet = new Set(indices);
  return (
    <>
      {text.split("").map((char, i) =>
        indexSet.has(i) ? (
          <span key={i} className="text-primary font-semibold">
            {char}
          </span>
        ) : (
          <span key={i}>{char}</span>
        ),
      )}
    </>
  );
}

// ---------------------------------------------------------------------------
// Keybinding pill
// ---------------------------------------------------------------------------
function Kbd({ children }: { children: string }) {
  return (
    <kbd className="rounded-sm border border-border bg-muted px-1.5 font-mono text-xs leading-5 text-secondary-foreground">
      {children}
    </kbd>
  );
}

function KeyCombo({ keys }: { keys: string[] }) {
  return (
    <span className="flex items-center gap-1">
      {keys.map((key, i) => (
        <Kbd key={i}>{key}</Kbd>
      ))}
    </span>
  );
}

// ---------------------------------------------------------------------------
// Mini terminal
// ---------------------------------------------------------------------------
function MiniTerminal({ lines, isTyping }: { lines: string[]; isTyping: boolean }) {
  return (
    <div className="bg-background px-4 py-3 font-mono text-xs leading-relaxed text-muted-foreground">
      {lines.map((line, i) => (
        <div key={i}>
          {line.startsWith("$") ? (
            <>
              <span className="text-green">$</span>
              <span className="text-foreground">{line.slice(1)}</span>
            </>
          ) : line.startsWith("!") ? (
            <span className="text-green">{line.slice(1)}</span>
          ) : (
            line
          )}
        </div>
      ))}
      {isTyping && <span className="inline-block h-3.5 w-1.5 bg-primary" />}
    </div>
  );
}

// ---------------------------------------------------------------------------
// INTERACTIVE PALETTE BROWSER (main component)
// ---------------------------------------------------------------------------
function InteractivePaletteBrowser() {
  const [searchQuery, setSearchQuery] = useState("");
  const [selectedIndex, setSelectedIndex] = useState(0);
  const [activeCommand, setActiveCommand] = useState<PaletteCommand | null>(null);
  const [copied, setCopied] = useState(false);
  const [sent, setSent] = useState(false);
  const [paletteOpen, setPaletteOpen] = useState(true);
  const [recentIds, setRecentIds] = useState<string[]>(() => [
    "send-prompt",
    "status-overview",
    "quick-review",
  ]);
  const [terminalLines, setTerminalLines] = useState<string[]>([
    "$ ntm palette",
    "> Loading command palette...",
    "> 20 commands loaded across 6 categories",
    "",
  ]);
  const [isTerminalTyping, setIsTerminalTyping] = useState(false);
  const [activeCategoryFilter, setActiveCategoryFilter] = useState<string | null>(null);

  const searchInputRef = useRef<HTMLInputElement>(null);
  const listContainerRef = useRef<HTMLDivElement>(null);
  const copiedTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const sentTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const typingTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  // Cleanup timers
  useEffect(() => {
    return () => {
      if (copiedTimerRef.current) clearTimeout(copiedTimerRef.current);
      if (sentTimerRef.current) clearTimeout(sentTimerRef.current);
      if (typingTimerRef.current) clearTimeout(typingTimerRef.current);
    };
  }, []);

  // Pre-filter by category, then fuzzy search
  const filteredResults = useMemo(() => {
    let pool = PALETTE_COMMANDS;
    if (activeCategoryFilter) {
      pool = pool.filter((c) => c.category === activeCategoryFilter);
    }
    return searchCommands(searchQuery, pool);
  }, [searchQuery, activeCategoryFilter]);

  // Group filtered results by category
  const groupedResults = useMemo(() => {
    const groups: Record<string, FuzzyMatch[]> = {};
    for (const r of filteredResults) {
      const cat = r.command.category;
      if (!groups[cat]) groups[cat] = [];
      groups[cat].push(r);
    }
    return groups;
  }, [filteredResults]);

  // Flat list for keyboard nav
  const flatResults = useMemo(() => {
    const flat: FuzzyMatch[] = [];
    for (const group of PALETTE_GROUPS) {
      const items = groupedResults[group];
      if (items) flat.push(...items);
    }
    return flat;
  }, [groupedResults]);

  // Clamp selected index
  useEffect(() => {
    if (selectedIndex >= flatResults.length) {
      const clamped = Math.max(0, flatResults.length - 1);
      setTimeout(() => setSelectedIndex(clamped), 0);
    }
  }, [flatResults.length, selectedIndex]);

  const recentCommands = useMemo(() => {
    return recentIds
      .map((id) => PALETTE_COMMANDS.find((c) => c.id === id))
      .filter((c): c is PaletteCommand => c !== undefined);
  }, [recentIds]);

  function selectCommand(cmd: PaletteCommand) {
    setActiveCommand(cmd);
    // Add to recent
    setRecentIds((prev) => {
      const next = [cmd.id, ...prev.filter((id) => id !== cmd.id)];
      return next.slice(0, 5);
    });
    // Terminal feedback
    setIsTerminalTyping(true);
    setTerminalLines((prev) => [
      ...prev.slice(-4),
      `> Selected: ${cmd.title}`,
      `> Category: ${cmd.category}`,
      `> ${cmd.description}`,
      "",
    ]);
    if (typingTimerRef.current) clearTimeout(typingTimerRef.current);
    typingTimerRef.current = setTimeout(() => {
      setIsTerminalTyping(false);
      typingTimerRef.current = null;
    }, 800);
  }

  function handleKeyDown(e: React.KeyboardEvent) {
    if (e.key === "ArrowDown") {
      e.preventDefault();
      setSelectedIndex((i) => Math.min(i + 1, flatResults.length - 1));
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      setSelectedIndex((i) => Math.max(i - 1, 0));
    } else if (e.key === "Enter") {
      e.preventDefault();
      const match = flatResults[selectedIndex];
      if (match) selectCommand(match.command);
    } else if (e.key === "Escape") {
      if (activeCommand) {
        setActiveCommand(null);
      } else if (searchQuery) {
        setSearchQuery("");
      }
    }
  }

  async function handleCopy() {
    if (!activeCommand) return;
    const ok = await copyTextToClipboard(activeCommand.fullText);
    if (!ok) return;
    setCopied(true);
    if (copiedTimerRef.current) clearTimeout(copiedTimerRef.current);
    copiedTimerRef.current = setTimeout(() => {
      setCopied(false);
      copiedTimerRef.current = null;
    }, 1500);
    setTerminalLines((prev) => [...prev.slice(-4), "!  Copied to clipboard", ""]);
  }

  function handleSend() {
    if (!activeCommand) return;
    setSent(true);
    if (sentTimerRef.current) clearTimeout(sentTimerRef.current);
    sentTimerRef.current = setTimeout(() => {
      setSent(false);
      sentTimerRef.current = null;
    }, 1500);
    setTerminalLines((prev) => [
      ...prev.slice(-4),
      `> Enter → target: All agents (key 1)`,
      "> Sent to 3 agents",
      "!  All agents received prompt",
      "",
    ]);
  }

  // Compute global index offsets per group for highlighting
  const groupOffsets = useMemo(() => {
    const offsets: number[] = [];
    let offset = 0;
    for (const group of PALETTE_GROUPS) {
      offsets.push(offset);
      const items = groupedResults[group];
      if (items) offset += items.length;
    }
    return offsets;
  }, [groupedResults]);

  return (
    <div className="space-y-3">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <button
          type="button"
          onClick={() => setPaletteOpen(!paletteOpen)}
          className="flex min-h-11 items-center gap-3 rounded-md border border-border px-4 text-sm font-semibold text-foreground transition-colors hover:bg-muted"
        >
          {paletteOpen ? "Close" : "Open"} Command Palette
          <KeyCombo keys={["Ctrl", "K"]} />
        </button>
        <span className="text-sm text-muted-foreground">
          {PALETTE_COMMANDS.length} commands available
        </span>
      </div>

      {paletteOpen && (
        <div className="overflow-hidden rounded-lg border border-border bg-card">
          {/* Search bar */}
          <div className="flex items-center gap-3 border-b border-border px-4">
            <Search aria-hidden="true" className="h-4 w-4 shrink-0 text-muted-foreground" />
            <input
              ref={searchInputRef}
              type="text"
              aria-label="Search commands"
              value={searchQuery}
              onChange={(e) => {
                setSearchQuery(e.target.value);
                setSelectedIndex(0);
                setActiveCommand(null);
              }}
              onKeyDown={handleKeyDown}
              placeholder="Search commands... (type to filter)"
              className="h-12 min-w-0 flex-1 bg-transparent text-base text-foreground placeholder:text-muted-foreground sm:text-sm"
            />
            {searchQuery && (
              <button
                type="button"
                aria-label="Clear search"
                onClick={() => {
                  setSearchQuery("");
                  setSelectedIndex(0);
                  searchInputRef.current?.focus();
                }}
                className="flex h-11 w-11 items-center justify-center text-muted-foreground transition-colors hover:text-foreground"
              >
                <X className="h-4 w-4" />
              </button>
            )}
            <span className="hidden items-center gap-1.5 text-xs text-muted-foreground sm:flex">
              <Kbd>Enter</Kbd> select
            </span>
          </div>

          {/* Category filter */}
          <div className="flex gap-x-4 overflow-x-auto border-b border-border px-4 sm:flex-wrap">
            {[null, ...PALETTE_GROUPS].map((group) => (
              <button
                key={group ?? "all"}
                type="button"
                aria-pressed={activeCategoryFilter === group}
                onClick={() => {
                  setActiveCategoryFilter(activeCategoryFilter === group ? null : group);
                  setSelectedIndex(0);
                }}
                className={cn(
                  "min-h-11 shrink-0 text-sm font-medium transition-colors focus-visible:-outline-offset-2",
                  activeCategoryFilter === group
                    ? "text-primary"
                    : "text-muted-foreground hover:text-foreground",
                )}
              >
                {group ?? "All"}
              </button>
            ))}
          </div>

          <div className="flex flex-col lg:max-h-[600px] lg:min-h-[420px] lg:flex-row">
            {/* Command list */}
            <div
              ref={listContainerRef}
              className="h-80 min-w-0 overflow-y-auto border-b border-border p-2 lg:h-auto lg:max-w-[420px] lg:flex-1 lg:border-b-0 lg:border-r"
            >
              {!searchQuery && !activeCategoryFilter && recentCommands.length > 0 && (
                <div className="mb-2 border-b border-border pb-2">
                  <p className="px-2 py-1.5 text-sm text-muted-foreground">Recently Used</p>
                  {recentCommands.map((cmd) => (
                    <button
                      key={`recent-${cmd.id}`}
                      type="button"
                      onClick={() => selectCommand(cmd)}
                      className={cn(
                        "flex min-h-11 w-full items-center justify-between gap-3 rounded-md px-2 text-left text-sm font-medium transition-colors focus-visible:-outline-offset-2",
                        activeCommand?.id === cmd.id
                          ? "bg-muted text-primary"
                          : "text-foreground hover:bg-muted",
                      )}
                    >
                      <span className="truncate">{cmd.title}</span>
                      <KeyCombo keys={cmd.shortcut} />
                    </button>
                  ))}
                </div>
              )}

              {PALETTE_GROUPS.map((group, groupIdx) => {
                const items = groupedResults[group];
                if (!items || items.length === 0) return null;
                return (
                  <div key={group} className="mb-2">
                    <p className="px-2 py-1.5 text-sm text-muted-foreground">
                      {group} <span className="font-mono text-xs">{items.length}</span>
                    </p>
                    {items.map((match, itemIdx) => {
                      const currentGlobalIdx = groupOffsets[groupIdx] + itemIdx;
                      const isSelected = currentGlobalIdx === selectedIndex;
                      const isActive = activeCommand?.id === match.command.id;
                      return (
                        <button
                          key={match.command.id}
                          type="button"
                          onClick={() => {
                            selectCommand(match.command);
                            setSelectedIndex(currentGlobalIdx);
                          }}
                          className={cn(
                            "flex w-full items-start gap-3 rounded-md px-2 py-2 text-left transition-colors focus-visible:-outline-offset-2",
                            isActive || isSelected ? "bg-muted" : "hover:bg-muted",
                          )}
                        >
                          <span className="min-w-0 flex-1">
                            <span className="flex flex-wrap items-center gap-x-2">
                              <span
                                className={cn(
                                  "text-sm font-medium",
                                  isActive ? "text-primary" : "text-foreground",
                                )}
                              >
                                {searchQuery ? (
                                  <HighlightedText
                                    text={match.command.title}
                                    indices={fuzzyMatch(searchQuery, match.command.title).indices}
                                  />
                                ) : (
                                  match.command.title
                                )}
                              </span>
                              {match.command.starred && (
                                <Star
                                  aria-label="Starred"
                                  className="h-3 w-3 shrink-0 fill-current text-muted-foreground"
                                />
                              )}
                              {match.command.params && (
                                <span className="max-w-full break-words font-mono text-xs text-muted-foreground">
                                  {match.command.params}
                                </span>
                              )}
                            </span>
                            <span className="block truncate text-xs leading-5 text-muted-foreground">
                              {match.command.description}
                            </span>
                          </span>
                          <KeyCombo keys={match.command.shortcut} />
                        </button>
                      );
                    })}
                  </div>
                );
              })}

              {flatResults.length === 0 && (
                <div className="px-2 py-8 text-sm text-muted-foreground">
                  <p className="text-foreground">No commands match &quot;{searchQuery}&quot;</p>
                  <p className="mt-1">Try a different search term</p>
                </div>
              )}
            </div>

            {/* Command detail / preview panel */}
            <div className="flex min-w-0 flex-col max-lg:max-h-[420px] lg:flex-1">
              {activeCommand ? (
                <>
                  <div className="px-4 pt-4">
                    <p className="flex flex-wrap items-center gap-x-2 text-sm text-muted-foreground">
                      {activeCommand.category}
                      {activeCommand.starred && (
                        <Star aria-label="Starred" className="h-3 w-3 fill-current" />
                      )}
                    </p>
                    <h3 className="font-semibold text-foreground">{activeCommand.title}</h3>
                    <p className="mt-1 text-sm text-muted-foreground">
                      {activeCommand.description}
                    </p>
                    <p className="mt-3 flex items-center gap-2 text-sm text-muted-foreground">
                      Shortcut: <KeyCombo keys={activeCommand.shortcut} />
                    </p>
                  </div>

                  <div
                    tabIndex={0}
                    role="region"
                    aria-label="Execution Preview"
                    className="mt-4 flex-1 overflow-auto border-y border-border bg-background px-4 py-3 focus-visible:-outline-offset-2"
                  >
                    <p className="mb-2 text-sm text-muted-foreground">Execution Preview</p>
                    <pre className="whitespace-pre-wrap font-mono text-xs leading-relaxed text-foreground">
                      {activeCommand.fullText}
                    </pre>
                    {activeCommand.params && (
                      <p className="mt-3 text-sm text-muted-foreground">
                        Accepts parameter:{" "}
                        <code className="font-mono text-xs text-foreground">
                          {activeCommand.params}
                        </code>
                      </p>
                    )}
                  </div>

                  <div className="flex gap-2 p-4">
                    <button
                      type="button"
                      onClick={handleSend}
                      className="flex min-h-11 flex-1 items-center justify-center gap-2 rounded-md bg-primary px-4 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90"
                    >
                      {sent ? <Check className="h-4 w-4" /> : <Send className="h-4 w-4" />}
                      {sent ? "Sent to All Agents" : "Send to All Agents"}
                    </button>
                    <button
                      type="button"
                      onClick={handleCopy}
                      className="flex min-h-11 items-center gap-2 rounded-md border border-border px-4 text-sm font-semibold text-foreground transition-colors hover:bg-muted"
                    >
                      {copied ? (
                        <Check className="h-4 w-4 text-green" />
                      ) : (
                        <Copy className="h-4 w-4" />
                      )}
                      {copied ? "Copied" : "Copy"}
                    </button>
                  </div>
                </>
              ) : (
                <div className="p-4 text-sm text-muted-foreground">
                  <p className="font-medium text-foreground">Select a command to preview</p>
                  <p className="mt-1">Use arrow keys or click to browse</p>
                  <div className="mt-4 flex flex-wrap items-center gap-x-4 gap-y-2 text-xs">
                    <span className="flex items-center gap-1.5">
                      <Kbd>↑</Kbd>
                      <Kbd>↓</Kbd> navigate
                    </span>
                    <span className="flex items-center gap-1.5">
                      <Kbd>Enter</Kbd> select
                    </span>
                    <span className="flex items-center gap-1.5">
                      <Kbd>Esc</Kbd> back
                    </span>
                  </div>
                </div>
              )}
            </div>
          </div>

          <div className="border-t border-border">
            <MiniTerminal lines={terminalLines} isTyping={isTerminalTyping} />
          </div>

          {/* Status bar */}
          <div className="flex flex-wrap justify-between gap-x-4 gap-y-1 border-t border-border px-4 py-2 font-mono text-xs text-muted-foreground">
            <span>{PALETTE_GROUPS.length} categories</span>
            <span>
              {flatResults.length} / {PALETTE_COMMANDS.length} commands
            </span>
            <span>{PALETTE_COMMANDS.filter((c) => c.starred).length} starred</span>
            <span>ntm v2.4.0</span>
          </div>
        </div>
      )}
    </div>
  );
}
