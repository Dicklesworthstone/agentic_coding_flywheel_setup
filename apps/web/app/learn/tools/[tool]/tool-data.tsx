import {
  BellRing,
  Bot,
  Brain,
  Cpu,
  FileText,
  GitBranch,
  GitMerge,
  GraduationCap,
  HardDrive,
  KeyRound,
  LayoutGrid,
  Package,
  Power,
  Repeat,
  Save,
  Search,
  Shield,
  ShieldAlert,
  ShieldCheck,
  Wrench,
  Zap,
} from "lucide-react";
import type { ReactNode } from "react";
import { getManifestCommand } from "@/lib/manifest-adapter";

export type ToolId =
  | "claude-code"
  | "codex-cli"
  | "antigravity-cli"
  | "gemini-cli"
  | "ntm"
  | "beads"
  | "agent-mail"
  | "ubs"
  | "cass"
  | "cm"
  | "caam"
  | "slb"
  | "dcg"
  | "ru"
  | "ms"
  | "apr"
  | "jfp"
  | "pt"
  | "srps"
  | "xf"
  | "rch"
  | "fsfs"
  | "sbh"
  | "casr"
  | "dsr"
  | "asb"
  | "pcr"
  | "ee"
  | "fmd"
  | "pi"
  | "pfr";

export type ToolCard = {
  id: ToolId;
  title: string;
  tagline: string;
  icon: ReactNode;
  gradient: string;
  glowColor: string;
  docsUrl: string;
  docsLabel: string;
  quickCommand?: string;
  relatedTools: ToolId[];
};

const manifestShortIdByToolId: Partial<Record<ToolId, string>> = {
  ntm: "ntm",
  beads: "br",
  "agent-mail": "mail",
  ubs: "ubs",
  cass: "cass",
  cm: "cm",
  caam: "caam",
  slb: "slb",
  dcg: "dcg",
  ru: "ru",
  ms: "ms",
  apr: "apr",
  jfp: "jfp",
  pt: "pt",
  srps: "srps",
  xf: "xf",
  rch: "rch",
  fsfs: "fsfs",
  sbh: "sbh",
  casr: "casr",
  dsr: "dsr",
  asb: "asb",
  pcr: "pcr",
  ee: "ee",
  fmd: "fmd",
  pi: "pi",
  pfr: "pfr",
};

function withCanonicalManifestMetadata(tools: Record<ToolId, ToolCard>): Record<ToolId, ToolCard> {
  return Object.fromEntries(
    Object.entries(tools).map(([toolId, tool]) => {
      const shortId = manifestShortIdByToolId[toolId as ToolId];
      const manifest = shortId ? getManifestCommand(shortId) : undefined;

      if (!manifest) {
        return [toolId, tool];
      }

      return [
        toolId,
        {
          ...tool,
          docsUrl: manifest.docsUrl ?? tool.docsUrl,
          quickCommand: manifest.commandExample ?? tool.quickCommand,
        },
      ];
    }),
  ) as Record<ToolId, ToolCard>;
}

const RAW_TOOLS: Record<ToolId, ToolCard> = {
  "claude-code": {
    id: "claude-code",
    title: "Claude Code",
    tagline: "Anthropic's AI coding agent - deep reasoning and architecture",
    icon: <Bot className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-orange-500/20 via-amber-500/20 to-orange-500/20",
    glowColor: "rgba(251,146,60,0.4)",
    docsUrl: "https://docs.claude.com/en/docs/claude-code/overview",
    docsLabel: "Anthropic Docs",
    quickCommand: "cc",
    relatedTools: ["codex-cli", "antigravity-cli", "ntm"],
  },
  "codex-cli": {
    id: "codex-cli",
    title: "Codex CLI",
    tagline: "OpenAI's coding agent - fast iteration and structured work",
    icon: <GraduationCap className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-emerald-500/20 via-teal-500/20 to-emerald-500/20",
    glowColor: "rgba(52,211,153,0.4)",
    docsUrl: "https://github.com/openai/codex",
    docsLabel: "GitHub",
    quickCommand: "cod",
    relatedTools: ["claude-code", "antigravity-cli", "ntm"],
  },
  "antigravity-cli": {
    id: "antigravity-cli",
    title: "Antigravity CLI",
    tagline: "Google's coding agent, pinned to Gemini 4 Neon (XHigh) - fresh-eyes docs & review",
    icon: <Search className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-blue-500/20 via-violet-500/20 to-purple-500/20",
    glowColor: "rgba(139,92,246,0.4)",
    docsUrl: "https://antigravity.google/cli",
    docsLabel: "Antigravity Docs",
    quickCommand: "agy",
    relatedTools: ["claude-code", "codex-cli", "ntm"],
  },
  "gemini-cli": {
    id: "gemini-cli",
    title: "Gemini CLI (legacy)",
    tagline: "Retired 2026-06-18 - legacy gmi now routes to locked agy",
    icon: <Search className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-blue-500/20 via-indigo-500/20 to-blue-500/20",
    glowColor: "rgba(99,102,241,0.4)",
    docsUrl: "https://github.com/google-gemini/gemini-cli",
    docsLabel: "GitHub",
    quickCommand: "gmi",
    relatedTools: ["antigravity-cli", "claude-code", "codex-cli"],
  },
  ntm: {
    id: "ntm",
    title: "Named Tmux Manager",
    tagline: "The agent cockpit - spawn and orchestrate multiple agents",
    icon: <LayoutGrid className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-sky-500/20 via-blue-500/20 to-sky-500/20",
    glowColor: "rgba(56,189,248,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/ntm",
    docsLabel: "GitHub",
    quickCommand: "ntm spawn myproject --cc=2",
    relatedTools: ["claude-code", "codex-cli", "agent-mail"],
  },
  beads: {
    id: "beads",
    title: "Beads",
    tagline: "Task graphs + robot triage for dependency-aware work tracking",
    icon: <GitBranch className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-emerald-500/20 via-teal-500/20 to-emerald-500/20",
    glowColor: "rgba(52,211,153,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/beads_rust",
    docsLabel: "GitHub",
    quickCommand: "br ready",
    relatedTools: ["agent-mail", "ubs"],
  },
  "agent-mail": {
    id: "agent-mail",
    title: "MCP Agent Mail",
    tagline: "Gmail for agents - messaging, threads, and file reservations",
    icon: <KeyRound className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-violet-500/20 via-purple-500/20 to-violet-500/20",
    glowColor: "rgba(139,92,246,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/mcp_agent_mail_rust",
    docsLabel: "GitHub",
    quickCommand: "am robot status",
    relatedTools: ["ntm", "beads", "cass"],
  },
  ubs: {
    id: "ubs",
    title: "Ultimate Bug Scanner",
    tagline: "Fast polyglot static analysis - your pre-commit quality gate",
    icon: <ShieldCheck className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-rose-500/20 via-red-500/20 to-rose-500/20",
    glowColor: "rgba(244,63,94,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/ultimate_bug_scanner",
    docsLabel: "GitHub",
    quickCommand: "ubs .",
    relatedTools: ["beads", "slb"],
  },
  cass: {
    id: "cass",
    title: "CASS",
    tagline: "Search across all your agent sessions instantly",
    icon: <Search className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-cyan-500/20 via-sky-500/20 to-cyan-500/20",
    glowColor: "rgba(34,211,238,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/coding_agent_session_search",
    docsLabel: "GitHub",
    quickCommand: "cass search 'auth error' --robot",
    relatedTools: ["cm", "agent-mail"],
  },
  cm: {
    id: "cm",
    title: "CASS Memory",
    tagline: "Procedural memory - playbooks and lessons from past sessions",
    icon: <Wrench className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-fuchsia-500/20 via-pink-500/20 to-fuchsia-500/20",
    glowColor: "rgba(217,70,239,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/cass_memory_system",
    docsLabel: "GitHub",
    quickCommand: "cm context 'my task' --json",
    relatedTools: ["cass", "beads"],
  },
  caam: {
    id: "caam",
    title: "CAAM",
    tagline: "Switch agent credentials safely without account confusion",
    icon: <Wrench className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-amber-500/20 via-orange-500/20 to-amber-500/20",
    glowColor: "rgba(251,146,60,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/coding_agent_account_manager",
    docsLabel: "GitHub",
    relatedTools: ["claude-code", "codex-cli", "antigravity-cli"],
  },
  slb: {
    id: "slb",
    title: "SLB",
    tagline: "Two-person rule for dangerous commands - safety first",
    icon: <ShieldCheck className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-yellow-500/20 via-orange-500/20 to-yellow-500/20",
    glowColor: "rgba(251,191,36,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/slb",
    docsLabel: "GitHub",
    relatedTools: ["ubs", "beads", "dcg"],
  },
  dcg: {
    id: "dcg",
    title: "Destructive Command Guard (DCG)",
    tagline: "Pre-execution safety net - blocks dangerous commands before damage",
    icon: <ShieldAlert className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-red-500/20 via-rose-500/20 to-red-500/20",
    glowColor: "rgba(244,63,94,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/destructive_command_guard",
    docsLabel: "GitHub",
    quickCommand: "dcg test 'rm -rf /' --explain",
    relatedTools: ["slb", "claude-code", "ntm"],
  },
  ru: {
    id: "ru",
    title: "Repo Updater",
    tagline: "Multi-repo sync + AI-driven commit automation",
    icon: <GitMerge className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-indigo-500/20 via-blue-500/20 to-indigo-500/20",
    glowColor: "rgba(99,102,241,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/repo_updater",
    docsLabel: "GitHub",
    quickCommand: "ru sync --parallel 4",
    relatedTools: ["ntm", "beads", "agent-mail"],
  },
  ms: {
    id: "ms",
    title: "Meta Skill",
    tagline:
      "Local-first skill management with hybrid search, MCP integration, and Git-backed audit trails",
    icon: <GraduationCap className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-purple-500/20 via-violet-500/20 to-purple-500/20",
    glowColor: "rgba(139,92,246,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/meta_skill",
    docsLabel: "GitHub",
    quickCommand: 'ms search "error handling"',
    relatedTools: ["jfp", "claude-code", "agent-mail"],
  },
  apr: {
    id: "apr",
    title: "Automated Plan Reviser",
    tagline: "Automated iterative spec refinement with 15+ AI review rounds",
    icon: <Wrench className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-teal-500/20 via-cyan-500/20 to-teal-500/20",
    glowColor: "rgba(45,212,191,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/automated_plan_reviser_pro",
    docsLabel: "GitHub",
    quickCommand: "apr run 1",
    relatedTools: ["beads", "claude-code", "ntm"],
  },
  jfp: {
    id: "jfp",
    title: "JeffreysPrompts",
    tagline: "Battle-tested prompt library for AI agents: search, copy, and export",
    icon: <GraduationCap className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-amber-500/20 via-yellow-500/20 to-amber-500/20",
    glowColor: "rgba(245,158,11,0.4)",
    docsUrl: "https://jeffreysprompts.com",
    docsLabel: "Website",
    quickCommand: "jfp list",
    relatedTools: ["ms", "claude-code", "codex-cli"],
  },
  pt: {
    id: "pt",
    title: "Process Triage",
    tagline: "Find and kill stuck/zombie processes with Bayesian scoring and decision memory",
    icon: <Wrench className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-lime-500/20 via-green-500/20 to-lime-500/20",
    glowColor: "rgba(132,204,22,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/process_triage",
    docsLabel: "GitHub",
    quickCommand: "pt --help",
    relatedTools: ["ntm", "slb", "dcg"],
  },
  srps: {
    id: "srps",
    title: "System Resource Protection Script",
    tagline: "Keep your workstation responsive under heavy agent load",
    icon: <Shield className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-yellow-500/20 via-orange-500/20 to-yellow-500/20",
    glowColor: "rgba(234, 179, 8, 0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/system_resource_protection_script",
    docsLabel: "GitHub",
    quickCommand: "sysmoni",
    relatedTools: ["ntm", "dcg", "slb"],
  },
  xf: {
    id: "xf",
    title: "X Archive Search",
    tagline: "Blazingly fast local search across your X/Twitter archive",
    icon: <Search className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-slate-500/20 via-gray-500/20 to-slate-500/20",
    glowColor: "rgba(148,163,184,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/xf",
    docsLabel: "GitHub",
    quickCommand: "xf search 'keyword'",
    relatedTools: ["cass", "cm"],
  },
  rch: {
    id: "rch",
    title: "Remote Compilation Helper",
    tagline: "Offload Rust, Go, C/C++ and Bun builds to remote workers - keep your machine responsive",
    icon: <Cpu className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-blue-500/20 via-cyan-500/20 to-blue-500/20",
    glowColor: "rgba(59,130,246,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/remote_compilation_helper",
    docsLabel: "GitHub",
    quickCommand: "rch exec -- cargo build --release",
    relatedTools: ["ntm", "pt", "sbh"],
  },
  fsfs: {
    id: "fsfs",
    title: "Frankensearch",
    tagline: "Two-tier hybrid local search: BM25 plus semantic retrieval with progressive refinement",
    icon: <Zap className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-purple-500/20 via-fuchsia-500/20 to-purple-500/20",
    glowColor: "rgba(168,85,247,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/frankensearch",
    docsLabel: "GitHub",
    quickCommand: "fsfs search 'query'",
    relatedTools: ["cass", "cm", "xf"],
  },
  sbh: {
    id: "sbh",
    title: "Storage Ballast Helper",
    tagline: "Predictive disk-pressure defense for AI coding workloads",
    icon: <HardDrive className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-green-500/20 via-emerald-500/20 to-green-500/20",
    glowColor: "rgba(16,185,129,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/storage_ballast_helper",
    docsLabel: "GitHub",
    quickCommand: "sbh status",
    relatedTools: ["pt", "rch", "ntm"],
  },
  casr: {
    id: "casr",
    title: "Cross-Agent Session Resumer",
    tagline: "Resume coding sessions across AI providers seamlessly",
    icon: <Repeat className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-fuchsia-500/20 via-pink-500/20 to-fuchsia-500/20",
    glowColor: "rgba(217,70,239,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/cross_agent_session_resumer",
    docsLabel: "GitHub",
    quickCommand: "casr providers",
    relatedTools: ["cass", "cm", "caam"],
  },
  dsr: {
    id: "dsr",
    title: "Doodlestein Self-Releaser",
    tagline: "Fallback release infrastructure when GitHub Actions is throttled",
    icon: <Package className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-orange-500/20 via-red-500/20 to-orange-500/20",
    glowColor: "rgba(249,115,22,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/doodlestein_self_releaser",
    docsLabel: "GitHub",
    quickCommand: "dsr check --all",
    relatedTools: ["ru", "ntm", "slb"],
  },
  asb: {
    id: "asb",
    title: "Agent Settings Backup",
    tagline: "Git-versioned backups for all your AI agent configurations",
    icon: <Save className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-amber-500/20 via-yellow-500/20 to-amber-500/20",
    glowColor: "rgba(245,158,11,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/agent_settings_backup_script",
    docsLabel: "GitHub",
    quickCommand: "asb backup",
    relatedTools: ["caam", "claude-code", "codex-cli"],
  },
  pcr: {
    id: "pcr",
    title: "Post-Compact Reminder",
    tagline: "Stop Claude from forgetting project rules after context compaction",
    icon: <BellRing className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-red-500/20 via-orange-500/20 to-red-500/20",
    glowColor: "rgba(220,38,38,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/post_compact_reminder",
    docsLabel: "GitHub",
    quickCommand:
      'printf \'{"session_id":"demo","source":"compact"}\\n\' | claude-post-compact-reminder',
    relatedTools: ["dcg", "claude-code", "slb"],
  },
  ee: {
    id: "ee",
    title: "Eidetic Engine",
    tagline: "Durable, explainable local memory for coding agents",
    icon: <Brain className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-violet-500/20 via-purple-500/20 to-violet-500/20",
    glowColor: "rgba(139,92,246,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/eidetic_engine_cli",
    docsLabel: "GitHub",
    quickCommand: 'ee pack "fix the auth bug"',
    relatedTools: ["cm", "cass", "claude-code"],
  },
  fmd: {
    id: "fmd",
    title: "Franken Markdown",
    tagline: "One binary turns Markdown into polished HTML and PDF",
    icon: <FileText className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-amber-500/20 via-orange-500/20 to-amber-500/20",
    glowColor: "rgba(245,158,11,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/franken_markdown",
    docsLabel: "GitHub",
    quickCommand: "fmd README.md --out README.html",
    relatedTools: ["dsr", "ms", "ubs"],
  },
  pi: {
    id: "pi",
    title: "Pi Agent (Rust)",
    tagline: "Native single-binary coding agent with local model support",
    icon: <Bot className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-cyan-500/20 via-sky-500/20 to-cyan-500/20",
    glowColor: "rgba(6,182,212,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/pi_agent_rust",
    docsLabel: "GitHub",
    quickCommand: 'pi "refactor this function"',
    relatedTools: ["claude-code", "codex-cli", "ntm"],
  },
  pfr: {
    id: "pfr",
    title: "Power Failure Resumer",
    tagline: "Bring a whole agent fleet back after a blackout",
    icon: <Power className="h-8 w-8" aria-hidden="true" />,
    gradient: "from-red-500/20 via-rose-500/20 to-red-500/20",
    glowColor: "rgba(239,68,68,0.4)",
    docsUrl: "https://github.com/Dicklesworthstone/power_failure_resumer",
    docsLabel: "GitHub",
    quickCommand: "pfr --dry-run",
    relatedTools: ["casr", "ntm", "claude-code"],
  },
};

export const TOOLS = withCanonicalManifestMetadata(RAW_TOOLS);

export const TOOL_IDS = Object.keys(TOOLS) as ToolId[];

/**
 * The tool a route segment names, or undefined. Only own keys count, so a URL
 * like /learn/tools/constructor is a 404 rather than Object.prototype.constructor.
 */
export function getTool(id: string): ToolCard | undefined {
  return Object.hasOwn(TOOLS, id) ? TOOLS[id as ToolId] : undefined;
}

/** Tools whose page here goes by another name than their short id. */
const PAGE_NAMES: Record<string, string> = { mail: "agent-mail", bv: "beads", br: "beads" };

/** The page for a tool from lib/flywheel.ts or lib/tldr-content.ts, or null if it has none. */
export function toolPagePath(shortId: string): string | null {
  const id = PAGE_NAMES[shortId] ?? shortId;
  return getTool(id) ? `/learn/tools/${id}` : null;
}
