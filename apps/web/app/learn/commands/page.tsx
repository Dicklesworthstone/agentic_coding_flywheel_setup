"use client";

import { Check, Copy } from "lucide-react";
import Link from "next/link";
import { Fragment, useMemo, useRef, useState } from "react";
import { AgentRoster } from "@/components/agent-roster";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { FilterBar, Highlight, NoMatches } from "@/components/tldr/filter-bar";
import { CopyStatus } from "@/components/ui/code-block";
import { commandCopyAnalyticsProperties, trackInteraction } from "@/lib/analytics";
import {
  ALL_COMMANDS as GENERATED_COMMANDS,
  getManifestCommandByCliName,
  getManifestCommandDocsUrl,
} from "@/lib/commands";
import { defaultManifestAgents, manifestAgents } from "@/lib/generated/manifest-web-index";
import { useCopyFeedback } from "@/lib/hooks/useCopyFeedback";
import { useDetectedOS, useUserOS } from "@/lib/userPreferences";

type CommandCategory = "agents" | "stack" | "search" | "git" | "system" | "languages" | "cloud";

type CategoryFilter = "all" | CommandCategory;

type CommandEntry = {
  name: string;
  fullName: string;
  description: string;
  example: string;
  category: CommandCategory;
  aliases?: string[];
  learnMoreHref?: string;
};

const CATEGORY_META: Array<{
  id: CommandCategory;
  name: string;
  /** For the filter row, which has to hold all of them. */
  shortName: string;
  description: string;
}> = [
  {
    id: "agents",
    name: "AI Agents",
    shortName: "Agents",
    // Counted from the manifest so this line cannot outlive the roster it
    // describes (the prose used to say "three" while the manifest shipped
    // seven agent modules).
    description: `${defaultManifestAgents.length} agents installed by default, ${
      manifestAgents.length - defaultManifestAgents.length
    } more you can opt into`,
  },
  {
    id: "stack",
    name: "Agent Flywheel Stack",
    shortName: "Stack",
    description: "Coordination, planning, memory and safety tools for agents",
  },
  {
    id: "search",
    name: "Search & Navigation",
    shortName: "Search",
    description: "Find code and jump around fast",
  },
  {
    id: "git",
    name: "Git & Repo Tools",
    shortName: "Git",
    description: "Version control and GitHub workflows",
  },
  {
    id: "system",
    name: "System & Terminal",
    shortName: "System",
    description: "Everyday terminal helpers",
  },
  {
    id: "languages",
    name: "Languages & Runtimes",
    shortName: "Languages",
    description: "Bun, Python (uv), Rust, Go",
  },
  {
    id: "cloud",
    name: "Cloud & Infra",
    shortName: "Cloud",
    description: "Deploy, DNS, secrets, databases",
  },
];

const FILTER_OPTIONS: Array<{ id: CategoryFilter; label: string }> = [
  { id: "all", label: "All" },
  ...CATEGORY_META.map(({ id, shortName }) => ({ id, label: shortName })),
];

const COMMANDS: CommandEntry[] = [
  // Agents
  {
    name: "cc",
    fullName: "Claude Code",
    description: "Anthropic coding agent (alias for `claude`)",
    example: 'cc "fix the bug in auth.ts"',
    category: "agents",
    learnMoreHref: "/learn/tools/claude-code",
  },
  {
    name: "cod",
    fullName: "Codex CLI",
    description: "OpenAI coding agent (alias for `codex`)",
    example: 'cod "add unit tests for utils.ts"',
    category: "agents",
    learnMoreHref: "/learn/tools/codex-cli",
  },
  {
    name: "agy",
    fullName: "Antigravity CLI",
    description: "Google coding agent, pinned to Gemini 4 Neon (XHigh)",
    example: 'agy -p "explain the repo structure"',
    category: "agents",
    learnMoreHref: "/learn/tools/antigravity-cli",
  },
  {
    name: "gmi",
    fullName: "Antigravity CLI (legacy gmi shortcut)",
    description: "Legacy shortcut retained for old habits; now launches locked `agy`",
    example: 'gmi -p "explain the repo structure"',
    category: "agents",
    learnMoreHref: "/learn/tools/antigravity-cli",
  },
  {
    name: "claude",
    fullName: "Claude Code",
    description:
      "Bare binary; `cc` adds a larger Node memory limit and, in vibe mode, --dangerously-skip-permissions",
    example: "claude --help",
    category: "agents",
    learnMoreHref: "/learn/tools/claude-code",
  },
  {
    name: "codex",
    fullName: "Codex CLI",
    description:
      "Bare binary; `cod` adds --search, the pinned model/effort, and (vibe mode) --dangerously-bypass-approvals-and-sandbox",
    example: "codex --help",
    category: "agents",
    learnMoreHref: "/learn/tools/codex-cli",
  },
  {
    name: "gemini",
    fullName: "Gemini CLI (legacy)",
    description: "Retired Gemini CLI reference; use `agy` or legacy shortcut `gmi`",
    example: "gemini --help",
    category: "agents",
    learnMoreHref: "/learn/tools/gemini-cli",
  },

  // Stack / orchestration
  {
    name: "ntm",
    fullName: "Named Tmux Manager",
    description: "Agent cockpit (spawn, send prompts, dashboards)",
    example: "ntm spawn myproject --cc=2 --cod=1 --agy=1",
    category: "stack",
    learnMoreHref: "/learn/tools/ntm",
  },
  {
    name: "br",
    fullName: "Beads CLI",
    description: "Create/update issues and dependencies",
    example: "br ready",
    category: "stack",
    learnMoreHref: "/learn/tools/beads",
  },
  {
    name: "bv",
    fullName: "Beads Viewer",
    description: "Analyze the task DAG and pick work (robot protocol)",
    example: "bv --robot-triage --recipe high-impact",
    category: "stack",
    learnMoreHref: "/learn/tools/beads",
  },
  {
    name: "ubs",
    fullName: "Ultimate Bug Scanner",
    description: "Fast polyglot static analysis",
    example: "ubs .",
    category: "stack",
    learnMoreHref: "/learn/tools/ubs",
  },
  {
    name: "cass",
    fullName: "Coding Agent Session Search",
    description: "Search across your agent session history",
    example: "cass --help",
    category: "stack",
    learnMoreHref: "/learn/tools/cass",
  },
  {
    name: "cm",
    fullName: "CASS Memory System",
    description: "Procedural memory for agents",
    example: "cm --help",
    category: "stack",
    learnMoreHref: "/learn/tools/cm",
  },
  {
    name: "caam",
    fullName: "Coding Agent Account Manager",
    description: "Switch agent auth contexts",
    example: "caam --help",
    category: "stack",
    learnMoreHref: "/learn/tools/caam",
  },
  {
    name: "slb",
    fullName: "Simultaneous Launch Button",
    description: "Two-person rule for dangerous commands",
    example: "slb --help",
    category: "stack",
    learnMoreHref: "/learn/tools/slb",
  },
  {
    name: "dcg",
    fullName: "Destructive Command Guard",
    description: "Pre-execution guard blocking dangerous commands",
    example: "dcg --help",
    category: "stack",
    learnMoreHref: "/learn/tools/dcg",
  },
  {
    name: "dcg test",
    fullName: "DCG Test Command",
    description: "Check if a command would be blocked without running it",
    example: "dcg test 'git reset --hard' --explain",
    category: "stack",
    learnMoreHref: "/learn/tools/dcg",
  },
  {
    name: "dcg packs",
    fullName: "DCG Pack List",
    description: "List available protection packs (git, database, k8s, cloud)",
    example: "dcg packs --enabled",
    category: "stack",
    learnMoreHref: "/learn/tools/dcg",
  },
  {
    name: "dcg allow-once",
    fullName: "DCG Allow Once",
    description: "Bypass a block using the short code from denial message",
    example: "dcg allow-once 123456",
    category: "stack",
    learnMoreHref: "/learn/tools/dcg",
  },
  {
    name: "dcg doctor",
    fullName: "DCG Doctor",
    description: "Check DCG installation and hook registration status",
    example: "dcg doctor --fix",
    category: "stack",
    learnMoreHref: "/learn/tools/dcg",
  },

  // Search
  {
    name: "rg",
    fullName: "ripgrep",
    description: "Ultra-fast recursive text search",
    example: 'rg "useCompletedLessons" apps/web',
    category: "search",
  },
  {
    name: "ast-grep",
    fullName: "ast-grep",
    description: "Structural search/replace",
    example: "ast-grep --help",
    category: "search",
  },
  {
    name: "fd",
    fullName: "fd-find",
    description: "Fast file finder",
    example: 'fd "\\.ts$" apps/web',
    category: "search",
  },
  {
    name: "fzf",
    fullName: "fzf",
    description: "Interactive fuzzy finder",
    example: "fzf",
    category: "search",
  },
  {
    name: "z",
    fullName: "zoxide",
    description: "Smart `cd` (jump to frequently-used folders)",
    example: "z projects",
    category: "search",
  },

  // Git
  {
    name: "git",
    fullName: "Git",
    description: "Version control",
    example: "git status -sb",
    category: "git",
  },
  {
    name: "gh",
    fullName: "GitHub CLI",
    description: "GitHub from the terminal",
    example: "gh auth status",
    category: "git",
  },
  {
    name: "lazygit",
    fullName: "LazyGit",
    description: "Git TUI",
    example: "lazygit",
    category: "git",
  },

  // System
  {
    name: "tmux",
    fullName: "tmux",
    description: "Terminal multiplexer (sessions survive disconnects)",
    example: "tmux new -s demo",
    category: "system",
  },
  {
    name: "bat",
    fullName: "bat",
    description: "Better `cat` with syntax highlighting",
    example: "bat README.md",
    category: "system",
  },
  {
    name: "lsd / eza",
    fullName: "Modern `ls`",
    description: "Prettier directory listing (ACFS installs one of these)",
    example: "lsd -la || eza -la",
    category: "system",
  },
  {
    name: "direnv",
    fullName: "direnv",
    description: "Auto-load per-directory env vars",
    example: "direnv allow",
    category: "system",
  },
  {
    name: "atuin",
    fullName: "atuin",
    description: "Searchable shell history (Ctrl-R)",
    example: "atuin --help",
    category: "system",
  },

  // Languages
  {
    name: "bun",
    fullName: "bun",
    description: "JS/TS runtime + package manager",
    example: "bun --version",
    category: "languages",
  },
  {
    name: "uv",
    fullName: "uv",
    description: "Fast Python tooling (pip/venv replacement)",
    example: "uv --version",
    category: "languages",
  },
  {
    name: "cargo",
    fullName: "cargo",
    description: "Rust package manager/build tool",
    example: "cargo --version",
    category: "languages",
  },
  {
    name: "go",
    fullName: "go",
    description: "Go toolchain",
    example: "go version",
    category: "languages",
  },

  // Cloud
  {
    name: "wrangler",
    fullName: "Cloudflare Wrangler",
    description: "Cloudflare Workers and Pages CLI",
    example: "wrangler --version",
    category: "cloud",
  },
  {
    name: "vercel",
    fullName: "Vercel CLI",
    description: "Deploy and manage Vercel projects",
    example: "vercel --version",
    category: "cloud",
  },
  {
    name: "supabase",
    fullName: "Supabase CLI",
    description: "Supabase management CLI",
    example: "supabase --version",
    category: "cloud",
  },
  {
    name: "vault",
    fullName: "HashiCorp Vault",
    description: "Secrets management",
    example: "vault --version",
    category: "cloud",
  },
];

function mergeCanonicalCommandEntry(command: CommandEntry): CommandEntry {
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
    learnMoreHref: command.learnMoreHref ?? getManifestCommandDocsUrl(manifestCommand.moduleId),
  };
}

const MERGED_COMMANDS = COMMANDS.map(mergeCanonicalCommandEntry);
const EXISTING_COMMAND_NAMES = new Set(MERGED_COMMANDS.map((command) => command.name));

const GENERATED_COMMAND_ENTRIES: CommandEntry[] = GENERATED_COMMANDS.filter(
  (command) => !EXISTING_COMMAND_NAMES.has(command.name),
).map((command) => ({
  name: command.name,
  fullName: command.fullName,
  description: command.description,
  example: command.example,
  category: command.category,
  aliases: command.aliases,
  learnMoreHref: command.docsUrl,
}));

const ALL_COMMAND_ENTRIES: CommandEntry[] = [...MERGED_COMMANDS, ...GENERATED_COMMAND_ENTRIES];

function toAnchorId(value: string): string {
  return value
    .toLowerCase()
    .trim()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

/** A description, with its `backticked` parts set as code. */
function Description({ text, query }: { text: string; query: string }) {
  return text.split("`").map((part, i) =>
    i % 2 === 1 ? (
      <code key={i} className="font-mono text-[0.8125rem] text-foreground">
        <Highlight text={part} query={query} />
      </code>
    ) : (
      <Highlight key={i} text={part} query={query} />
    ),
  );
}

/** An example line. A flag never breaks after its own dashes. */
function Example({ text }: { text: string }) {
  return text.split(" ").map((word, i) => (
    <Fragment key={i}>
      {i > 0 && " "}
      {word.startsWith("-") ? <span className="whitespace-nowrap">{word}</span> : word}
    </Fragment>
  ));
}

function CommandRow({
  command,
  query,
  os,
}: {
  command: CommandEntry;
  query: string;
  /** For the copy event only. */
  os: string;
}) {
  const { state: copyState, copy } = useCopyFeedback();
  const copied = copyState === "copied";
  const codeRef = useRef<HTMLElement | null>(null);
  const anchorId = toAnchorId(command.name);

  const handleCopy = async () => {
    const copiedOk = await copy(command.example, { selectOnFailure: codeRef.current });
    if (!copiedOk) return;
    trackInteraction("copy", "command-card", "command", {
      ...commandCopyAnalyticsProperties(command.example),
      run_location: undefined,
      os,
    });
  };

  return (
    <li
      id={anchorId}
      className="grid scroll-mt-[9.5rem] grid-cols-[minmax(0,1fr)_auto] gap-x-8 py-1.5 text-sm leading-6 target:bg-muted md:scroll-mt-[7.5rem] lg:grid-cols-[13rem_minmax(0,1fr)_minmax(0,1.1fr)_2.5rem] lg:py-0"
    >
      <p className="flex min-w-0 flex-wrap items-baseline gap-x-2.5 py-2.5 lg:block">
        <a
          href={`#${anchorId}`}
          title="Link to this command"
          className="font-mono text-[0.9375rem] font-bold text-foreground underline-offset-4 [overflow-wrap:anywhere] hover:underline focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
        >
          <code>
            <Highlight text={command.name} query={query} />
          </code>
        </a>
        {/* Some, like `cargo`, are their own full name */}
        {command.fullName.toLowerCase() !== command.name.toLowerCase() && (
          <span className="text-muted-foreground lg:block">
            <Highlight text={command.fullName} query={query} />
          </span>
        )}
      </p>

      <p className="max-w-prose text-secondary-foreground max-lg:col-span-2 lg:py-2.5">
        <Description text={command.description} query={query} />
      </p>

      <div className="min-w-0 max-lg:col-span-2">
        <div className="flex items-start justify-between gap-2">
          <p className="min-w-0 py-2.5 font-mono text-[0.8125rem] [overflow-wrap:anywhere]">
            <span className="select-none text-green" aria-hidden="true">
              ${" "}
            </span>
            <code ref={codeRef}>
              <Example text={command.example} />
            </code>
          </p>
          <button
            type="button"
            onClick={handleCopy}
            aria-label={copied ? "Copied!" : `Copy ${command.example}`}
            className="inline-flex size-11 shrink-0 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring max-lg:-mr-3.5"
          >
            {copied ? (
              <Check className="size-4 text-green" aria-hidden="true" />
            ) : (
              <Copy className="size-4" aria-hidden="true" />
            )}
          </button>
        </div>
        <CopyStatus state={copyState} className="pb-2" />
      </div>

      {command.learnMoreHref && (
        <Link
          href={command.learnMoreHref}
          className="inline-flex min-h-11 items-center self-start justify-self-end font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring max-lg:col-start-2 max-lg:row-start-1"
        >
          Docs
          <span className="sr-only"> for {command.fullName}</span>
        </Link>
      )}
    </li>
  );
}

export default function CommandReferencePage() {
  const [searchQuery, setSearchQuery] = useState("");
  const [category, setCategory] = useState<CategoryFilter>("all");
  const [storedOS] = useUserOS();
  const detectedOS = useDetectedOS();
  const os = storedOS ?? detectedOS ?? "mac";

  const normalizedQuery = searchQuery.trim().toLowerCase();

  const filteredCommands = useMemo(() => {
    return ALL_COMMAND_ENTRIES.filter((cmd) => {
      if (category !== "all" && cmd.category !== category) {
        return false;
      }
      if (!normalizedQuery) return true;
      const haystack = [
        cmd.name,
        cmd.fullName,
        cmd.description,
        cmd.example,
        ...(cmd.aliases ?? []),
      ]
        .join(" ")
        .toLowerCase();
      return haystack.includes(normalizedQuery);
    });
  }, [category, normalizedQuery]);

  const grouped = useMemo(() => {
    const groups: Record<CommandCategory, CommandEntry[]> = {
      agents: [],
      stack: [],
      search: [],
      git: [],
      system: [],
      languages: [],
      cloud: [],
    };

    filteredCommands.forEach((cmd) => {
      groups[cmd.category].push(cmd);
    });

    return groups;
  }, [filteredCommands]);

  const isFiltered = normalizedQuery !== "" || category !== "all";

  return (
    <>
      <SiteHeader themeable sticky={false} />

      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 sm:px-8">
          <PageIntro title="Command Reference" className="pb-6 sm:pb-8">
            The {ALL_COMMAND_ENTRIES.length} commands you will use most on your server, each with an
            example to copy. The coding agents have{" "}
            <a
              href="#compatible-agents"
              className="font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
            >
              their own list
            </a>{" "}
            at the end.
          </PageIntro>

          {/* The search stays in view for as long as this box does */}
          <div>
            <FilterBar
              query={searchQuery}
              onQueryChange={setSearchQuery}
              searchLabel="Search commands"
              placeholder="Search commands"
              filterLabel="Command category"
              options={FILTER_OPTIONS}
              active={category}
              onSelect={setCategory}
              status={isFiltered ? `${filteredCommands.length} of ${ALL_COMMAND_ENTRIES.length}` : ""}
            />

            {filteredCommands.length === 0 && (
              <NoMatches
                action="Show every command"
                onReset={() => {
                  setSearchQuery("");
                  setCategory("all");
                }}
              >
                No commands match your search. Try a shorter word.
              </NoMatches>
            )}

            {CATEGORY_META.map((meta) => {
              const commands = grouped[meta.id];
              if (commands.length === 0) return null;
              return (
                <section key={meta.id} aria-labelledby={`category-${meta.id}`} className="pb-8">
                  {/* Sits right under the filter bar, whose heights these are */}
                  <div className="sticky top-[6.3125rem] z-10 flex flex-wrap items-baseline gap-x-4 border-b border-border bg-background pb-2.5 pt-4 md:top-[4.3125rem]">
                    <h2
                      id={`category-${meta.id}`}
                      className="font-mono text-lg font-bold leading-6 tracking-tight"
                    >
                      {meta.name}
                    </h2>
                    <p className="text-sm text-muted-foreground max-md:sr-only">
                      {meta.description}
                    </p>
                  </div>
                  <ul className="divide-y divide-border">
                    {commands.map((command) => (
                      <CommandRow
                        key={`${command.category}:${command.name}`}
                        command={command}
                        query={searchQuery}
                        os={os}
                      />
                    ))}
                  </ul>
                </section>
              );
            })}
          </div>

          {/* Compatible agents roster - generated from acfs.manifest.yaml */}
          <section
            id="compatible-agents"
            aria-labelledby="compatible-agents-heading"
            className="scroll-mt-4 border-t border-border pb-16 pt-10 sm:pb-24 sm:pt-12"
          >
            <h2
              id="compatible-agents-heading"
              className="font-mono text-2xl font-bold leading-tight tracking-[-0.04em]"
            >
              Compatible Agents
            </h2>
            <p className="mb-6 mt-3 max-w-2xl leading-relaxed text-muted-foreground">
              Every coding agent the installer can set up, and how to turn each one on.
            </p>
            <AgentRoster variant="glass" />
          </section>
        </div>
      </main>

      <SiteFooter />
    </>
  );
}
