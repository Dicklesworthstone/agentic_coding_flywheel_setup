"use client";

import {
  AlertTriangle,
  Bot,
  CheckCircle,
  CheckCircle2,
  Circle,
  Clock,
  FolderSync,
  Loader2,
  Play,
  RefreshCw,
  Settings,
  Shield,
  Terminal,
  XCircle,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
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

export function RuLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Master multi-repo synchronization and AI-driven commit automation with RU.
      </GoalBanner>

      {/* Section 1: What Is RU */}
      <Section title="What Is RU?" icon={<RefreshCw className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>RU (Repo Updater)</Highlight> manages dozens of GitHub repositories. One
          command syncs everything, and another groups the changes in your dirty repos into commits.
        </Paragraph>
        <Paragraph>
          Without RU, you&apos;d manually cd into each repo and run git pull. With 20+ repos,
          that&apos;s tedious and error-prone. RU handles it all with parallel workers.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<FolderSync className="h-5 w-5" />}
              title="Parallel Sync"
              description="Work-stealing queue syncs repos 4x faster"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<Bot className="h-5 w-5" />}
              title="Commit Sweep"
              description="Group dirty worktrees into conventional commits"
              gradient="from-violet-500/20 to-purple-500/20"
            />
            <FeatureCard
              icon={<Clock className="h-5 w-5" />}
              title="Resume Support"
              description="Pick up where you left off"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Shield className="h-5 w-5" />}
              title="Git Plumbing"
              description="No string parsing, locale-safe"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>

        <div className="mt-8">
          <InteractiveRepoSync />
        </div>
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.15}>
        <Paragraph>Start with these core commands. They cover 90% of daily usage.</Paragraph>

        <CommandList
          commands={[
            { command: "ru sync", description: "Clone missing + pull all repos" },
            { command: "ru sync -j4", description: "Parallel sync with 4 workers" },
            { command: "ru sync --autostash", description: "Stash local changes before pull" },
            { command: "ru status", description: "Check all repo states" },
            { command: "ru status --fetch", description: "Fetch + show ahead/behind" },
            { command: "ru list --paths", description: "Show all repo paths" },
            { command: "ru doctor", description: "Health check RU installation" },
          ]}
        />

        <TipBox variant="tip">
          Use <code>ru sync --resume</code> if sync was interrupted. RU remembers progress.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Commit Sweep */}
      <Section
        title="Commit Sweep: Clean Up Dirty Worktrees"
        icon={<Bot className="h-5 w-5" />}
        delay={0.2}
      >
        <Paragraph>
          After a swarm session you are left with dirty worktrees across many repos.{" "}
          <Highlight>ru commit-sweep</Highlight> groups the changes in each repo into logical
          conventional commits. It is a dry-run by default: you see the plan first and apply it with{" "}
          <code>--execute</code>.
        </Paragraph>

        <CodeBlock
          code={`# Phase 1: Scan
# RU finds every repo with uncommitted changes

# Phase 2: Plan (default, no git writes)
# Changes are grouped into logical conventional commits
# Manually staged files stay their own group with --respect-staging

# Phase 3: Execute
# ru commit-sweep --execute runs the planned commits with plain git`}
          filename="Three-Phase Workflow"
        />

        <CommandList
          commands={[
            {
              command: "ru commit-sweep",
              description: "Preview the commit plan (dry-run is the default)",
            },
            { command: "ru commit-sweep --execute", description: "Run the planned commits" },
            {
              command: "ru commit-sweep --respect-staging",
              description: "Keep manually staged files as their own commit",
            },
            {
              command: 'ru commit-sweep --repos="cass*"',
              description: "Limit the sweep to repos matching a glob",
            },
          ]}
        />

        <TipBox variant="warning">
          Read the plan before adding <code>--execute</code>: the sweep commits everything it
          grouped, in every matching repo.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: AI Code Review */}
      <Section title="AI Code Review" icon={<CheckCircle className="h-5 w-5" />} delay={0.23}>
        <Paragraph>
          RU can orchestrate AI-assisted reviews of open GitHub issues and pull requests across
          your repos using <Highlight>ru review</Highlight>. The review system integrates with
          ntm&apos;s robot mode to spawn Claude agents for thorough analysis.
        </Paragraph>

        <CommandList
          commands={[
            {
              command: "ru review",
              description: "Prioritize open GitHub issues/PRs across your repos (plan mode)",
            },
            { command: "ru review --dry-run", description: "Discovery only, no agent sessions" },
            { command: "ru review --priority=high", description: "Only high and critical items" },
            { command: "ru review --apply --push", description: "Execute approved plans and push" },
          ]}
        />

        <TipBox variant="tip">
          Combine with <code>ubs</code> for comprehensive coverage: run <code>ubs .</code> for
          static analysis, then <code>ru review</code> to work through open issues and PRs.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 5: Configuration */}
      <Section title="Configuration" icon={<Settings className="h-5 w-5" />} delay={0.25}>
        <Paragraph>RU follows XDG conventions. Configure once, sync everywhere.</Paragraph>

        <CodeBlock
          code={`# Base directory for repositories
PROJECTS_DIR=/data/projects

# Parallel workers (1-8)
PARALLEL=4

# Update strategy: ff-only | rebase | merge
UPDATE_STRATEGY=ff-only

# Auto-stash local changes before pull
AUTOSTASH=false`}
          filename="~/.config/ru/config"
        />

        <CodeBlock
          code={`# Shorthand
Dicklesworthstone/ntm
Dicklesworthstone/beads_viewer

# With branch
owner/repo@develop

# Custom local name
owner/repo as my-fork

# SSH URL
git@github.com:owner/repo.git as myrepo`}
          filename="~/.config/ru/repos.d/public.txt"
        />

        <TipBox variant="tip">
          Run <code>ru init --example</code> to create starter config files.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 6: Integration */}
      <Section title="Tool Integration" icon={<Zap className="h-5 w-5" />} delay={0.3}>
        <Paragraph>RU becomes more powerful when combined with other flywheel tools.</Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          <div className="py-4">
            <dt className="font-semibold text-foreground">RU + NTM</dt>
            <dd className="mt-1 text-muted-foreground">
              <InlineCode>ru review --mode=ntm</InlineCode> drives its Claude sessions through NTM.
              NTM manages the tmux panes, RU orchestrates the review workflow.
            </dd>
          </div>
          <div className="py-4">
            <dt className="font-semibold text-foreground">RU + BV</dt>
            <dd className="mt-1 text-muted-foreground">
              After syncing repos, use BV to check beads across all projects. Combine{" "}
              <InlineCode>ru status</InlineCode> with <InlineCode>bv --robot-triage</InlineCode>.
            </dd>
          </div>
          <div className="py-4">
            <dt className="font-semibold text-foreground">RU + Mail</dt>
            <dd className="mt-1 text-muted-foreground">
              Agents can claim repos via Mail to prevent conflicts during parallel{" "}
              <InlineCode>ru review</InlineCode> sessions.
            </dd>
          </div>
        </dl>
      </Section>

      <Divider />

      {/* Section 7: Exit Codes */}
      <Section title="Exit Codes" icon={<Play className="h-5 w-5" />} delay={0.35}>
        <Paragraph>RU uses meaningful exit codes for scripting and automation.</Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          {[
            ["0", "Success"],
            ["1", "Partial failure (some repos failed)"],
            ["2", "Conflicts (manual resolution needed)"],
            ["5", "Interrupted (use --resume)"],
          ].map(([code, meaning]) => (
            <div key={code} className="flex items-baseline gap-4 py-3">
              <dt className="w-6 shrink-0 font-mono font-bold text-foreground">{code}</dt>
              <dd className="text-muted-foreground">{meaning}</dd>
            </div>
          ))}
        </dl>
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// InteractiveRepoSync - Multi-repo sync operations center with 6 scenarios
// ---------------------------------------------------------------------------

type RepoSyncStatus =
  | "pending"
  | "cloning"
  | "pulling"
  | "dirty"
  | "ai-commit"
  | "conflict"
  | "synced"
  | "error";

interface SyncRepo {
  name: string;
  owner: string;
  status: RepoSyncStatus;
  progress: number;
  branch: string;
  ahead: number;
  behind: number;
  changedFiles: number;
  commitMsg: string;
  lastAction: string;
}

type ScenarioId =
  | "parallel-sync"
  | "initial-clone"
  | "dirty-detect"
  | "ai-commit"
  | "conflict-resolve"
  | "full-sweep";

interface Scenario {
  id: ScenarioId;
  label: string;
  description: string;
  command: string;
}

const SCENARIOS: Scenario[] = [
  {
    id: "parallel-sync",
    label: "Parallel Sync",
    description: "10 repos synced with 4 workers",
    command: "ru sync -j4",
  },
  {
    id: "initial-clone",
    label: "Initial Clone",
    description: "Clone missing repos from manifest",
    command: "ru sync --clone-only",
  },
  {
    id: "dirty-detect",
    label: "Dirty Detection",
    description: "Identify repos with uncommitted changes",
    command: "ru status --fetch",
  },
  {
    id: "ai-commit",
    label: "Commit Plan",
    description: "Group dirty changes into conventional commits (dry-run)",
    command: "ru commit-sweep",
  },
  {
    id: "conflict-resolve",
    label: "Conflict Resolution",
    description: "Detect and report merge conflicts",
    command: "ru sync --autostash",
  },
  {
    id: "full-sweep",
    label: "Execute Sweep",
    description: "Run the planned commits across every dirty repo",
    command: "ru commit-sweep --execute",
  },
];

const ALL_REPOS: SyncRepo[] = [
  {
    name: "ntm",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "main",
    ahead: 0,
    behind: 3,
    changedFiles: 0,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "beads_rust",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "main",
    ahead: 0,
    behind: 1,
    changedFiles: 0,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "cass",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "develop",
    ahead: 2,
    behind: 0,
    changedFiles: 4,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "slb",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "main",
    ahead: 0,
    behind: 5,
    changedFiles: 0,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "dcg",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "main",
    ahead: 1,
    behind: 2,
    changedFiles: 2,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "ubs",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "main",
    ahead: 0,
    behind: 0,
    changedFiles: 0,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "ru",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "main",
    ahead: 0,
    behind: 7,
    changedFiles: 0,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "caam",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "main",
    ahead: 0,
    behind: 0,
    changedFiles: 1,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "flywheel",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "main",
    ahead: 0,
    behind: 4,
    changedFiles: 0,
    commitMsg: "",
    lastAction: "",
  },
  {
    name: "bv",
    owner: "Dicklesworthstone",
    status: "pending",
    progress: 0,
    branch: "feat/ui",
    ahead: 3,
    behind: 1,
    changedFiles: 6,
    commitMsg: "",
    lastAction: "",
  },
];

const AI_COMMIT_MESSAGES = [
  "fix(parser): handle edge case in nested TOML arrays",
  "refactor(core): extract validation into shared module",
  "feat(api): add batch endpoint for parallel queries",
  "chore(deps): bump framer-motion to v12.1.0",
  "fix(ui): correct z-index stacking in modal overlay",
  "docs(readme): update CLI usage examples",
];

function InteractiveRepoSync() {
  const [activeScenario, setActiveScenario] = useState<ScenarioId>("parallel-sync");
  const [repos, setRepos] = useState<SyncRepo[]>(() => ALL_REPOS.map((r) => ({ ...r })));
  const [isRunning, setIsRunning] = useState(false);
  const [terminalLines, setTerminalLines] = useState<string[]>([]);
  const [aiTyping, setAiTyping] = useState("");
  const [aiTargetRepo, setAiTargetRepo] = useState("");
  const [completedScenario, setCompletedScenario] = useState(false);
  const [workerSlots, setWorkerSlots] = useState<(string | null)[]>([null, null, null, null]);
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);
  const terminalRef = useRef<HTMLDivElement>(null);

  const clearTimers = useCallback(() => {
    timersRef.current.forEach((t) => clearTimeout(t));
    timersRef.current = [];
  }, []);

  const addTimer = useCallback((fn: () => void, ms: number) => {
    const id = setTimeout(fn, ms);
    timersRef.current.push(id);
    return id;
  }, []);

  const addTerminalLine = useCallback((line: string) => {
    setTerminalLines((prev) => [...prev.slice(-14), line]);
  }, []);

  // Auto-scroll terminal
  useEffect(() => {
    if (terminalRef.current) {
      terminalRef.current.scrollTop = terminalRef.current.scrollHeight;
    }
  }, [terminalLines]);

  const resetAll = useCallback(() => {
    clearTimers();
    setRepos(ALL_REPOS.map((r) => ({ ...r })));
    setTerminalLines([]);
    setAiTyping("");
    setAiTargetRepo("");
    setIsRunning(false);
    setCompletedScenario(false);
    setWorkerSlots([null, null, null, null]);
  }, [clearTimers]);

  // ---- Update a single repo in state ----
  const updateRepo = useCallback((name: string, updates: Partial<SyncRepo>) => {
    setRepos((prev) => prev.map((r) => (r.name === name ? { ...r, ...updates } : r)));
  }, []);

  // ---- Scenario: Parallel Sync ----
  const runParallelSync = useCallback(() => {
    const order = [
      "ntm",
      "beads_rust",
      "slb",
      "ru",
      "cass",
      "dcg",
      "ubs",
      "flywheel",
      "caam",
      "bv",
    ];
    const workerQueue = [...order];
    const delay = 300;
    const activeSlots: (string | null)[] = [null, null, null, null];
    const finishTimes: Record<string, number> = {};

    // Assign duration pseudo-randomly based on name length
    order.forEach((name) => {
      finishTimes[name] = 1200 + name.length * 200;
    });

    // Start initial batch
    for (let s = 0; s < 4 && workerQueue.length > 0; s++) {
      const repo = workerQueue.shift()!;
      activeSlots[s] = repo;
      const staggeredDelay = delay + s * 120;
      addTimer(() => {
        updateRepo(repo, { status: "pulling", progress: 15, lastAction: "git fetch origin" });
        addTerminalLine(`[worker-${s}] pulling ${repo}...`);
        setWorkerSlots((prev) => {
          const next = [...prev];
          next[s] = repo;
          return next;
        });
      }, staggeredDelay);
    }

    // Process completions + next starts. Delays count from the moment a worker
    // picks the repo up, so the four workers really do overlap.
    const processedRepos: string[] = [];

    const scheduleCompletion = (repoName: string, slotIndex: number, startDelay = 0) => {
      const isError = repoName === "bv"; // bv has conflicts in this scenario
      const thisDuration = finishTimes[repoName] ?? 1500;

      // Progress ticks
      const ticks = 4;
      for (let t = 1; t <= ticks; t++) {
        const tickDelay = startDelay + (thisDuration / ticks) * t;
        const prog = Math.min(15 + (85 / ticks) * t, isError ? 60 : 100);
        addTimer(() => updateRepo(repoName, { progress: prog }), tickDelay);
      }

      addTimer(() => {
        if (isError) {
          updateRepo(repoName, {
            status: "conflict",
            progress: 60,
            lastAction: "CONFLICT in merge",
          });
          addTerminalLine(`[worker-${slotIndex}] CONFLICT: ${repoName}, manual resolution needed`);
        } else {
          updateRepo(repoName, {
            status: "synced",
            progress: 100,
            lastAction: "fast-forward to origin/main",
          });
          addTerminalLine(`[worker-${slotIndex}] synced ${repoName} (ff)`);
        }
        processedRepos.push(repoName);

        // Assign next from queue
        if (workerQueue.length > 0) {
          const next = workerQueue.shift()!;
          activeSlots[slotIndex] = next;
          setWorkerSlots((prev) => {
            const n = [...prev];
            n[slotIndex] = next;
            return n;
          });
          updateRepo(next, { status: "pulling", progress: 10, lastAction: "git fetch origin" });
          addTerminalLine(`[worker-${slotIndex}] pulling ${next}...`);
          scheduleCompletion(next, slotIndex);
        } else {
          activeSlots[slotIndex] = null;
          setWorkerSlots((prev) => {
            const n = [...prev];
            n[slotIndex] = null;
            return n;
          });
        }

        // Check if all done
        if (processedRepos.length === order.length) {
          addTimer(() => {
            addTerminalLine("9/10 synced, 1 conflict (exit code 2)");
            setIsRunning(false);
            setCompletedScenario(true);
          }, 400);
        }
      }, startDelay + thisDuration);
    };

    // Schedule first batch completions
    for (let s = 0; s < 4; s++) {
      if (activeSlots[s]) {
        scheduleCompletion(activeSlots[s]!, s, delay + s * 120);
      }
    }
  }, [addTimer, addTerminalLine, updateRepo]);

  // ---- Scenario: Initial Clone ----
  const runInitialClone = useCallback(() => {
    const cloneOrder = ["ntm", "beads_rust", "cass", "slb", "dcg"];
    const delay = 200;

    addTerminalLine("$ ru sync --clone-only");
    addTerminalLine("Scanning repos.d/ manifest...");

    addTimer(() => addTerminalLine(`Found ${cloneOrder.length} missing repos to clone`), 600);

    cloneOrder.forEach((name, i) => {
      const startDelay = delay + i * 1600;

      addTimer(() => {
        updateRepo(name, {
          status: "cloning",
          progress: 10,
          lastAction: `git clone git@github.com:Dicklesworthstone/${name}.git`,
        });
        addTerminalLine(`Cloning ${name}...`);
      }, startDelay);

      // Progress ticks
      for (let t = 1; t <= 5; t++) {
        addTimer(
          () => {
            updateRepo(name, { progress: Math.min(10 + t * 18, 100) });
          },
          startDelay + t * 280,
        );
      }

      addTimer(() => {
        updateRepo(name, { status: "synced", progress: 100, lastAction: "clone complete" });
        addTerminalLine(`Cloned ${name} (${Math.floor(12 + name.length * 2.3)}MB)`);
      }, startDelay + 1400);
    });

    addTimer(
      () => {
        addTerminalLine(`${cloneOrder.length}/${cloneOrder.length} cloned (exit code 0)`);
        setIsRunning(false);
        setCompletedScenario(true);
      },
      delay + cloneOrder.length * 1600 + 400,
    );
  }, [addTimer, addTerminalLine, updateRepo]);

  // ---- Scenario: Dirty Detection ----
  const runDirtyDetect = useCallback(() => {
    const dirtyRepos = ["cass", "dcg", "caam", "bv"];
    const cleanRepos = ["ntm", "beads_rust", "slb", "ubs", "ru", "flywheel"];
    const delay = 200;

    addTerminalLine("$ ru status --fetch");
    addTerminalLine("Fetching all remotes...");

    // Scan all repos
    [...cleanRepos, ...dirtyRepos].forEach((name, i) => {
      const scanDelay = delay + 400 + i * 350;
      addTimer(() => {
        const isDirty = dirtyRepos.includes(name);
        const repo = ALL_REPOS.find((r) => r.name === name)!;
        updateRepo(name, {
          status: isDirty ? "dirty" : "synced",
          progress: 100,
          changedFiles: isDirty ? repo.changedFiles : 0,
          lastAction: isDirty ? `${repo.changedFiles} modified files` : "clean",
        });
        if (isDirty) {
          addTerminalLine(
            `  DIRTY  ${name} (${repo.changedFiles} files, +${repo.ahead} -${repo.behind})`,
          );
        } else {
          addTerminalLine(`  CLEAN  ${name}`);
        }
      }, scanDelay);
    });

    addTimer(
      () => {
        addTerminalLine("4 dirty, 6 clean (exit code 0)");
        setIsRunning(false);
        setCompletedScenario(true);
      },
      delay + 400 + 10 * 350 + 500,
    );
  }, [addTimer, addTerminalLine, updateRepo]);

  // ---- Scenario: AI Commit ----
  const runAiCommit = useCallback(() => {
    const dirtyRepos = ["cass", "dcg", "bv"];
    const delay = 200;

    addTerminalLine("$ ru commit-sweep");
    addTerminalLine("Phase 1: Scanning for dirty repos (dry-run)...");

    // Mark dirty repos
    dirtyRepos.forEach((name, i) => {
      addTimer(
        () => {
          const repo = ALL_REPOS.find((r) => r.name === name)!;
          updateRepo(name, { status: "dirty", progress: 30, changedFiles: repo.changedFiles });
          addTerminalLine(`Found dirty: ${name} (${repo.changedFiles} files)`);
        },
        delay + 600 + i * 400,
      );
    });

    // AI analysis per repo
    let aiDelay = delay + 600 + dirtyRepos.length * 400 + 600;

    dirtyRepos.forEach((name, i) => {
      const msgIndex = i % AI_COMMIT_MESSAGES.length;
      const msg = AI_COMMIT_MESSAGES[msgIndex];

      addTimer(() => {
        addTerminalLine(`Phase 2: Grouping changes in ${name}...`);
        updateRepo(name, { status: "ai-commit", progress: 50 });
        setAiTargetRepo(name);
        setAiTyping("");
      }, aiDelay);

      // Type out the commit message character by character
      const chars = msg.split("");
      chars.forEach((char, ci) => {
        addTimer(
          () => {
            setAiTyping((prev) => prev + char);
          },
          aiDelay + 400 + ci * 35,
        );
      });

      const typingDuration = 400 + chars.length * 35 + 300;

      addTimer(() => {
        updateRepo(name, {
          status: "synced",
          progress: 100,
          commitMsg: msg,
          lastAction: "commit planned",
        });
        addTerminalLine(`  Planned: "${msg}"`);
        setAiTyping("");
        setAiTargetRepo("");
      }, aiDelay + typingDuration);

      aiDelay += typingDuration + 500;
    });

    addTimer(() => {
      addTerminalLine(`${dirtyRepos.length} repos planned, nothing committed yet (exit code 0)`);
      setIsRunning(false);
      setCompletedScenario(true);
    }, aiDelay + 300);
  }, [addTimer, addTerminalLine, updateRepo]);

  // ---- Scenario: Conflict Resolution ----
  const runConflictResolve = useCallback(() => {
    const syncRepos = ["ntm", "dcg", "bv", "slb"];
    const delay = 200;

    addTerminalLine("$ ru sync --autostash");

    syncRepos.forEach((name, i) => {
      const startDelay = delay + 400 + i * 2000;

      addTimer(() => {
        updateRepo(name, { status: "pulling", progress: 20, lastAction: "git stash" });
        addTerminalLine(`[${name}] stashing local changes...`);
      }, startDelay);

      addTimer(() => {
        updateRepo(name, { progress: 50, lastAction: "git pull --rebase" });
        addTerminalLine(`[${name}] pulling with rebase...`);
      }, startDelay + 600);

      if (name === "bv") {
        // Conflict scenario
        addTimer(() => {
          updateRepo(name, {
            status: "conflict",
            progress: 65,
            lastAction: "CONFLICT: src/main.rs",
          });
          addTerminalLine(`[${name}] CONFLICT in src/main.rs, stash pop failed`);
        }, startDelay + 1200);

        addTimer(() => {
          addTerminalLine(`[${name}] Attempting auto-resolve via 3-way merge...`);
        }, startDelay + 1500);

        addTimer(() => {
          updateRepo(name, {
            status: "synced",
            progress: 100,
            lastAction: "conflict auto-resolved",
          });
          addTerminalLine(`[${name}] Conflict auto-resolved, stash re-applied`);
        }, startDelay + 1800);
      } else {
        addTimer(() => {
          updateRepo(name, { status: "synced", progress: 100, lastAction: "ff + stash pop" });
          addTerminalLine(`[${name}] synced, stash re-applied`);
        }, startDelay + 1200);
      }
    });

    addTimer(
      () => {
        addTerminalLine("4/4 synced, 1 conflict auto-resolved (exit code 0)");
        setIsRunning(false);
        setCompletedScenario(true);
      },
      delay + 400 + syncRepos.length * 2000 + 500,
    );
  }, [addTimer, addTerminalLine, updateRepo]);

  // ---- Scenario: Full Sweep ----
  const runFullSweep = useCallback(() => {
    const sweepRepos = ["cass", "dcg", "caam", "bv", "ntm", "slb"];
    const delay = 200;

    addTerminalLine("$ ru commit-sweep --execute");
    addTerminalLine("Executing planned commits...");

    // Phase 1: Detect dirty
    sweepRepos.forEach((name, i) => {
      addTimer(
        () => {
          const repo = ALL_REPOS.find((r) => r.name === name)!;
          updateRepo(name, {
            status: "dirty",
            progress: 15,
            changedFiles: Math.max(repo.changedFiles, 1),
          });
        },
        delay + 300 + i * 150,
      );
    });

    addTimer(
      () => {
        addTerminalLine(`Found ${sweepRepos.length} repos needing attention`);
      },
      delay + 300 + sweepRepos.length * 150 + 200,
    );

    // Phase 2: Parallel AI commit (2 at a time for visual clarity)
    let agentDelay = delay + 1600;
    for (let batch = 0; batch < sweepRepos.length; batch += 2) {
      const batchRepos = sweepRepos.slice(batch, batch + 2);

      batchRepos.forEach((name, bi) => {
        const msgIdx = (batch + bi) % AI_COMMIT_MESSAGES.length;

        addTimer(
          () => {
            updateRepo(name, { status: "ai-commit", progress: 50 });
            addTerminalLine(`[${name}] grouping changes...`);
          },
          agentDelay + bi * 150,
        );

        addTimer(
          () => {
            updateRepo(name, { progress: 80, commitMsg: AI_COMMIT_MESSAGES[msgIdx] });
            addTerminalLine(`[${name}] commit: "${AI_COMMIT_MESSAGES[msgIdx].slice(0, 40)}..."`);
          },
          agentDelay + 1000 + bi * 150,
        );

        addTimer(
          () => {
            updateRepo(name, {
              status: "synced",
              progress: 100,
              changedFiles: 0,
              lastAction: "committed",
            });
          },
          agentDelay + 1600 + bi * 150,
        );
      });

      agentDelay += 2000;
    }

    addTimer(() => {
      addTerminalLine(`${sweepRepos.length}/${sweepRepos.length} swept (exit code 0)`);
      setIsRunning(false);
      setCompletedScenario(true);
    }, agentDelay + 400);
  }, [addTimer, addTerminalLine, updateRepo]);

  // ---- Run selected scenario ----
  const runScenario = useCallback(() => {
    resetAll();
    addTimer(() => {
      setIsRunning(true);
      switch (activeScenario) {
        case "parallel-sync":
          runParallelSync();
          break;
        case "initial-clone":
          runInitialClone();
          break;
        case "dirty-detect":
          runDirtyDetect();
          break;
        case "ai-commit":
          runAiCommit();
          break;
        case "conflict-resolve":
          runConflictResolve();
          break;
        case "full-sweep":
          runFullSweep();
          break;
      }
    }, 80);
  }, [
    activeScenario,
    resetAll,
    addTimer,
    runParallelSync,
    runInitialClone,
    runDirtyDetect,
    runAiCommit,
    runConflictResolve,
    runFullSweep,
  ]);

  useEffect(() => clearTimers, [clearTimers]);

  const scenario = SCENARIOS.find((s) => s.id === activeScenario)!;
  const count = (...statuses: RepoSyncStatus[]) =>
    repos.filter((r) => statuses.includes(r.status)).length;
  const errorCount = count("conflict", "error");
  const readings = [
    { label: "clean", value: count("synced"), tone: "text-green" },
    { label: "active", value: count("pulling", "cloning", "ai-commit"), tone: "text-primary" },
    { label: "dirty", value: count("dirty", "ai-commit"), tone: "text-amber" },
    { label: "issues", value: errorCount, tone: "text-destructive" },
  ];

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="grid grid-cols-2 gap-px border-b border-border bg-border sm:grid-cols-3">
        {SCENARIOS.map((s) => (
          <button
            key={s.id}
            type="button"
            aria-pressed={activeScenario === s.id}
            onClick={() => {
              if (!isRunning) {
                setActiveScenario(s.id);
                resetAll();
              }
            }}
            // aria-disabled, not disabled: the click handler already ignores
            // clicks mid-run, and the buttons must stay focusable so keyboard
            // users keep their place.
            aria-disabled={isRunning || undefined}
            className={cn(
              "min-h-11 px-4 py-2 text-left text-sm font-semibold leading-snug transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              activeScenario === s.id ? "bg-muted text-primary" : "bg-card text-foreground",
              isRunning ? "cursor-not-allowed" : "hover:bg-muted",
            )}
          >
            {s.label}
          </button>
        ))}
      </div>

      {/* Command bar */}
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 px-4 py-3">
        <div className="min-w-0">
          <p className="font-mono text-sm text-foreground">
            <span className="select-none text-green">$</span> {scenario.command}
          </p>
          <p className="mt-0.5 text-sm text-muted-foreground">{scenario.description}</p>
        </div>
        <button
          type="button"
          onClick={runScenario}
          disabled={isRunning}
          className="flex min-h-11 min-w-28 items-center justify-center gap-2 rounded-md bg-primary px-5 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:cursor-not-allowed disabled:bg-muted disabled:text-muted-foreground max-sm:w-full"
        >
          {isRunning && (
            <Loader2 className="size-3.5 animate-spin motion-reduce:animate-none" aria-hidden="true" />
          )}
          {isRunning ? "Running" : completedScenario ? "Replay" : "Run"}
        </button>
      </div>

      {/* Worker slots */}
      {activeScenario === "parallel-sync" && (
        <dl className="grid grid-cols-2 gap-px border-t border-border bg-border font-mono text-xs sm:grid-cols-4">
          {workerSlots.map((slot, i) => (
            <div key={i} className="flex justify-between gap-2 bg-card px-4 py-2">
              <dt className="text-muted-foreground">worker-{i}</dt>
              <dd className={slot ? "text-primary" : "text-muted-foreground"}>{slot ?? "idle"}</dd>
            </div>
          ))}
        </dl>
      )}

      {/* One row per repo */}
      <table className="w-full table-fixed border-t border-border text-left font-mono text-xs">
        <thead className="text-muted-foreground">
          <tr className="[&>th]:py-2 [&>th]:font-normal">
            <th className="w-[40%] pl-4 sm:w-36">Repo</th>
            <th className="w-[23%] pl-2 sm:w-20">Branch</th>
            <th className="w-[17%] pl-2 sm:w-16">
              <span aria-hidden="true">+/-</span>
              <span className="sr-only">Commits ahead and behind</span>
            </th>
            <th className="w-[20%] pl-2 pr-4 sm:w-20">Changed</th>
            <th className="hidden pl-2 pr-4 sm:table-cell">State</th>
          </tr>
        </thead>
        <tbody>
          {repos.map((repo) => (
            <RepoRow
              key={repo.name}
              repo={repo}
              typing={aiTargetRepo === repo.name ? aiTyping : ""}
            />
          ))}
        </tbody>
      </table>

      {/* Terminal output */}
      <div
        ref={terminalRef}
        className="h-52 overflow-y-auto border-t border-border bg-background px-4 py-3 font-mono text-xs leading-relaxed focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
        tabIndex={0}
        role="region"
        aria-label="Command output (scrollable)"
      >
        {terminalLines.map((line, i) => (
          <p key={`${i}-${line.slice(0, 20)}`} className={lineTone(line)}>
            {line}
          </p>
        ))}
        {terminalLines.length === 0 && (
          <p className="text-muted-foreground">Press Run to start...</p>
        )}
      </div>

      {/* Totals */}
      <div className="border-t border-border px-4 py-3 font-mono text-xs">
        <div className="flex flex-wrap justify-between gap-x-4 gap-y-1">
          <p className="flex flex-wrap gap-x-4 gap-y-1">
            {readings.map((r) => (
              <span key={r.label} className={r.value > 0 ? r.tone : "text-muted-foreground"}>
                {r.value} {r.label}
              </span>
            ))}
          </p>
          {completedScenario && (
            <span className={errorCount > 0 ? "text-destructive" : "text-green"}>
              exit {errorCount > 0 ? 2 : 0}
            </span>
          )}
        </div>
      </div>
    </div>
  );
}

function lineTone(line: string) {
  if (line.includes("CONFLICT")) return "text-destructive";
  if (line.includes("DIRTY")) return "text-amber";
  if (line.includes("exit code")) return "font-bold text-foreground";
  if (/synced|cloned|CLEAN|Planned:|commit:|resolved/i.test(line)) return "text-green";
  return "text-muted-foreground";
}

const STATUS: Record<RepoSyncStatus, { icon: typeof Loader2; tone: string }> = {
  pending: { icon: Circle, tone: "text-muted-foreground" },
  cloning: { icon: Loader2, tone: "text-primary" },
  pulling: { icon: Loader2, tone: "text-primary" },
  dirty: { icon: AlertTriangle, tone: "text-amber" },
  "ai-commit": { icon: Loader2, tone: "text-primary" },
  conflict: { icon: XCircle, tone: "text-destructive" },
  synced: { icon: CheckCircle2, tone: "text-green" },
  error: { icon: XCircle, tone: "text-destructive" },
};

function RepoRow({ repo, typing }: { repo: SyncRepo; typing: string }) {
  const { icon: Icon, tone } = STATUS[repo.status];
  return (
    <tr className="h-9 border-t border-border text-muted-foreground [&>td]:pl-2">
      <th scope="row" className="pl-4 font-normal">
        <span className="flex items-center gap-2">
          <Icon
            aria-hidden="true"
            className={cn(
              "size-3.5 shrink-0",
              tone,
              Icon === Loader2 && "animate-spin motion-reduce:animate-none",
            )}
          />
          <span className="min-w-0 truncate text-foreground">{repo.name}</span>
          <span className="sr-only">{repo.status}</span>
        </span>
        <span aria-hidden="true" className={cn("mt-1 block h-0.5 rounded-full bg-border", tone)}>
          <span
            className="block h-full rounded-full bg-current"
            style={{ width: `${repo.progress}%` }}
          />
        </span>
      </th>
      <td className="truncate">{repo.branch}</td>
      <td className="whitespace-nowrap">
        {repo.ahead > 0 && `+${repo.ahead} `}
        {repo.behind > 0 && `-${repo.behind}`}
      </td>
      <td className="pr-4">{repo.changedFiles > 0 && repo.changedFiles}</td>
      <td className="hidden truncate pr-4 sm:table-cell">
        {typing ? (
          <span className="text-foreground">msg: {typing}</span>
        ) : (
          repo.commitMsg || repo.lastAction || repo.status
        )}
      </td>
    </tr>
  );
}
