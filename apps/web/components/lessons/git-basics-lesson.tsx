"use client";

import {
  AlertTriangle,
  Eye,
  FileX,
  GitBranch,
  GitCommit,
  GitMerge,
  History,
  Play,
  RotateCcw,
  Shield,
  Terminal,
  Undo2,
  X,
} from "lucide-react";
import { useCallback, useMemo, useState } from "react";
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

const CONCEPTS = [
  {
    term: "Repository",
    definition: "A project folder tracked by git (contains a .git directory)",
    example: "git init creates a new repository",
  },
  {
    term: "Commit",
    definition: "A snapshot of your code at a point in time",
    example: "Like saving a checkpoint in a game",
  },
  {
    term: "Staging Area",
    definition: "Where you prepare changes before committing",
    example: "git add puts files in staging",
  },
  {
    term: "Branch",
    definition: "An independent line of development",
    example: "main, feature/login, bugfix/auth",
  },
  {
    term: "Remote",
    definition: "A copy of your repository on a server (like GitHub)",
    example: "origin is the default remote name",
  },
];

const IGNORED: { pattern: string; reason: string; critical?: boolean }[] = [
  { pattern: ".env", reason: "Contains API keys and secrets", critical: true },
  { pattern: "node_modules/", reason: "Dependencies (huge, regeneratable)" },
  { pattern: ".venv/", reason: "Python virtual environments" },
  { pattern: "*.log", reason: "Log files with potentially sensitive data" },
  { pattern: "credentials.json", reason: "Service account keys", critical: true },
  { pattern: ".claude/", reason: "Claude Code session data" },
];

const DANGEROUS = [
  {
    command: "git reset --hard",
    effect: "Destroys all uncommitted changes permanently",
    alternative: "git stash (saves changes for later)",
  },
  {
    command: "git clean -fd",
    effect: "Deletes all untracked files permanently",
    alternative: "Review with git clean -n first (dry run)",
  },
  {
    command: "git push --force",
    effect: "Overwrites remote history, can delete teammates' work",
    alternative: "git push --force-with-lease (safer)",
  },
  {
    command: "git checkout .",
    effect: "Discards all uncommitted changes to tracked files",
    alternative: "git stash or commit first",
  },
  {
    command: "git rebase main",
    effect: "Rewrites commit history (can cause conflicts)",
    alternative: "Only rebase unpushed commits",
  },
  {
    command: "rm -rf .git",
    effect: "Destroys entire repository history forever",
    alternative: "There is no alternative. Never do this.",
  },
];

const BEST_PRACTICES = [
  [
    "Commit early and often",
    "Small commits are easier to revert. Agents work better with clear history.",
  ],
  [
    "Always run git status before destructive commands",
    "Know what you're about to lose before you lose it.",
  ],
  [
    "Use git stash as your safety net",
    "Stash uncommitted work before letting agents run risky operations.",
  ],
  [
    "Review agent-proposed git commands",
    "Agents may suggest --force or reset --hard. Always understand before approving.",
  ],
  ["Push your work frequently", "Remote backups protect against local disasters."],
] as const;

export function GitBasicsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Learn git basics and recognize dangerous operations before they happen.
      </GoalBanner>

      {/* What Is Git */}
      <Section title="What Is Git?" icon={<GitBranch className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>Git</Highlight> is a version control system that tracks changes to your code
          over time. Think of it like a detailed history of every change you&apos;ve ever made, with
          the ability to go back to any point.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<History className="h-5 w-5" />}
            title="Full History"
            description="Every change is recorded and reversible"
          />
          <FeatureCard
            icon={<GitBranch className="h-5 w-5" />}
            title="Branching"
            description="Work on features without affecting main code"
          />
          <FeatureCard
            icon={<GitMerge className="h-5 w-5" />}
            title="Collaboration"
            description="Multiple people can work on the same project"
          />
          <FeatureCard
            icon={<Shield className="h-5 w-5" />}
            title="Safety Net"
            description="Recover from mistakes (if you know how)"
          />
        </FeatureGrid>
      </Section>

      <Divider />

      {/* Core Concepts */}
      <Section title="Core Concepts" icon={<GitCommit className="h-5 w-5" />} delay={0.15}>
        <dl className="divide-y divide-border border-y border-border">
          {CONCEPTS.map(({ term, definition, example }) => (
            <div
              key={term}
              className="grid gap-x-6 gap-y-0.5 py-3.5 sm:grid-cols-[9rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{term}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-secondary-foreground">
                {definition}
                <span className="block text-muted-foreground">Example: {example}</span>
              </dd>
            </div>
          ))}
        </dl>

        <h3 className="pt-3 text-lg font-semibold text-foreground">
          Try It: Interactive Staging Area
        </h3>
        <InteractiveGitFlow />
      </Section>

      <Divider />

      {/* Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            {
              command: "git status",
              description: "See what's changed (run this often)",
            },
            {
              command: "git add <file>",
              description: "Stage a file for commit",
            },
            {
              command: "git add .",
              description: "Stage all changes",
            },
            {
              command: 'git commit -m "message"',
              description: "Create a commit with a message",
            },
            {
              command: "git push",
              description: "Upload commits to remote",
            },
            {
              command: "git pull",
              description: "Download and merge remote changes",
            },
            {
              command: "git log --oneline",
              description: "View commit history",
            },
            {
              command: "git diff",
              description: "See uncommitted changes",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* .gitignore */}
      <Section title="Understanding .gitignore" icon={<FileX className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          The <InlineCode>.gitignore</InlineCode> file tells git which files to ignore. This is{" "}
          <strong>critical for security</strong> because you never want to commit:
        </Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          {IGNORED.map(({ pattern, reason, critical }) => (
            <div
              key={pattern}
              className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[10rem_minmax(0,1fr)]"
            >
              <dt className="font-mono text-sm leading-6 text-foreground">{pattern}</dt>
              <dd className="flex flex-wrap justify-between gap-x-4 text-[0.9375rem] text-muted-foreground">
                {reason}
                {critical && <span className="text-sm text-destructive">Security risk</span>}
              </dd>
            </div>
          ))}
        </dl>

        <TipBox variant="warning">
          <strong>Never commit secrets.</strong> If you accidentally commit an API key, consider it
          compromised. Rotate it immediately.
        </TipBox>
      </Section>

      <Divider />

      {/* Branches */}
      <Section title="Working with Branches" icon={<GitBranch className="h-5 w-5" />} delay={0.3}>
        <CommandList
          commands={[
            {
              command: "git branch",
              description: "List all local branches",
            },
            {
              command: "git branch <name>",
              description: "Create a new branch",
            },
            {
              command: "git checkout <branch>",
              description: "Switch to a branch",
            },
            {
              command: "git checkout -b <name>",
              description: "Create and switch in one command",
            },
            {
              command: "git merge <branch>",
              description: "Merge branch into current branch",
            },
            {
              command: "git branch -d <name>",
              description: "Delete a merged branch",
            },
          ]}
        />

        <TipBox variant="tip">
          Always create a new branch for features or experiments. Keep <InlineCode>main</InlineCode>{" "}
          stable.
        </TipBox>
      </Section>

      <Divider />

      {/* DANGEROUS OPERATIONS - THE CRITICAL SECTION */}
      <Section
        title="Dangerous Operations"
        icon={<AlertTriangle className="h-5 w-5" />}
        delay={0.35}
      >
        <Paragraph>
          <strong className="text-destructive">AI agents may propose these commands.</strong> Know
          what they do before approving them:
        </Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          {DANGEROUS.map(({ command, effect, alternative }) => (
            <div
              key={command}
              className="grid gap-x-6 gap-y-1 py-4 sm:grid-cols-[11rem_minmax(0,1fr)]"
            >
              <dt className="font-mono text-sm leading-6 text-destructive">{command}</dt>
              <dd className="space-y-1 text-[0.9375rem] leading-relaxed text-muted-foreground">
                <p className="text-foreground">{effect}</p>
                <p>
                  <span className="text-green">Alternative:</span> {alternative}
                </p>
              </dd>
            </div>
          ))}
        </dl>

        <TipBox variant="warning">
          <strong>Before approving any git command from an agent:</strong>
          <br />
          1. Run <InlineCode>git status</InlineCode> to see current state
          <br />
          2. Run <InlineCode>git stash</InlineCode> to save uncommitted work
          <br />
          3. Only then proceed with destructive commands
        </TipBox>
      </Section>

      <Divider />

      {/* Recovery Tools */}
      <Section title="Recovery Tools" icon={<Undo2 className="h-5 w-5" />} delay={0.4}>
        <Paragraph>When things go wrong, these commands can help:</Paragraph>

        <CommandList
          commands={[
            {
              command: "git stash",
              description: "Temporarily save uncommitted changes",
            },
            {
              command: "git stash pop",
              description: "Restore stashed changes",
            },
            {
              command: "git reflog",
              description: "View history of HEAD (find lost commits)",
            },
            {
              command: "git reset --soft HEAD~1",
              description: "Undo last commit, keep changes staged",
            },
            {
              command: "git checkout <file>",
              description: "Discard changes to a specific file",
            },
            {
              command: "git revert <commit>",
              description: "Create new commit that undoes a previous one",
            },
          ]}
        />

        <CodeBlock
          code={`# Lost a commit after reset --hard? Find it!
$ git reflog
# Look for your commit hash, then:
$ git checkout <hash>
# Or create a branch at that commit:
$ git branch recovery <hash>`}
          language="bash"
        />
      </Section>

      <Divider />

      {/* Best Practices */}
      <Section
        title="Best Practices with Agents"
        icon={<Shield className="h-5 w-5" />}
        delay={0.45}
      >
        <dl className="divide-y divide-border border-y border-border">
          {BEST_PRACTICES.map(([title, description]) => (
            <div key={title} className="grid gap-x-8 gap-y-1 py-3.5 sm:grid-cols-2">
              <dt className="font-semibold leading-snug text-foreground">{title}</dt>
              <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">
                {description}
              </dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now" icon={<Eye className="h-5 w-5" />} delay={0.5}>
        <CodeBlock
          code={`# Check your repository status
$ git status

# View recent commits
$ git log --oneline -5

# See what's in your .gitignore
$ cat .gitignore

# Practice stashing (safe to try!)
$ echo "test" > temp.txt
$ git stash
$ git stash pop
$ rm temp.txt`}
          showLineNumbers
        />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE GIT FLOW - commit graph beside the staging area
// =============================================================================

type FileStatus = "added" | "modified" | "deleted";

interface GitGraphCommit {
  id: string;
  hash: string;
  message: string;
  branch: "main" | "feature";
  author: string;
  filesChanged: { name: string; status: FileStatus }[];
  isMerge?: boolean;
  parentIds: string[];
}

interface StagingFile {
  id: string;
  name: string;
  status: FileStatus;
  zone: "working" | "staging" | "committed";
}

type FlowStep = 0 | 1 | 2 | 3 | 4 | 5;

const STEP_LABELS: Record<FlowStep, string> = {
  0: "Start: main branch with initial commits",
  1: "Create feature branch (git checkout -b feature/auth)",
  2: "Make commits on feature branch",
  3: "Meanwhile, a commit lands on main",
  4: "Merge feature back into main",
  5: "Clean merged history",
};

const DANGER_COMMANDS = [
  { cmd: "git push --force", desc: "Overwrites remote history" },
  { cmd: "git reset --hard", desc: "Destroys uncommitted changes" },
];

function buildCommitsForStep(step: FlowStep): GitGraphCommit[] {
  const base: GitGraphCommit[] = [
    {
      id: "c1",
      hash: "a1b2c3d",
      message: "Initial commit",
      branch: "main",
      author: "dev",
      filesChanged: [
        { name: "package.json", status: "added" },
        { name: "README.md", status: "added" },
      ],
      parentIds: [],
    },
    {
      id: "c2",
      hash: "e4f5g6h",
      message: "Add project structure",
      branch: "main",
      author: "dev",
      filesChanged: [
        { name: "src/index.ts", status: "added" },
        { name: "tsconfig.json", status: "added" },
      ],
      parentIds: ["c1"],
    },
  ];

  if (step < 2) return base;

  const featureCommits: GitGraphCommit[] = [
    {
      id: "f1",
      hash: "i7j8k9l",
      message: "Add auth module",
      branch: "feature",
      author: "dev",
      filesChanged: [
        { name: "src/auth.ts", status: "added" },
        { name: "src/types.ts", status: "added" },
      ],
      parentIds: ["c2"],
    },
    {
      id: "f2",
      hash: "m0n1o2p",
      message: "Add login endpoint",
      branch: "feature",
      author: "dev",
      filesChanged: [
        { name: "src/routes/login.ts", status: "added" },
        { name: "src/auth.ts", status: "modified" },
      ],
      parentIds: ["f1"],
    },
    {
      id: "f3",
      hash: "q3r4s5t",
      message: "Add auth tests",
      branch: "feature",
      author: "dev",
      filesChanged: [
        { name: "tests/auth.test.ts", status: "added" },
        { name: "package.json", status: "modified" },
      ],
      parentIds: ["f2"],
    },
  ];

  const result = [...base, ...featureCommits];

  if (step >= 3) {
    result.push({
      id: "c3",
      hash: "u6v7w8x",
      message: "Fix README typo",
      branch: "main",
      author: "teammate",
      filesChanged: [{ name: "README.md", status: "modified" }],
      parentIds: ["c2"],
    });
  }

  if (step >= 4) {
    result.push({
      id: "m1",
      hash: "y9z0a1b",
      message: "Merge feature/auth into main",
      branch: "main",
      author: "dev",
      filesChanged: [
        { name: "src/auth.ts", status: "added" },
        { name: "src/routes/login.ts", status: "added" },
        { name: "tests/auth.test.ts", status: "added" },
      ],
      isMerge: true,
      parentIds: ["c3", "f3"],
    });
  }

  return result;
}

function buildStagingFilesForStep(step: FlowStep): StagingFile[] {
  if (step === 0) {
    return [
      { id: "s1", name: "src/auth.ts", status: "added", zone: "working" },
      { id: "s2", name: "src/types.ts", status: "added", zone: "working" },
      { id: "s3", name: ".env.local", status: "added", zone: "working" },
    ];
  }
  if (step === 1) {
    return [
      { id: "s1", name: "src/auth.ts", status: "added", zone: "working" },
      { id: "s2", name: "src/types.ts", status: "added", zone: "working" },
      { id: "s3", name: ".env.local", status: "added", zone: "working" },
    ];
  }
  if (step === 2) {
    return [
      { id: "s1", name: "src/auth.ts", status: "added", zone: "staging" },
      { id: "s2", name: "src/types.ts", status: "added", zone: "staging" },
      { id: "s3", name: ".env.local", status: "added", zone: "working" },
    ];
  }
  if (step === 3) {
    return [
      { id: "s1", name: "src/auth.ts", status: "added", zone: "committed" },
      { id: "s2", name: "src/types.ts", status: "added", zone: "committed" },
      { id: "s4", name: "src/routes/login.ts", status: "modified", zone: "staging" },
      { id: "s3", name: ".env.local", status: "added", zone: "working" },
    ];
  }
  if (step === 4) {
    return [
      { id: "s1", name: "src/auth.ts", status: "added", zone: "committed" },
      { id: "s2", name: "src/types.ts", status: "added", zone: "committed" },
      { id: "s4", name: "src/routes/login.ts", status: "modified", zone: "committed" },
      { id: "s5", name: "tests/auth.test.ts", status: "added", zone: "committed" },
    ];
  }
  return [
    { id: "s1", name: "src/auth.ts", status: "added", zone: "committed" },
    { id: "s2", name: "src/types.ts", status: "added", zone: "committed" },
    { id: "s4", name: "src/routes/login.ts", status: "modified", zone: "committed" },
    { id: "s5", name: "tests/auth.test.ts", status: "added", zone: "committed" },
    { id: "s6", name: "package.json", status: "modified", zone: "committed" },
  ];
}

function InteractiveGitFlow() {
  const [currentStep, setCurrentStep] = useState<FlowStep>(0);
  const [selectedCommit, setSelectedCommit] = useState<string | null>(null);
  const [showDanger, setShowDanger] = useState(false);

  const commits = useMemo(() => buildCommitsForStep(currentStep), [currentStep]);
  const stagingFiles = useMemo(() => buildStagingFilesForStep(currentStep), [currentStep]);
  const headCommitId = useMemo(() => {
    if (currentStep >= 4) return "m1";
    if (currentStep >= 3) return "c3";
    if (currentStep >= 2) return "f3";
    return "c2";
  }, [currentStep]);

  const selectedCommitData = useMemo(
    () => commits.find((c) => c.id === selectedCommit) ?? null,
    [commits, selectedCommit],
  );

  const advanceStep = useCallback(() => {
    setCurrentStep((prev) => (prev < 5 ? ((prev + 1) as FlowStep) : prev));
    setSelectedCommit(null);
  }, []);

  const goBack = useCallback(() => {
    setCurrentStep((prev) => (prev > 0 ? ((prev - 1) as FlowStep) : prev));
    setSelectedCommit(null);
  }, []);

  const resetFlow = useCallback(() => {
    setCurrentStep(0);
    setSelectedCommit(null);
    setShowDanger(false);
  }, []);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 border-b border-border px-4 py-2.5 sm:px-5">
        <h4 className="font-mono text-sm font-bold text-foreground">Interactive Git Graph</h4>
        <div className="flex gap-2 max-sm:w-full">
          <Button
            variant="outline"
            disableMotion
            className="text-destructive max-sm:flex-1"
            aria-expanded={showDanger}
            onClick={() => setShowDanger((shown) => !shown)}
          >
            <AlertTriangle aria-hidden="true" />
            Danger Ops
          </Button>
          <Button
            variant="outline"
            disableMotion
            className="max-sm:flex-1"
            onClick={resetFlow}
          >
            <RotateCcw aria-hidden="true" />
            Reset
          </Button>
        </div>
      </div>

      {showDanger && (
        <div className="border-b border-border px-4 py-4 sm:px-5">
          <p className="font-semibold text-destructive">DCG: Dangerous Commands</p>
          <p className="text-sm text-muted-foreground">Always review before approving</p>
          <dl className="mt-3 space-y-1.5 text-sm">
            {DANGER_COMMANDS.map((d) => (
              <div key={d.cmd} className="grid gap-x-6 sm:grid-cols-[11rem_minmax(0,1fr)]">
                <dt className="font-mono text-foreground">{d.cmd}</dt>
                <dd className="text-muted-foreground">{d.desc}</dd>
              </div>
            ))}
          </dl>
          <Button
            variant="outline"
            disableMotion
            className="mt-4 max-sm:w-full"
            onClick={() => setShowDanger(false)}
          >
            Understood, close
          </Button>
        </div>
      )}

      {/* Steps */}
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3 border-b border-border px-4 py-3 sm:px-5">
        <p className="text-sm text-foreground max-sm:min-h-10">
          <span className="font-semibold text-primary">Step {currentStep + 1}/6:</span>{" "}
          {STEP_LABELS[currentStep]}
        </p>
        <div className="flex gap-2 max-sm:w-full">
          <Button
            variant="outline"
            disableMotion
            className="max-sm:flex-1"
            onClick={goBack}
            disabled={currentStep === 0}
          >
            Back
          </Button>
          <Button
            disableMotion
            className="max-sm:flex-1"
            onClick={advanceStep}
            disabled={currentStep === 5}
          >
            <Play aria-hidden="true" />
            {currentStep === 5 ? "Complete" : "Next Step"}
          </Button>
        </div>
      </div>

      <div className="grid lg:grid-cols-[minmax(0,1fr)_16rem]">
        <div className="min-w-0 px-4 py-4 sm:px-5 lg:min-h-[25rem]">
          <p className="mb-2 flex gap-4 font-mono text-xs text-foreground">
            <span className="flex items-center gap-1.5">
              <span aria-hidden="true" className="size-2.5 rounded-full bg-foreground" />
              main
            </span>
            {currentStep >= 1 && (
              <span className="flex items-center gap-1.5">
                <span aria-hidden="true" className="size-2.5 rounded-full bg-primary" />
                feature/auth
              </span>
            )}
          </p>

          <CommitGraph
            commits={commits}
            headCommitId={headCommitId}
            selectedCommit={selectedCommit}
            onSelect={(id) => setSelectedCommit(selectedCommit === id ? null : id)}
          />

          {selectedCommitData && (
            <div className="mt-3 border-t border-border pt-2 text-sm">
              <div className="flex items-center justify-between gap-3">
                <p className="font-mono text-xs text-foreground">
                  {selectedCommitData.hash}
                  {selectedCommitData.isMerge && (
                    <span className="ml-2 text-primary">Merge</span>
                  )}
                </p>
                <button
                  type="button"
                  aria-label="Close commit details"
                  onClick={() => setSelectedCommit(null)}
                  className="-mr-3 flex size-11 items-center justify-center rounded-md text-muted-foreground hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                >
                  <X className="size-4" aria-hidden="true" />
                </button>
              </div>
              <p className="text-foreground">{selectedCommitData.message}</p>
              <p className="text-muted-foreground">{selectedCommitData.author}</p>
              <FileList files={selectedCommitData.filesChanged} />
            </div>
          )}
        </div>

        <div className="border-border px-4 py-4 max-lg:border-t sm:px-5 lg:border-l">
          <h5 className="text-sm font-semibold text-foreground">Staging Area</h5>
          <StagingZone
            title="Working Dir"
            files={stagingFiles.filter((f) => f.zone === "working")}
          />
          <StagingZone
            title="Staged"
            command="git add"
            files={stagingFiles.filter((f) => f.zone === "staging")}
          />
          <StagingZone
            title="Committed"
            command="commit"
            files={stagingFiles.filter((f) => f.zone === "committed")}
          />
        </div>
      </div>
    </div>
  );
}

// =============================================================================
// COMMIT GRAPH - newest first, one row per commit, as `git log --graph` prints it
// =============================================================================

const ROW_HEIGHT = 44;
const LANE_X = { main: 10, feature: 30 };

function CommitGraph({
  commits,
  headCommitId,
  selectedCommit,
  onSelect,
}: {
  commits: GitGraphCommit[];
  headCommitId: string;
  selectedCommit: string | null;
  onSelect: (id: string) => void;
}) {
  const rows = [...commits].reverse();
  const pointOf = (id: string) => {
    const row = rows.findIndex((c) => c.id === id);
    return { x: LANE_X[rows[row].branch], y: row * ROW_HEIGHT + ROW_HEIGHT / 2 };
  };

  return (
    <div className="relative">
      <svg
        aria-hidden="true"
        width={40}
        height={rows.length * ROW_HEIGHT}
        className="pointer-events-none absolute left-0 top-0 z-10"
      >
        {rows.flatMap((commit) =>
          commit.parentIds.map((parentId) => {
            const from = pointOf(commit.id);
            const to = pointOf(parentId);
            // A line that changes lane does so within its first row, then runs straight down.
            const bend =
              from.x === to.x
                ? ""
                : `C ${from.x} ${from.y + 24} ${to.x} ${from.y + 20} ${to.x} ${from.y + ROW_HEIGHT}`;
            return (
              <path
                key={`${commit.id}-${parentId}`}
                d={`M ${from.x} ${from.y} ${bend} V ${to.y}`}
                fill="none"
                strokeWidth={2}
                className={
                  from.x === to.x && commit.branch === "main"
                    ? "stroke-muted-foreground"
                    : "stroke-primary"
                }
              />
            );
          }),
        )}
        {rows.map((commit) => {
          const { x, y } = pointOf(commit.id);
          return (
            <circle
              key={commit.id}
              cx={x}
              cy={y}
              r={6}
              strokeWidth={3}
              className={cn(
                "stroke-card",
                commit.branch === "main" ? "fill-foreground" : "fill-primary",
              )}
            />
          );
        })}
      </svg>

      <ol>
        {rows.map((commit) => (
          <li key={commit.id}>
            <button
              type="button"
              aria-pressed={selectedCommit === commit.id}
              onClick={() => onSelect(commit.id)}
              className={cn(
                "flex h-11 w-full items-center gap-3 rounded-md pl-12 pr-2 text-left transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                selectedCommit === commit.id && "bg-muted",
              )}
            >
              <span className="line-clamp-2 min-w-0 flex-1 text-sm leading-tight text-foreground">
                {commit.message}
              </span>
              {headCommitId === commit.id && (
                <span className="font-mono text-xs font-bold text-amber">HEAD</span>
              )}
              <span className="font-mono text-xs text-muted-foreground">{commit.hash}</span>
            </button>
          </li>
        ))}
      </ol>
    </div>
  );
}

// =============================================================================
// FILES
// =============================================================================

/** The letters `git status --short` uses. */
const FILE_STATUS: Record<FileStatus, { letter: string; tone: string }> = {
  added: { letter: "A", tone: "text-green" },
  modified: { letter: "M", tone: "text-amber" },
  deleted: { letter: "D", tone: "text-destructive" },
};

function FileList({ files }: { files: { name: string; status: FileStatus }[] }) {
  return (
    <ul className="mt-1.5 space-y-1 font-mono text-xs">
      {files.map((file) => (
        <li key={file.name} className="flex items-center gap-2 text-secondary-foreground">
          <span title={file.status} className={FILE_STATUS[file.status].tone}>
            {FILE_STATUS[file.status].letter}
          </span>
          <span className="min-w-0 truncate">{file.name}</span>
          {file.name.includes(".env") && (
            <span className="font-sans text-destructive">secrets</span>
          )}
        </li>
      ))}
    </ul>
  );
}

function StagingZone({
  title,
  command,
  files,
}: {
  title: string;
  /** What moves files here from the zone above. */
  command?: string;
  files: StagingFile[];
}) {
  return (
    <div className={cn("mt-3", command && "border-t border-border pt-3")}>
      <p className="flex items-baseline justify-between gap-3 text-sm text-foreground">
        {title}
        {command && <span className="font-mono text-xs text-muted-foreground">{command}</span>}
      </p>
      {files.length === 0 ? (
        <p className="mt-1.5 text-xs text-muted-foreground">Empty</p>
      ) : (
        <FileList files={files} />
      )}
    </div>
  );
}
