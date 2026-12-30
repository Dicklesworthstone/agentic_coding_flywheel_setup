// ============================================================
// AGENTIC CODING FLYWHEEL - The Complete Multi-Agent Ecosystem
// ============================================================
//
// The tools, what each one plugs into, and the workflows, combinations
// and prompts on /flywheel. Text in `backticks` is rendered as code.
// ============================================================

import { getManifestTool } from "./manifest-adapter";

export type FlywheelTool = {
  id: string;
  name: string;
  shortName: string;
  href: string;
  icon: string;
  color: string;
  tagline: string;
  description: string;
  deepDescription: string;
  connectsTo: string[];
  connectionDescriptions: Record<string, string>;
  stars?: number;
  demoUrl?: string;
  features: string[];
  cliCommands?: string[];
  installCommand?: string;
  language: string;
};

export type WorkflowScenario = {
  id: string;
  title: string;
  description: string;
  steps: Array<{
    tool: string;
    action: string;
    result: string;
  }>;
  outcome: string;
  timeframe: string;
};

export type AgentPrompt = {
  id: string;
  title: string;
  category: "exploration" | "review" | "improvement" | "planning" | "execution";
  prompt: string;
  whenToUse: string;
  bestWith: string[];
};

// ============================================================
// WORKFLOW SCENARIOS - How the tools work together in practice
// ============================================================

export const workflowScenarios: WorkflowScenario[] = [
  {
    id: "daily-parallel",
    title: "Three projects at once",
    description:
      "How I keep several projects moving when I don't have the headspace for all of them.",
    steps: [
      {
        tool: "ntm",
        action:
          "Start agents in each project: `ntm spawn proj1 --cc=2` `ntm spawn proj2 --cod=2` `ntm spawn proj3 --agy=2`",
        result: "Six agents running at the same time",
      },
      {
        tool: "bv",
        action: "Each agent runs `bv --robot-triage`",
        result: "It picks the most useful task that nothing is blocking",
      },
      {
        tool: "mail",
        action: "Agents write to each other when their work overlaps",
        result: "Files get reserved before anyone edits them",
      },
      {
        tool: "cm",
        action: "`cm context` brings back rules from earlier sessions",
        result: "Nobody has to learn the same lesson twice",
      },
    ],
    outcome: "You come back three hours later to commits on all three.",
    timeframe: "About 3 hours, unattended",
  },
  {
    id: "agent-review",
    title: "Agents reviewing agents",
    description: "One agent writes the code. Another one, with no stake in it, goes looking for bugs.",
    steps: [
      {
        tool: "cass",
        action: "Look up the history: `cass search 'authentication flow' --robot`",
        result: "Every earlier session on the topic, whichever agent it was",
      },
      {
        tool: "ubs",
        action: "Scan for bugs: `ubs . --format=json`",
        result: "Static analysis across 15 languages",
      },
      {
        tool: "br",
        action: "File each problem: `br create --title='Fix auth bug'`",
        result: "It has a priority, and a list of what it blocks",
      },
      {
        tool: "slb",
        action: "Ask before anything drastic: `slb run 'git reset --hard'`",
        result: "The command waits until someone else approves it",
      },
    ],
    outcome: "Bugs get caught by another agent before they ship.",
    timeframe: "Runs all day",
  },
  {
    id: "massive-planning",
    title: "5,500 lines into 347 beads",
    description:
      "A huge plan is no use to an agent until it's broken into tasks that know what they depend on.",
    steps: [
      {
        tool: "br",
        action: "Turn the plan into small beads, each with its dependencies",
        result: "347 tasks, and a clear record of what blocks what",
      },
      {
        tool: "bv",
        action: "Put them in order: `bv --robot-plan`",
        result: "Shows which ones can be done side by side",
      },
      {
        tool: "mail",
        action: "Agents claim beads and post their progress",
        result: "No two agents on the same task",
      },
      {
        tool: "cm",
        action: "Save the approaches that worked",
        result: "The next project starts with them",
      },
    ],
    outcome: "Nearly finished the same day, with agents still pushing commits after I'd gone to bed.",
    timeframe: "About a day for a complex feature",
  },
  {
    id: "fresh-eyes",
    title: "Fresh-eyes code review",
    description: "A new session has no memory of writing the code, so it reads what's really there.",
    steps: [
      {
        tool: "ntm",
        action: "Start a new agent and paste in the exploration prompt from further down this page",
        result: "It traces the code file by file, looking for mistakes",
      },
      {
        tool: "ubs",
        action: "Scan the project alongside it: `ubs .`",
        result: "Null safety, async and security bugs, with line numbers",
      },
      {
        tool: "cm",
        action: "Check the playbook: `cm context \"fix auth bug\"`",
        result: "Rules that came out of similar bugs before",
      },
      {
        tool: "br",
        action: "File what's left as beads that block the release",
        result: "The release isn't ready until they're closed",
      },
    ],
    outcome: "Whatever the first agent talked itself into, the second one questions.",
    timeframe: "After every big change",
  },
  {
    id: "multi-repo-morning",
    title: "Morning sync across every repo",
    description: "Everything pulled, checked and staffed before the day starts.",
    steps: [
      {
        tool: "ru",
        action: "Sync the lot: `ru sync -j4 --autostash`",
        result: "20+ repos up to date in under two minutes",
      },
      {
        tool: "ru",
        action: "See what needs you: `ru status --fetch`",
        result: "Lists the repos with unpushed commits or conflicts",
      },
      {
        tool: "ntm",
        action: "Put agents where the work is: `ntm spawn proj1 --cc=2` and `ntm spawn proj2 --cc=2`",
        result: "Four Claude agents ready in two projects",
      },
      {
        tool: "bv",
        action: "Each agent runs `bv --robot-triage`",
        result: "It finds its own first task",
      },
    ],
    outcome: "Agents are working before the coffee's ready.",
    timeframe: "Under 10 minutes",
  },
  {
    id: "commit-sweep-bulk",
    title: "Commit every dirty repo",
    description: "Uncommitted work piles up fast when agents touch 20 repos. This clears it.",
    steps: [
      {
        tool: "ru",
        action: "Preview the sweep: `ru commit-sweep`",
        result: "Shows the commits it would make, and changes nothing",
      },
      {
        tool: "ru",
        action: "Run it: `ru commit-sweep --execute`",
        result: "Related changes go into one commit, repo by repo",
      },
      {
        tool: "ntm",
        action: "Then the open issues and PRs: `ru review --plan` first, then `ru review --apply` once you agree",
        result: "RU runs the reviewers through NTM",
      },
      {
        tool: "br",
        action: "Close what's finished: `br close <id>`",
        result: "The task list matches what was committed",
      },
    ],
    outcome: "Every repo is clean, and the history still makes sense.",
    timeframe: "30 minutes to 2 hours",
  },
  {
    id: "resource-protected-swarm",
    title: "A swarm that doesn't freeze the machine",
    description:
      "Six agents all compiling at once will lock up a terminal. SRPS gives your own keystrokes priority.",
    steps: [
      {
        tool: "srps",
        action: "Check it's running: `systemctl status ananicy-cpp`",
        result: "The daemon that sets process priorities is active",
      },
      {
        tool: "ntm",
        action: "Start the heavy work: `ntm spawn proj1 --cc=2` and `ntm spawn proj2 --cod=2`",
        result: "Four agents, each starting compilers and test runs",
      },
      {
        tool: "srps",
        action: "Watch it live: `sysmoni`",
        result: "Builds drop to low priority as they start",
      },
      {
        tool: "ntm",
        action: "Add two more: `ntm add proj1 --agy=2`",
        result: "Six agents, and the terminal is still responsive",
      },
    ],
    outcome: "Hours of heavy work, and you can still type.",
    timeframe: "As long as you like",
  },
];

// ============================================================
// AGENT PROMPTS - The actual prompts that power the workflow
// ============================================================

export const agentPrompts: AgentPrompt[] = [
  {
    id: "exploration",
    title: "Deep code exploration",
    category: "exploration",
    prompt: `I want you to sort of randomly explore the code files in this project, choosing code files to deeply investigate and understand and trace their functionality and execution flows through the related code files which they import or which they are imported by. Once you understand the purpose of the code in the larger context of the workflows, I want you to do a super careful, methodical, and critical check with "fresh eyes" to find any obvious bugs, problems, errors, issues, silly mistakes, etc. and then systematically and meticulously and intelligently correct them.`,
    whenToUse: "When you want agents to find hidden bugs and understand the codebase deeply",
    bestWith: ["cass", "ubs", "bv"],
  },
  {
    id: "peer-review",
    title: "Agent peer review",
    category: "review",
    prompt: `Ok can you now turn your attention to reviewing the code written by your fellow agents and checking for any issues, bugs, errors, problems, inefficiencies, security problems, reliability issues, etc. and carefully diagnose their underlying root causes using first-principle analysis and then fix or revise them if necessary? Don't restrict yourself to the latest commits, cast a wider net and go super deep!`,
    whenToUse: "After agents have been working independently, have them review each other",
    bestWith: ["mail", "cass", "ubs"],
  },
  {
    id: "ux-polish",
    title: "A hard look at the UX",
    category: "improvement",
    prompt: `I want you to super carefully scrutinize every aspect of the application workflow and implementation and look for things that just seem sub-optimal or even wrong/mistaken to you, things that could very obviously be improved from a user-friendliness and intuitiveness standpoint, places where our UI/UX could be improved and polished to be slicker, more visually appealing, and more premium feeling and just ultra high-quality, like Stripe-level apps.`,
    whenToUse: "When the UX bothers you but you don't have the energy to deal with it yourself",
    bestWith: ["bv", "cm"],
  },
  {
    id: "beads-creation",
    title: "Turn a plan into beads",
    category: "planning",
    prompt: `OK so please take ALL of that and elaborate on it more and then create a comprehensive and granular set of beads for all this with tasks, subtasks, and dependency structure overlaid, with detailed comments so that the whole thing is totally self-contained and self-documenting (including relevant background, reasoning/justification, considerations, etc.-- anything we'd want our "future self" to know about the goals and intentions and thought process and how it serves the over-arching goals of the project.)`,
    whenToUse: "After generating improvement suggestions, turn them into actionable tasks",
    bestWith: ["bv", "mail"],
  },
  {
    id: "beads-validation",
    title: "Check the beads first",
    category: "planning",
    prompt: `Check over each bead super carefully-- are you sure it makes sense? Is it optimal? Could we change anything to make the system work better for users? If so, revise the beads. It's a lot easier and faster to operate in "plan space" before we start implementing these things!`,
    whenToUse: "Before executing a large batch of beads, validate the plan",
    bestWith: ["bv"],
  },
  {
    id: "systematic-execution",
    title: "Work through the beads",
    category: "execution",
    prompt: `OK, so start systematically and methodically and meticulously and diligently executing those remaining beads tasks that you created in the optimal logical order! Don't forget to mark beads as you work on them.`,
    whenToUse: "After planning and validation, execute the work",
    bestWith: ["bv", "mail", "slb", "ru"],
  },
  {
    id: "fresh-eyes-review",
    title: "Fresh-eyes review",
    category: "review",
    prompt: `Great, now I want you to carefully read over all of the new code you just wrote and other existing code you just modified with "fresh eyes" looking super carefully for any obvious bugs, errors, problems, issues, confusion, etc. Carefully fix anything you uncover.`,
    whenToUse: "After a batch of implementation work, review everything",
    bestWith: ["ubs", "cass"],
  },
  {
    id: "smart-commit",
    title: "Commit in sensible groups",
    category: "execution",
    prompt: `Now, based on your knowledge of the project, commit all changed files now in a series of logically connected groupings with super detailed commit messages for each and then push. Take your time to do it right. Don't edit the code at all. Don't commit obviously ephemeral files.`,
    whenToUse: "Final step after all work is done",
    bestWith: ["slb", "ru"],
  },
];

// ============================================================
// SYNERGY EXPLANATIONS - What two or three tools do together
// ============================================================

export const synergyExplanations = [
  {
    tools: ["ntm", "mail", "bv"],
    title: "The core loop",
    description:
      "NTM starts the agents, BV tells each one what to work on, and Agent Mail keeps them out of each other's files.",
    example: "Six agents, three projects, and nobody handing out tasks.",
  },
  {
    tools: ["cass", "cm"],
    title: "Collective memory",
    description:
      "CASS searches every past agent session. CM boils those sessions down to rules that agents read before they start.",
    example: "“How did we handle auth?” CASS finds the session, and CM has the rule that came out of it.",
  },
  {
    tools: ["dcg", "slb"],
    title: "Two layers of brakes",
    description:
      "DCG blocks destructive commands before they run. SLB covers the ones that are sometimes right, by getting a second opinion.",
    example: "`rm -rf ./src` is stopped cold. A force-push you really need goes to another agent for approval.",
  },
  {
    tools: ["ru", "ntm", "bv"],
    title: "Multi-repo orchestra",
    description: "RU syncs every repo in parallel, NTM starts agents in them, and BV ranks the work in each.",
    example: "`ru sync -j4` pulls 15 updates in the morning, and by lunch there's progress on eight projects.",
  },
  {
    tools: ["caam", "ntm"],
    title: "Account switching",
    description: "CAAM swaps logins in under 100 ms, so NTM can start agents on whichever account has room.",
    example: "Rate limited on one Claude account? `caam next claude` moves to the next healthy one.",
  },
  {
    tools: ["ubs", "slb"],
    title: "A safety net",
    description:
      "UBS catches bugs before they're committed. SLB holds a dangerous command until someone else approves it.",
    example: "An agent wants to run `git reset --hard` on a bad fix. It has to ask first.",
  },
  {
    tools: ["mail", "slb"],
    title: "Approval by mail",
    description:
      "SLB can send its requests to agents' inboxes, so the reviewer sees the context and the decision stays on record.",
    example: "One agent proposes a database migration. Another reads the diff and says yes.",
  },
  {
    tools: ["bv", "cm"],
    title: "Learned patterns",
    description: "BV shows what's done and what it unlocked. CM remembers how it got done.",
    example: "The same kind of bug turns up in a new project, and the fix from last time comes with it.",
  },
  {
    tools: ["ru", "mail"],
    title: "Repo coordination",
    description: "Agents claim a repo over Agent Mail before they commit to it, then run RU only on their own.",
    example: "One takes repo-1, the other takes repo-2, and each runs `ru commit-sweep --execute --repos=<its repo>`",
  },
  {
    tools: ["dcg", "ntm", "mail"],
    title: "A protected fleet",
    description:
      "Every agent NTM starts runs under DCG. When one gets blocked, it can warn the rest over Agent Mail.",
    example: "“DCG blocked `git clean -fdx` in project-x.” Now nobody else tries it.",
  },
];

// ============================================================
// TOOL DEFINITIONS - Detailed info about each tool
// ============================================================

const _flywheelTools: FlywheelTool[] = [
  {
    id: "ntm",
    name: "Named Tmux Manager",
    shortName: "NTM",
    href: "https://github.com/Dicklesworthstone/ntm",
    icon: "LayoutGrid",
    color: "from-sky-400 to-blue-500",
    tagline: "Multi-agent tmux command center",
    description:
      "Orchestrate multiple AI coding agents across tmux sessions. Spawn Claude, Codex, Antigravity, Oh My Pi, and Grok Build agents in named panes. 110+ commands for session management, prompt broadcasting, file conflict detection, and context rotation. Persistent sessions survive SSH disconnects.",
    deepDescription:
      "NTM transforms tmux into a multi-agent command center with 110+ commands. Spawn agents with type classification (cc/cod/agy, plus omp and grok), broadcast prompts with filtering, and use the command palette TUI for quick actions. Features context window monitoring with automatic compaction recovery, checkpoints for session state management, agent profiles/personas for specialized roles, and deep integrations with Agent Mail (file reservations, messaging), CASS (session search), and beads (--robot-bead-* commands). Robot mode (--robot-*) provides JSON output for automation.",
    connectsTo: ["slb", "mail", "cass", "caam", "ru", "srps", "bv", "br", "dcg"],
    connectionDescriptions: {
      slb: "Sends dangerous commands to SLB for approval",
      mail: "Its agents register with Mail and message each other",
      cass: "Searches past sessions from robot mode",
      caam: "Switches accounts when an agent hits a rate limit",
      ru: "RU runs its issue and PR reviews through NTM",
      srps: "Keeps the terminal responsive during heavy builds",
      bv: "Uses BV's plan and graph to hand out work",
      br: "Creates, claims and closes beads from robot mode",
      dcg: "Protects every agent in the session",
    },
    stars: 16,
    features: [
      "110+ commands: spawn, send, dashboard, palette, checkpoint, health, and more",
      "Agent types: Claude (cc), Codex (cod), Antigravity (agy), Oh My Pi (omp), Grok Build (grok)",
      "Context rotation: warns at 70%, tries compaction first, rotates at 95%",
      "Command palette TUI with fuzzy search, Catppuccin themes, pinned commands",
      "Robot mode: --robot-status, --robot-snapshot, --robot-plan, --robot-mail",
      "Hooks: pre/post-spawn, pre/post-send, pre/post-shutdown with env vars",
    ],
    cliCommands: [
      "ntm spawn <session> --cc=N --cod=N --agy=N",
      "ntm send <session> --cc 'prompt'",
      "ntm --robot-status",
      "ntm --robot-snapshot",
      "ntm dashboard <session>",
      "ntm checkpoint save <session> -m 'description'",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL https://raw.githubusercontent.com/Dicklesworthstone/ntm/main/install.sh | bash -s -- --easy-mode",
    language: "Go",
  },
  {
    id: "mail",
    name: "MCP Agent Mail",
    shortName: "Mail",
    href: "https://github.com/Dicklesworthstone/mcp_agent_mail_rust",
    icon: "Mail",
    color: "from-violet-400 to-purple-500",
    tagline: "Gmail for your agents",
    description:
      "A complete coordination system for multi-agent workflows. Agents register identities, send/receive messages, search conversations, and declare file reservations to prevent edit conflicts. Rust MCP server (Streamable HTTP or stdio) with the am operator CLI, a TUI, static export, and a Web UI.",
    deepDescription:
      "Agent Mail is the nervous system of the flywheel. Rust MCP server over Streamable HTTP or stdio, plus the am operator CLI with agent-first robot commands. Provides: agent identities (adjective+noun names like 'BlueLake'), threaded GFM messages, Tantivy-backed full-text search (Search V3), and advisory file reservations. SQLite + Git dual persistence means human-auditable artifacts. 45+ MCP tools including macros for common workflows. Static mailbox export with Ed25519 signing and age encryption for audits. Web UI for exploration and Human Overseer for human-to-agent messaging.",
    connectsTo: ["bv", "cm", "slb", "ntm", "ru"],
    connectionDescriptions: {
      bv: "Task IDs tie a conversation to its bead",
      cm: "Shared memories, whichever agent learned them",
      slb: "Delivers approval requests to agents' inboxes",
      ntm: "Agents that NTM starts register themselves",
      ru: "Agents reserve a repo before running RU on it",
    },
    stars: 284,
    demoUrl: "https://dicklesworthstone.github.io/cass-memory-system-agent-mailbox-viewer/viewer/",
    features: [
      "Agent identities with adjective+noun names (BlueLake, GreenCastle)",
      "GitHub-flavored Markdown messages with threading",
      "Advisory file reservations with pre-commit guard enforcement",
      "Tantivy-backed full-text search (Search V3) with boolean operators",
      "Contact policies with auto-allow heuristics",
      "Static export with Ed25519 signing and age encryption",
      "Web UI and Human Overseer for human-to-agent messaging",
      "Product bus for multi-repo coordination",
    ],
    cliCommands: [
      "am serve-http --port 8765",
      "am robot status --project <abs-path> --agent <name>",
      "am guard install <project> <repo>",
      "am share wizard",
      "am doctor check --verbose",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL \"https://raw.githubusercontent.com/Dicklesworthstone/mcp_agent_mail_rust/refs/heads/main/install.sh\" | bash -s -- --yes",
    language: "Rust",
  },
  {
    id: "ubs",
    name: "Ultimate Bug Scanner",
    shortName: "UBS",
    href: "https://github.com/Dicklesworthstone/ultimate_bug_scanner",
    icon: "Bug",
    color: "from-rose-400 to-red-500",
    tagline: "1000+ bug patterns for AI workflows",
    description:
      "AST-grep patterns detecting 1000+ bug types across 15 languages. 18 detection categories from null safety to security vulnerabilities. Sub-5-second scans. Auto-wires into Claude Code, Codex, Cursor, Gemini, Windsurf, Cline, and OpenCode agents.",
    deepDescription:
      "UBS is a meta-runner that fans out per-language scanners (ubs-js.sh, ubs-python.sh, etc.) and merges results into unified output. Uses ast-grep for AST-based pattern matching with 18 detection categories: null safety, async/await bugs, security holes (XSS, injection), memory leaks, type coercion, and more. Supports --beads-jsonl for Beads integration. The installer auto-detects local coding agents and wires guardrails (on-file-write hooks for Claude Code, .cursor/rules blocks).",
    connectsTo: ["bv", "br"],
    connectionDescriptions: {
      bv: "Bugs it finds get ranked with the rest of the work",
      br: "Writes its findings as beads with --beads-jsonl",
    },
    stars: 91,
    features: [
      "15 languages: JS/TS, Python, Go, Rust, C/C++, Java, Kotlin, Ruby, Swift, C#, Elixir, Bash, PHP, SQL, Terraform HCL",
      "18 detection categories: security, async, null safety, memory leaks",
      "5 output formats: text, json, jsonl, sarif, toon",
      "Agent guardrails: Claude Code hooks, .cursor/rules, .codex/rules",
      "Baseline comparison: --comparison for drift detection",
      "Git-aware: --staged, --diff for targeted scans",
    ],
    cliCommands: [
      "ubs . --format=json",
      "ubs --staged --fail-on-warning",
      "ubs --only=python,js src/",
      "ubs --beads-jsonl findings.jsonl .",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL \"https://raw.githubusercontent.com/Dicklesworthstone/ultimate_bug_scanner/main/install.sh\" | bash -s -- --easy-mode",
    language: "Shell",
  },
  {
    id: "bv",
    name: "Beads Viewer",
    shortName: "BV",
    href: "https://github.com/Dicklesworthstone/beads_viewer",
    icon: "GitBranch",
    color: "from-emerald-400 to-teal-500",
    tagline: "Task dependency graphs",
    description:
      "Transforms task tracking with DAG-based analysis. Nine graph metrics, robot protocol for AI, time-travel diffing. Agents use BV to figure out what to work on next.",
    deepDescription:
      "BV treats your project as a Directed Acyclic Graph. Computes PageRank, Betweenness Centrality, HITS, Critical Path, and more. Robot protocol (--robot-*) outputs structured JSON for agents. Time-travel lets you diff across git history.",
    connectsTo: ["br", "mail", "ubs", "cass", "cm", "ru", "ntm"],
    connectionDescriptions: {
      br: "Reads the beads that BR creates and ranks them",
      mail: "Agents tell each other what they've picked up",
      ubs: "Bugs from a scan show up as tasks",
      cass: "Past sessions give a task its background",
      cm: "Remembers how similar tasks got done",
      ru: "Keeps each repo and its beads in sync across machines",
      ntm: "NTM uses its plan and graph to hand out work",
    },
    stars: 1736,
    demoUrl: "https://dicklesworthstone.github.io/beads_viewer-pages/",
    features: [
      "9 graph metrics: PageRank, Betweenness, HITS, Critical Path, Eigenvector, Degree, Density, Cycles, Topo Sort",
      "6 TUI views: list, kanban, graph, tree, insights, history",
      "Robot protocol: --robot-triage, --robot-plan, --robot-insights, --robot-alerts, --robot-forecast",
      "11 built-in recipes: actionable, high-impact, bottlenecks, stale, quick-wins",
      "Export to Markdown, HTML (D3.js force-graph), SQLite static sites (--pages)",
      "Live reload when beads data changes, TOON format for low-token output",
    ],
    cliCommands: [
      "bv --robot-triage",
      "bv --robot-plan --label backend",
      "bv --robot-insights --force-full-analysis",
      "bv --diff-since HEAD~100",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL \"https://raw.githubusercontent.com/Dicklesworthstone/beads_viewer/main/install.sh\" | bash",
    language: "Go",
  },
  {
    id: "br",
    name: "beads_rust",
    shortName: "BR",
    href: "https://github.com/Dicklesworthstone/beads_rust",
    icon: "ListTodo",
    color: "from-amber-400 to-orange-500",
    tagline: "Rust-powered issue tracking CLI",
    description:
      "Local-first issue tracking for AI agents. SQLite primary storage with JSONL export for git. Dependencies, labels, priorities (P0-P4), blocking relationships. Non-invasive: never runs git commands automatically. The bd alias provides backward compatibility.",
    deepDescription:
      "beads_rust (br) is the Rust port of the classic SQLite + JSONL beads issue tracker. SQLite for fast local queries, JSONL for git-friendly collaboration. Full dependency graph, labels, priorities, comments. Agent-first design: all commands support --json. Successful changes auto-flush to .beads/issues.jsonl by default; br sync --flush-only is a final check, and br never commits, pushes, or pulls. Works offline. Doctor diagnostics, swarm scheduler, and schema output (--format toon/json).",
    connectsTo: ["bv", "mail", "ntm", "ru", "ubs"],
    connectionDescriptions: {
      bv: "BV works out which bead matters most",
      mail: "Agents announce which bead they've claimed",
      ntm: "Agents in a session pick their work from beads",
      ru: "Beads live in the repo, so RU syncs them too",
      ubs: "Imports the bugs UBS finds as beads",
    },
    stars: 128,
    features: [
      "SQLite + JSONL hybrid: fast queries, git-friendly export",
      "Non-invasive: never runs git commands automatically",
      "Full dependency graph: blocks/blocked-by, cycles detection",
      "Labels, priorities (P0-P4), comments, assignees",
      "Agent-first: all commands support --json/--robot output",
      "Rich terminal output with auto TTY detection, doctor diagnostics",
    ],
    cliCommands: [
      "br create 'Fix bug' --priority 1 --type bug",
      "br list --status open --priority 0-1 --json",
      "br ready --json",
      "br dep add bd-child bd-parent",
      "br sync --flush-only",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL \"https://raw.githubusercontent.com/Dicklesworthstone/beads_rust/main/install.sh\" | bash",
    language: "Rust",
  },
  {
    id: "cass",
    name: "Coding Agent Session Search",
    shortName: "CASS",
    href: "https://github.com/Dicklesworthstone/coding_agent_session_search",
    icon: "Search",
    color: "from-cyan-400 to-sky-500",
    tagline: "Instant search across all agents",
    description:
      "Unified search for all AI coding sessions. Indexes 35 agent connectors, including Claude Code, Codex, Cursor, Antigravity, Gemini CLI, Copilot, ChatGPT, Cline, Aider, Pi-Agent, Factory, OpenCode, and Amp. Quill BM25 lexical engine with <60ms queries and optional semantic search.",
    deepDescription:
      "CASS unifies session history from 35 agent connectors into a single searchable timeline. Three search modes: lexical (Quill BM25 with prefix matching), semantic (local MiniLM; hash embedder opt-in), and hybrid (RRF fusion). Robot mode with cursor pagination, field selection, and token budgeting. HTML export with optional AES-256-GCM encryption. Multi-machine search via SSH/rsync with interactive setup wizard.",
    connectsTo: ["cm", "ntm", "bv"],
    connectionDescriptions: {
      cm: "Supplies the session history CM mines for rules",
      ntm: "Searches the history of every NTM session",
      bv: "Finds earlier work on the task in front of you",
    },
    stars: 145,
    features: [
      "35 agent connectors: Claude Code, Codex, Cursor, Antigravity, Gemini CLI, Copilot, ChatGPT, Cline, Aider, and more",
      "Three search modes: lexical (Quill BM25), semantic (MiniLM; hash opt-in), hybrid (RRF)",
      "Sub-60ms queries with prefix matching",
      "Aggregations for 99% token reduction (--aggregate agent,workspace)",
      "Robot mode with cursor pagination and token budgeting",
      "Context command finds related sessions for a source path",
      "HTML export with optional AES-256-GCM encryption",
      "Multi-machine search via SSH with interactive setup wizard",
    ],
    cliCommands: [
      'cass search "query" --robot --limit 10 --fields minimal',
      'cass search "*" --json --aggregate agent',
      "cass context /path/to/file.ts --json",
      "cass health --json",
      "cass sources setup",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL https://raw.githubusercontent.com/Dicklesworthstone/coding_agent_session_search/main/install.sh | bash -s -- --easy-mode",
    language: "Rust",
  },
  {
    id: "cm",
    name: "CASS Memory System",
    shortName: "CM",
    href: "https://github.com/Dicklesworthstone/cass_memory_system",
    icon: "Brain",
    color: "from-pink-400 to-fuchsia-500",
    tagline: "Cross-agent procedural memory",
    description:
      "Transforms scattered agent sessions into persistent, cross-agent memory. Patterns discovered in Cursor automatically help Claude Code on the next session. Three-layer cognitive architecture: Episodic → Working → Procedural.",
    deepDescription:
      "CM implements a three-layer memory system mirroring human expertise: raw sessions (episodic via CASS) → structured summaries (working via diary) → distilled playbook rules (procedural). Rules have 90-day decay half-life and 4× harmful weight. Scientific validation requires evidence from CASS history before rules are accepted. Bad rules auto-invert into anti-pattern warnings.",
    connectsTo: ["cass", "mail", "bv"],
    connectionDescriptions: {
      cass: "Mines the sessions CASS has indexed",
      mail: "Agents share what they've learned in messages",
      bv: "Remembers how earlier tasks got done",
    },
    stars: 71,
    features: [
      "Three-layer architecture: Episodic → Working → Procedural",
      "Cross-agent learning: all agent sessions feed unified playbook",
      "Confidence decay (90-day half-life) prevents stale rules",
      "Anti-pattern learning: bad rules become warnings",
      "Scientific validation against CASS history",
      "Agent-native onboarding with gap analysis",
    ],
    cliCommands: [
      'cm context "task description" --json',
      "cm onboard status --json",
      "cm playbook list --json",
      "cm stats --json",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL https://raw.githubusercontent.com/Dicklesworthstone/cass_memory_system/main/install.sh | bash -s -- --easy-mode --verify",
    language: "TypeScript",
  },
  {
    id: "caam",
    name: "Coding Agent Account Manager",
    shortName: "CAAM",
    href: "https://github.com/Dicklesworthstone/coding_agent_account_manager",
    icon: "KeyRound",
    color: "from-amber-400 to-orange-500",
    tagline: "Instant auth switching",
    description:
      "Manage multiple accounts for Claude Code, Codex CLI, Antigravity CLI, Gemini CLI, Grok Build, OpenCode, and Cursor with sub-100ms switching. Smart rotation algorithms, cooldown tracking, health scoring, and vault-based profile isolation for parallel agent sessions.",
    deepDescription:
      "CAAM enables seamless multi-account workflows for AI coding CLIs. Vault profiles store auth files for instant switching without browser flows. Smart rotation considers cooldown state, health status (healthy/warning/critical), recency, and plan type. Robot mode provides JSON output for agent automation. Features include profile isolation for parallel sessions, background token refresh daemon, and multi-machine vault sync. AES-256-GCM encrypted bundles with Argon2id key derivation for secure export/import.",
    connectsTo: ["ntm", "caut", "casr"],
    connectionDescriptions: {
      ntm: "Separate profiles, so agents can run on different accounts",
      caut: "Shows which accounts are close to their limits",
      casr: "CAAM swaps the account, CASR moves the session",
    },
    stars: 12,
    features: [
      "Sub-100ms account switching via vault profiles",
      "7 providers: Claude Code, Codex CLI, Antigravity CLI, Gemini CLI, Grok Build, OpenCode, Cursor",
      "Smart rotation: cooldown, health, recency, plan type",
      "Health scoring: healthy (🟢), warning (🟡), critical (🔴)",
      "caam run with automatic failover on rate limits",
      "Project-profile associations (per-directory defaults)",
      "Profile isolation for parallel agent sessions",
      "Robot mode with JSON output for agent automation",
    ],
    cliCommands: [
      "caam pick claude              # fzf-style profile picker",
      "caam run claude -- 'prompt'   # Auto-failover on limits",
      "caam project set claude work  # Per-directory profile",
      "caam robot status             # JSON status for agents",
      "caam cooldown set claude/work # Mark rate-limited",
      "caam exec codex work -- 'x'   # Isolated session",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL \"https://raw.githubusercontent.com/Dicklesworthstone/coding_agent_account_manager/main/install.sh\" | bash",
    language: "Go",
  },
  {
    id: "slb",
    name: "Simultaneous Launch Button",
    shortName: "SLB",
    href: "https://github.com/Dicklesworthstone/slb",
    icon: "ShieldCheck",
    color: "from-yellow-400 to-amber-500",
    tagline: "Two-person rule for agents",
    description:
      "Nuclear-launch-style safety for AI agents. Four risk tiers (CRITICAL/DANGEROUS/CAUTION/SAFE) with 40+ regex patterns. CRITICAL commands require 2+ approvals from different agents (local agent review requires opting in with approval_policy = same_host; the default refuses local approvals). Cryptographic signing, rollback support, and outcome analytics.",
    deepDescription:
      "SLB implements a two-person authorization rule for dangerous commands. Commands are classified by regex patterns: CRITICAL (rm -rf /, DROP DATABASE, terraform destroy) needs 2+ approvals, DANGEROUS (git reset --hard, rm -rf) needs 1, CAUTION auto-approves after 30s, SAFE skips entirely. Approvals are cryptographically signed with HMAC. Features include Claude Code hooks, Cursor rules generation, session management for agents, watch mode (NDJSON streaming) for reviewing agents, pre-execution state capture for rollback, and outcome recording for pattern improvement.",
    connectsTo: ["dcg", "mail", "ntm"],
    connectionDescriptions: {
      dcg: "DCG blocks outright, SLB asks for a second opinion",
      mail: "Can route approval requests through Agent Mail",
      ntm: "Collects approvals from the agents in a session",
    },
    stars: 23,
    features: [
      "4-tier risk: CRITICAL (2+), DANGEROUS (1), CAUTION (30s), SAFE (skip)",
      "40+ built-in regex patterns across all four tiers",
      "HMAC-SHA256 cryptographic approval signatures",
      "Self-review protection (agents can't approve own requests)",
      "Watch mode for reviewing agents (NDJSON streaming)",
      "Rollback support with pre-execution state capture",
      "Claude Code hooks and Cursor rules generation",
      "Outcome recording for pattern analytics and learning",
    ],
    cliCommands: [
      'slb run "rm -rf ./build" --reason "Clean artifacts"',
      'slb check "git push --force"      # Test classification',
      "slb approve <id> --session-id $SESSION_ID -k $KEY",
      "slb watch --auto-approve-caution  # Review agent mode",
      "slb tui                           # Interactive dashboard",
      "slb session start -a MyAgent      # Start agent session",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL https://raw.githubusercontent.com/Dicklesworthstone/slb/main/scripts/install.sh | bash",
    language: "Go",
  },
  {
    id: "dcg",
    name: "Destructive Command Guard",
    shortName: "DCG",
    href: "https://github.com/Dicklesworthstone/destructive_command_guard",
    icon: "ShieldAlert",
    color: "from-red-400 to-rose-500",
    tagline: "Pre-execution safety net",
    description:
      "Pre-execution hook that blocks dangerous commands BEFORE they run in Claude Code, Codex CLI, Gemini CLI, Copilot, Cursor, Antigravity (agy), OpenCode, and more. 100+ packs across 28 categories: git, filesystem, databases, Kubernetes, cloud providers, CI/CD, and more. Unreadable hook input is allowed with an audit warning; analysis that cannot finish asks for review or blocks.",
    deepDescription:
      "DCG protects your codebase from destructive operations. As a pre-execution hook for Claude Code, Codex CLI, Gemini CLI, Copilot, Cursor, agy, OpenCode, and other agents, it intercepts commands before execution with sub-millisecond latency. 100+ protection packs cover git (reset --hard, force push, branch -D), filesystem (rm -rf outside temp dirs), databases (DROP TABLE, TRUNCATE), Kubernetes (delete namespace, drain), and cloud providers (AWS, GCP, Azure). Commands are classified as blocked or allowed with safe directory exceptions for literal /tmp and /var/tmp paths ($TMPDIR-based deletes stay blocked, since the caller controls that variable). Output formats include text, JSON, and SARIF for security tooling integration.",
    connectsTo: ["slb", "ntm", "mail", "srps"],
    connectionDescriptions: {
      slb: "SLB gets a second opinion on what DCG lets through",
      ntm: "Its hooks protect the agents NTM starts",
      mail: "Agents can warn each other about a blocked command",
      srps: "DCG stops bad commands, SRPS stops resource hogs",
    },
    stars: 50,
    features: [
      "Sub-millisecond SIMD-accelerated pre-execution hook",
      "Heredoc/inline script scanning (python -c, bash -c, etc.)",
      "Smart context detection: data vs execution contexts",
      "100+ packs: git, filesystem, database, k8s, cloud, cicd",
      "Agent-specific trust profiles (claude-code, antigravity, etc.)",
      "MCP server mode for direct agent integration",
      "Bounded failure policy: unfinished analysis asks or blocks",
      "Output: text, JSON, SARIF for security tooling",
    ],
    cliCommands: [
      "dcg test 'rm -rf /'       # Test if command blocked",
      "dcg explain 'command'     # Decision trace with reasons",
      "dcg scan src/             # CI/pre-commit integration",
      "dcg packs --verbose       # List packs with counts",
      "dcg mcp-server            # Start MCP server",
      "dcg doctor                # Health check + verification",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL https://raw.githubusercontent.com/Dicklesworthstone/destructive_command_guard/main/install.sh | bash",
    language: "Rust",
  },
  {
    id: "ru",
    name: "Repo Updater",
    shortName: "RU",
    href: "https://github.com/Dicklesworthstone/repo_updater",
    icon: "GitMerge",
    color: "from-indigo-400 to-blue-500",
    tagline: "Multi-repo sync + AI review orchestration",
    description:
      "Synchronize 100+ GitHub repos with one command. AI-assisted code review with priority scoring. Dependency updates across package managers. Pure Bash with git plumbing.",
    deepDescription: `RU is a multi-repo management system with AI orchestration. Pure Bash using git plumbing commands
(rev-list, status --porcelain) - never parses human-readable output, so it's locale-independent.

**Core sync:** Clone missing repos, pull updates, detect conflicts. Parallel work-stealing queue with
portable locking. Resume interrupted syncs from checkpoint. Actionable resolution commands for every
conflict type (dirty tree, diverged branches, auth failures).

**AI-Assisted Review (ru review):**
- GraphQL batch queries discover issues/PRs across all repos
- Multi-factor priority scoring: type (+20 PRs), labels (+150 security/critical, +30 bugs), age, staleness
- Git worktree isolation for parallel sessions (main directory untouched)
- Session drivers: auto, ntm (robot mode API), local (raw tmux)
- Two-phase workflow: --plan (discover) → --apply --push (execute)
- Quality gates: ShellCheck, tests, lint before push

**Commit Sweep (ru commit-sweep):**
- Groups dirty worktrees into logical conventional commits
- Dry run by default; --execute applies the plan
- --repos=PATTERN to scope, --respect-staging to keep hand-staged files separate

**Dependency Updates (ru dep-update):**
- Supported: npm, cargo, go, composer (pip, yarn/pnpm, bundler, maven/gradle detected but not yet scanned)
- Per-dependency test verification with auto-fix attempts
- Major version filtering, regex include/exclude patterns

**Automation & Scripting:**
- Output modes: text, TOON, JSON for CI integration
- Meaningful exit codes: 0=ok, 1=partial, 2=conflicts, 3=system, 4=bad args, 5=interrupted
- Bulk import from files or GitHub stars/orgs/users (ru import)
- Orphan repo detection and cleanup with ru prune`,
    connectsTo: ["ntm", "mail", "bv"],
    connectionDescriptions: {
      ntm: "Runs its issue and PR reviews through NTM",
      mail: "Agents claim a repo before running RU on it",
      bv: "Syncs the repos whose beads BV ranks",
    },
    stars: 78,
    features: [
      "Parallel sync with work-stealing queue (ru sync -j4)",
      "AI code review with priority scoring (ru review)",
      "Dependency updates across package managers (ru dep-update)",
      "Commit sweep for multi-repo automation (ru commit-sweep)",
      "Git worktree isolation for parallel sessions",
      "Resume from checkpoint: ru sync --resume",
      "Quality gates: ShellCheck, tests, lint",
      "TOON/JSON output modes for CI integration",
      "Bulk import from files or GitHub stars/orgs/users (ru import)",
    ],
    cliCommands: [
      "ru sync                    # Clone missing + pull updates",
      "ru sync -j4 --autostash    # Parallel with auto-stash",
      "ru sync --resume           # Resume interrupted sync",
      "ru status --no-fetch       # Quick local status check",
      "ru review --plan           # AI-assisted code review",
      "ru review --apply --push   # Apply approved changes",
      "ru commit-sweep --execute  # Commit dirty worktrees logically",
      "ru import --org=NAME       # Bulk import an org's repos",
      "ru prune                   # List orphan repos (--archive/--delete to act)",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/repo_updater/main/install.sh" | bash',
    language: "Bash",
  },
  {
    id: "ms",
    name: "Meta Skill",
    shortName: "MS",
    href: "https://github.com/Dicklesworthstone/meta_skill",
    icon: "Sparkles",
    color: "from-teal-500 to-emerald-600",
    tagline: "Local-first skill management platform",
    description:
      "Dual persistence (SQLite + Git), hybrid search (BM25 + semantic + RRF), UCB bandit optimization, multi-layer security (ACIP + DCG), graph analysis via bv, MCP server for AI agents.",
    deepDescription: `MS is a local-first skill management platform with comprehensive capabilities:

**Persistence:** Dual storage - SQLite for fast queries, Git for audit trails. Neither is privileged;
they serve different needs. Database corrupts? Rebuild from Git. Git unavailable? SQLite still works.

**Search:** Hybrid BM25 + hash embeddings (deterministic, no external models) fused with RRF.
Same text = same vector on any machine. Combines keyword precision with semantic recall.

**Suggestions:** UCB bandit optimization that learns from feedback. Each signal (BM25, semantic,
recency, feedback) is an arm with beta distributions. Context modifiers adjust for project type.
Over time, the system learns which signals matter for your workflow.

**Security:** Multi-layer defense:
- ACIP: Classifies content by trust boundary, quarantines prompt injections
- DCG: Command safety tiers (Safe/Caution/Danger/Critical) with approval gates
- Path Policy: Prevents symlink escapes and directory traversal
- Secret Scanner: Redacts credentials and API keys

**Graph Analysis:** Converts skills to JSONL and delegates to bv for PageRank, betweenness,
cycles, critical path analysis, HITS algorithm. Use the right tool for each job.

**MCP Server:** Exposes 15 tools (search, load, evidence, list, show, doctor, lint, suggest,
feedback, index, validate, config, safety, security, dedup) so Claude, Codex, and other MCP-aware agents can use ms
as a native tool, not string-parsing.`,
    connectsTo: ["cass", "cm", "bv", "br", "jfp"],
    connectionDescriptions: {
      cass: "Past sessions are one source of new skills",
      cm: "CM keeps rules, MS keeps whole procedures",
      bv: "Borrows BV's graph analysis",
      br: "A skill's workflow can create beads to track itself",
      jfp: "JFP downloads prompts, MS manages local skills",
    },
    stars: 68,
    features: [
      "Dual persistence: SQLite + Git archive",
      "Hybrid search: BM25 + hash embeddings + RRF",
      "UCB bandit: Learns from feedback to optimize suggestions",
      "MCP server: 15 native tools for AI agent integration",
      "ACIP + DCG: Multi-layer security with quarantine",
      "Token packing with pack contracts (debug/refactor/learn)",
      "Auto-loading: Context-aware skill suggestions",
      "Graph analysis: PageRank, bottlenecks, cycles via bv",
    ],
    cliCommands: [
      "ms doctor                 # Health checks and repairs",
      "ms search 'error handling' # Hybrid BM25 + semantic search",
      "ms suggest                # Bandit-optimized suggestions",
      "ms mcp serve              # Start MCP server (15 tools)",
      "ms build --from-cass <query> # Build skills from CASS",
      "ms sync                   # Multi-machine Git sync",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/meta_skill/main/scripts/install.sh" | bash -s -- --easy-mode',
    language: "Rust",
  },
  {
    id: "rch",
    name: "Remote Compilation Helper",
    shortName: "RCH",
    href: "https://github.com/Dicklesworthstone/remote_compilation_helper",
    icon: "Cloud",
    color: "from-blue-500 to-indigo-600",
    tagline: "Offload Rust, Go, C/C++ and Bun builds to remote workers",
    description:
      "Hooks for Claude Code, Codex CLI, and Gemini CLI plus a cargo shim (for every other agent and script) that offload builds to remote workers: cargo, go, gcc/clang, make/cmake/ninja, bun/tsc, nix. Syncs source via rsync + zstd, compiles on server-grade hardware, and streams artifacts back; fails open to local.",
    deepDescription:
      "RCH runs as a PreToolUse hook (and, via `rch shim`, a cargo shim for every other agent) intercepting build commands before execution. Workers are managed via `rch workers` with health probes and priority scheduling. The rchd daemon owns worker state, slot accounting, and scheduling. `rch agents list` detects installed agents (Claude Code, Codex CLI, Gemini CLI, Cursor, and others), and `rch agents install-hook` adds the RCH hook to the ones that support hooks (Claude Code, Codex CLI, Gemini CLI). Doctor command validates workers, daemon, and hook configuration.",
    connectsTo: ["ntm", "ru", "br"],
    connectionDescriptions: {
      ntm: "Agents in a session get their builds sent elsewhere",
      ru: "RU syncs the repos that RCH builds remotely",
      br: "Build work gets tracked as beads",
    },
    stars: 45,
    features: [
      "PreToolUse hook + cargo shim intercept builds automatically",
      "rsync + zstd sync with incremental artifact streaming",
      "Worker pool with health probes and priority scheduling",
      "rchd daemon for worker state and scheduling",
      "Agent detection for Claude Code, Codex CLI, Gemini CLI, Cursor, and more",
      "Doctor command validates entire configuration",
    ],
    cliCommands: [
      "rch doctor                  # Comprehensive diagnostics",
      "rch workers list            # Show configured workers",
      "rch workers probe --all     # Test worker connectivity",
      "rch daemon start            # Start persistent daemon",
      "rch hook install            # Install PreToolUse hook",
      "rch agents list             # Detect installed AI agents",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL \"https://raw.githubusercontent.com/Dicklesworthstone/remote_compilation_helper/main/install.sh\" | bash -s -- --easy-mode",
    language: "Rust",
  },
  {
    // Kept as id "wa" so existing links and graph connections keep working;
    // the tool itself is now FrankenTerm (ft), which superseded WezTerm Automata.
    id: "wa",
    name: "FrankenTerm",
    shortName: "FT",
    href: "https://github.com/Dicklesworthstone/frankenterm",
    icon: "Terminal",
    color: "from-purple-500 to-violet-600",
    tagline: "Swarm-native terminal platform (successor to WezTerm Automata)",
    description:
      "FrankenTerm (ft) supersedes WezTerm Automata (wa): it captures pane output on its own vendored WezTerm-fork terminal engine, detects agent state transitions, and exposes policy-gated Robot Mode and MCP control. ACFS does not install it; use FrankenTerm's own installer.",
    deepDescription: `FrankenTerm (ft) is the successor to WezTerm Automata (wa); the wezterm_automata repository
now redirects to frankenterm and there is no wa binary. ft runs on its own in-tree fork of
WezTerm's mux/term crates, captures bounded pane-output deltas, and detects agent states
(usage limits, approval prompts, compaction, errors) with pattern rules plus change-point detection.

Robot Mode provides a JSON/TOON API for external orchestration:
- ft robot state: Current state of all observed panes
- ft robot get-text <pane>: Extract recent pane output
- ft robot send <pane> "text": Policy-gated input injection
- ft robot wait-for <pane> "pattern": Block until a pattern appears
- ft robot search "query": Lexical, semantic, or hybrid search over captured output

Captured output is stored in SQLite with FTS5; a policy gate, approvals, and audit records
guard every send. ACFS does not install ft: use the FrankenTerm installer, which verifies the
release checksum and minisign signature.`,
    connectsTo: ["ntm", "mail", "br"],
    connectionDescriptions: {
      ntm: "The same job with its own terminal engine, no tmux",
      mail: "Has Agent Mail's file reservations built in",
      br: "Incident reports include the state of your beads",
    },
    stars: 129,
    features: [
      "Own terminal engine (in-tree WezTerm fork), no tmux required",
      "Multi-agent pattern detection with change-point detection",
      "Robot Mode JSON/TOON API for orchestration",
      "Lexical, semantic, and hybrid search over captured output",
      "Policy gate, approvals, and audit trail on every send",
      "Workflow automation triggered by pattern matches",
      "Explainability via 'ft why' command",
    ],
    cliCommands: [
      "ft watch                      # Start the background watcher",
      "ft robot state                # JSON state of all panes",
      "ft robot get-text 1 --tail 50 # Extract pane content",
      "ft robot send 1 'cmd'         # Policy-gated input",
      "ft robot wait-for 0 'pattern' # Event-driven wait",
      "ft robot events               # Recent detection events",
      "ft why deny.alt_screen        # Explain policy denials",
    ],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/frankenterm/main/install.sh | bash",
    language: "Rust",
  },
  {
    id: "brenner",
    name: "Brenner Bot",
    shortName: "BRENNER",
    href: "https://github.com/Dicklesworthstone/brenner_bot",
    icon: "Bot",
    color: "from-rose-500 to-red-600",
    tagline: "Multi-agent scientific research orchestration",
    description:
      "Operationalizes Sydney Brenner's scientific methodology. Orchestrates multi-agent research sessions with hypothesis lifecycle tracking, discriminative test design, anomaly management, and evidence pack integration.",
    deepDescription: `Brenner Bot is a research orchestration platform that turns AI agents into a collaborative research group.
Built around Sydney Brenner's methodology (Nobel laureate, discoverer of mRNA), it provides a curated corpus (236 transcript
sections with §n anchors), multi-model syntheses (Opus, GPT, Gemini), and full artifact lifecycle management.

**Research Artifact Lifecycle:**
- Hypothesis management: proposed → active → confirmed/refuted/superseded/deferred (via hypothesis validate/kill/refine/park)
- Discriminative tests: designed → ready → in_progress → completed/blocked/abandoned (exclusion beats accumulation)
- Anomaly tracking: active → resolved/deferred/paradigm_shifting (can spawn new hypotheses)
- Critique system: adversarial attacks with severity levels and response tracking
- Evidence packs: import papers, datasets, prior sessions with stable EV-NNN citations

**Cockpit Runtime:**
- Multi-agent sessions via ntm with role-specific prompts (hypothesis_generator, test_designer, adversarial_critic)
- Thread ID is global join key: ties Agent Mail, ntm sessions, artifacts, beads
- Session state machine with phase detection (awaiting_responses → partially_complete → awaiting_compilation)
- Artifact compiler with 50+ validation rules: third alternative checks, potency controls, citation anchors

**The Brenner Approach:**
- Two axioms: Reality has a generative grammar, Understanding = Reconstruction
- "Exclusion is always a tremendously good thing" - design for sharp discriminative experiments
- Third alternative check: "Both could be wrong" - always consider misspecification`,
    connectsTo: ["mail", "ntm", "cass", "br"],
    connectionDescriptions: {
      mail: "Its researchers talk in Agent Mail threads",
      ntm: "Starts one research agent per role",
      cass: "Keeps past research sessions searchable",
      br: "Tracks research tasks as beads",
    },
    stars: 28,
    features: [
      "Hypothesis lifecycle: proposed → active → confirmed/refuted with discriminative tests",
      "Evidence packs: import papers, datasets, prior sessions with stable EV-NNN citations",
      "Anomaly tracking with paradigm_shifting status and hypothesis spawning",
      "Critique system for adversarial review with severity levels",
      "Cockpit runtime: multi-agent sessions with role-specific prompts",
      "236-section transcript corpus with §n citations and quote bank",
      "Artifact compiler with 50+ Brenner-style validation rules",
      "Session state machine with phase detection and progress tracking",
      "Experiment capture with result encoding and Agent Mail posting",
    ],
    cliCommands: [
      "brenner corpus search 'query' # Full-text corpus search with §n anchors",
      "brenner hypothesis create --statement 'H' # Create hypothesis with category",
      "brenner evidence add --type paper --title 'T' # Import external evidence",
      "brenner anomaly create --observation 'O' # Track unexpected results",
      "brenner session start --to A,B --question 'Q' # Orchestrate multi-agent session",
      "brenner cockpit start --role-map 'A=hypothesis_generator' # Full cockpit",
      "brenner critique create --target H-001 --attack 'A' # Adversarial critique",
      "brenner doctor --json # Verify installation with JSON output",
    ],
    installCommand:
      "curl --proto '=https' --proto-redir '=https' -fsSL \"https://raw.githubusercontent.com/Dicklesworthstone/brenner_bot/main/install.sh\" | bash",
    language: "TypeScript",
  },
  {
    id: "jfp",
    name: "JeffreysPrompts",
    shortName: "JFP",
    href: "https://jeffreysprompts.com",
    icon: "BookOpen",
    color: "from-amber-400 to-yellow-500",
    tagline: "Curated prompt library + CLI",
    description:
      "Browse a curated library of battle-tested prompts, then copy or export them as Markdown. Works via CLI or web UI with interactive fzf-style picker; Claude Code skills are managed by its sibling jsm.",
    deepDescription:
      "JFP (JeffreysPrompts.com CLI) is the fastest way to discover prompts that actually work in production agent workflows. It mirrors the website library in a CLI: search, preview, copy, and export prompts in seconds. Features include an interactive fzf-style picker (jfp i), task-based suggestion engine (jfp suggest), and prompt bundles (jfp bundles) for team standardization. Premium features include collections, sync across machines, and premium prompt packs.",
    connectsTo: ["ms", "apr", "cm"],
    connectionDescriptions: {
      ms: "Find a prompt in JFP, keep it as a skill in MS",
      apr: "A good prompt is a better starting point for a spec",
      cm: "Prompts that work can be saved as memories",
    },
    stars: 50,
    features: [
      "Interactive fzf-style prompt picker (jfp i)",
      "Task-based prompt suggestions (jfp suggest)",
      "Skills live in its sibling CLI jsm (jsm install <skill>), not jfp",
      "Prompt bundles for team standardization (jfp bundles)",
      "MCP server mode for agent integration (jfp serve)",
      "Variable rendering with placeholder fill (jfp render --fill)",
      "Premium: collections, sync, notes, prompt packs",
      "Shell completion and auto-updates",
    ],
    cliCommands: [
      "jfp i",
      'jfp suggest "write unit tests"',
      'jfp search "code review"',
      "jfp copy idea-wizard",
      "jfp bundles",
      "jfp serve",
    ],
    installCommand: "curl -fsSL https://jeffreysprompts.com/install-cli.sh | bash",
    language: "TypeScript (Bun)",
  },
  {
    id: "srps",
    name: "System Resource Protection Script",
    shortName: "SRPS",
    href: "https://github.com/Dicklesworthstone/system_resource_protection_script",
    icon: "Shield",
    color: "from-yellow-400 to-orange-500",
    tagline: "Keep your workstation responsive under heavy agent load",
    description:
      "Installs ananicy-cpp with curated rules to automatically deprioritize background processes. Includes sysmoni Go TUI with per-process IO throughput, FD counts, and JSON export. Works on Linux and WSL2.",
    deepDescription: `When AI coding agents run cargo build, npm install, or spawn
multiple parallel processes, your system can become unresponsive. SRPS solves this
by automatically lowering the priority of known resource hogs (compilers, bundlers,
test runners) while keeping your terminal and IDE snappy.

Built on ananicy-cpp with curated rules for developer workloads. The sysmoni Go TUI
(Bubble Tea) shows real-time CPU/memory per process, IO throughput (read/write kB/s),
open FD counts, per-core sparklines, and JSON/NDJSON export.

Helper tools: check-throttled, cursor-guard (log/renice-only), srps-doctor, srps-reload-rules.
Safety-first: no automated process killing. Aliases: limited, cargo-limited, make-limited.

Supports Linux (Debian/Ubuntu) and WSL2. Idempotent installer with --plan dry-run.`,
    connectsTo: ["ntm", "dcg", "pt"],
    connectionDescriptions: {
      ntm: "Keeps the session responsive while agents build",
      dcg: "DCG stops bad commands, SRPS stops resource hogs",
      pt: "PT ends stuck processes, SRPS slows the greedy ones",
    },
    stars: 50,
    features: [
      "ananicy-cpp daemon with curated process priority rules",
      "sysmoni Go TUI: CPU/MEM gauges, IO throughput, FD counts",
      "Per-core sparklines, JSON/NDJSON export, GPU monitoring",
      "Sysctl tweaks + systemd limits for WSL2 compatibility",
      "Helper tools: check-throttled, srps-doctor, cursor-guard",
      "Idempotent installer with --plan dry-run, --uninstall",
    ],
    cliCommands: ["sysmoni", "check-throttled", "srps-doctor", "sysmoni --json"],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/system_resource_protection_script/main/install.sh | bash -s -- --install",
    language: "Go + C++ + Bash",
  },
  {
    id: "apr",
    name: "Automated Plan Reviser Pro",
    shortName: "APR",
    href: "https://github.com/Dicklesworthstone/automated_plan_reviser_pro",
    icon: "FileText",
    color: "from-amber-500 to-yellow-600",
    tagline: "Iterative spec refinement via GPT Pro Extended Reasoning + Oracle",
    description:
      "Automates multi-round specification review using GPT Pro extended reasoning in ChatGPT (driven by Oracle). Document bundling, convergence analytics, session management, and robot mode for coding agents.",
    deepDescription: `APR automates iterative specification refinement like numerical optimization converging on a steady state. Rounds 1-3 fix major architectural issues and security gaps, rounds 4-7 refine interfaces, rounds 8-12 handle edge cases, rounds 13+ polish abstractions.

Workflow: apr setup (interactive wizard) → apr run <N> (execute round) → apr integrate <N> (Claude Code prompt). Document bundling automatically combines README + spec + implementation (every 3-4 rounds). Background execution with 10-60 minute GPT Pro reasoning and desktop notifications on completion.

Convergence analytics: apr stats shows weighted score (output_trend 35% + change_velocity 35% + similarity_trend 30%). Score ≥0.75 = approaching stability. apr diff compares rounds with delta/diff. apr dashboard provides full-screen analytics.

Reliability: Pre-flight validation before expensive Oracle runs. Auto-retry with exponential backoff (10s → 30s → 90s). Session locking prevents concurrent runs. Identity validation for GPT Pro Extended Thinking stability (minStableMs=30s, stableCycles=12).

Robot mode (JSON API): apr robot validate <N> → apr robot run <N> → apr robot history. Semantic error codes: ok, usage_error, not_configured, config_error, validation_failed, dependency_missing, busy. TOON format support via tru.`,
    connectsTo: ["jfp", "cm", "bv"],
    connectionDescriptions: {
      jfp: "Refines a prompt from JFP into a full spec",
      cm: "Finished plans stay around for the next project",
      bv: "A refined plan becomes beads that BV can rank",
    },
    stars: 85,
    features: [
      "Iterative convergence: architecture → refinement → polish",
      "Document bundling (README + spec + implementation)",
      "Background processing with session management",
      "Convergence analytics with weighted scoring",
      "Pre-flight validation and auto-retry",
      "Session locking prevents concurrent runs",
      "Robot mode JSON API with semantic error codes",
      "Claude Code integration prompts (apr integrate)",
      "Round diff comparison with delta support",
    ],
    cliCommands: [
      "apr setup",
      "apr run <N>",
      "apr run <N> --include-impl",
      "apr status",
      "apr diff <N> [M]",
      "apr integrate <N> --copy",
      "apr stats",
      "apr robot validate <N>",
    ],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/automated_plan_reviser_pro/main/install.sh | bash",
    language: "Bash",
  },
  {
    id: "pt",
    name: "Process Triage",
    shortName: "PT",
    href: "https://github.com/Dicklesworthstone/process_triage",
    icon: "Activity",
    color: "from-red-500 to-orange-600",
    tagline: "Bayesian-inference zombie/abandoned process detection and cleanup",
    description:
      "Four-state classification model (Useful, Useful-but-bad, Abandoned, Zombie) with evidence-based posterior inference. Interactive Rust TUI (ftui), agent/robot mode and an MCP server for automation.",
    deepDescription: `PT identifies abandoned processes using Bayesian posterior inference. Every process is classified into one of four states: Useful (productive work), Useful-but-bad (stuck/leaking), Abandoned (forgotten), or Zombie (terminated but not reaped).

Evidence sources: process type (test runner? dev server?), age vs expected lifetime, parent PID (orphaned?), CPU activity, I/O activity, TTY state, memory usage, and past decisions (learns from your patterns). Confidence levels: very_high (>0.99), high (>0.95), medium (>0.80), low (<0.80).

Safety model: Identity validation (boot_id:start_time_ticks:pid) prevents PID reuse attacks. Protected processes (systemd, sshd, docker, postgres, etc.) are never flagged. Staged kill signals: SIGTERM → wait → SIGKILL. Blast radius assessment includes memory freed, CPU released, and child process impact.

Agent/robot mode safety gates (robot mode is off by default via robot_mode.enabled): min_posterior (0.95 default), max_kills (5 per run), max_blast_radius_mb (4096 per action), fdr_control.alpha (0.05), plus live identity/protection pre-checks before every action. Output formats: json, toon, md, jsonl, summary, metrics, slack, exitcode, prose.

Tech stack: Rust pt-core inference engine (built-in ftui TUI, MCP server via pt-core mcp, SSH fleet mode) + thin Bash wrapper. Session bundles (.ptb) enable sharing and reproducibility with optional encryption.`,
    connectsTo: ["srps", "ntm"],
    connectionDescriptions: {
      srps: "PT ends stuck processes, SRPS slows the greedy ones",
      ntm: "Cleans up runaway processes across your sessions",
    },
    stars: 45,
    features: [
      "Four-state Bayesian classification (Useful/Bad/Abandoned/Zombie)",
      "Evidence-based posterior inference with confidence levels",
      "Protected process lists (systemd, sshd, docker, postgres)",
      "Identity validation prevents PID reuse attacks",
      "Staged kill signals (SIGTERM → wait → SIGKILL)",
      "Blast radius assessment before termination",
      "Interactive ftui TUI for process selection",
      "Agent/robot mode with safety gates",
      "Session bundles (.ptb) for sharing/reproducibility",
    ],
    cliCommands: [
      "pt",
      "pt scan",
      "pt deep",
      "pt agent plan --format json",
      "pt robot plan --format toon",
      "pt history",
    ],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/process_triage/main/install.sh | bash",
    language: "Rust/Bash",
  },
  {
    id: "xf",
    name: "X Archive Search",
    shortName: "XF",
    href: "https://github.com/Dicklesworthstone/xf",
    icon: "Archive",
    color: "from-blue-500 to-indigo-600",
    tagline: "Ultra-fast search over your X/Twitter archive",
    description:
      "Hybrid BM25 + semantic search over X/Twitter data exports. Zero-dependency local processing with Reciprocal Rank Fusion.",
    deepDescription: `XF indexes your X (Twitter) data export and provides sub-millisecond full-text search
across tweets, likes, DMs, bookmarks, and Grok conversations. Three search modes: hybrid (default),
lexical (BM25 keyword matching), and semantic (vector similarity via hash embedder or
optional MiniLM with --semantic flag).

Key capabilities:
- Rust + Tantivy for sub-millisecond lexical search (<10ms typical)
- Hybrid BM25 + semantic search with RRF fusion
- Zero-dependency hash embedder (default) or optional MiniLM embeddings (--semantic)
- SIMD-accelerated vector search with F16 quantization
- Fully local, privacy-preserving processing (no network calls)
- DM context search: view full conversation threads with matches highlighted
- Parses all X archive formats: tweets, likes, DMs, Grok chats, followers`,
    connectsTo: ["cass", "cm"],
    connectionDescriptions: {
      cass: "The same kind of hybrid search, for your X archive",
      cm: "A post you find can be saved as a memory",
    },
    stars: 156,
    features: [
      "Sub-millisecond lexical search (<10ms typical)",
      "Hybrid BM25 + semantic search with RRF fusion",
      "Hash embedder (default) or MiniLM (--semantic)",
      "SIMD-accelerated vector search, F16 quantization",
      "DM context search with full conversation threads",
      "Parses tweets, likes, DMs, Grok chats, followers",
    ],
    cliCommands: [
      "xf index ~/x-archive               # Index archive",
      "xf search 'query'                  # Hybrid search (default)",
      "xf search 'query' --mode semantic  # Vector similarity",
      "xf search 'topic' --types dm --context  # DM threads",
      "xf stats --format json             # Archive stats",
    ],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/xf/main/install.sh | bash",
    language: "Rust",
  },
  // ============================================================
  // UTILITY TOOLS - Supporting tools for the flywheel
  // ============================================================
  {
    id: "giil",
    name: "Get Image from Internet Link",
    shortName: "GIIL",
    href: "https://github.com/Dicklesworthstone/giil",
    icon: "Image",
    color: "from-slate-500 to-slate-600",
    tagline: "Download full-resolution cloud images via four-tier capture",
    description:
      "Download images from iCloud, Dropbox, Google Photos, and Google Drive share links with intelligent four-tier capture strategy and MozJPEG compression.",
    deepDescription: `GIIL (Hybrid Edition) solves the remote image retrieval problem for AI-assisted debugging.
When users share screenshots via cloud links, agents can download full-resolution originals directly.

Four-tier capture strategy ensures maximum quality:
1. Download button detection (e.g., Dropbox "Download" button click)
2. Network CDN interception (catches direct image URLs from requests)
3. Element screenshot (targets largest image element)
4. Viewport screenshot (final fallback)

Supports iCloud (share.icloud.com), Dropbox (dropbox.com/s/, dropbox.com/scl/fi/; direct curl, no browser),
Google Photos (photos.app.goo.gl, photos.google.com/share; original-file download), and Google Drive
(drive.google.com). Album mode (--all flag) extracts all images from multi-image shares. Several URLs can be
passed in one run.

Processing: MozJPEG compression (default 85% quality), HEIC/AVIF to JPEG conversion via Sharp.
Output formats: default (absolute file path), JSON ({"ok","platform","path","method","size","width","height",...}), TOON (same envelope, token-optimized via toon), base64.

Exit codes enable scripting: 0=success, 10=network error, 11=auth required, 12=not found, 13=unsupported platform.
Tech stack: Bash wrapper orchestrating Node.js/Playwright/Chromium/Sharp for headless browser automation.`,
    connectsTo: ["cass", "cm"],
    connectionDescriptions: {
      cass: "Sessions that used an image stay searchable",
      cm: "What a screenshot taught you can be saved as a rule",
    },
    stars: 24,
    features: [
      "Four-tier capture strategy (download→CDN→element→viewport)",
      "iCloud, Dropbox, Google Photos, Google Drive support",
      "Album mode (--all) for multi-image shares",
      "MozJPEG compression with configurable quality",
      "HEIC/AVIF to JPEG conversion",
      "JSON/TOON/base64 output formats",
      "Structured exit codes for scripting",
      "Headless Chromium via Playwright",
    ],
    cliCommands: [
      'giil "https://share.icloud.com/..."',
      'giil --all "https://photos.google.com/share/..."',
      "giil --format json --quality 90 URL",
      "giil --help",
    ],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/giil/main/install.sh | bash",
    language: "Bash/Node.js",
  },
  {
    id: "csctf",
    name: "Chat Shared Conversation to File",
    shortName: "CSCTF",
    href: "https://github.com/Dicklesworthstone/chat_shared_conversation_to_file",
    icon: "FileText",
    color: "from-emerald-500 to-teal-600",
    tagline: "Convert AI chat share links to Markdown/HTML",
    description:
      "Archive AI conversations from ChatGPT, Gemini, Grok, and Claude share links into clean Markdown and HTML files.",
    deepDescription: `AI conversations are ephemeral - share links expire, contexts get lost. CSCTF converts
share links from major AI platforms into permanent Markdown and HTML archives.

Perfect for:
- Building a searchable knowledge base of solved problems
- Sharing AI-assisted solutions with team members
- Documenting debugging sessions for future reference
- Creating training data from real conversations

Key capabilities:
- ChatGPT share link conversion
- Claude share link conversion
- Gemini share link conversion
- Grok share link conversion
- Clean Markdown with preserved code blocks
- Static HTML with syntax highlighting
- Stable, slug-based output filenames`,
    connectsTo: ["cass", "cm"],
    connectionDescriptions: {
      cass: "Archived chats become searchable in CASS",
      cm: "Converted chats can feed the playbook",
    },
    stars: 45,
    features: [
      "ChatGPT share link support",
      "Claude share link support",
      "Gemini share link support",
      "Grok share link support",
      "Clean Markdown output",
      "Static HTML with syntax highlighting",
      "Stable slug-based filenames",
    ],
    cliCommands: [
      'csctf "https://chatgpt.com/share/..."',
      'csctf "https://grok.com/share/..." --md-only',
      "csctf --help",
    ],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/chat_shared_conversation_to_file/main/install.sh | bash",
    language: "TypeScript",
  },
  {
    id: "tru",
    name: "TOON Rust",
    shortName: "TRU",
    href: "https://github.com/Dicklesworthstone/toon_rust",
    icon: "Minimize2",
    color: "from-violet-500 to-purple-600",
    tagline: "JSON to TOON encoder for LLM context efficiency",
    description:
      "Encode JSON as TOON (Token-Optimized Object Notation) so structured data costs 40-60% fewer tokens in an LLM context.",
    deepDescription: `LLM context windows are precious. TOON (Token-Optimized Object Notation) carries the same
data as JSON without the quotes, braces, brackets and commas that tokenizers charge for.

Objects become indented key-value lines, arrays declare their length, and uniform arrays of
objects become one header row plus one CSV-like row per record. Tables shrink by roughly half;
deeply nested objects with unique keys save less. It is a data format, not a code minifier.

Key capabilities:
- JSON to TOON encoding and TOON to JSON decoding (spec-first port of the reference)
- --stats token estimates for any payload
- Key folding, path expansion and tab/pipe delimiters for extra savings
- Streaming decode, deterministic output, single native binary`,
    connectsTo: ["cm", "cass"],
    connectionDescriptions: {
      cm: "Shrinks CM's JSON before an agent reads it",
      cass: "Shrinks search results before an agent reads them",
    },
    stars: 67,
    features: [
      "40-60% fewer tokens than JSON on typical payloads",
      "JSON to TOON encoding",
      "TOON to JSON decoding",
      "Token estimates (--stats)",
      "Streaming decode",
      "Key folding and delimiter options",
    ],
    cliCommands: ["toon data.json -o data.toon", "toon --decode data.toon", "toon --stats data.json"],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/toon_rust/main/install.sh | bash",
    language: "Rust",
  },
  {
    id: "rano",
    name: "Request/Response Network Observer",
    shortName: "RANO",
    href: "https://github.com/Dicklesworthstone/rano",
    icon: "Wifi",
    color: "from-cyan-500 to-blue-600",
    tagline: "Network observer that attributes AI CLI connections to processes",
    description:
      "Polls /proc (or macOS libproc) to attribute sockets opened by Claude Code, Codex, Gemini CLI and their children to a PID and provider. No proxy, no payload capture.",
    deepDescription: `AI CLIs spawn subprocesses and open sockets you can't easily attribute to a provider.
RANO polls Linux /proc (or macOS libproc), maps each socket to its owning PID and monitored
root, tags it anthropic/openai/google/unknown, and logs observed history to SQLite.

Use cases:
- Spot retry storms (rapid reconnects to one endpoint)
- Audit which subprocess talks to which provider or host
- Compare sessions with rano diff; summarize with rano report

Key capabilities:
- No proxy and no code changes; payloads are never captured and TLS is never decrypted
  (optional pcap mode reads only DNS answers and TLS SNI)
- Descendant-aware process matching (--pattern, --pid, --exclude-pattern)
- SQLite history, CSV/JSONL export, alerts, presets, prompt-friendly rano status`,
    connectsTo: ["caut", "cm"],
    connectionDescriptions: {
      caut: "RANO shows the connections, CAUT shows what they cost",
      cm: "Usage patterns can be saved as rules",
    },
    stars: 32,
    features: [
      "Per-process socket attribution via /proc or libproc",
      "Provider tagging (anthropic/openai/google)",
      "No proxy, no payload capture",
      "No code changes required",
      "SQLite history with report and diff",
      "CSV/JSONL export",
    ],
    cliCommands: ["rano --pattern claude", "rano report --latest", "rano --help"],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/rano/main/install.sh | bash",
    language: "Rust",
  },
  {
    id: "mdwb",
    name: "Markdown Web Browser",
    shortName: "MDWB",
    href: "https://github.com/Dicklesworthstone/markdown_web_browser",
    icon: "Globe",
    color: "from-orange-500 to-amber-600",
    tagline: "Convert websites to Markdown for LLM consumption",
    description:
      "Fetch web pages and convert them to clean Markdown, perfect for including documentation in LLM context.",
    deepDescription: `AI agents often need to reference documentation, but web pages are full of navigation,
ads, and formatting that waste precious context tokens. MDWB fetches pages and converts them
to clean, readable Markdown.

Perfect for:
- Including API documentation in agent context
- Referencing library docs without leaving the terminal
- Creating offline documentation archives
- Feeding web content to AI for analysis

Key capabilities:
- Renders pages in headless Chrome (handles JS-heavy sites)
- Reads the screenshots with Tesseract on your machine, or with an OCR service such as olmOCR
- Every section carries provenance
- links.json, full-text search, batch and crawl jobs
- CLI talks to a local server you start with mdwb serve; no account needed`,
    connectsTo: ["tru", "cm"],
    connectionDescriptions: {
      tru: "Shrinks the page metadata it extracts",
      cm: "What you read on a page can be saved as a memory",
    },
    stars: 89,
    features: [
      "Headless Chrome capture of JavaScript pages",
      "Works without an account or key",
      "Links and per-tile provenance",
      "Batch jobs and recursive crawling",
      "Full-text search across captured pages",
    ],
    cliCommands: [
      "mdwb serve",
      "mdwb fetch https://docs.example.com",
      "mdwb crawl https://docs.example.com",
      "mdwb --help",
    ],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/markdown_web_browser/main/install.sh | bash",
    language: "Python",
  },
  {
    id: "s2p",
    name: "Source to Prompt TUI",
    shortName: "S2P",
    href: "https://github.com/Dicklesworthstone/source_to_prompt_tui",
    icon: "FileCode",
    color: "from-green-500 to-emerald-600",
    tagline: "World-class TUI for combining source code into LLM-ready prompts",
    description:
      "Terminal UI for selecting code files and generating structured, token-counted prompts with XML-like output format optimized for LLM parsing.",
    deepDescription: `S2P solves the code-to-context problem for AI-assisted development. Features a tree explorer with file sizes and line counts, vim-style navigation (j/k/h/l), quick file-type selects (1-9,0,r for JS/React/TS/JSON/MD/Python/Go/Java/Ruby/PHP/Rust), live syntax preview, and real-time token estimation using tiktoken (o200k_base, falling back to cl100k_base).

Structured XML-like output with <preamble>, <goal>, <project_structure>, and <files> tags for reliable LLM parsing. Context window bar shows usage against 128K limit with cost estimates.

Processing options: JS/TS minification via Terser, CSS via csso, comment stripping for multiple languages. Presets save file selections and options to ~/.source2prompt.json for reproducible workflows.

Single compiled binary via Bun with zero runtime dependencies. Respects .gitignore recursively including nested gitignores. Handles large projects (10K+ files) with lazy content loading and virtualized rendering.`,
    connectsTo: ["cass", "cm"],
    connectionDescriptions: {
      cass: "Prompts it builds turn up in later searches",
      cm: "Prompt patterns that work can be saved as rules",
    },
    stars: 78,
    features: [
      "Tree file explorer with sizes and line counts",
      "Vim-style navigation (j/k/h/l)",
      "Quick file-type shortcuts (1-9,0,r)",
      "Live syntax-highlighted preview",
      "Real-time tiktoken token counting",
      "Context window usage bar with cost estimate",
      "Code minification (Terser/csso)",
      "Comment stripping (C-style, hash-style, HTML)",
      "Preset save/load to ~/.source2prompt.json",
      "Recursive .gitignore support",
      "Clipboard integration (Ctrl+G, y to copy)",
    ],
    cliCommands: ["s2p", "s2p /path/to/project", "s2p --help"],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/source_to_prompt_tui/main/install.sh | bash",
    language: "TypeScript",
  },
  {
    id: "rust_proxy",
    name: "Rust Proxy",
    shortName: "RustProxy",
    href: "https://github.com/Dicklesworthstone/rust_proxy",
    icon: "Network",
    color: "from-gray-500 to-zinc-600",
    tagline: "Targeted transparent proxy routing for selected domains",
    description:
      "Machine-wide transparent proxy that routes only selected domains through an upstream HTTP proxy using iptables + ipset.",
    deepDescription: `Sometimes only a few hosts (an AI provider's API, a CDN) need to go through an upstream
proxy while everything else stays direct. Rust Proxy sets that up machine-wide with iptables
+ ipset: pick an upstream HTTP proxy, add target domains, and activate.

Key capabilities:
- Per-domain targets (Anthropic, OpenAI, Google, AWS, Cloudflare, ... or your own list)
- CONNECT tunneling through the upstream proxy; traffic is never inspected (no MITM)
- Health checks with failover between upstream proxies, live reload
- status, test, trace, ping, and doctor commands with JSON or TOON output
- Linux and IPv4 only`,
    connectsTo: ["rano"],
    connectionDescriptions: {
      rano: "RP picks the route, RANO shows who opened it",
    },
    stars: 28,
    features: [
      "Routes only selected domains via iptables + ipset",
      "CONNECT tunneling to an upstream HTTP proxy",
      "Health checks and failover",
      "Live reload of targets",
      "JSON/TOON diagnostics (status, test, trace, ping)",
      "No traffic inspection (no MITM)",
    ],
    cliCommands: [
      "rust_proxy init",
      "rust_proxy activate --select",
      "sudo rust_proxy daemon",
      "rust_proxy status --json",
    ],
    installCommand: "cargo install --git https://github.com/Dicklesworthstone/rust_proxy",
    language: "Rust",
  },
  {
    id: "aadc",
    name: "ASCII Diagram Corrector",
    shortName: "AADC",
    href: "https://github.com/Dicklesworthstone/aadc",
    icon: "BoxSelect",
    color: "from-indigo-500 to-blue-600",
    tagline: "Fix malformed ASCII art diagrams",
    description:
      "Fix misaligned right borders in ASCII diagrams (AI-generated or hand-edited) by adding padding, never removing content.",
    deepDescription: `AI-generated ASCII diagrams often have ragged right edges - box borders that drift by a
character or two from line to line. AADC finds diagram blocks heuristically and pads lines so
the right borders line up again. It only ever adds padding; it never deletes content.

Ways to run it:
- Read stdin or files and print the corrected text
- -i to fix files in place (with optional --backup), -r to walk a directory
- --diff to preview changes, --dry-run to check (exit 3 when fixes are needed)
- --watch for live re-runs, --json for machine-readable results
- aadc hook install to add a git pre-commit check (or auto-fix)

Perfect for:
- Cleaning up AI-generated architecture diagrams
- Fixing documentation ASCII art
- Checking diagrams in CI before they land`,
    connectsTo: ["cm"],
    connectionDescriptions: {
      cm: "Diagram habits worth keeping can become rules",
    },
    stars: 34,
    features: [
      "Right-border alignment correction",
      "Heuristic diagram block detection",
      "Adds padding only, never removes content",
      "In-place, recursive, diff, and dry-run modes",
      "Watch mode and JSON output",
      "Git pre-commit hook (aadc hook install)",
    ],
    cliCommands: ["aadc diagram.txt", "aadc -i diagram.txt", "aadc --diff diagram.txt", "aadc -r docs/"],
    installCommand:
      "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/aadc/main/install.sh | bash",
    language: "Rust",
  },
  {
    id: "caut",
    name: "Coding Agent Usage Tracker",
    shortName: "CAUT",
    href: "https://github.com/Dicklesworthstone/coding_agent_usage_tracker",
    icon: "BarChart3",
    color: "from-pink-500 to-rose-600",
    tagline: "Track LLM provider usage and costs",
    description:
      "Check remaining quota, rate-limit windows, credits and local costs across 16 coding-agent providers (Codex, Claude, Gemini, Cursor, Copilot, and more) from one CLI.",
    deepDescription: `Running multiple AI agents across projects quickly adds up in API costs. CAUT tracks
usage across all your LLM providers in one place, helping you understand where tokens go
and optimize spending.

Tracks:
- Session/weekly quota windows, reset times and credits per provider
- Local cost from agent JSONL logs (caut cost)
- Per-session cost attribution (caut session)
- Usage history and trends (caut history show)

Key capabilities:
- 16 providers via CLI, web-cookie, OAuth, API or local sources
- JSON/Markdown robot output, a TUI dashboard, and an MCP server (caut mcp)
- Background HTTP server (caut serve / caut query)
- History export to CSV/JSON (caut history export)
- Shell-prompt integration (caut prompt)`,
    connectsTo: ["rano", "cm"],
    connectionDescriptions: {
      rano: "RANO shows the connections, CAUT shows what they cost",
      cm: "Usage patterns can be saved as rules",
    },
    stars: 42,
    features: [
      "Quota and rate-limit windows for 16 providers",
      "Local cost from agent logs",
      "Per-session cost attribution",
      "Usage history and trends",
      "TUI dashboard and MCP server",
      "CSV/JSON history export",
    ],
    cliCommands: [
      "caut usage --provider all",
      "caut cost",
      "caut history show --days 7",
      "caut session --today",
    ],
    installCommand:
      "cargo install --locked --git https://github.com/Dicklesworthstone/coding_agent_usage_tracker",
    language: "Rust",
  },
  {
    id: "fsfs",
    name: "FrankenSearch",
    shortName: "FSFS",
    href: "https://github.com/Dicklesworthstone/frankensearch",
    icon: "Search",
    color: "from-purple-500 to-violet-600",
    tagline: "Two-tier hybrid search with progressive delivery",
    description:
      "BM25 lexical + semantic retrieval in a single binary. Returns fast initial results then refines with ML models. JSON API for agent integration.",
    deepDescription: `FrankenSearch combines the best of both search worlds: BM25 lexical retrieval for exact
keyword matches and semantic vector search for conceptual similarity. Results are delivered
progressively — an Initial phase fuses BM25 with a fast embedding tier (potion-multilingual-128M) via RRF, then a quality model (MiniLM) refines the top candidates.

Local ML model support runs without external API calls. Indexing
is incremental and handles code, documentation, and session logs equally well.

JSON API enables direct integration from AI agents — ask natural language questions about
your codebase and get ranked file + line references back. Particularly useful when ripgrep
finds too many results and you need semantic narrowing.`,
    connectsTo: ["cass", "cm"],
    connectionDescriptions: {
      cass: "The search engine inside CASS",
      cm: "Finds memories by meaning as well as by word",
    },
    stars: 30,
    features: [
      "BM25 lexical + semantic retrieval",
      "Progressive delivery (fast initial + quality refinement)",
      "Local ML model support (no API calls)",
      "JSON API for agent integration",
      "Incremental indexing",
    ],
    cliCommands: [
      "fsfs search 'query'          # Hybrid search",
      "fsfs index /path/to/project  # Index a project",
      "fsfs status                  # Index health",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/frankensearch/main/install.sh" | bash -s -- --easy-mode',
    language: "Rust",
  },
  {
    id: "sbh",
    name: "Storage Ballast Helper",
    shortName: "SBH",
    href: "https://github.com/Dicklesworthstone/storage_ballast_helper",
    icon: "HardDrive",
    color: "from-green-500 to-emerald-600",
    tagline: "Predictive disk-pressure defense for AI workloads",
    description:
      "Monitors disk usage and maintains a ballast pool of pre-allocated files that can be instantly released when disk pressure spikes during builds or large clones.",
    deepDescription: `AI coding workloads are bursty — cargo builds, node_modules installs, and git clones can
consume gigabytes in seconds. SBH maintains a configurable ballast pool (default 10 GiB: ten 1 GiB files) of
pre-allocated files. When free space drops below thresholds, ballast files are released
instantly to prevent disk-full failures.

Policies are explainable: 'sbh explain' shows exactly why each cleanup decision was made.
Safe cleanup targets build artifacts, caches, and temporary files — never source code.

The daemon monitors continuously with configurable check intervals. It complements SRPS
(SBH covers disk, SRPS covers CPU/memory) and prunes idle rch worker staging trees.`,
    connectsTo: ["srps", "ru"],
    connectionDescriptions: {
      srps: "SBH watches the disk, SRPS watches CPU and memory",
      ru: "Frees space when a big sync fills the disk",
    },
    stars: 20,
    features: [
      "Predictive disk space monitoring",
      "Instant ballast file release under pressure",
      "Safe cleanup policies (never touches source code)",
      "Explainable policy decisions",
      "Configurable thresholds and check intervals",
    ],
    cliCommands: [
      "sbh status                   # Current disk and ballast state",
      "sbh explain --last 10        # Why recent cleanup decisions were made",
      "sbh install                  # Run the monitoring daemon as a service",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/storage_ballast_helper/main/scripts/install.sh" | bash',
    language: "Rust",
  },
  {
    id: "casr",
    name: "Cross-Agent Session Resumer",
    shortName: "CASR",
    href: "https://github.com/Dicklesworthstone/cross_agent_session_resumer",
    icon: "Repeat",
    color: "from-fuchsia-500 to-pink-600",
    tagline: "Resume coding sessions across AI providers",
    description:
      "Converts session history between Claude, Codex, Gemini, and 14 more providers (17 total). Resume work started in one agent using another without losing context.",
    deepDescription: `When you hit a rate limit on Claude and need to continue in Codex, or want to pick up an
Antigravity session in Claude Code, CASR handles the conversion. It normalizes session history
into a canonical model, then generates provider-specific resume contexts.

Supports 17 providers: Claude Code, Codex CLI, Gemini CLI, Cursor, Aider, Cline, and more (Antigravity read-only).
'casr list' and 'casr info <session-id>' show which sessions exist and what they hold before you convert one.

The conversion carries tool calls and file edits into a format each target provider understands;
source reasoning is dropped unless you pass --keep-reasoning, tool output is truncated (--max-tool-output, default 4000 chars),
and history is capped at about 200k tokens (--max-context-tokens). Quality depends on what was captured — inspect the generated
conversion with 'casr resume <target> <session-id> --dry-run' before trusting it.`,
    connectsTo: ["cass", "ntm", "caam"],
    connectionDescriptions: {
      cass: "Converts the session logs CASS has indexed",
      ntm: "Resumes a session in another of NTM's agents",
      caam: "Switch accounts, then pick up where you left off",
    },
    stars: 25,
    features: [
      "Cross-provider session conversion",
      "Canonical session model",
      "17-provider support",
      "Session listing and inspection",
      "Preview before commit",
    ],
    cliCommands: [
      "casr providers               # List supported providers",
      "casr list                    # Sessions saved for this project",
      "casr resume cod <session-id> # Convert a session and resume in Codex",
      "casr resume cod <session-id> --dry-run  # Inspect conversion",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/cross_agent_session_resumer/main/install.sh" | bash',
    language: "Rust",
  },
  {
    id: "dsr",
    name: "Doodlestein Self-Releaser",
    shortName: "DSR",
    href: "https://github.com/Dicklesworthstone/doodlestein_self_releaser",
    icon: "Package",
    color: "from-orange-500 to-amber-600",
    tagline: "Fallback release infra when CI is throttled",
    description:
      "Reuses your existing GitHub Actions YAML to build releases locally via nektos/act when GitHub Actions is unavailable or rate-limited.",
    deepDescription: `When GitHub Actions hits quota limits or is too slow, DSR runs your release workflow
locally using nektos/act (a local GitHub Actions runner). It reuses the exact same
workflow YAML you already have — no separate release config to maintain.

Linux targets build in Docker via act; macOS and Windows targets build natively on your
own hosts over SSH. Minisign signatures and syft SBOMs ensure release integrity. 'dsr check'
detects throttled Actions runs (queued past the 10-minute default threshold) so you know when to fall back.`,
    connectsTo: ["ru", "slb"],
    connectionDescriptions: {
      ru: "RU syncs the repos before DSR releases them",
      slb: "A release can wait for a second approval",
    },
    stars: 15,
    features: [
      "Reuses existing GitHub Actions YAML",
      "Local builds via nektos/act",
      "Linux via act, macOS/Windows over SSH",
      "Artifact signing with minisign",
      "Throttled-Actions detection (dsr check)",
    ],
    cliCommands: [
      "dsr check                    # Detect throttled Actions runs",
      "dsr build <tool>             # Run local release build",
      "dsr doctor                   # Diagnose release setup",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/doodlestein_self_releaser/main/install.sh" | bash -s -- --easy-mode',
    language: "Bash",
  },
  {
    id: "asb",
    name: "Agent Settings Backup",
    shortName: "ASB",
    href: "https://github.com/Dicklesworthstone/agent_settings_backup_script",
    icon: "Save",
    color: "from-sky-500 to-cyan-600",
    tagline: "Git-versioned backups for AI agent configs",
    description:
      "Creates per-agent git repositories that version-control configuration folders. Supports 13+ agent types with full history and easy restoration.",
    deepDescription: `Before experimenting with hook configurations, auth changes, or shell integrations,
ASB snapshots everything into per-agent git repos. Each backup is a proper git commit
with full history — you can diff, bisect, and restore any previous state.

Supports Claude Code, Cursor, Codex, Antigravity, Aider, Cline, and more. The backup repos
contain agent-specific settings, MCP configs, hooks, and local preferences.

Login tokens and API key files (.credentials.json, auth.json, oauth_creds.json, .env) are excluded by default
(ASB_INCLUDE_CREDENTIALS=true opts in); still treat backup repos as private.`,
    connectsTo: ["caam", "dcg"],
    connectionDescriptions: {
      caam: "Backs up your configs before CAAM switches accounts",
      dcg: "Backs up hook settings before DCG changes them",
    },
    stars: 10,
    features: [
      "Per-agent git repositories",
      "Full version history with diffs",
      "Easy restoration to any point",
      "13+ agent type support",
      "Automatic commit messages with timestamps",
    ],
    cliCommands: [
      "asb backup                   # Back up all detected agents",
      "asb backup claude            # Back up specific agent",
      "asb history claude           # Show available snapshots",
      "asb version                  # Show ASB version",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/agent_settings_backup_script/main/install.sh" | bash',
    language: "Bash",
  },
  {
    id: "pcr",
    name: "Post-Compact Reminder",
    shortName: "PCR",
    href: "https://github.com/Dicklesworthstone/post_compact_reminder",
    icon: "Bell",
    color: "from-yellow-500 to-amber-600",
    tagline: "Forces AGENTS.md re-read after Claude Code compaction",
    description:
      "A Claude Code hook that detects context compaction events and injects a reminder to re-read AGENTS.md, preventing agents from forgetting project rules.",
    deepDescription: `When Claude Code compacts its context window, project-specific rules from AGENTS.md
can be lost. PCR is a Claude Code hook that fires after compaction events, injecting
a system reminder to re-read the project's AGENTS.md file.

Zero runtime overhead — it only activates on compaction events. Configurable reminder
text lets you customize what gets injected. The hook script lives at
~/.local/bin/claude-post-compact-reminder and is registered in Claude Code settings.

This is a hook, not an interactive CLI. Verify installation by checking both the hook
script and the Claude settings entry.`,
    connectsTo: ["dcg"],
    connectionDescriptions: {
      dcg: "Both are hooks that keep Claude to your rules",
    },
    stars: 40,
    features: [
      "Auto-detects compaction events",
      "Injects AGENTS.md re-read reminder",
      "Zero overhead (only fires on compaction)",
      "Configurable reminder text",
      "Works alongside other Claude Code hooks",
    ],
    cliCommands: [
      'test -x "$HOME/.local/bin/claude-post-compact-reminder"  # Verify hook exists',
      'grep "post-compact-reminder" ~/.claude/settings.json     # Verify registration',
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/post_compact_reminder/main/install-post-compact-reminder.sh" | bash -s -- --yes',
    language: "Bash",
  },
  {
    id: "ee",
    name: "Eidetic Engine",
    shortName: "EE",
    href: "https://github.com/Dicklesworthstone/eidetic_engine_cli",
    icon: "Brain",
    color: "from-violet-500 to-purple-600",
    tagline: "Durable, explainable local memory for coding agents",
    description:
      "Stores typed durable memories (rules, decisions, failures, conventions) with hybrid BM25 + local vector search, and packs the most relevant ones into a token-budgeted context pack for each task.",
    deepDescription: `Agents forget everything between sessions. EE gives them durable, local-first memory:
typed entries with confidence that decays over time, harmful memories demoted, and every
retrieval explained with a per-item score breakdown and evidence pointer.

'ee pack "<task>"' builds a token-budgeted context pack for the current task, with
deterministic pack hashes and a versioned JSON contract on every machine-facing command.
'ee import cass' mines your existing CASS session corpus so real agent history becomes
searchable evidence. 'ee preflight' offers advisory risk lookup before destructive commands.

Everything runs locally: hybrid BM25 + Model2Vec embeddings and SQLite storage, with no
cloud dependency, no paid API, and no required daemon.`,
    connectsTo: ["cm", "cass"],
    connectionDescriptions: {
      cm: "CM writes playbooks, EE recalls facts for one task",
      cass: "Imports CASS sessions as evidence for its memories",
    },
    stars: 25,
    features: [
      "Hybrid BM25 + local vector retrieval with explainable scores",
      "Typed durable memories with confidence decay",
      "CASS session import turns agent history into evidence",
      "Token-budgeted context packs with deterministic hashes",
      "Advisory pre-flight risk lookup before destructive commands",
    ],
    cliCommands: [
      'ee pack "fix the auth bug"   # Build a context pack for a task',
      'ee remember "<rule text>"    # Capture a durable rule',
      "ee doctor --json             # Health check",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/eidetic_engine_cli/main/install.sh" | bash -s -- --easy-mode',
    language: "Rust",
  },
  {
    id: "fmd",
    name: "Franken Markdown",
    shortName: "FMD",
    href: "https://github.com/Dicklesworthstone/franken_markdown",
    icon: "FileText",
    color: "from-amber-500 to-orange-600",
    tagline: "One binary turns Markdown into polished HTML and PDF",
    description:
      "A clean-room, pure-Rust Markdown engine that renders self-contained HTML and tagged compact PDF from one AST, with no browser, LaTeX, or Node stack required.",
    deepDescription: `FMD owns the entire rendering pipeline: parser, AST, theme model, HTML emitter,
syntax highlighter, table layout, typography (Knuth-Plass line breaking, hyphenation,
kerning), font subsetting, SVG-to-PDF vector drawing, and PDF serialization.

HTML output is fully self-contained: inlined CSS, embedded font subsets, data-URI
images, and dark mode. PDF output is tagged and compact with real typography. Renders
are deterministic: the same input and options always produce the same bytes, and
SOURCE_DATE_EPOCH controls PDF dates for reproducible builds.

Agents get a machine-facing surface too: 'fmd capabilities --json', 'fmd doctor --json',
and 'fmd --robot-triage' return stable JSON, and 'fmd render --to both --json' emits a
machine-readable status for every render in CI.`,
    connectsTo: ["dsr", "ms"],
    connectionDescriptions: {
      dsr: "Turns release notes into a page that ships with the build",
      ms: "Turns a skill's Markdown into a PDF you can share",
    },
    stars: 30,
    features: [
      "Self-contained HTML with inlined CSS, fonts, and dark mode",
      "Tagged compact PDF with real typography from the same AST",
      "Deterministic renders: same input yields same bytes",
      "Clean-room syntax highlighting plus Mermaid and SVG fidelity",
      "WASM/browser package with native parity",
    ],
    cliCommands: [
      "fmd README.md --out README.html   # Self-contained HTML",
      "fmd README.md --to pdf            # Tagged compact PDF",
      "fmd render SPEC.md --to both --json   # CI render, JSON status",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/franken_markdown/main/install.sh" | bash -s -- --easy-mode',
    language: "Rust",
  },
  {
    id: "pi",
    name: "Pi Agent (Rust)",
    shortName: "PI",
    href: "https://github.com/Dicklesworthstone/pi_agent_rust",
    icon: "Bot",
    color: "from-cyan-500 to-sky-600",
    tagline: "Native single-binary coding agent with local model support",
    description:
      "A from-scratch Rust port of the Pi coding agent: streaming responses with inline thinking, a full built-in toolset, and multi-provider support including zero-config local models.",
    deepDescription: `Pi Agent Rust is a native, single-binary AI coding agent for the terminal. It streams
model responses with extended thinking inline, ships a full built-in toolset (read,
write, edit, hashline_edit, bash, grep, find, ls, plus opt-in subagent and todo), and
drives Rust subagents defined in plain Markdown.

It supports many providers, including built-in local ones (ollama, llama.cpp, and mistral.rs need
no API key; LM Studio is also built in), plus any OpenAI-compatible server via ~/.pi/agent/models.json.

Compared to the TypeScript original: native cold start with no Node/Bun bootstrap,
bounded-resource long sessions (SQLite index + segmented log for fast resume), and a
capability-gated extension security model with two-stage exec mediation, a per-extension
trust lifecycle, kill switches, and a tamper-evident risk ledger.`,
    connectsTo: ["ntm", "caam"],
    connectionDescriptions: {
      ntm: "Runs in an NTM session next to Claude and Codex",
      caam: "Useful when you point Pi at a hosted model",
    },
    stars: 45,
    features: [
      "Streaming responses with inline extended thinking",
      "Full built-in toolset plus Markdown-defined Rust subagents",
      "Multi-provider support including zero-config local models",
      "Capability-gated extensions with two-stage exec mediation",
      "Bounded-resource long sessions with fast SQLite resume",
    ],
    cliCommands: [
      'pi "refactor this function"   # Interactive session',
      'pi -p "explain" < error.log   # Single-shot scripted mode',
      "pi --continue                 # Resume the last session",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/pi_agent_rust/main/install.sh" | bash -s -- --yes --easy-mode',
    language: "Rust",
  },
  {
    id: "pfr",
    name: "Power Failure Resumer",
    shortName: "PFR",
    href: "https://github.com/Dicklesworthstone/power_failure_resumer",
    icon: "Power",
    color: "from-red-500 to-rose-600",
    tagline: "Bring a whole agent fleet back after a blackout",
    description:
      "Detects agent sessions killed by a hard power cut by clustering files whose writes stopped just before boot, then reopens each one with its recorded model and resume command.",
    deepDescription: `A blackout leaves a forensic signature: every process mid-write stops touching its
session file at nearly the same wall-clock moment just before boot. PFR scans Codex and
Claude Code session files, isolates that simultaneous-death pocket, and scores the
confidence that it was a real crash, with printed reasons.

Sessions you already resumed by hand are skipped (found via ps). Decisions are frozen
into last-plan.json so discovery and reopening are separate, repeatable steps. Each
victim reopens in its own Ghostty tab on macOS (its own ghostty window on Linux) running its exact resume command on the model it
was actually using. PFR then polls ps for resume evidence, writes last-report.json, and
exits non-zero on silent failures.

There is no --version flag; health-check with 'pfr --doctor --json'. It is a local
workstation tool: headless servers can plan and inspect but not reopen terminal tabs.`,
    connectsTo: ["casr", "ntm"],
    connectionDescriptions: {
      casr: "CASR moves a session, PFR brings it back after a crash",
      ntm: "Leaves NTM's own panes alone unless you say otherwise",
    },
    stars: 15,
    features: [
      "Pre-boot mtime crash-cluster detection with scored confidence",
      "Frozen recovery plans so discovery and reopening are repeatable",
      "Model-matched resume commands for Codex and Claude Code",
      "Post-open verification against ps with a JSON report",
      "Skips sessions already resumed by hand",
    ],
    cliCommands: [
      "pfr --dry-run                # Preview the recovery plan",
      "pfr -y                       # Reopen every crashed session",
      "pfr --doctor --json          # Health check",
    ],
    installCommand:
      'curl -fsSL "https://raw.githubusercontent.com/Dicklesworthstone/power_failure_resumer/main/install.sh" | bash -s -- --easy-mode',
    language: "Bash",
  },
];

// Merge basic metadata from manifest (source of truth for names, taglines,
// stars, language, href). Rich UI data (deepDescription, connectsTo,
// connectionDescriptions, icon, color) stays hand-maintained.
export const flywheelTools: FlywheelTool[] = _flywheelTools.map((tool) => {
  const gen = getManifestTool(tool.id);
  if (!gen) return tool;
  return {
    ...tool,
    name: gen.displayName,
    shortName: gen.shortName,
    href: gen.href ?? tool.href,
    tagline: gen.tagline,
    stars: gen.stars ?? tool.stars,
    language: gen.language ?? tool.language,
    features: gen.features.length > 0 ? gen.features : tool.features,
  };
});

export const flywheelToolCount = flywheelTools.length;
export const flywheelTotalStars = flywheelTools.reduce((sum, tool) => sum + (tool.stars ?? 0), 0);
export const flywheelTotalStarsLabel = new Intl.NumberFormat("en", {
  notation: "compact",
  maximumFractionDigits: 1,
}).format(flywheelTotalStars);

// ============================================================
// HELPER FUNCTIONS
// ============================================================

export function getToolSynergy(toolId: string): number {
  const tool = flywheelTools.find((t) => t.id === toolId);
  if (!tool) return 0;
  let connections = tool.connectsTo.length;
  connections += flywheelTools.filter((t) => t.connectsTo.includes(toolId)).length;
  return connections;
}

export function getToolsBySynergy(): FlywheelTool[] {
  return [...flywheelTools].sort((a, b) => getToolSynergy(b.id) - getToolSynergy(a.id));
}

export function getAllConnections(): Array<{ from: string; to: string }> {
  const seen = new Set<string>();
  const connections: Array<{ from: string; to: string }> = [];
  flywheelTools.forEach((tool) => {
    tool.connectsTo.forEach((targetId) => {
      const key = [tool.id, targetId].sort().join("-");
      if (!seen.has(key)) {
        seen.add(key);
        connections.push({ from: tool.id, to: targetId });
      }
    });
  });
  return connections;
}

export function getPromptsByCategory(category: AgentPrompt["category"]): AgentPrompt[] {
  return agentPrompts.filter((p) => p.category === category);
}

export function getScenarioById(id: string): WorkflowScenario | undefined {
  return workflowScenarios.find((s) => s.id === id);
}
