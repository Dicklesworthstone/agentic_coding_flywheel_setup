import type { ManifestCommand } from "./generated/manifest-web-index";
import { lessonSlugByModuleId, manifestCommands } from "./generated/manifest-web-index";

export type CommandCategory =
  | "agents"
  | "search"
  | "git"
  | "system"
  | "stack"
  | "languages"
  | "cloud";

export interface CommandRef {
  name: string;
  fullName: string;
  description: string;
  category: CommandCategory;
  example: string;
  aliases?: string[];
  docsUrl?: string;
}

const manifestCommandsByCliName = new Map<string, ManifestCommand>(
  manifestCommands.map((command) => [command.cliName, command]),
);

export function getManifestCommandByCliName(name: string): ManifestCommand | undefined {
  return manifestCommandsByCliName.get(name);
}

export function getManifestCommandDocsUrl(moduleId: string): string | undefined {
  switch (moduleId) {
    case "stack.ntm":
      return "/learn/tools/ntm";
    case "stack.beads_rust":
    case "stack.beads_viewer":
      return "/learn/tools/beads";
  }

  const lessonSlug = lessonSlugByModuleId[moduleId];
  if (lessonSlug) {
    return `/learn/tools/${lessonSlug}`;
  }
  return manifestCommands.find((command) => command.moduleId === moduleId)?.docsUrl;
}

function mergeCommandWithManifest(command: CommandRef): CommandRef {
  const manifestCommand = getManifestCommandByCliName(command.name);
  if (!manifestCommand) {
    return command;
  }

  return {
    ...command,
    example: manifestCommand.commandExample ?? command.example,
    aliases:
      command.aliases && command.aliases.length > 0
        ? command.aliases
        : manifestCommand.cliAliases.length > 0
          ? manifestCommand.cliAliases
          : undefined,
    docsUrl: command.docsUrl ?? getManifestCommandDocsUrl(manifestCommand.moduleId),
  };
}

export const COMMAND_CATEGORIES: Array<{
  id: CommandCategory;
  label: string;
  description: string;
}> = [
  {
    id: "agents",
    label: "Agents",
    description: "AI coding assistants installed by ACFS",
  },
  {
    id: "search",
    label: "Search",
    description: "Find files and patterns fast",
  },
  {
    id: "git",
    label: "Git",
    description: "Version control helpers",
  },
  {
    id: "system",
    label: "System",
    description: "Shell, terminal, and quality-of-life tools",
  },
  {
    id: "stack",
    label: "Stack",
    description: "Agent Flywheel tools for agent workflows",
  },
  {
    id: "languages",
    label: "Languages",
    description: "Language runtimes and package managers",
  },
  {
    id: "cloud",
    label: "Cloud",
    description: "Cloud and database CLIs",
  },
];

export const COMMANDS: CommandRef[] = [
  {
    name: "cc",
    fullName: "Claude Code",
    description: "Anthropic's coding agent, started with my settings.",
    category: "agents",
    example: 'cc "fix the auth bug in auth.ts"',
    aliases: ["claude"],
    docsUrl: "/learn/tools/claude-code",
  },
  {
    name: "cod",
    fullName: "Codex CLI",
    description: "OpenAI's coding agent, started with my settings.",
    category: "agents",
    example: 'cod "add tests for utils.ts"',
    aliases: ["codex"],
    docsUrl: "/learn/tools/codex-cli",
  },
  {
    name: "agy",
    fullName: "Antigravity CLI",
    description: "Google's coding agent, pinned to Gemini 4 Neon (XHigh).",
    category: "agents",
    example: 'agy -p "review this PR"',
    docsUrl: "/learn/tools/antigravity-cli",
  },
  {
    name: "gmi",
    fullName: "Antigravity CLI (legacy gmi shortcut)",
    description: "The old Gemini shortcut. It starts `agy` now.",
    category: "agents",
    example: 'gmi -p "review this PR"',
    docsUrl: "/learn/tools/antigravity-cli",
  },
  {
    name: "rg",
    fullName: "ripgrep",
    description: "Searches every file in a project for some text, almost instantly.",
    category: "search",
    example: 'rg "TODO" ./apps',
    aliases: ["rgrep", "search"],
  },
  {
    name: "fd",
    fullName: "fd-find",
    description: "Finds files by name.",
    category: "search",
    example: 'fd "*.ts"',
    aliases: ["fdfind"],
  },
  {
    name: "fzf",
    fullName: "Fuzzy Finder",
    description: "Narrows a long list as you type, even if you only half remember the name.",
    category: "search",
    example: "fzf",
  },
  {
    name: "ast-grep",
    fullName: "ast-grep",
    description: "Finds and rewrites code by its structure, so spacing and line breaks don't matter.",
    category: "search",
    example: "ast-grep -p 'foo($A)' -r 'bar($A)'",
  },
  {
    name: "git",
    fullName: "Git",
    description: "Remembers every version of your project, so you can always go back.",
    category: "git",
    example: "git status",
  },
  {
    name: "lazygit",
    fullName: "LazyGit",
    description: "Git as a full-screen app, with menus instead of commands to remember.",
    category: "git",
    example: "lazygit",
    aliases: ["lg"],
  },
  {
    name: "ntm",
    fullName: "Named Tmux Manager",
    description: "Session management for agents and workflows.",
    category: "stack",
    example: "ntm spawn myproject --cc=2 --cod=1",
    docsUrl: "/learn/tools/ntm",
  },
  {
    name: "tmux",
    fullName: "tmux",
    description: "Keeps your terminals running on the server after you disconnect.",
    category: "system",
    example: "tmux new -s work",
  },
  {
    name: "lsd",
    fullName: "LSDeluxe",
    description: "Lists what's in a folder, like `ls` but with colors and icons.",
    category: "system",
    example: "lsd -la",
    aliases: ["eza", "ls"],
  },
  {
    name: "bat",
    fullName: "bat",
    description: "Prints a file, like `cat` but with line numbers and colored code.",
    category: "system",
    example: "bat README.md",
    aliases: ["cat", "batcat"],
  },
  {
    name: "zoxide",
    fullName: "zoxide",
    description: "Jumps to a folder you've been to before from just part of its name.",
    category: "system",
    example: "z project",
  },
  {
    name: "atuin",
    fullName: "atuin",
    description: "Searches every command you've ever run.",
    category: "system",
    example: "atuin search ssh",
  },
  {
    name: "ananicy-cpp",
    fullName: "Ananicy",
    description:
      "Runs in the background and puts heavy programs at the back of the queue, so the terminal stays quick.",
    category: "system",
    example: "systemctl status ananicy-cpp",
    docsUrl: "https://gitlab.com/ananicy-cpp/ananicy-cpp",
  },
  {
    name: "direnv",
    fullName: "direnv",
    description: "Loads a project's settings when you enter its folder, and unloads them when you leave.",
    category: "system",
    example: "direnv allow",
  },
  {
    name: "br",
    fullName: "Beads CLI",
    description: "Task graph management.",
    category: "stack",
    example: "br ready",
    docsUrl: "/learn/tools/beads",
  },
  {
    name: "bv",
    fullName: "Beads Viewer",
    description: "Issue and workflow viewer (use --robot-* flags).",
    category: "stack",
    example: "bv --robot-triage",
    docsUrl: "/learn/tools/beads",
  },
  {
    name: "ms",
    fullName: "Meta Skill",
    description: "Local-first skill management with hybrid search and MCP integration.",
    category: "stack",
    example: "ms search 'auth flow'",
    aliases: ["meta-skill"],
    docsUrl: "/learn/tools/ms",
  },
  {
    name: "ubs",
    fullName: "Ultimate Bug Scanner",
    description: "Static analysis with guardrails.",
    category: "stack",
    example: "ubs .",
    docsUrl: "/learn/tools/ubs",
  },
  {
    name: "cass",
    fullName: "CASS",
    description: "Session search across agents.",
    category: "stack",
    example: "cass health",
    docsUrl: "/learn/tools/cass",
  },
  {
    name: "cm",
    fullName: "CASS Memory",
    description: "Procedural memory for agent workflows.",
    category: "stack",
    example: 'cm context "auth flow"',
    docsUrl: "/learn/tools/cm",
  },
  {
    name: "caam",
    fullName: "CAAM",
    description: "Agent account manager.",
    category: "stack",
    example: "caam status",
    docsUrl: "/learn/tools/caam",
  },
  {
    name: "slb",
    fullName: "Simultaneous Launch Button",
    description: "Two-person rule for dangerous commands.",
    category: "stack",
    example: "slb",
    docsUrl: "/learn/tools/slb",
  },
  {
    name: "dcg",
    fullName: "Destructive Command Guard",
    description: "Pre-execution hook (Claude Code, Codex, and more) blocking dangerous git/fs commands.",
    category: "stack",
    example: "dcg test 'rm -rf /'",
    aliases: ["destructive-command-guard"],
    docsUrl: "/learn/tools/dcg",
  },
  {
    name: "ru",
    fullName: "Repo Updater",
    description: "Multi-repo sync with AI-driven commit automation.",
    category: "stack",
    example: "ru sync -j4",
    aliases: ["repo-updater"],
    docsUrl: "/learn/tools/ru",
  },
  {
    name: "am",
    fullName: "Agent Mail",
    description: "Agent coordination and messaging.",
    category: "stack",
    example: "am status",
    docsUrl: "/learn/tools/agent-mail",
  },
  {
    name: "apr",
    fullName: "Automated Plan Reviser",
    description: "Automated iterative spec refinement with extended AI reasoning.",
    category: "stack",
    example: "apr run 1",
    aliases: ["automated-plan-reviser"],
    docsUrl: "/learn/tools/apr",
  },
  {
    name: "jfp",
    fullName: "JeffreysPrompts CLI",
    description: "Battle-tested prompt library; skills install via its sibling jsm.",
    category: "stack",
    example: "jfp copy idea-wizard",
    aliases: ["jeffreysprompts"],
    docsUrl: "/learn/tools/jfp",
  },
  {
    name: "pt",
    fullName: "Process Triage",
    description: "Find and kill stuck/zombie processes with Bayesian scoring.",
    category: "stack",
    example: "pt",
    aliases: ["process-triage"],
    docsUrl: "/learn/tools/pt",
  },
  {
    name: "sysmoni",
    fullName: "SRPS System Monitor",
    description: "Real-time TUI showing per-process CPU, memory, IO, FD counts and nice values.",
    category: "stack",
    example: "sysmoni",
    docsUrl: "/learn/tools/srps",
  },
  {
    name: "xf",
    fullName: "X Archive Search",
    description: "Blazingly fast local search across your X/Twitter archive.",
    category: "stack",
    example: 'xf search "machine learning"',
    docsUrl: "/learn/tools/xf",
  },
  {
    name: "bun",
    fullName: "Bun",
    description: "Runs JavaScript and TypeScript, and installs their packages.",
    category: "languages",
    example: "bun install",
  },
  {
    name: "uv",
    fullName: "uv",
    description: "Installs Python, and the packages a Python project needs.",
    category: "languages",
    example: "uv venv",
  },
  {
    name: "cargo",
    fullName: "Cargo, for Rust",
    description: "Builds, tests and runs Rust programs.",
    category: "languages",
    example: "cargo build",
  },
  {
    name: "go",
    fullName: "Go",
    description: "Builds, tests and runs Go programs.",
    category: "languages",
    example: "go test ./...",
  },
  {
    name: "wrangler",
    fullName: "Wrangler",
    description: "Deploys sites and Workers to Cloudflare.",
    category: "cloud",
    example: "wrangler whoami",
  },
  {
    name: "supabase",
    fullName: "Supabase CLI",
    description: "Manages your Supabase database, on your machine or theirs.",
    category: "cloud",
    example: "supabase status",
  },
  {
    name: "vercel",
    fullName: "Vercel CLI",
    description: "Puts a website live on Vercel.",
    category: "cloud",
    example: "vercel whoami",
  },
  {
    name: "psql",
    fullName: "PostgreSQL Client",
    description: "Opens a PostgreSQL database so you can run queries on it.",
    category: "cloud",
    example: "psql -h localhost -U postgres",
  },
  {
    name: "vault",
    fullName: "Vault CLI",
    description: "Keeps passwords and API keys out of your code.",
    category: "cloud",
    example: "vault status",
  },
];

function mapGeneratedCategoryToCommandCategory(moduleCategory: string): CommandCategory {
  switch (moduleCategory) {
    case "agents":
      return "agents";
    case "cloud":
    case "db":
      return "cloud";
    case "lang":
      return "languages";
    case "stack":
    case "tools":
      return "stack";
    default:
      return "system";
  }
}

// Auto-merge any manifest-defined commands not already in the hand-maintained list.
// This ensures new tools added to acfs.manifest.yaml appear automatically.
const _mergedHandMaintainedCommands = COMMANDS.map(mergeCommandWithManifest);
const _handMaintainedNames = new Set(_mergedHandMaintainedCommands.map((c) => c.name));
const _generatedExtras: CommandRef[] = manifestCommands
  .filter((mc) => !_handMaintainedNames.has(mc.cliName))
  .map((mc) => ({
    name: mc.cliName,
    fullName: mc.displayName,
    description: mc.description,
    category: mapGeneratedCategoryToCommandCategory(mc.moduleCategory),
    example: mc.commandExample ?? `${mc.cliName} --help`,
    aliases: mc.cliAliases.length > 0 ? mc.cliAliases : undefined,
    docsUrl: getManifestCommandDocsUrl(mc.moduleId),
  }));

/** All commands: hand-maintained + auto-discovered from manifest. */
export const ALL_COMMANDS: CommandRef[] = [..._mergedHandMaintainedCommands, ..._generatedExtras];
