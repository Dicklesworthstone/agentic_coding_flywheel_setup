"use client";

import {
  ArrowRight,
  CheckCircle,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  CircleDot,
  FileEdit,
  FilePlus,
  GitMerge,
  GitPullRequest,
  Loader2,
  Pause,
  Play,
  Tag,
  Workflow,
} from "lucide-react";
import { type ReactNode, useCallback, useEffect, useId, useRef, useState } from "react";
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

export function GithubCliLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Manage GitHub issues, PRs, releases, and actions from the command line.
      </GoalBanner>

      {/* What Is GitHub CLI */}
      <Section title="What Is GitHub CLI?">
        <Paragraph>
          <Highlight>GitHub CLI (gh)</Highlight> lets you interact with GitHub directly from your
          terminal. No more switching between your editor and browser for common tasks.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<CircleDot className="h-5 w-5" />}
            title="Issues"
            description="Create, view, and close issues"
          />
          <FeatureCard
            icon={<GitPullRequest className="h-5 w-5" />}
            title="Pull Requests"
            description="Create, review, and merge PRs"
          />
          <FeatureCard
            icon={<Tag className="h-5 w-5" />}
            title="Releases"
            description="Create tags and releases"
          />
          <FeatureCard
            icon={<Workflow className="h-5 w-5" />}
            title="Actions"
            description="View and manage workflows"
          />
        </FeatureGrid>

        <InteractiveGitHubWorkflow />

        <TipBox variant="info">
          AI agents use <InlineCode>gh</InlineCode> extensively for GitHub operations. Understanding
          these commands helps you review what agents propose.
        </TipBox>
      </Section>

      <Divider />

      {/* Authentication */}
      <Section title="Authentication">
        <Paragraph>First, authenticate with your GitHub account:</Paragraph>

        <CodeBlock
          code={`# Interactive login (recommended)
$ gh auth login

# Check your auth status
$ gh auth status

# View current user
$ gh api user --jq '.login'`}
          language="bash"
        />

        <TipBox variant="tip">
          The interactive login will guide you through browser-based OAuth. Choose HTTPS for the git
          protocol unless you have SSH keys set up.
        </TipBox>
      </Section>

      <Divider />

      {/* Issues */}
      <Section title="Working with Issues">
        <CommandList
          commands={[
            {
              command: "gh issue list",
              description: "List open issues",
            },
            {
              command: "gh issue list --state all",
              description: "List all issues (open and closed)",
            },
            {
              command: "gh issue view 123",
              description: "View issue #123 details",
            },
            {
              command: 'gh issue create --title "Bug" --body "Description"',
              description: "Create a new issue",
            },
            {
              command: "gh issue close 123",
              description: "Close issue #123",
            },
            {
              command: 'gh issue comment 123 --body "Comment text"',
              description: "Add a comment to issue #123",
            },
          ]}
        />

        <CodeBlock
          code={`# Create an issue interactively
$ gh issue create

# Create with labels and assignee
$ gh issue create \\
  --title "Fix login bug" \\
  --body "Users can't login with email" \\
  --label bug \\
  --assignee @me`}
          language="bash"
        />
      </Section>

      <Divider />

      {/* Pull Requests */}
      <Section title="Pull Requests">
        <Paragraph>Create and manage pull requests without leaving your terminal:</Paragraph>

        <CommandList
          commands={[
            {
              command: "gh pr list",
              description: "List open pull requests",
            },
            {
              command: "gh pr view 456",
              description: "View PR #456 details",
            },
            {
              command: "gh pr create",
              description: "Create a PR (interactive)",
            },
            {
              command: "gh pr checkout 456",
              description: "Check out PR #456 locally",
            },
            {
              command: "gh pr merge 456",
              description: "Merge PR #456",
            },
            {
              command: "gh pr diff 456",
              description: "View PR diff",
            },
          ]}
        />

        <CodeBlock
          code={`# Create a PR with title and body
$ gh pr create \\
  --title "Add user authentication" \\
  --body "## Summary
Implements OAuth2 login flow.

## Test plan
- [x] Unit tests pass
- [ ] Manual testing on staging"

# Create a draft PR
$ gh pr create --draft

# Request review
$ gh pr edit 456 --add-reviewer username

# View PR checks status
$ gh pr checks 456`}
          language="bash"
        />

        <TipBox variant="tip">
          Agents often create PRs using heredocs for the body. This format is common:{" "}
          <InlineCode>--body &quot;$(cat &lt;&lt;&apos;EOF&apos; ... EOF)&quot;</InlineCode>
        </TipBox>
      </Section>

      <Divider />

      {/* Releases and Tags */}
      <Section title="Releases & Tags">
        <CommandList
          commands={[
            {
              command: "gh release list",
              description: "List releases",
            },
            {
              command: "gh release view v1.2.0",
              description: "View release details",
            },
            {
              command: 'gh release create v1.2.0 --notes "Release notes"',
              description: "Create a release with tag",
            },
            {
              command: "gh release create v1.2.0 --generate-notes",
              description: "Auto-generate notes from commits",
            },
            {
              command: "gh release download v1.2.0",
              description: "Download release assets",
            },
          ]}
        />

        <CodeBlock
          code={`# Create a release with assets
$ gh release create v2.0.0 \\
  --title "Version 2.0.0" \\
  --notes "Major update with new features" \\
  ./dist/*.zip

# Create a pre-release
$ gh release create v2.1.0-beta --prerelease

# Delete a release (be careful!)
$ gh release delete v1.0.0-test --yes`}
          language="bash"
        />
      </Section>

      <Divider />

      {/* GitHub Actions */}
      <Section title="GitHub Actions">
        <Paragraph>Monitor and interact with your CI/CD workflows:</Paragraph>

        <CommandList
          commands={[
            {
              command: "gh workflow list",
              description: "List all workflows",
            },
            {
              command: "gh run list",
              description: "List recent workflow runs",
            },
            {
              command: "gh run view 123456",
              description: "View run details",
            },
            {
              command: "gh run view 123456 --log",
              description: "View run logs",
            },
            {
              command: "gh run watch 123456",
              description: "Watch a run in real-time",
            },
            {
              command: "gh run rerun 123456",
              description: "Re-run a failed workflow",
            },
          ]}
        />

        <CodeBlock
          code={`# View failed runs
$ gh run list --status failure

# Trigger a workflow manually
$ gh workflow run build.yml

# Trigger with inputs
$ gh workflow run deploy.yml -f environment=staging

# View job logs for a specific job
$ gh run view 123456 --job 789 --log`}
          language="bash"
        />
      </Section>

      <Divider />

      {/* Repository Info */}
      <Section title="Repository Operations">
        <CommandList
          commands={[
            {
              command: "gh repo view",
              description: "View current repo info",
            },
            {
              command: "gh repo clone owner/repo",
              description: "Clone a repository",
            },
            {
              command: "gh repo fork",
              description: "Fork current repo",
            },
            {
              command: "gh repo create my-project --public",
              description: "Create a new repository",
            },
            {
              command: "gh browse",
              description: "Open repo in browser",
            },
            {
              command: "gh browse issues",
              description: "Open issues page in browser",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* API Access */}
      <Section title="Direct API Access">
        <Paragraph>For advanced use cases, access the GitHub API directly:</Paragraph>

        <CodeBlock
          code={`# Get repo info as JSON
$ gh api repos/owner/repo

# List PR comments
$ gh api repos/owner/repo/pulls/123/comments

# Use jq to extract specific fields
$ gh api user --jq '.login, .email'

# POST to create something
$ gh api repos/owner/repo/issues \\
  -f title="API created issue" \\
  -f body="Created via gh api"`}
          language="bash"
        />

        <TipBox variant="info">
          Agents use <InlineCode>gh api</InlineCode> for operations not covered by the standard
          commands. Review these carefully as they have full API access.
        </TipBox>
      </Section>

      <Divider />

      {/* Best Practices */}
      <Section title="Best Practices">
        <dl className="divide-y divide-border border-y border-border">
          <BestPractice
            title="Always review PR details before merging"
            description="Use gh pr view and gh pr diff to understand changes."
          />
          <BestPractice
            title="Use --dry-run where available"
            description="Some commands support --dry-run to preview actions."
          />
          <BestPractice
            title="Check workflow status before deploying"
            description="Run gh run list to ensure CI passed before releasing."
          />
          <BestPractice
            title="Use labels and milestones"
            description="Organize issues with --label and --milestone flags."
          />
          <BestPractice
            title="Review agent-created PRs carefully"
            description="Agents may create PRs automatically. Always review before merging."
          />
        </dl>
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now">
        <CodeBlock
          code={`# Check if gh is installed and authenticated
$ gh auth status

# View the current repository
$ gh repo view

# List recent issues
$ gh issue list --limit 5

# List recent PRs
$ gh pr list --limit 5

# Check recent workflow runs
$ gh run list --limit 5`}
          showLineNumbers
        />
      </Section>
    </div>
  );
}

function BestPractice({ title, description }: { title: string; description: string }) {
  return (
    <div className="grid gap-x-6 gap-y-1 py-3.5 sm:grid-cols-2">
      <dt className="font-semibold leading-snug text-foreground">{title}</dt>
      <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{description}</dd>
    </div>
  );
}

// =============================================================================
// WORKFLOW DATA
// =============================================================================

interface WorkflowStage {
  id: string;
  label: string;
  command: string;
  detail: string;
}

const WORKFLOW_STAGES: WorkflowStage[] = [
  {
    id: "branch",
    label: "Create Branch",
    command: "git checkout -b feat/add-auth",
    detail: "Isolate your work on a dedicated branch so main stays stable.",
  },
  {
    id: "changes",
    label: "Make Changes",
    command: "claude --task 'Implement auth module'",
    detail: "AI agent writes code, tests, and documentation for the auth feature.",
  },
  {
    id: "create-pr",
    label: "Create PR",
    command: 'gh pr create --title "Add auth" --body "Closes #42"',
    detail: "Push changes and create a PR linking to the original issue.",
  },
  {
    id: "review",
    label: "Code Review",
    command: "gh pr review 43 --approve",
    detail: "Reviewers leave comments, request changes, or approve the PR.",
  },
  {
    id: "ci",
    label: "CI Checks",
    command: "gh pr checks 43 --watch",
    detail: "Lint, type-check, unit tests, and build all run in parallel.",
  },
  {
    id: "merge",
    label: "Merge & Deploy",
    command: "gh pr merge 43 --squash --delete-branch",
    detail: "Squash-merge into main, delete the feature branch, and trigger deployment.",
  },
];

type JobState = "pending" | "running" | "passed";

const CONTROL_BUTTON =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-40 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:px-4";

const PANEL_TITLE = "font-mono text-sm font-bold text-foreground";

// =============================================================================
// INTERACTIVE GITHUB WORKFLOW - MAIN COMPONENT
// =============================================================================
function InteractiveGitHubWorkflow() {
  const [activeStage, setActiveStage] = useState(0);
  const [isPlaying, setIsPlaying] = useState(false);
  const [expandedPanel, setExpandedPanel] = useState<string | null>("timeline");
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  // CI sub-animation states
  const [ciJobStates, setCiJobStates] = useState<Record<string, JobState>>({
    lint: "pending",
    typecheck: "pending",
    tests: "pending",
    build: "pending",
  });

  // Review thread states
  const [reviewCommentIndex, setReviewCommentIndex] = useState(0);

  // Terminal history
  const [terminalLines, setTerminalLines] = useState<string[]>([]);

  const totalStages = WORKFLOW_STAGES.length;

  const resetCiJobs = useCallback(() => {
    setCiJobStates({
      lint: "pending",
      typecheck: "pending",
      tests: "pending",
      build: "pending",
    });
  }, []);

  // Auto-play timer
  useEffect(() => {
    if (!isPlaying) return;
    const delay = activeStage === 4 ? 4000 : 2800;
    timerRef.current = setTimeout(() => {
      if (activeStage >= totalStages - 1) {
        setIsPlaying(false);
      } else {
        setActiveStage((s) => s + 1);
      }
    }, delay);
    return () => {
      if (timerRef.current) clearTimeout(timerRef.current);
    };
  }, [isPlaying, activeStage, totalStages]);

  // CI job animations when on CI stage
  useEffect(() => {
    if (activeStage !== 4) {
      setTimeout(() => {
        resetCiJobs();
      }, 0);
      return;
    }
    // Stagger the CI jobs through running -> passed
    const jobs = ["lint", "typecheck", "tests", "build"];
    const timers: ReturnType<typeof setTimeout>[] = [];

    jobs.forEach((job, i) => {
      // Start running
      timers.push(
        setTimeout(() => {
          setCiJobStates((prev) => ({ ...prev, [job]: "running" }));
        }, i * 400),
      );
      // Finish
      timers.push(
        setTimeout(
          () => {
            setCiJobStates((prev) => ({ ...prev, [job]: "passed" }));
          },
          i * 400 + 800 + i * 200,
        ),
      );
    });

    return () => {
      timers.forEach(clearTimeout);
    };
  }, [activeStage, resetCiJobs]);

  // Review comments animation
  useEffect(() => {
    if (activeStage !== 3) {
      setTimeout(() => {
        setReviewCommentIndex(0);
      }, 0);
      return;
    }
    const t1 = setTimeout(() => {
      setReviewCommentIndex(1);
    }, 600);
    const t2 = setTimeout(() => {
      setReviewCommentIndex(2);
    }, 1400);
    const t3 = setTimeout(() => {
      setReviewCommentIndex(3);
    }, 2200);
    return () => {
      clearTimeout(t1);
      clearTimeout(t2);
      clearTimeout(t3);
    };
  }, [activeStage]);

  // Update terminal lines when stage changes
  useEffect(() => {
    const stage = WORKFLOW_STAGES[activeStage];
    setTimeout(() => {
      setTerminalLines((prev) => {
        const next = [...prev, `$ ${stage.command}`];
        // Keep only the last 4 lines
        return next.slice(-4);
      });
    }, 0);
  }, [activeStage]);

  const goPrev = useCallback(() => {
    resetCiJobs();
    setActiveStage((s) => Math.max(s - 1, 0));
  }, [resetCiJobs]);

  const goNext = useCallback(() => {
    resetCiJobs();
    setActiveStage((s) => Math.min(s + 1, totalStages - 1));
  }, [resetCiJobs, totalStages]);

  const togglePlay = useCallback(() => {
    if (activeStage >= totalStages - 1) {
      resetCiJobs();
      setActiveStage(0);
      setTimeout(() => {
        setTerminalLines([]);
      }, 0);
      setIsPlaying(true);
    } else {
      setIsPlaying((p) => !p);
    }
  }, [activeStage, totalStages, resetCiJobs]);

  const togglePanel = useCallback((panel: string) => {
    setExpandedPanel((prev) => (prev === panel ? null : panel));
  }, []);

  const stage = WORKFLOW_STAGES[activeStage];

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Header */}
      <div className="flex items-baseline justify-between gap-4 border-b border-border px-4 py-3 sm:px-5">
        <div>
          <h3 className={PANEL_TITLE}>PR Lifecycle Automation</h3>
          <p className="mt-0.5 text-sm text-muted-foreground">Full workflow with gh CLI</p>
        </div>
        <span className="font-mono text-sm text-muted-foreground">
          {activeStage + 1}/{totalStages}
        </span>
      </div>

      {/* Stages: numbers on a phone, names where there is room */}
      <div className="grid grid-cols-6 border-b border-border px-2 sm:grid-cols-3 sm:px-3">
        {WORKFLOW_STAGES.map((s, i) => (
          <button
            type="button"
            key={s.id}
            aria-label={`Go to stage ${i + 1}: ${s.label}`}
            aria-current={i === activeStage ? "step" : undefined}
            onClick={() => {
              resetCiJobs();
              setActiveStage(i);
              setIsPlaying(false);
            }}
            className={cn(
              "min-h-11 rounded-sm px-2 text-center text-sm transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:text-left",
              i === activeStage
                ? "font-semibold text-primary hover:text-primary"
                : i < activeStage
                  ? "text-foreground"
                  : "text-muted-foreground",
            )}
          >
            <span className="font-mono sm:mr-2">{i + 1}</span>
            <span className="max-sm:hidden">{s.label}</span>
          </button>
        ))}
      </div>

      {/* Current stage + playback controls */}
      <div className="flex flex-col gap-4 px-4 py-4 sm:flex-row sm:items-center sm:justify-between sm:px-5">
        <div className="min-w-0 max-sm:min-h-[4.5rem]">
          <p className="font-semibold leading-snug text-foreground">{stage.label}</p>
          <p className="mt-0.5 text-[0.9375rem] leading-relaxed text-muted-foreground">
            {stage.detail}
          </p>
        </div>

        <div className="grid shrink-0 grid-cols-3 gap-2">
          <button
            type="button"
            onClick={goPrev}
            aria-label="Previous stage"
            disabled={activeStage <= 0}
            className={CONTROL_BUTTON}
          >
            <ChevronLeft className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={togglePlay}
            className={cn(
              CONTROL_BUTTON,
              "border-primary bg-primary text-primary-foreground hover:bg-primary/90",
            )}
          >
            {isPlaying ? (
              <Pause className="size-4" aria-hidden="true" />
            ) : (
              <Play className="size-4" aria-hidden="true" />
            )}
            {isPlaying ? "Pause" : "Play"}
          </button>
          <button
            type="button"
            onClick={goNext}
            aria-label="Next stage"
            disabled={activeStage >= totalStages - 1}
            className={CONTROL_BUTTON}
          >
            <ChevronRight className="size-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      {/* Command history + current command */}
      <div className="min-h-[7.5rem] border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 text-muted-foreground sm:px-5">
        <p className="mb-1">gh-workflow ~/my-project</p>
        {terminalLines.slice(0, -1).map((line, i) => (
          <p key={i} className="truncate">
            {line}
          </p>
        ))}
        <p className="text-foreground [overflow-wrap:anywhere]">
          <span className="text-green">$ </span>
          {stage.command}
        </p>
      </div>

      {/* What the stage looks like */}
      <div className="min-h-64 border-t border-border px-4 py-4 sm:min-h-60 sm:px-5">
        <StageVisual
          stageIndex={activeStage}
          ciJobStates={ciJobStates}
          reviewCommentIndex={reviewCommentIndex}
        />
      </div>

      {/* Collapsible detail panels */}
      <div className="divide-y divide-border border-t border-border">
        <CollapsiblePanel
          title="Branch Flow"
          expanded={expandedPanel === "branch"}
          onToggle={() => togglePanel("branch")}
        >
          <BranchFlow activeStage={activeStage} />
        </CollapsiblePanel>

        <CollapsiblePanel
          title="PR Details"
          expanded={expandedPanel === "pr-detail"}
          onToggle={() => togglePanel("pr-detail")}
        >
          <PRDetailPanel activeStage={activeStage} ciJobStates={ciJobStates} />
        </CollapsiblePanel>

        <CollapsiblePanel
          title="Activity Feed"
          expanded={expandedPanel === "timeline"}
          onToggle={() => togglePanel("timeline")}
        >
          <ActivityFeed activeStage={activeStage} />
        </CollapsiblePanel>
      </div>
    </div>
  );
}

function CollapsiblePanel({
  title,
  expanded,
  onToggle,
  children,
}: {
  title: string;
  expanded: boolean;
  onToggle: () => void;
  children: ReactNode;
}) {
  const panelId = useId();
  return (
    <div>
      <button
        type="button"
        onClick={onToggle}
        aria-expanded={expanded}
        aria-controls={panelId}
        className="flex min-h-11 w-full items-center justify-between px-4 py-2.5 text-left text-sm font-semibold text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-5"
      >
        {title}
        <ChevronDown
          className={cn(
            "size-4 text-muted-foreground transition-transform",
            expanded && "rotate-180",
          )}
          aria-hidden="true"
        />
      </button>
      <div id={panelId} hidden={!expanded} className="px-4 pb-4 pt-1 sm:px-5">
        {children}
      </div>
    </div>
  );
}

// =============================================================================
// STAGE VISUALS
// =============================================================================
function StageVisual({
  stageIndex,
  ciJobStates,
  reviewCommentIndex,
}: {
  stageIndex: number;
  ciJobStates: Record<string, JobState>;
  reviewCommentIndex: number;
}) {
  switch (stageIndex) {
    case 0:
      return <CreateBranchVisual />;
    case 1:
      return <MakeChangesVisual />;
    case 2:
      return <CreatePRVisual />;
    case 3:
      return <CodeReviewVisual commentIndex={reviewCommentIndex} />;
    case 4:
      return <CIPipelineVisual jobStates={ciJobStates} />;
    case 5:
      return <MergeDeployVisual />;
    default:
      return null;
  }
}

/** Main along the top, the feature branch below it, and the merge back. */
function BranchGraph({ state }: { state: "creating" | "active" | "merged" }) {
  return (
    <svg viewBox="0 0 320 64" className="h-auto w-full max-w-md" aria-hidden="true">
      <path
        d={state === "merged" ? "M8 14 H312" : "M8 14 H190"}
        className="fill-none stroke-muted-foreground"
        strokeWidth="2"
      />
      <path
        d={
          state === "creating"
            ? "M136 14 C160 14 156 50 180 50"
            : state === "active"
              ? "M136 14 C160 14 156 50 180 50 H236"
              : "M136 14 C160 14 156 50 180 50 H236 C264 50 260 14 284 14"
        }
        className="fill-none stroke-primary"
        strokeWidth="2"
      />
      {[40, 88, 136].map((x) => (
        <circle key={x} cx={x} cy="14" r="5" className="fill-muted-foreground" />
      ))}
      <circle cx="180" cy="50" r="5" className="fill-primary" />
      {state !== "creating" && <circle cx="236" cy="50" r="5" className="fill-primary" />}
      {state === "merged" && <circle cx="284" cy="14" r="6" className="fill-green" />}
    </svg>
  );
}

// Stage 0: Create Branch
function CreateBranchVisual() {
  return (
    <div>
      <p className="flex flex-wrap items-center gap-2 font-mono text-sm">
        <span className="text-foreground">main</span>
        <ArrowRight className="size-4 text-muted-foreground" aria-hidden="true" />
        <span className="font-bold text-primary">feat/add-auth</span>
      </p>
      <div className="my-5">
        <BranchGraph state="creating" />
      </div>
      <p className="font-mono text-xs text-muted-foreground">HEAD now at feat/add-auth</p>
    </div>
  );
}

// Stage 1: Make Changes
function MakeChangesVisual() {
  const files = [
    { name: "src/auth/login.ts", type: "added" as const, lines: "+84" },
    { name: "src/auth/session.ts", type: "added" as const, lines: "+127" },
    { name: "src/auth/middleware.ts", type: "added" as const, lines: "+43" },
    { name: "src/config.ts", type: "modified" as const, lines: "+12 -3" },
    { name: "tests/auth.test.ts", type: "added" as const, lines: "+96" },
  ];

  return (
    <div>
      <p className="text-sm">
        <span className="font-semibold text-foreground">Agent Working</span>{" "}
        <span className="text-muted-foreground">writing code...</span>
      </p>

      <ul className="mt-2 divide-y divide-border/50 font-mono text-xs">
        {files.map((file) => (
          <li key={file.name} className="flex items-center gap-2.5 py-1.5">
            {file.type === "added" ? (
              <FilePlus className="size-3.5 shrink-0 text-green" aria-label="Added" />
            ) : (
              <FileEdit className="size-3.5 shrink-0 text-amber" aria-label="Modified" />
            )}
            <span className="min-w-0 flex-1 truncate text-foreground">{file.name}</span>
            <span className={file.type === "added" ? "text-green" : "text-amber"}>
              {file.lines}
            </span>
          </li>
        ))}
      </ul>

      <p className="mt-3 font-mono text-xs text-muted-foreground">
        export async function <span className="text-foreground">authenticate</span>()
      </p>
    </div>
  );
}

// Stage 2: Create PR
function CreatePRVisual() {
  return (
    <div>
      <p className="flex flex-wrap items-baseline gap-x-3 gap-y-1 font-mono text-xs text-muted-foreground">
        <span className="font-bold text-foreground">PR #43</span>
        feat/add-auth → main
        <span className="ml-auto text-green">Open</span>
      </p>
      <p className="mt-3 font-semibold text-foreground">Add authentication module</p>
      <p className="mt-1 text-[0.9375rem] leading-relaxed text-muted-foreground">
        Implements OAuth2 login flow with session management. Closes #42
      </p>

      <dl className="mt-4 grid grid-cols-[auto_minmax(0,1fr)] gap-x-5 gap-y-1.5 text-sm">
        <dt className="text-muted-foreground">Diff</dt>
        <dd className="text-foreground">
          5 files changed <span className="ml-2 font-mono text-green">+362</span>{" "}
          <span className="font-mono text-destructive">-3</span>
        </dd>
        <dt className="text-muted-foreground">Labels</dt>
        <dd className="text-foreground">feature, auth, needs-review</dd>
        <dt className="text-muted-foreground">Review requested from</dt>
        <dd className="text-foreground">alice, bob</dd>
      </dl>
    </div>
  );
}

// Stage 3: Code Review
function CodeReviewVisual({ commentIndex }: { commentIndex: number }) {
  const comments = [
    {
      author: "alice",
      text: "Looks clean! The OAuth2 flow is well-structured.",
      type: "comment" as const,
    },
    {
      author: "bob",
      text: "Consider adding rate limiting to the login endpoint.",
      type: "suggestion" as const,
    },
    {
      author: "you",
      text: "Good call! Added rate limiting middleware.",
      type: "reply" as const,
    },
  ];

  return (
    <div>
      <p className="text-sm font-semibold text-foreground">Review Comments</p>
      <ul className="mt-2 divide-y divide-border/50">
        {comments.slice(0, commentIndex).map((comment) => (
          <li
            key={comment.author}
            className={cn("py-2 text-sm leading-relaxed", comment.type === "reply" && "pl-6")}
          >
            <span className="font-semibold text-foreground">@{comment.author}</span>
            {comment.type === "suggestion" && <span className="ml-2 text-amber">suggestion</span>}
            <span className="block text-muted-foreground">{comment.text}</span>
          </li>
        ))}
      </ul>

      {commentIndex >= 3 && (
        <p className="mt-2 flex items-center gap-2 text-sm font-semibold text-green">
          <CheckCircle className="size-4" aria-hidden="true" />
          Changes approved
        </p>
      )}
    </div>
  );
}

// Stage 4: CI Pipeline
function CIPipelineVisual({ jobStates }: { jobStates: Record<string, JobState> }) {
  const jobs = [
    { id: "lint", label: "Lint", duration: "12s" },
    { id: "typecheck", label: "Type Check", duration: "28s" },
    { id: "tests", label: "Unit Tests (48)", duration: "1m 14s" },
    { id: "build", label: "Build", duration: "45s" },
  ];

  const allPassed = Object.values(jobStates).every((s) => s === "passed");

  return (
    <div>
      <p className="flex items-baseline justify-between gap-3 text-sm">
        <span className="font-semibold text-foreground">CI Pipeline</span>
        {allPassed && <span className="text-green">All checks passed</span>}
      </p>

      <ul className="mt-2 grid gap-x-8 sm:grid-cols-2">
        {jobs.map((job) => {
          const state = jobStates[job.id] ?? "pending";
          return (
            <li key={job.id} className="border-b border-border/50 py-3">
              <p className="flex items-center gap-2 font-mono text-xs">
                <JobStatusIcon state={state} />
                <span className={state === "pending" ? "text-muted-foreground" : "text-foreground"}>
                  {job.label}
                </span>
                {state === "passed" && (
                  <span className="ml-auto text-muted-foreground">{job.duration}</span>
                )}
              </p>
              <span className="mt-2 block h-1 overflow-hidden rounded-full bg-muted">
                <span
                  className={cn(
                    "block h-full transition-[width] duration-700 motion-reduce:transition-none",
                    state === "passed"
                      ? "w-full bg-green"
                      : state === "running"
                        ? "w-3/5 bg-amber"
                        : "w-0",
                  )}
                />
              </span>
            </li>
          );
        })}
      </ul>
    </div>
  );
}

function JobStatusIcon({ state }: { state: JobState }) {
  if (state === "running") {
    return (
      <Loader2
        className="size-3.5 shrink-0 animate-spin text-amber motion-reduce:animate-none"
        aria-label="Running"
      />
    );
  }
  if (state === "passed") {
    return <CheckCircle className="size-3.5 shrink-0 text-green" aria-label="Passed" />;
  }
  return <CircleDot className="size-3.5 shrink-0 text-muted-foreground" aria-label="Pending" />;
}

// Stage 5: Merge & Deploy
function MergeDeployVisual() {
  return (
    <div>
      <p className="flex flex-wrap items-center gap-2 font-mono text-sm">
        <span className="text-muted-foreground line-through">feat/add-auth</span>
        <ArrowRight className="size-4 text-muted-foreground" aria-hidden="true" />
        <span className="font-bold text-foreground">main</span>
      </p>
      <div className="my-4">
        <BranchGraph state="merged" />
      </div>
      <ul className="space-y-1 text-sm">
        <li className="flex items-center gap-2 text-foreground">
          <CheckCircle className="size-4 text-green" aria-hidden="true" />
          PR #43 merged
        </li>
        <li className="flex items-center gap-2 text-foreground">
          <CheckCircle className="size-4 text-green" aria-hidden="true" />
          Deployed to production
        </li>
      </ul>
      <p className="mt-3 font-mono text-xs text-muted-foreground">
        Issue #42 automatically closed. Branch deleted.
      </p>
    </div>
  );
}

// =============================================================================
// PANEL CONTENTS
// =============================================================================
function BranchFlow({ activeStage }: { activeStage: number }) {
  // Branch states per stage
  const branchState = activeStage <= 0 ? "creating" : activeStage <= 4 ? "active" : "merged";

  return (
    <div>
      <BranchGraph state={branchState} />
      <p className="mt-3 flex flex-wrap items-baseline gap-x-5 gap-y-1 font-mono text-xs">
        <span className="text-foreground">main</span>
        <span
          className={
            branchState === "merged" ? "text-muted-foreground line-through" : "text-primary"
          }
        >
          feat/add-auth
        </span>
        <span className={branchState === "merged" ? "text-green" : "text-muted-foreground"}>
          {branchState}
        </span>
      </p>
    </div>
  );
}

function PRDetailPanel({
  activeStage,
  ciJobStates,
}: {
  activeStage: number;
  ciJobStates: Record<string, JobState>;
}) {
  const prCreated = activeStage >= 2;
  const hasReview = activeStage >= 3;
  const ciComplete = activeStage >= 5 || Object.values(ciJobStates).every((s) => s === "passed");
  const merged = activeStage >= 5;
  const ciState = (job: string): JobState =>
    activeStage >= 4 ? (ciJobStates[job] ?? "pending") : "pending";

  if (!prCreated) {
    return (
      <p className="text-sm text-muted-foreground">
        PR not yet created. Advance to stage 3 to see PR details.
      </p>
    );
  }

  return (
    <div>
      <p className="flex items-baseline justify-between gap-3 text-sm">
        <span className="font-semibold text-foreground">Add authentication module</span>
        <span className={merged ? "text-primary" : "text-green"}>{merged ? "Merged" : "Open"}</span>
      </p>

      <dl className="mt-2 flex gap-x-8 text-sm">
        <div>
          <dt className="text-muted-foreground">Files</dt>
          <dd className="font-mono text-foreground">5</dd>
        </div>
        <div>
          <dt className="text-muted-foreground">Added</dt>
          <dd className="font-mono text-green">+362</dd>
        </div>
        <div>
          <dt className="text-muted-foreground">Removed</dt>
          <dd className="font-mono text-destructive">-3</dd>
        </div>
      </dl>

      <ul className="mt-3 divide-y divide-border/50 border-t border-border/50">
        <PRCheckRow
          label="Review"
          status={hasReview ? "passed" : "pending"}
          detail={hasReview ? "Approved by alice" : "Awaiting review"}
        />
        <PRCheckRow
          label="CI / Lint"
          status={ciState("lint")}
          detail={ciState("lint") === "passed" ? "12s" : ""}
        />
        <PRCheckRow
          label="CI / Tests"
          status={ciState("tests")}
          detail={ciState("tests") === "passed" ? "48/48 passed" : ""}
        />
        <PRCheckRow
          label="CI / Build"
          status={ciState("build")}
          detail={ciState("build") === "passed" ? "45s" : ""}
        />
      </ul>

      {/* Merge readiness */}
      {ciComplete && hasReview && (
        <p
          className={cn(
            "mt-3 flex items-center gap-2 text-sm font-medium",
            merged ? "text-primary" : "text-green",
          )}
        >
          {merged ? (
            <>
              <GitMerge className="size-4" aria-hidden="true" />
              Squash merged into main
            </>
          ) : (
            <>
              <CheckCircle className="size-4" aria-hidden="true" />
              Ready to merge: all checks passed
            </>
          )}
        </p>
      )}
    </div>
  );
}

function PRCheckRow({
  label,
  status,
  detail,
}: {
  label: string;
  status: JobState;
  detail: string;
}) {
  return (
    <li className="flex items-center gap-2 py-1.5 text-xs">
      <JobStatusIcon state={status} />
      <span
        className={cn("font-mono", status === "pending" ? "text-muted-foreground" : "text-foreground")}
      >
        {label}
      </span>
      {detail && <span className="ml-auto text-muted-foreground">{detail}</span>}
    </li>
  );
}

function ActivityFeed({ activeStage }: { activeStage: number }) {
  const events = [
    { stage: 0, text: "Branch feat/add-auth created from main", time: "2m ago" },
    { stage: 1, text: "5 files changed (+362 -3)", time: "1m ago" },
    { stage: 2, text: "PR #43 opened: Add authentication module", time: "45s ago" },
    { stage: 3, text: "alice approved, 2 comments resolved", time: "30s ago" },
    { stage: 4, text: "All 4 CI checks passed", time: "15s ago" },
    { stage: 5, text: "PR #43 merged, deployed to production", time: "just now" },
  ];

  return (
    <ul className="space-y-1.5 text-sm">
      {events
        .filter((e) => e.stage <= activeStage)
        .map((event) => (
          <li key={event.stage} className="grid grid-cols-[4.75rem_minmax(0,1fr)]">
            <span className="text-muted-foreground">{event.time}</span>
            <span className="text-secondary-foreground">{event.text}</span>
          </li>
        ))}
    </ul>
  );
}
