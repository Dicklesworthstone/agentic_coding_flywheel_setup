"use client";

import {
  ArrowRight,
  Bug,
  Check,
  ChevronRight,
  Clock,
  Code2,
  Command,
  Copy,
  CornerDownLeft,
  FileText,
  FolderOpen,
  Hash,
  Keyboard,
  Layers,
  Lightbulb,
  Monitor,
  Palette,
  Play,
  Search,
  Send,
  Settings,
  Sparkles,
  Star,
  Terminal,
  TestTube,
  X,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { AnimatePresence, motion, useInView } from "@/components/motion";
import { copyTextToClipboard } from "@/lib/utils";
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

        <div className="mt-8 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <CategoryCard
            icon={<Layers className="h-5 w-5" />}
            title="Analysis & Review"
            items={["Fresh review", "Check other agents' work", "Apply UBS"]}
            gradient="from-violet-500/20 to-purple-500/20"
            delay={0.1}
          />
          <CategoryCard
            icon={<Code2 className="h-5 w-5" />}
            title="Coding & Development"
            items={["Fix bug", "Create tests", "Build UI/UX"]}
            gradient="from-sky-500/20 to-blue-500/20"
            delay={0.2}
          />
          <CategoryCard
            icon={<TestTube className="h-5 w-5" />}
            title="Planning & Workflow"
            items={["Turn plan into beads", "Use BV", "Next bead"]}
            gradient="from-emerald-500/20 to-teal-500/20"
            delay={0.3}
          />
          <CategoryCard
            icon={<FileText className="h-5 w-5" />}
            title="Documentation"
            items={["Improve README", "Revise README", "Add missing features to README"]}
            gradient="from-amber-500/20 to-orange-500/20"
            delay={0.4}
          />
          <CategoryCard
            icon={<Bug className="h-5 w-5" />}
            title="Agent Coordination"
            items={["Default new agent", "Check and respond to mail", "Introduce to fellow agents"]}
            gradient="from-red-500/20 to-rose-500/20"
            delay={0.5}
          />
        </div>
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
            <p className="mt-3 text-white/60">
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
      <Section title="Example Prompts" icon={<Sparkles className="h-5 w-5" />} delay={0.25}>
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
            gradient="from-sky-500/20 to-blue-500/20"
          />

          <ExamplePrompt
            title="Architecture Analysis"
            prompt={`Analyze the architecture of this codebase:
1. Identify the main components
2. Map the data flow
3. Note any anti-patterns
4. Suggest improvements

Create a simple diagram if helpful.`}
            gradient="from-violet-500/20 to-purple-500/20"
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
// CATEGORY CARD - Display a palette category
// =============================================================================
function CategoryCard({
  icon,
  title,
  items,
  gradient,
  delay,
}: {
  icon: React.ReactNode;
  title: string;
  items: string[];
  gradient: string;
  delay: number;
}) {
  return (
    <motion.div
      initial={{ opacity: 0, y: 20 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ delay }}
      whileHover={{ y: -4, scale: 1.02 }}
      className={`relative rounded-2xl border border-white/[0.08] bg-gradient-to-br ${gradient} p-5 backdrop-blur-xl transition duration-500 hover:border-white/[0.15]`}
    >
      <div className="flex items-center gap-3 mb-4">
        <div className="text-white">{icon}</div>
        <h3 className="font-bold text-white">{title}</h3>
      </div>
      <ul className="space-y-2">
        {items.map((item, i) => (
          <li key={i} className="text-sm text-white/60 flex items-center gap-2">
            <div className="h-1 w-1 rounded-full bg-white/40" />
            {item}
          </li>
        ))}
      </ul>
    </motion.div>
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
    <motion.div
      initial={{ opacity: 0, x: -20 }}
      animate={{ opacity: 1, x: 0 }}
      className="min-w-0 border-t border-white/10 py-6 first:border-t-0 first:pt-0"
    >
      <div className="flex items-center gap-4 mb-4">
        <div className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg border border-violet-300/20 bg-violet-300/10 font-mono font-semibold text-violet-200">
          {number}
        </div>
        <h3 className="text-lg font-semibold text-white">
          {title}
        </h3>
      </div>

      {steps.length > 0 && (
        <ol className="space-y-3 sm:ml-14">
          {steps.map((step, i) => (
            <li
              key={i}
              className="flex items-start gap-3 leading-relaxed text-zinc-300"
            >
              <span aria-hidden="true" className="shrink-0 font-mono text-violet-300">{i + 1}.</span>
              <span className="min-w-0 [overflow-wrap:anywhere]">{step}</span>
            </li>
          ))}
        </ol>
      )}

      {children}
    </motion.div>
  );
}

// =============================================================================
// EXAMPLE PROMPT - Display an example prompt
// =============================================================================
function ExamplePrompt({
  title,
  prompt,
  gradient,
}: {
  title: string;
  prompt: string;
  gradient: string;
}) {
  return (
    <motion.div
      initial={{ opacity: 0, y: 10 }}
      animate={{ opacity: 1, y: 0 }}
      whileHover={{ y: -4, scale: 1.02 }}
      className={`group relative rounded-2xl border border-white/[0.08] bg-gradient-to-br ${gradient} overflow-hidden transition duration-300 hover:border-white/[0.15] hover:shadow-lg hover:shadow-primary/10`}
    >
      <div className="p-4 border-b border-white/[0.08] bg-black/20 group-hover:bg-black/30 transition-colors">
        <h3 className="font-bold text-white group-hover:text-primary transition-colors">{title}</h3>
      </div>
      <div className="p-4">
        <pre className="text-sm text-white/80 whitespace-pre-wrap font-mono group-hover:text-white/90 transition-colors">
          {prompt}
        </pre>
      </div>
    </motion.div>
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

interface PaletteGroup {
  name: string;
  icon: React.ReactNode;
  color: string;
  gradient: string;
  badgeBg: string;
  badgeText: string;
}

const PALETTE_GROUPS: PaletteGroup[] = [
  {
    name: "Session Management",
    icon: <Terminal className="h-3.5 w-3.5" />,
    color: "emerald",
    gradient: "from-emerald-500/20 to-teal-500/20",
    badgeBg: "bg-emerald-500/20",
    badgeText: "text-emerald-400",
  },
  {
    name: "Agent Control",
    icon: <Zap className="h-3.5 w-3.5" />,
    color: "violet",
    gradient: "from-violet-500/20 to-purple-500/20",
    badgeBg: "bg-violet-500/20",
    badgeText: "text-violet-400",
  },
  {
    name: "Window Layout",
    icon: <Monitor className="h-3.5 w-3.5" />,
    color: "sky",
    gradient: "from-sky-500/20 to-blue-500/20",
    badgeBg: "bg-sky-500/20",
    badgeText: "text-sky-400",
  },
  {
    name: "Monitoring",
    icon: <Bug className="h-3.5 w-3.5" />,
    color: "amber",
    gradient: "from-amber-500/20 to-orange-500/20",
    badgeBg: "bg-amber-500/20",
    badgeText: "text-amber-400",
  },
  {
    name: "Configuration",
    icon: <Settings className="h-3.5 w-3.5" />,
    color: "red",
    gradient: "from-red-500/20 to-rose-500/20",
    badgeBg: "bg-red-500/20",
    badgeText: "text-red-400",
  },
  {
    name: "Quick Actions",
    icon: <Sparkles className="h-3.5 w-3.5" />,
    color: "cyan",
    gradient: "from-cyan-500/20 to-sky-500/20",
    badgeBg: "bg-cyan-500/20",
    badgeText: "text-cyan-400",
  },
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
function KeyCombo({ keys }: { keys: string[] }) {
  return (
    <div className="flex items-center gap-0.5">
      {keys.map((key, i) => (
        <span key={i} className="flex items-center gap-0.5">
          {i > 0 && <span className="text-muted-foreground text-xs mx-0.5">+</span>}
          <kbd className="inline-flex h-5 min-w-[20px] items-center justify-center rounded border border-white/[0.12] bg-white/[0.06] px-1.5 font-mono text-xs font-medium text-white/80 shadow-sm">
            {key}
          </kbd>
        </span>
      ))}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Mini terminal
// ---------------------------------------------------------------------------
function MiniTerminal({ lines, isTyping }: { lines: string[]; isTyping: boolean }) {
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { amount: 0.15 });
  return (
    <div ref={ref} className="rounded-lg border border-white/[0.08] bg-black/40 overflow-hidden">
      <div className="flex items-center gap-1.5 border-b border-white/[0.06] bg-black/30 px-3 py-1.5">
        <div className="h-2 w-2 rounded-full bg-red-400/60" />
        <div className="h-2 w-2 rounded-full bg-yellow-400/60" />
        <div className="h-2 w-2 rounded-full bg-green-400/60" />
        <span className="ml-2 text-xs text-muted-foreground font-mono">ntm palette</span>
      </div>
      <div className="p-3 font-mono text-xs leading-relaxed">
        {lines.map((line, i) => (
          <div key={i} className="text-white/60">
            {line.startsWith("$") ? (
              <>
                <span className="text-emerald-400">$</span>
                <span className="text-white/80">{line.slice(1)}</span>
              </>
            ) : line.startsWith(">") ? (
              <span className="text-sky-400">{line}</span>
            ) : line.startsWith("!") ? (
              <span className="text-amber-400">{line.slice(1)}</span>
            ) : (
              line
            )}
          </div>
        ))}
        {isTyping && (
          <motion.span
            animate={inView ? { opacity: [1, 0] } : { opacity: 1 }}
            transition={
              inView
                ? { duration: 0.8, repeat: Infinity, repeatType: "reverse" }
                : { duration: 0.2 }
            }
            className="inline-block h-3.5 w-1.5 bg-emerald-400/80 ml-0.5"
          />
        )}
      </div>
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
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });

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
      const items = groupedResults[group.name];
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

  const findGroupForCommand = useCallback((cmd: PaletteCommand) => {
    return PALETTE_GROUPS.find((g) => g.name === cmd.category) ?? PALETTE_GROUPS[0];
  }, []);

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
    if (!ok) {
      setTerminalLines((prev) => [...prev.slice(-4), "!  Your browser blocked the copy", ""]);
      return;
    }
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
      const items = groupedResults[group.name];
      if (items) offset += items.length;
    }
    return offsets;
  }, [groupedResults]);

  return (
    <div ref={rootRef} className="space-y-4">
      {/* Palette toggle bar */}
      <motion.div
        initial={{ opacity: 0, y: 12 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ type: "spring", stiffness: 200, damping: 25 }}
        className="flex items-center gap-3"
      >
        <motion.button
          whileHover={{ scale: 1.03 }}
          whileTap={{ scale: 0.97 }}
          transition={{ type: "spring", stiffness: 400, damping: 25 }}
          onClick={() => setPaletteOpen(!paletteOpen)}
          className="flex shrink-0 items-center gap-2 rounded-xl border border-white/[0.1] bg-white/[0.04] px-4 py-2.5 text-sm font-medium text-white/80 hover:bg-white/[0.08] hover:text-white transition-colors backdrop-blur-xl"
        >
          <Command className="h-4 w-4 shrink-0 text-primary" />
          <span className="whitespace-nowrap">{paletteOpen ? "Close" : "Open"} Command Palette</span>
          <div className="ml-2 hidden items-center gap-0.5 sm:flex">
            <kbd className="rounded border border-white/[0.12] bg-white/[0.06] px-1.5 py-0.5 font-mono text-xs text-muted-foreground">
              Ctrl
            </kbd>
            <span className="text-muted-foreground text-xs">+</span>
            <kbd className="rounded border border-white/[0.12] bg-white/[0.06] px-1.5 py-0.5 font-mono text-xs text-muted-foreground">
              K
            </kbd>
          </div>
        </motion.button>
        <span className="text-xs text-muted-foreground">{PALETTE_COMMANDS.length} commands available</span>
      </motion.div>

      <AnimatePresence mode="wait">
        {paletteOpen && (
          <motion.div
            key="palette"
            initial={{ opacity: 0, y: 20, scale: 0.98 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: -10, scale: 0.98 }}
            transition={{ type: "spring", stiffness: 200, damping: 25 }}
            className="rounded-2xl border border-white/[0.08] bg-white/[0.02] backdrop-blur-xl overflow-hidden shadow-2xl shadow-black/40"
          >
            {/* Search bar */}
            <div className="relative border-b border-white/[0.08] bg-black/30">
              <div className="flex items-center gap-3 px-4 py-3">
                <Search className="h-4 w-4 text-muted-foreground shrink-0" />
                <input
                  ref={searchInputRef}
                  type="text"
                  value={searchQuery}
                  onChange={(e) => {
                    setSearchQuery(e.target.value);
                    setSelectedIndex(0);
                    setActiveCommand(null);
                  }}
                  onKeyDown={handleKeyDown}
                  placeholder="Search commands... (type to filter)"
                  aria-label="Search commands"
                  // 16px on phones: iOS zooms the page into smaller fields.
                  className="min-h-11 min-w-0 flex-1 bg-transparent text-base text-white/90 placeholder:text-muted-foreground focus-visible:outline-hidden sm:min-h-0 sm:text-sm"
                />
                {searchQuery && (
                  <motion.button
                    initial={{ opacity: 0, scale: 0.8 }}
                    animate={{ opacity: 1, scale: 1 }}
                    transition={{ type: "spring", stiffness: 200, damping: 25 }}
                    onClick={() => {
                      setSearchQuery("");
                      setSelectedIndex(0);
                      searchInputRef.current?.focus();
                    }}
                    type="button"
                    aria-label="Clear search"
                    className="-my-2 rounded-md p-3.5 text-muted-foreground sm:my-0 sm:p-0.5 hover:text-foreground hover:bg-white/[0.06] transition-colors"
                  >
                    <X className="h-3.5 w-3.5" />
                  </motion.button>
                )}
                <div className="flex items-center gap-1 text-muted-foreground">
                  <kbd className="rounded border border-white/[0.1] bg-white/[0.04] px-1 py-0.5 font-mono text-xs">
                    <CornerDownLeft className="h-2.5 w-2.5" />
                  </kbd>
                  <span className="text-xs">select</span>
                </div>
              </div>

              {/* Category filter pills */}
              <div className="flex gap-1.5 overflow-x-auto px-4 pb-2.5">
                <button
                  onClick={() => {
                    setActiveCategoryFilter(null);
                    setSelectedIndex(0);
                  }}
                  type="button"
                  aria-pressed={activeCategoryFilter === null}
                  className={`min-h-11 min-w-11 shrink-0 rounded-full px-2.5 py-1 text-xs font-medium transition sm:min-h-0 sm:min-w-0 ${
                    activeCategoryFilter === null
                      ? "bg-white/[0.12] text-white"
                      : "bg-white/[0.04] text-muted-foreground hover:bg-white/[0.08] hover:text-foreground"
                  }`}
                >
                  All
                </button>
                {PALETTE_GROUPS.map((group) => (
                  <button
                    key={group.name}
                    type="button"
                    aria-label={group.name}
                    aria-pressed={activeCategoryFilter === group.name}
                    onClick={() => {
                      setActiveCategoryFilter(
                        activeCategoryFilter === group.name ? null : group.name,
                      );
                      setSelectedIndex(0);
                    }}
                    className={`flex min-h-11 min-w-11 shrink-0 items-center justify-center gap-1 rounded-full px-2.5 py-1 text-xs font-medium transition sm:min-h-0 sm:min-w-0 ${
                      activeCategoryFilter === group.name
                        ? `${group.badgeBg} ${group.badgeText}`
                        : "bg-white/[0.04] text-muted-foreground hover:bg-white/[0.08] hover:text-foreground"
                    }`}
                  >
                    {group.icon}
                    <span className="hidden sm:inline">{group.name}</span>
                  </button>
                ))}
              </div>
            </div>

            {/* Main content area */}
            <div className="flex flex-col lg:flex-row min-h-[420px] max-h-[600px]">
              {/* Command list */}
              <div
                ref={listContainerRef}
                className="flex-1 overflow-y-auto border-b border-white/[0.08] lg:border-b-0 lg:border-r lg:max-w-[420px]"
              >
                {/* Recently Used section */}
                {!searchQuery && !activeCategoryFilter && recentCommands.length > 0 && (
                  <div className="px-3 pt-3 pb-1">
                    <div className="flex items-center gap-2 px-2 pb-2">
                      <Clock className="h-3 w-3 text-muted-foreground" />
                      <span className="text-xs font-medium uppercase tracking-wider text-muted-foreground">
                        Recently Used
                      </span>
                    </div>
                    <div className="space-y-0.5">
                      {recentCommands.map((cmd) => {
                        const group = findGroupForCommand(cmd);
                        return (
                          <motion.button
                            key={`recent-${cmd.id}`}
                            whileHover={{ x: 2 }}
                            transition={{ type: "spring", stiffness: 200, damping: 25 }}
                            onClick={() => selectCommand(cmd)}
                            className={`flex min-h-11 w-full items-center gap-2.5 rounded-lg px-2.5 py-2 text-left transition-colors sm:min-h-0 ${
                              activeCommand?.id === cmd.id
                                ? "bg-white/[0.08]"
                                : "hover:bg-white/[0.04]"
                            }`}
                          >
                            <div className={`${group.badgeText}`}>{group.icon}</div>
                            <span className="text-xs font-medium text-white/70 truncate">
                              {cmd.title}
                            </span>
                            <span className="ml-auto">
                              <KeyCombo keys={cmd.shortcut} />
                            </span>
                          </motion.button>
                        );
                      })}
                    </div>
                    <div className="mx-2 my-2 h-px bg-white/[0.06]" />
                  </div>
                )}

                {/* Grouped command list */}
                <div className="px-3 py-2 space-y-1">
                  {PALETTE_GROUPS.map((group, groupIdx) => {
                    const items = groupedResults[group.name];
                    if (!items || items.length === 0) return null;
                    return (
                      <div key={group.name}>
                        <div className="flex items-center gap-2 px-2 py-1.5">
                          <span className={group.badgeText}>{group.icon}</span>
                          <span className="text-xs font-medium uppercase tracking-wider text-muted-foreground">
                            {group.name}
                          </span>
                          <span className="text-xs text-muted-foreground">{items.length}</span>
                        </div>
                        <AnimatePresence mode="popLayout">
                          <div className="space-y-0.5">
                            {items.map((match, itemIdx) => {
                              const currentGlobalIdx = groupOffsets[groupIdx] + itemIdx;
                              const isSelected = currentGlobalIdx === selectedIndex;
                              const isActive = activeCommand?.id === match.command.id;
                              return (
                                <motion.button
                                  key={match.command.id}
                                  initial={{ opacity: 0, x: -8 }}
                                  animate={{ opacity: 1, x: 0 }}
                                  transition={{ type: "spring", stiffness: 200, damping: 25 }}
                                  whileHover={{ x: 2 }}
                                  onClick={() => {
                                    selectCommand(match.command);
                                    setSelectedIndex(currentGlobalIdx);
                                  }}
                                  className={`group/item flex w-full items-center gap-2.5 rounded-lg px-2.5 py-2 text-left transition ${
                                    isActive
                                      ? "bg-white/[0.08] border border-white/[0.12]"
                                      : isSelected
                                        ? "bg-white/[0.05] border border-white/[0.08]"
                                        : "border border-transparent hover:bg-white/[0.04]"
                                  }`}
                                >
                                  {/* Star indicator */}
                                  {match.command.starred && (
                                    <Star className="h-2.5 w-2.5 text-amber-400/60 fill-amber-400/40 shrink-0" />
                                  )}
                                  <div className="flex-1 min-w-0">
                                    <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
                                      <span className="text-xs font-medium text-white/80 truncate">
                                        {searchQuery ? (
                                          <HighlightedText
                                            text={match.command.title}
                                            indices={
                                              fuzzyMatch(searchQuery, match.command.title).indices
                                            }
                                          />
                                        ) : (
                                          match.command.title
                                        )}
                                      </span>
                                      {match.command.params && (
                                        <span className="max-w-full break-words rounded bg-white/[0.06] px-1.5 py-0.5 font-mono text-xs text-muted-foreground">
                                          {match.command.params}
                                        </span>
                                      )}
                                    </div>
                                    <p className="mt-0.5 truncate text-xs text-muted-foreground">
                                      {match.command.description}
                                    </p>
                                  </div>
                                  <div className="shrink-0 ml-2 opacity-60 group-hover/item:opacity-100 transition-opacity">
                                    <KeyCombo keys={match.command.shortcut} />
                                  </div>
                                  <ChevronRight
                                    className={`h-3.5 w-3.5 shrink-0 transition ${
                                      isActive
                                        ? "text-primary"
                                        : "text-muted-foreground group-hover/item:text-foreground"
                                    }`}
                                  />
                                </motion.button>
                              );
                            })}
                          </div>
                        </AnimatePresence>
                      </div>
                    );
                  })}

                  {/* Empty state */}
                  {flatResults.length === 0 && (
                    <motion.div
                      initial={{ opacity: 0 }}
                      animate={{ opacity: 1 }}
                      transition={{ type: "spring", stiffness: 200, damping: 25 }}
                      className="flex flex-col items-center justify-center py-12 text-center"
                    >
                      <Search className="h-8 w-8 text-muted-foreground mb-3" />
                      <p className="text-sm text-muted-foreground">
                        No commands match &quot;{searchQuery}&quot;
                      </p>
                      <p className="text-xs text-muted-foreground mt-1">Try a different search term</p>
                    </motion.div>
                  )}
                </div>
              </div>

              {/* Command detail / preview panel */}
              <div className="flex-1 flex flex-col min-h-[300px]">
                <AnimatePresence mode="wait">
                  {activeCommand ? (
                    <motion.div
                      key={activeCommand.id}
                      initial={{ opacity: 0, x: 16 }}
                      animate={{ opacity: 1, x: 0 }}
                      exit={{ opacity: 0, x: -8 }}
                      transition={{ type: "spring", stiffness: 200, damping: 25 }}
                      className="flex flex-col h-full"
                    >
                      {/* Command header */}
                      <div className="border-b border-white/[0.06] px-5 py-4">
                        <div className="flex items-center gap-2.5 mb-2">
                          <span className={`${findGroupForCommand(activeCommand).badgeText}`}>
                            {findGroupForCommand(activeCommand).icon}
                          </span>
                          <span
                            className={`rounded-full px-2 py-0.5 text-xs font-medium ${findGroupForCommand(activeCommand).badgeBg} ${findGroupForCommand(activeCommand).badgeText}`}
                          >
                            {activeCommand.category}
                          </span>
                          {activeCommand.starred && (
                            <Star className="h-3 w-3 text-amber-400/60 fill-amber-400/40" />
                          )}
                        </div>
                        <h3 className="text-base font-bold text-white">{activeCommand.title}</h3>
                        <p className="mt-1 text-xs text-muted-foreground">{activeCommand.description}</p>

                        {/* Keybinding visualization */}
                        <div className="mt-3 flex items-center gap-2">
                          <Keyboard className="h-3.5 w-3.5 text-muted-foreground" />
                          <span className="text-xs text-muted-foreground mr-1">Shortcut:</span>
                          <div className="flex items-center gap-1">
                            {activeCommand.shortcut.map((key, i) => (
                              <span key={i} className="flex items-center gap-1">
                                {i > 0 && <ArrowRight className="h-2.5 w-2.5 text-muted-foreground" />}
                                <motion.kbd
                                  initial={{ opacity: 0, y: 4 }}
                                  animate={{ opacity: 1, y: 0 }}
                                  transition={{
                                    type: "spring",
                                    stiffness: 200,
                                    damping: 25,
                                    delay: i * 0.08,
                                  }}
                                  className="inline-flex h-7 min-w-[28px] items-center justify-center rounded-md border border-white/[0.15] bg-gradient-to-b from-white/[0.08] to-white/[0.03] px-2 font-mono text-xs font-medium text-white/60 shadow-sm shadow-black/20"
                                >
                                  {key}
                                </motion.kbd>
                              </span>
                            ))}
                          </div>
                        </div>
                      </div>

                      {/* Execution preview */}
                      <div className="flex-1 overflow-auto px-5 py-4">
                        <div className="flex items-center gap-2 mb-2">
                          <Hash className="h-3 w-3 text-muted-foreground" />
                          <span className="text-xs font-medium uppercase tracking-wider text-muted-foreground">
                            Execution Preview
                          </span>
                        </div>
                        <div className="rounded-lg border border-white/[0.08] bg-black/30 p-4 overflow-auto">
                          <pre className="whitespace-pre-wrap font-mono text-xs leading-relaxed text-white/65">
                            {activeCommand.fullText}
                          </pre>
                        </div>

                        {/* Parameter hint */}
                        {activeCommand.params && (
                          <motion.div
                            initial={{ opacity: 0, y: 8 }}
                            animate={{ opacity: 1, y: 0 }}
                            transition={{
                              type: "spring",
                              stiffness: 200,
                              damping: 25,
                              delay: 0.15,
                            }}
                            className="mt-3 flex items-center gap-2 rounded-lg border border-white/[0.06] bg-white/[0.02] px-3 py-2"
                          >
                            <Lightbulb className="h-3.5 w-3.5 text-amber-400/60 shrink-0" />
                            <span className="text-xs text-muted-foreground">
                              Accepts parameter:{" "}
                              <code className="rounded bg-white/[0.06] px-1 py-0.5 font-mono text-xs text-white/60">
                                {activeCommand.params}
                              </code>
                            </span>
                          </motion.div>
                        )}
                      </div>

                      {/* Action buttons */}
                      <div className="border-t border-white/[0.06] px-5 py-3">
                        <div className="flex gap-2">
                          <motion.button
                            whileHover={{ scale: 1.02 }}
                            whileTap={{ scale: 0.98 }}
                            transition={{ type: "spring", stiffness: 200, damping: 25 }}
                            onClick={handleSend}
                            className="relative flex flex-1 items-center justify-center gap-2 rounded-lg bg-gradient-to-r from-primary/80 to-violet-500/80 px-4 py-2.5 text-xs font-semibold text-white shadow-lg shadow-primary/20 hover:from-primary hover:to-violet-500 transition overflow-hidden"
                          >
                            {sent && (
                              <motion.div
                                initial={{ scale: 0, opacity: 0.6 }}
                                animate={{ scale: 4, opacity: 0 }}
                                transition={{ type: "spring", stiffness: 200, damping: 20 }}
                                className="absolute h-8 w-8 rounded-full bg-white/30"
                              />
                            )}
                            <Send className="h-3.5 w-3.5" />
                            <span className="relative">
                              {sent ? "Sent to All Agents!" : "Send to All Agents"}
                            </span>
                          </motion.button>
                          <motion.button
                            whileHover={{ scale: 1.02 }}
                            whileTap={{ scale: 0.98 }}
                            transition={{ type: "spring", stiffness: 200, damping: 25 }}
                            onClick={handleCopy}
                            className="flex items-center gap-1.5 rounded-lg border border-white/[0.1] bg-white/[0.04] px-4 py-2.5 text-xs font-medium text-white/70 hover:bg-white/[0.08] hover:text-white transition-colors"
                          >
                            {copied ? (
                              <Check className="h-3.5 w-3.5 text-emerald-400" />
                            ) : (
                              <Copy className="h-3.5 w-3.5" />
                            )}
                            <span>{copied ? "Copied!" : "Copy"}</span>
                          </motion.button>
                        </div>
                      </div>
                    </motion.div>
                  ) : (
                    <motion.div
                      key="empty-preview"
                      initial={{ opacity: 0 }}
                      animate={{ opacity: 1 }}
                      exit={{ opacity: 0 }}
                      transition={{ type: "spring", stiffness: 200, damping: 25 }}
                      className="flex flex-col items-center justify-center h-full px-8 py-12"
                    >
                      <motion.div
                        animate={inView ? { y: [0, -6, 0] } : { y: 0 }}
                        transition={
                          inView
                            ? {
                                duration: 3,
                                repeat: Infinity,
                                repeatType: "loop",
                                ease: "easeInOut",
                              }
                            : { duration: 0.2 }
                        }
                        className="mb-4"
                      >
                        <div className="flex h-16 w-16 items-center justify-center rounded-2xl bg-gradient-to-br from-primary/10 to-violet-500/10 border border-white/[0.06]">
                          <Command className="h-7 w-7 text-muted-foreground" />
                        </div>
                      </motion.div>
                      <p className="text-sm font-medium text-muted-foreground text-center">
                        Select a command to preview
                      </p>
                      <p className="mt-1 text-xs text-muted-foreground text-center">
                        Use arrow keys or click to browse
                      </p>
                      <div className="mt-4 flex items-center gap-3 text-white/60">
                        <div className="flex items-center gap-1">
                          <kbd className="rounded border border-white/[0.08] bg-white/[0.04] px-1.5 py-0.5 font-mono text-xs">
                            &uarr;
                          </kbd>
                          <kbd className="rounded border border-white/[0.08] bg-white/[0.04] px-1.5 py-0.5 font-mono text-xs">
                            &darr;
                          </kbd>
                          <span className="text-xs ml-0.5">navigate</span>
                        </div>
                        <div className="flex items-center gap-1">
                          <kbd className="rounded border border-white/[0.08] bg-white/[0.04] px-1.5 py-0.5 font-mono text-xs">
                            Enter
                          </kbd>
                          <span className="text-xs ml-0.5">select</span>
                        </div>
                        <div className="flex items-center gap-1">
                          <kbd className="rounded border border-white/[0.08] bg-white/[0.04] px-1.5 py-0.5 font-mono text-xs">
                            Esc
                          </kbd>
                          <span className="text-xs ml-0.5">back</span>
                        </div>
                      </div>
                    </motion.div>
                  )}
                </AnimatePresence>
              </div>
            </div>

            {/* Mini terminal footer */}
            <div className="border-t border-white/[0.06]">
              <MiniTerminal lines={terminalLines} isTyping={isTerminalTyping} />
            </div>

            {/* Status bar */}
            <div className="flex items-center justify-between border-t border-white/[0.06] bg-black/20 px-4 py-1.5">
              <div className="flex items-center gap-3 text-xs text-muted-foreground">
                <span className="hidden items-center gap-1 sm:flex">
                  <Layers className="h-2.5 w-2.5" />
                  {PALETTE_GROUPS.length} categories
                </span>
                <span className="flex items-center gap-1">
                  <Hash className="h-2.5 w-2.5" />
                  {flatResults.length} / {PALETTE_COMMANDS.length} commands
                </span>
              </div>
              <div className="flex items-center gap-2 text-xs text-muted-foreground">
                <span className="flex items-center gap-1">
                  <Star className="h-2.5 w-2.5 text-amber-400/40 fill-amber-400/30" />
                  {PALETTE_COMMANDS.filter((c) => c.starred).length} starred
                </span>
                <span className="hidden sm:inline">ntm v2.4.0</span>
              </div>
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}
