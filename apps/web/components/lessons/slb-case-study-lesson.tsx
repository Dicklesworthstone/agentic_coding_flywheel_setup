"use client";

import {
  CheckCircle2,
  Key,
  LayoutDashboard,
  Lightbulb,
  Loader2,
  MessageSquare,
  Play,
  RefreshCw,
  RotateCcw,
  Shield,
  Terminal,
  XCircle,
  Zap,
} from "lucide-react";
import { type ReactNode, useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useInView } from "@/components/motion";
import { cn } from "@/lib/utils";
import {
  BulletList,
  CodeBlock,
  Divider,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
  StepList,
  TipBox,
} from "./lesson-components";

export function SlbCaseStudyLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        See how a tweet becomes working code in one evening: 76 beads, 268 commits, from idea to
        ~70% complete in hours.
      </GoalBanner>

      {/* The Spark */}
      <Section
        title="The Spark: From Tweet to Tool"
        icon={<Lightbulb className="h-5 w-5" />}
        delay={0.1}
      >
        <Paragraph>
          On December 13, 2025, a conversation on X about AI agents accidentally deleting Kubernetes
          nodes sparked an idea: what if dangerous commands required{" "}
          <Highlight>peer review from another agent</Highlight>?
        </Paragraph>

        <figure className="max-w-[65ch] border-l-2 border-primary pl-4 sm:pl-5">
          <blockquote className="leading-[1.7] text-foreground">
            &quot;You know how in movies like WarGames they show how the two guys have to turn the
            keys at the same time to arm the nuclear warheads? I want to make something like that
            where for potentially damaging commands, the agents have to get one other agent to agree
            with their reasoning and sign off on the command.&quot;
          </blockquote>
          <figcaption className="mt-2 text-sm text-muted-foreground">
            The WarGames insight: a two-person rule for AI agents
          </figcaption>
        </figure>

        <Paragraph>
          The idea was simple: like the &quot;two-person rule&quot; for nuclear launch codes, agents
          should need a second opinion before running destructive commands like{" "}
          <InlineCode>rm -rf</InlineCode>, <InlineCode>kubectl delete</InlineCode>, or{" "}
          <InlineCode>DROP TABLE</InlineCode>.
        </Paragraph>
      </Section>

      <Divider />

      {/* Immediate Action */}
      <Section
        title="Immediate Action: The First Hour"
        icon={<Zap className="h-5 w-5" />}
        delay={0.15}
      >
        <Paragraph>
          Instead of just noting the idea for later, the flywheel approach is to{" "}
          <Highlight>start immediately</Highlight> while the idea is fresh.
        </Paragraph>

        <h3 className="font-semibold text-foreground">December 13, 2025 Timeline</h3>
        <RuledRows
          rows={[
            { term: "3:55 PM", detail: "Idea sparked from tweet" },
            { term: "~4:30 PM", detail: "Initial plan drafted with Claude Code" },
            { term: "5:25 PM", detail: "Plan document published" },
            { term: "Evening", detail: "Multi-model feedback gathered" },
            { term: "Night", detail: "Beads created, implementation started" },
          ]}
        />

        <div className="mt-6">
          <TipBox variant="tip">
            The key insight: an initial plan within the first hour, even if rough, is worth more
            than a perfect plan days later. The agents will help refine it.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Multi-Model Feedback */}
      <Section
        title="The Feedback Loop: Four Models, One Plan"
        icon={<MessageSquare className="h-5 w-5" />}
        delay={0.2}
      >
        <Paragraph>
          Once the initial plan existed, it was sent to multiple frontier models for review and
          improvement:
        </Paragraph>

        <RuledRows
          rows={[
            { term: "Claude Opus 4.5", detail: "Architecture refinement" },
            { term: "Gemini 3 Deep Think", detail: "Edge case analysis" },
            { term: "GPT 5.2 Pro", detail: "Security considerations" },
            { term: "Claude (synthesis)", detail: "Combining all feedback" },
          ]}
        />

        <div className="mt-6">
          <Paragraph>
            The feedback was then integrated by Claude Code, with{" "}
            <strong>multiple verification passes</strong> to ensure nothing was missed:
          </Paragraph>
        </div>

        <div className="mt-6">
          <CodeBlock
            code={`# First pass: Integrate all feedback
cc "Revise the plan document using all the feedback.
Make sure ALL changes are reflected properly."

# Second pass: Verification
cc "Go over everything again. Did we miss anything?"
# Result: Found small oversights

# Third pass: Final check
cc "One more careful review. Any remaining gaps?"
# Result: Found 2 more edge cases`}
            showLineNumbers
          />
        </div>

        <div className="mt-6">
          <TipBox variant="info">
            Each verification pass found something. This is why multiple passes are critical - they
            catch problems in the planning phase when they&apos;re easiest to fix.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Converting to Beads */}
      <Section
        title="Plan to Beads: Making It Executable"
        icon={<LayoutDashboard className="h-5 w-5" />}
        delay={0.25}
      >
        <Paragraph>
          The refined plan was then transformed into structured, trackable beads. The prompt was
          carefully crafted to ensure thoroughness:
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`cc "First read ALL of the AGENTS.md file and
PLAN_TO_MAKE_SLB.md file super carefully.
Understand ALL of both! Use /effort max.

Take ALL of that and elaborate on it more, then create
a comprehensive and granular set of beads with:
- Tasks and subtasks
- Dependency structure
- Detailed comments making everything self-contained
- Background, reasoning, justification
- Anything our 'future self' would need to know

Use the br tool repeatedly to create the actual beads."`}
            showLineNumbers
          />
        </div>

        <h3 className="font-semibold text-foreground">Final Beads Structure</h3>
        <Figures
          items={[
            { value: "14", label: "Epics" },
            { value: "62", label: "Tasks" },
            { value: "76", label: "Total Beads" },
          ]}
        />
        <Paragraph>
          Smaller than cass-memory&apos;s 693 beads, but still comprehensive enough to capture the
          full implementation.
        </Paragraph>

        <div className="mt-6">
          <Paragraph>
            Then, just like the plan itself, the beads went through verification passes:
          </Paragraph>
        </div>

        <div className="mt-6">
          <CodeBlock
            code={`# Beads verification prompt
cc "Check over each bead super carefully:
- Does it make sense?
- Is it optimal?
- Could we change anything to make the system work better?

If so, revise the beads. It's a lot easier and faster
to operate in 'plan space' before implementing!"`}
            showLineNumbers
          />
        </div>
      </Section>

      <Divider />

      {/* What SLB Does */}
      <Section title="What SLB Does" icon={<Shield className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          The Simultaneous Launch Button implements a <Highlight>two-person rule</Highlight> for AI
          coding agents:
        </Paragraph>

        <RiskTiers />

        <div className="mt-8">
          <BulletList
            items={[
              <span key="1">
                <strong>Client-side execution:</strong> Commands run in the user&apos;s shell,
                inheriting all credentials
              </span>,
              <span key="2">
                <strong>Command hash binding:</strong> Approvals tied to exact commands via SHA-256
              </span>,
              <span key="3">
                <strong>Pre-flight validation:</strong> Automatic dry-runs for supported commands
              </span>,
              <span key="4">
                <strong>Rollback capture:</strong> System state saved before dangerous operations
              </span>,
              <span key="5">
                <strong>Agent Mail integration:</strong> Reviewers notified automatically
              </span>,
            ]}
          />
        </div>
      </Section>

      <Divider />

      {/* The Implementation Sprint */}
      <Section
        title="The Implementation Sprint"
        icon={<Terminal className="h-5 w-5" />}
        delay={0.35}
      >
        <Paragraph>
          With beads ready, the agent swarm began implementation. The project was smaller than
          cass-memory, but the workflow was identical:
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Launch agents
ntm spawn slb --cc=3 --cod=2

# Each agent runs:
bv --robot-triage        # What's ready?
br update <id> --status in_progress
# ... implement ...
br close <id>

# Commit agent runs every 15-20 min
cc "Commit all changes in logical groupings with
detailed messages. Don't edit code. Push when done."`}
            showLineNumbers
          />
        </div>

        <h3 className="font-semibold text-foreground">Implementation Results</h3>
        <Figures
          items={[
            { value: "268", label: "Total Commits" },
            { value: "Go 1.21+", label: "Built In" },
            { value: "~70%", label: "Day 1 Complete" },
          ]}
        />

        <Paragraph>
          By dinner time, about two-thirds of the project was complete. The agent swarm continued
          working while the developer ate, pushing commits autonomously.
        </Paragraph>

        <div className="mt-8">
          <InteractiveBuildTimeline />
        </div>
      </Section>

      <Divider />

      {/* Key Differences from Large Projects */}
      <Section title="Small vs Large Projects" icon={<RefreshCw className="h-5 w-5" />} delay={0.4}>
        <Paragraph>
          Compared to the 693-bead cass-memory project, SLB&apos;s 76 beads allowed for some
          workflow optimizations:
        </Paragraph>

        <div className="grid gap-x-10 gap-y-6 sm:grid-cols-2">
          <ProjectColumn
            title="Small Project (SLB)"
            items={[
              "76 beads (14 epics, 62 tasks)",
              "3-5 agents sufficient",
              "Faster verification passes",
              "Easier to track in bv",
              "One evening to ~70%",
            ]}
          />
          <ProjectColumn
            title="Large Project (cass-memory)"
            items={[
              "693 beads (14 epics, 350+ tasks)",
              "10+ agents needed",
              "Multiple planning sessions",
              "Graph analysis critical",
              "One day to ~85%",
            ]}
          />
        </div>

        <div className="mt-6">
          <TipBox variant="tip">
            Start with smaller projects to learn the workflow. Once you&apos;re comfortable with
            50-100 beads, scale up to larger projects.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Lessons Learned */}
      <Section title="Lessons Learned" icon={<CheckCircle2 className="h-5 w-5" />} delay={0.45}>
        <StepList
          steps={[
            {
              title: "Act immediately on good ideas",
              description: "An hour from idea to initial plan keeps momentum high",
            },
            {
              title: "Multi-model feedback finds blind spots",
              description: "Each model brings different perspectives and catches different issues",
            },
            {
              title: "Multiple verification passes are essential",
              description: "Each pass found something - never skip this step",
            },
            {
              title: "Smaller projects are great for learning",
              description: "76 beads is manageable while still demonstrating the full workflow",
            },
            {
              title: "Document everything",
              description: "The conversation transcripts become valuable learning resources",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* Try It Yourself */}
      <Section
        title="Try It Yourself: Weekend Project"
        icon={<Play className="h-5 w-5" />}
        delay={0.5}
      >
        <Paragraph>
          Pick a small tool idea (something that would take you a day or two manually) and try this
          workflow:
        </Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`# Hour 1: Draft initial plan
cc "I want to build [your idea]. Help me create a
detailed plan document covering architecture,
features, and implementation approach."

# Hour 2: Multi-model feedback
# Send plan to 2-3 different frontier models
# Collect their suggestions and improvements

# Hour 3: Synthesize and create beads
cc "Read the plan and all feedback. Create a
revised plan incorporating the best suggestions."

cc "Convert the plan into 50-100 beads with
dependencies. Use br CLI."

# Hour 4+: Implementation
ntm spawn myproject --cc=2 --cod=1
# Let the swarm work!

# Every 15-20 min: Commit agent
cc "Commit all changes with detailed messages."`}
            showLineNumbers
          />
        </div>

        <div className="mt-6">
          <TipBox variant="info">
            For your first flywheel project, aim for something with 50-100 beads. CLI tools,
            utilities, and small libraries are perfect candidates.
          </TipBox>
        </div>
      </Section>
    </div>
  );
}

// =============================================================================
// RULED ROWS - A term and what happened or what it did
// =============================================================================
function RuledRows({ rows }: { rows: { term: string; detail: string }[] }) {
  return (
    <dl className="divide-y divide-border border-y border-border">
      {rows.map((row) => (
        <div
          key={row.term}
          className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[12rem_minmax(0,1fr)]"
        >
          <dt className="font-semibold text-foreground">{row.term}</dt>
          <dd className="text-muted-foreground">{row.detail}</dd>
        </div>
      ))}
    </dl>
  );
}

// =============================================================================
// FIGURES - Three numbers in a row
// =============================================================================
function Figures({ items }: { items: { value: string; label: string }[] }) {
  return (
    <dl className="grid grid-cols-3 gap-x-4 border-y border-border py-4">
      {items.map((item) => (
        <div key={item.label} className="flex min-w-0 flex-col-reverse justify-end">
          <dt className="text-sm text-muted-foreground">{item.label}</dt>
          <dd className="font-mono text-xl font-bold tracking-tight text-foreground sm:text-2xl">
            {item.value}
          </dd>
        </div>
      ))}
    </dl>
  );
}

// =============================================================================
// RISK TIERS - How many approvals each kind of command needs
// =============================================================================
function RiskTiers() {
  const tiers = [
    {
      name: "CRITICAL",
      approvals: "2+ approvals",
      examples: "System destruction, database drops",
      tone: "text-destructive",
    },
    {
      name: "DANGEROUS",
      approvals: "1 approval",
      examples: "rm -rf ./build, git reset --hard",
      tone: "text-amber",
    },
    {
      name: "CAUTION",
      approvals: "Auto (30s)",
      examples: "Single file delete, branch remove",
      tone: "text-foreground",
    },
    {
      name: "SAFE",
      approvals: "Skip",
      examples: "Temp file cleanup, cache clear",
      tone: "text-green",
    },
  ];

  return (
    <ul className="divide-y divide-border border-y border-border">
      {tiers.map((tier) => (
        <li
          key={tier.name}
          className="grid grid-cols-[minmax(0,1fr)_auto] gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[8rem_minmax(0,1fr)_auto]"
        >
          <span className={cn("font-mono text-sm font-bold leading-6", tier.tone)}>
            {tier.name}
          </span>
          <span className="text-sm leading-6 text-foreground sm:order-last">{tier.approvals}</span>
          <span className="text-muted-foreground max-sm:col-span-2">{tier.examples}</span>
        </li>
      ))}
    </ul>
  );
}

// =============================================================================
// PROJECT COLUMN - One side of the small vs large comparison
// =============================================================================
function ProjectColumn({ title, items }: { title: string; items: string[] }) {
  return (
    <div>
      <h3 className="font-semibold text-foreground">{title}</h3>
      <ul className="mt-2 divide-y divide-border border-y border-border text-muted-foreground">
        {items.map((item) => (
          <li key={item} className="py-2">
            {item}
          </li>
        ))}
      </ul>
    </div>
  );
}

// =============================================================================
// INTERACTIVE BUILD TIMELINE - Two-Person Rule Launch Console
// =============================================================================

type RiskLevel = "CRITICAL" | "DANGEROUS" | "CAUTION";
type ScenarioPhase =
  | "idle"
  | "initiating"
  | "reviewing"
  | "countdown"
  | "executing"
  | "complete"
  | "denied"
  | "aborted";

interface LaunchScenario {
  id: string;
  title: string;
  command: string;
  risk: RiskLevel;
  agentA: string;
  agentB: string;
  reasoning: string;
  reviewComment: string;
  outcome: "approved" | "denied";
  auditEntries: string[];
  terminalOutput: string[];
  denyReason?: string;
}

/** `color` is the same colour as `text`, for the SVG drawings. */
const RISK_CONFIG: Record<RiskLevel, { text: string; color: string; gaugePercent: number }> = {
  CRITICAL: { text: "text-destructive", color: "var(--destructive)", gaugePercent: 95 },
  DANGEROUS: { text: "text-amber", color: "var(--amber)", gaugePercent: 70 },
  CAUTION: { text: "text-foreground", color: "var(--foreground)", gaugePercent: 40 },
};

const LAUNCH_SCENARIOS: LaunchScenario[] = [
  {
    id: "db-migration",
    title: "Database Migration",
    command: "psql -c 'ALTER TABLE users DROP COLUMN legacy_auth;'",
    risk: "CRITICAL",
    agentA: "claude-cc-1",
    agentB: "claude-cc-2",
    reasoning:
      "Legacy auth column is no longer referenced after migration to OAuth2. All 847 references have been updated. Backup verified at snapshot-2025-12-13-1845.",
    reviewComment:
      "Confirmed: grep shows 0 references to legacy_auth. Backup snapshot verified. Approve.",
    outcome: "approved",
    auditEntries: [
      "[18:45:03] Agent claude-cc-1 initiated SLB request",
      "[18:45:03] Command hash: sha256:a3f8c2...e91d",
      "[18:45:04] Risk classification: CRITICAL (schema drop)",
      "[18:45:04] Notified reviewer claude-cc-2 via agent-mail",
      "[18:45:07] Reviewer claude-cc-2 opened review",
      "[18:45:12] Pre-flight: dry-run passed",
      "[18:45:15] Reviewer APPROVED with comment",
      "[18:45:15] Countdown initiated: 5s",
      "[18:45:20] Command executed successfully",
      "[18:45:21] Rollback point saved: rb-20251213-184520",
    ],
    terminalOutput: [
      "$ slb request 'psql -c \"ALTER TABLE users DROP COLUMN legacy_auth;\"'",
      "SLB: Risk level CRITICAL detected",
      "SLB: Command hash: sha256:a3f8c2...e91d",
      "SLB: Awaiting peer review from claude-cc-2...",
      "SLB: Review APPROVED",
      "SLB: Executing in 5...4...3...2...1...",
      "ALTER TABLE",
      "SLB: Command completed. Rollback: rb-20251213-184520",
    ],
  },
  {
    id: "prod-deploy",
    title: "Production Deploy",
    command: "kubectl apply -f deploy/production.yaml --namespace=prod",
    risk: "CRITICAL",
    agentA: "claude-cc-2",
    agentB: "codex-1",
    reasoning:
      "Deploying v2.3.1 with the new rate limiter. All 47 tests pass. Staging verified for 2 hours with no errors. Canary showed 0% error rate.",
    reviewComment:
      "Test suite green, staging clean, canary clean. Image sha matches build. Approve deploy.",
    outcome: "approved",
    auditEntries: [
      "[20:12:01] Agent claude-cc-2 initiated SLB request",
      "[20:12:01] Command hash: sha256:7b2e1a...f43c",
      "[20:12:02] Risk classification: CRITICAL (prod namespace)",
      "[20:12:02] Pre-flight: image exists, namespace valid",
      "[20:12:03] Notified reviewer codex-1 via agent-mail",
      "[20:12:08] Reviewer codex-1 opened review",
      "[20:12:14] Reviewer APPROVED with comment",
      "[20:12:14] Countdown initiated: 5s",
      "[20:12:19] kubectl apply completed (3 resources updated)",
      "[20:12:20] Rollback manifest saved: rb-20251213-201219",
    ],
    terminalOutput: [
      "$ slb request 'kubectl apply -f deploy/production.yaml --namespace=prod'",
      "SLB: Risk level CRITICAL detected (production namespace)",
      "SLB: Pre-flight: image sha256:9c4f... verified",
      "SLB: Awaiting peer review from codex-1...",
      "SLB: Review APPROVED",
      "SLB: Executing in 5...4...3...2...1...",
      "deployment.apps/api-server configured",
      "service/api-service unchanged",
      "SLB: Deploy complete. Rollback: rb-20251213-201219",
    ],
  },
  {
    id: "force-push",
    title: "Force Push to Main",
    command: "git push --force origin main",
    risk: "CRITICAL",
    agentA: "codex-2",
    agentB: "claude-cc-3",
    reasoning:
      "Need to force push to fix corrupted merge commit. Interactive rebase cleaned history. 3 commits affected, all authored by us in last hour.",
    reviewComment:
      "DENIED: Force push to main is blocked by policy. Use a revert commit instead. This would destroy CI history.",
    outcome: "denied",
    denyReason:
      "Force push to protected branch 'main' violates repository policy. Reviewer recommends git revert instead.",
    auditEntries: [
      "[21:30:45] Agent codex-2 initiated SLB request",
      "[21:30:45] Command hash: sha256:e4d2f8...b17a",
      "[21:30:46] Risk classification: CRITICAL (force push)",
      "[21:30:46] WARNING: Target branch 'main' is protected",
      "[21:30:47] Notified reviewer claude-cc-3 via agent-mail",
      "[21:30:52] Reviewer claude-cc-3 opened review",
      "[21:30:58] Reviewer DENIED with reason",
      "[21:30:58] Command BLOCKED - no execution",
      "[21:30:58] Incident logged: INC-20251213-001",
    ],
    terminalOutput: [
      "$ slb request 'git push --force origin main'",
      "SLB: Risk level CRITICAL detected",
      "SLB: WARNING: Protected branch 'main' targeted",
      "SLB: Awaiting peer review from claude-cc-3...",
      "SLB: Review DENIED",
      "SLB: BLOCKED - Command will not execute",
      "SLB: Reason: Force push to protected branch violates policy",
      "SLB: Suggestion: Use 'git revert <sha>' instead",
    ],
  },
  {
    id: "infra-teardown",
    title: "Infrastructure Teardown",
    command: "terraform destroy -auto-approve -target=module.staging",
    risk: "CRITICAL",
    agentA: "claude-cc-1",
    agentB: "claude-cc-3",
    reasoning:
      "Staging environment rebuild required after config drift. All staging data has been archived. No active staging users. Rebuild plan in bead SLB-47.",
    reviewComment:
      "Verified: no active sessions in staging. Archive confirmed. Rebuild bead exists. Approve teardown.",
    outcome: "approved",
    auditEntries: [
      "[22:05:11] Agent claude-cc-1 initiated SLB request",
      "[22:05:11] Command hash: sha256:1c9f3e...d82b",
      "[22:05:12] Risk classification: CRITICAL (terraform destroy)",
      "[22:05:12] Pre-flight: 7 resources will be destroyed",
      "[22:05:13] Notified reviewer claude-cc-3 via agent-mail",
      "[22:05:18] Reviewer claude-cc-3 opened review",
      "[22:05:24] Pre-flight: no active connections confirmed",
      "[22:05:28] Reviewer APPROVED with comment",
      "[22:05:28] Countdown initiated: 5s",
      "[22:05:33] terraform destroy completed (7 resources)",
      "[22:05:34] State backup: tf-state-20251213-220533",
    ],
    terminalOutput: [
      "$ slb request 'terraform destroy -auto-approve -target=module.staging'",
      "SLB: Risk level CRITICAL detected",
      "SLB: Pre-flight: 7 resources targeted for destruction",
      "SLB: Awaiting peer review from claude-cc-3...",
      "SLB: Review APPROVED",
      "SLB: Executing in 5...4...3...2...1...",
      "module.staging.aws_instance.web: Destroying...",
      "module.staging.aws_db_instance.main: Destroying...",
      "Destroy complete! Resources: 7 destroyed.",
      "SLB: State backup saved: tf-state-20251213-220533",
    ],
  },
  {
    id: "secret-rotation",
    title: "Secret Rotation",
    command: "vault write -f sys/rotate && vault write auth/token/tidy",
    risk: "DANGEROUS",
    agentA: "claude-cc-3",
    agentB: "claude-cc-1",
    reasoning:
      "Scheduled quarterly key rotation. All services use dynamic secrets. Rotation window is 15 minutes. Monitoring alerts suppressed for rotation period.",
    reviewComment:
      "Rotation schedule confirmed. Dynamic secret renewal verified. Approve rotation.",
    outcome: "approved",
    auditEntries: [
      "[23:00:01] Agent claude-cc-3 initiated SLB request",
      "[23:00:01] Command hash: sha256:5a8b7c...f29e",
      "[23:00:02] Risk classification: DANGEROUS (secret rotation)",
      "[23:00:02] Pre-flight: vault status healthy",
      "[23:00:03] Notified reviewer claude-cc-1 via agent-mail",
      "[23:00:07] Reviewer claude-cc-1 opened review",
      "[23:00:11] Reviewer APPROVED with comment",
      "[23:00:11] Countdown initiated: 5s",
      "[23:00:16] vault rotate completed successfully",
      "[23:00:17] vault tidy completed (12 tokens revoked)",
    ],
    terminalOutput: [
      "$ slb request 'vault write -f sys/rotate && vault write auth/token/tidy'",
      "SLB: Risk level DANGEROUS detected",
      "SLB: Pre-flight: vault status: sealed=false",
      "SLB: Awaiting peer review from claude-cc-1...",
      "SLB: Review APPROVED",
      "SLB: Executing in 5...4...3...2...1...",
      "Success! Data written to: sys/rotate",
      "Success! Tidied 12 expired tokens",
      "SLB: Rotation complete. Next rotation: 2026-03-13",
    ],
  },
  {
    id: "emergency-rollback",
    title: "Emergency Rollback",
    command: "kubectl rollout undo deployment/api-server --namespace=prod",
    risk: "CAUTION",
    agentA: "codex-1",
    agentB: "claude-cc-2",
    reasoning:
      "Error rate spiked to 12% after v2.3.1 deploy. P95 latency at 4.2s (normal: 200ms). Rolling back to previous stable revision.",
    reviewComment:
      "Error rate confirmed at 12%. Previous revision was stable for 48h. Approve immediate rollback.",
    outcome: "approved",
    auditEntries: [
      "[20:18:44] Agent codex-1 initiated SLB request",
      "[20:18:44] Command hash: sha256:d3f1a9...c45b",
      "[20:18:45] Risk classification: CAUTION (rollout undo)",
      "[20:18:45] CAUTION tier: auto-approves after 30s unless a reviewer acts first",
      "[20:18:46] Notified reviewer claude-cc-2 via agent-mail",
      "[20:18:48] Reviewer claude-cc-2 opened review",
      "[20:18:50] Reviewer APPROVED inside the 30s window",
      "[20:18:50] Countdown initiated: 3s",
      "[20:18:53] Rollback executed successfully",
      "[20:18:55] Error rate dropping: 12% -> 3% -> 0.1%",
    ],
    terminalOutput: [
      "$ slb request 'kubectl rollout undo deployment/api-server --namespace=prod' --reason 'Error rate 12% after v2.3.1 deploy'",
      "SLB: Risk level CAUTION detected (rollout undo)",
      "SLB: Auto-approves in 30s unless a reviewer acts first",
      "SLB: Awaiting peer review from claude-cc-2...",
      "SLB: Review APPROVED",
      "SLB: Executing in 3...2...1...",
      "deployment.apps/api-server rolled back",
      "SLB: Rollback complete. Monitoring error rate...",
      "SLB: Error rate: 12% -> 0.1% (stable)",
    ],
  },
];

function InteractiveBuildTimeline() {
  const [selectedScenario, setSelectedScenario] = useState(0);
  const [phase, setPhase] = useState<ScenarioPhase>("idle");
  const [countdownValue, setCountdownValue] = useState(5);
  const [auditIndex, setAuditIndex] = useState(0);
  const [terminalIndex, setTerminalIndex] = useState(0);
  const [keyARotation, setKeyARotation] = useState(0);
  const [keyBRotation, setKeyBRotation] = useState(0);
  const phaseTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const auditTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const simTimersRef = useRef<ReturnType<typeof setTimeout>[]>([]);
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });
  const scenario = LAUNCH_SCENARIOS[selectedScenario];

  // Cleanup timers
  useEffect(() => {
    const pRef = phaseTimerRef;
    const aRef = auditTimerRef;
    const sRef = simTimersRef;
    return () => {
      if (pRef.current) clearTimeout(pRef.current);
      if (aRef.current) clearTimeout(aRef.current);
      for (const t of sRef.current) clearTimeout(t);
    };
  }, []);

  // Audit trail auto-advance
  useEffect(() => {
    if (phase === "idle" || phase === "initiating") return;
    if (auditIndex < scenario.auditEntries.length) {
      auditTimerRef.current = setTimeout(() => {
        setAuditIndex((prev) => prev + 1);
        setTerminalIndex((prev) => (prev < scenario.terminalOutput.length ? prev + 1 : prev));
      }, 400);
    }
    return () => {
      if (auditTimerRef.current) clearTimeout(auditTimerRef.current);
    };
  }, [phase, auditIndex, scenario.auditEntries.length, scenario.terminalOutput.length]);

  // Countdown timer
  useEffect(() => {
    if (phase !== "countdown") return;
    if (countdownValue <= 0) {
      setTimeout(() => {
        setPhase("executing");
        phaseTimerRef.current = setTimeout(() => {
          setPhase("complete");
        }, 1500);
      }, 0);
      return;
    }
    const timer = setTimeout(() => {
      setCountdownValue((prev) => prev - 1);
    }, 1000);
    return () => clearTimeout(timer);
  }, [phase, countdownValue]);

  const resetSimulation = useCallback(() => {
    if (phaseTimerRef.current) clearTimeout(phaseTimerRef.current);
    if (auditTimerRef.current) clearTimeout(auditTimerRef.current);
    // simTimersRef cleared in startSimulation before use
    setPhase("idle");
    setCountdownValue(5);
    setAuditIndex(0);
    setTerminalIndex(0);
    setKeyARotation(0);
    setKeyBRotation(0);
  }, []);

  const startSimulation = useCallback(() => {
    resetSimulation();
    // Clear previous simulation timers
    while (simTimersRef.current.length > 0) {
      const t = simTimersRef.current.pop();
      if (t) clearTimeout(t);
    }

    // Use setTimeout to avoid synchronous setState in sequence
    const t0 = setTimeout(() => {
      setPhase("initiating");
      setKeyARotation(90);
    }, 50);
    simTimersRef.current.push(t0);

    const t1 = setTimeout(() => {
      setPhase("reviewing");
    }, 2000);
    simTimersRef.current.push(t1);
    phaseTimerRef.current = t1;

    const t2 = setTimeout(() => {
      if (scenario.outcome === "denied") {
        const t3 = setTimeout(() => {
          setPhase("denied");
          const t4 = setTimeout(() => {
            setPhase("aborted");
          }, 1500);
          simTimersRef.current.push(t4);
        }, 4000);
        simTimersRef.current.push(t3);
        phaseTimerRef.current = t3;
      } else {
        const t3 = setTimeout(() => {
          setKeyBRotation(90);
          setPhase("countdown");
          setCountdownValue(scenario.id === "emergency-rollback" ? 3 : 5);
        }, 4000);
        simTimersRef.current.push(t3);
        phaseTimerRef.current = t3;
      }
    }, 100);
    simTimersRef.current.push(t2);
  }, [resetSimulation, scenario]);

  const handleScenarioChange = useCallback(
    (index: number) => {
      resetSimulation();
      setSelectedScenario(index);
    },
    [resetSimulation],
  );

  const phaseLabel = getPhaseLabel(phase);
  const riskConfig = RISK_CONFIG[scenario.risk];

  return (
    <div ref={rootRef} className="overflow-hidden rounded-lg border border-border bg-card">
      {/* Console Header */}
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 border-b border-border px-4 py-3 font-mono sm:px-5">
        <span className="text-sm font-bold text-foreground">SLB Launch Console</span>
        <span className="text-xs text-muted-foreground">slb v0.7.0 | two-person-rule</span>
      </div>

      {/* Scenario Selector */}
      <div className="grid grid-cols-2 gap-2 p-4 sm:flex sm:flex-wrap sm:px-5">
        {LAUNCH_SCENARIOS.map((s, i) => (
          <button
            key={s.id}
            type="button"
            onClick={() => handleScenarioChange(i)}
            className={cn(
              "min-h-11 rounded-md border px-3 py-1 text-sm font-medium leading-snug transition-colors",
              i === selectedScenario
                ? "border-primary text-primary"
                : "border-border text-muted-foreground hover:text-foreground",
            )}
          >
            {s.title}
          </button>
        ))}
      </div>

      <div className="border-t border-border">
        {/* Top row: Risk Gauge + Key-Turn SVG + Status */}
        <div className="grid grid-cols-2 border-b border-border sm:grid-cols-3">
          {/* Risk Assessment Gauge */}
          <div className="p-4 text-center">
            <p className="mb-3 text-sm text-muted-foreground">Risk Assessment</p>
            <RiskGauge percent={riskConfig.gaugePercent} risk={scenario.risk} />
            <p className={cn("mt-2 font-mono text-sm font-bold", riskConfig.text)}>
              {scenario.risk}
            </p>
          </div>

          {/* Key-Turn SVG Diagram */}
          <div className="flex min-w-0 flex-col items-center border-l border-border p-4 text-center">
            <p className="mb-3 text-sm text-muted-foreground">Dual-Key Authorization</p>
            <KeyTurnSVG
              keyARotation={keyARotation}
              keyBRotation={keyBRotation}
              phase={phase}
              risk={scenario.risk}
            />
          </div>

          {/* Launch Status */}
          <div className="border-border p-4 max-sm:col-span-2 max-sm:border-t sm:border-l sm:px-5">
            <p className="mb-3 text-sm text-muted-foreground">Launch Status</p>
            <div className="space-y-2">
              <StatusRow label="Phase" value={phaseLabel} phase={phase} />
              <StatusRow label="Initiator" value={scenario.agentA} phase={phase} />
              <StatusRow label="Reviewer" value={scenario.agentB} phase={phase} />
              <StatusRow
                label="Outcome"
                value={
                  phase === "complete"
                    ? "EXECUTED"
                    : phase === "aborted"
                      ? "BLOCKED"
                      : phase === "denied"
                        ? "DENIED"
                        : "PENDING"
                }
                phase={phase}
              />
            </div>
          </div>
        </div>

        {/* Dual Console View */}
        <div className="grid divide-border max-sm:divide-y sm:grid-cols-2 sm:divide-x">
          {/* Agent A Console */}
          <AgentConsole
            agentName={scenario.agentA}
            role="INITIATOR"
            phase={phase}
            command={scenario.command}
            reasoning={scenario.reasoning}
            isActive={phase !== "idle"}
          />

          {/* Agent B Console */}
          <AgentConsole
            agentName={scenario.agentB}
            role="REVIEWER"
            phase={phase}
            command={scenario.command}
            reasoning={
              phase === "denied" || phase === "aborted"
                ? scenario.denyReason || "Request denied."
                : scenario.reviewComment
            }
            isActive={
              phase === "reviewing" ||
              phase === "countdown" ||
              phase === "executing" ||
              phase === "complete" ||
              phase === "denied" ||
              phase === "aborted"
            }
          />
        </div>

        {/* Countdown / Abort Animation */}
        <AnimatePresence mode="wait">
          {phase === "countdown" && (
            <CountdownDisplay value={countdownValue} risk={scenario.risk} />
          )}
          {(phase === "denied" || phase === "aborted") && (
            <AbortDisplay reason={scenario.denyReason} />
          )}
          {phase === "executing" && <ExecutingDisplay active={inView} />}
          {phase === "complete" && <CompleteDisplay command={scenario.command} />}
        </AnimatePresence>

        {/* Bottom panels: Audit Trail + Terminal */}
        <div className="grid divide-border border-t border-border bg-background max-lg:divide-y lg:grid-cols-2 lg:divide-x">
          {/* Audit Trail */}
          <div
            tabIndex={0}
            role="region"
            aria-label="Audit Trail"
            className="max-h-56 min-w-0 overflow-y-auto p-4 focus-visible:-outline-offset-2 sm:px-5"
          >
            <p className="mb-2 text-sm text-muted-foreground">Audit Trail</p>
            <div className="space-y-1 font-mono text-xs [overflow-wrap:anywhere]">
              {phase === "idle" ? (
                <span className="text-muted-foreground">Waiting for launch sequence...</span>
              ) : (
                scenario.auditEntries.slice(0, auditIndex).map((entry, i) => (
                  <motion.div
                    key={i}
                    initial={{ opacity: 0, x: -8 }}
                    animate={{ opacity: 1, x: 0 }}
                    transition={{ type: "spring", stiffness: 300, damping: 25 }}
                    className={`leading-relaxed ${
                      entry.includes("DENIED") || entry.includes("BLOCKED")
                        ? "text-destructive"
                        : entry.includes("APPROVED")
                          ? "text-green"
                          : entry.includes("WARNING")
                            ? "text-amber"
                            : "text-muted-foreground"
                    }`}
                  >
                    {entry}
                  </motion.div>
                ))
              )}
            </div>
          </div>

          {/* Mini Terminal */}
          <div
            tabIndex={0}
            role="region"
            aria-label="Terminal Output"
            className="max-h-56 min-w-0 overflow-y-auto p-4 focus-visible:-outline-offset-2 sm:px-5"
          >
            <p className="mb-2 text-sm text-muted-foreground">Terminal Output</p>
            <div className="space-y-1 font-mono text-xs [overflow-wrap:anywhere]">
              {phase === "idle" ? (
                <span className="text-muted-foreground">$ _</span>
              ) : (
                scenario.terminalOutput.slice(0, terminalIndex).map((line, i) => (
                  <motion.div
                    key={i}
                    initial={{ opacity: 0 }}
                    animate={{ opacity: 1 }}
                    transition={{ duration: 0.15 }}
                    className={`leading-relaxed ${
                      line.startsWith("$")
                        ? "text-foreground"
                        : line.includes("BLOCKED") || line.includes("DENIED")
                          ? "text-destructive"
                          : "text-muted-foreground"
                    }`}
                  >
                    {line}
                  </motion.div>
                ))
              )}
            </div>
          </div>
        </div>

        {/* Control Bar */}
        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-border px-4 py-3 sm:px-5">
          <p className="text-sm text-muted-foreground">
            {scenario.title} | {scenario.risk} |{" "}
            {scenario.outcome === "approved" ? "Will approve" : "Will deny"}
          </p>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={resetSimulation}
              className="flex min-h-11 items-center gap-2 rounded-md border border-border px-3 text-sm font-semibold text-foreground transition-colors hover:bg-muted sm:px-4"
            >
              <RotateCcw className="size-4" aria-hidden="true" />
              Reset
            </button>
            <button
              type="button"
              onClick={startSimulation}
              disabled={phase !== "idle"}
              className="flex min-h-11 items-center gap-2 rounded-md bg-primary px-3 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 disabled:cursor-not-allowed disabled:opacity-50 sm:px-4"
            >
              <Key className="size-4" aria-hidden="true" />
              Initiate Launch Sequence
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}

// =============================================================================
// RISK GAUGE - SVG arc gauge showing danger level
// =============================================================================
function RiskGauge({ percent, risk }: { percent: number; risk: RiskLevel }) {
  const strokeColor = RISK_CONFIG[risk].color;

  return (
    <div className="flex justify-center">
      <svg width="100" height="60" viewBox="0 0 100 60">
        {/* Background arc */}
        <path
          d="M 10 55 A 40 40 0 0 1 90 55"
          fill="none"
          stroke="var(--border)"
          strokeWidth="6"
          strokeLinecap="round"
        />
        {/* Filled arc */}
        <motion.path
          d="M 10 55 A 40 40 0 0 1 90 55"
          fill="none"
          stroke={strokeColor}
          strokeWidth="6"
          strokeLinecap="round"
          initial={{ pathLength: 0 }}
          animate={{ pathLength: percent / 100 }}
          transition={{ type: "spring", stiffness: 100, damping: 20, delay: 0.3 }}
        />
        {/* Percentage text */}
        <text
          x="50"
          y="50"
          textAnchor="middle"
          fill={strokeColor}
          fontSize="16"
          fontWeight="bold"
          className="font-mono"
        >
          {percent}%
        </text>
      </svg>
    </div>
  );
}

// =============================================================================
// KEY-TURN SVG - Animated dual-key launch sequence
// =============================================================================
function KeyTurnSVG({
  keyARotation,
  keyBRotation,
  phase,
  risk,
}: {
  keyARotation: number;
  keyBRotation: number;
  phase: ScenarioPhase;
  risk: RiskLevel;
}) {
  const activeColor = RISK_CONFIG[risk].color;
  const isActive = phase !== "idle";
  const bothTurned = keyARotation > 0 && keyBRotation > 0;

  return (
    <svg width="160" height="80" viewBox="0 0 160 80" className="max-sm:-mx-3">
      {/* Connection line */}
      <line
        x1="40"
        y1="40"
        x2="120"
        y2="40"
        stroke={bothTurned ? activeColor : "var(--border)"}
        strokeWidth="2"
        strokeDasharray="4 4"
      />

      {/* Key A */}
      <g>
        {/* Key slot */}
        <circle
          cx="40"
          cy="40"
          r="18"
          fill="none"
          stroke={keyARotation > 0 ? activeColor : "var(--border)"}
          strokeWidth="2"
        />
        {/* Key shape */}
        <motion.g
          animate={{ rotate: keyARotation }}
          transition={{ type: "spring", stiffness: 200, damping: 25 }}
          style={{ originX: 0.5, originY: 0.5 }}
        >
          <rect
            x="36"
            y="26"
            width="8"
            height="28"
            rx="2"
            fill={keyARotation > 0 ? activeColor : "var(--muted-foreground)"}
          />
          <circle
            cx="40"
            cy="30"
            r="4"
            fill="none"
            stroke={keyARotation > 0 ? activeColor : "var(--muted-foreground)"}
            strokeWidth="1.5"
          />
        </motion.g>
        {/* Label */}
        <text
          x="40"
          y="74"
          textAnchor="middle"
          fill="var(--muted-foreground)"
          fontSize="12"
          className="font-mono"
        >
          KEY A
        </text>
      </g>

      {/* Key B */}
      <g>
        <circle
          cx="120"
          cy="40"
          r="18"
          fill="none"
          stroke={keyBRotation > 0 ? activeColor : "var(--border)"}
          strokeWidth="2"
        />
        <motion.g
          animate={{ rotate: keyBRotation }}
          transition={{ type: "spring", stiffness: 200, damping: 25 }}
          style={{ originX: 0.5, originY: 0.5 }}
        >
          <rect
            x="116"
            y="26"
            width="8"
            height="28"
            rx="2"
            fill={keyBRotation > 0 ? activeColor : "var(--muted-foreground)"}
          />
          <circle
            cx="120"
            cy="30"
            r="4"
            fill="none"
            stroke={keyBRotation > 0 ? activeColor : "var(--muted-foreground)"}
            strokeWidth="1.5"
          />
        </motion.g>
        <text
          x="120"
          y="74"
          textAnchor="middle"
          fill="var(--muted-foreground)"
          fontSize="12"
          className="font-mono"
        >
          KEY B
        </text>
      </g>

      {/* Center status indicator */}
      <circle
        cx="80"
        cy="40"
        r="6"
        fill={bothTurned ? activeColor : isActive ? "var(--muted-foreground)" : "var(--border)"}
      />
    </svg>
  );
}

// =============================================================================
// AGENT CONSOLE - Shows agent's perspective
// =============================================================================
function AgentConsole({
  agentName,
  role,
  phase,
  command,
  reasoning,
  isActive,
}: {
  agentName: string;
  role: "INITIATOR" | "REVIEWER";
  phase: ScenarioPhase;
  command: string;
  reasoning: string;
  isActive: boolean;
}) {
  const isDenied = role === "REVIEWER" && (phase === "denied" || phase === "aborted");

  return (
    <div className="min-w-0 p-4 text-sm sm:px-5">
      <p className="mb-3 flex items-baseline justify-between gap-3 font-mono text-xs">
        <span
          className={cn("font-bold", isActive ? "text-foreground" : "text-muted-foreground")}
        >
          {agentName}
        </span>
        <span className="text-muted-foreground">{role}</span>
      </p>

      <AnimatePresence mode="wait">
        {!isActive ? (
          <motion.div
            key="waiting"
            initial={{ opacity: 0 }}
            animate={{ opacity: 1 }}
            exit={{ opacity: 0 }}
            className="text-muted-foreground"
          >
            {role === "INITIATOR" ? "Ready to initiate..." : "Awaiting review request..."}
          </motion.div>
        ) : (
          <motion.div
            key="active"
            initial={{ opacity: 0, y: 8 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, y: -8 }}
            transition={{ type: "spring", stiffness: 200, damping: 25 }}
            className="space-y-3"
          >
            {role === "INITIATOR" && (
              <div>
                <p className="text-muted-foreground">Command</p>
                <p className="mt-0.5 font-mono text-xs leading-relaxed text-foreground [overflow-wrap:anywhere]">
                  {command}
                </p>
              </div>
            )}
            <div>
              <p className={isDenied ? "text-destructive" : "text-muted-foreground"}>
                {role === "INITIATOR"
                  ? "Reasoning"
                  : isDenied
                    ? "Denial Reason"
                    : "Review Comment"}
              </p>
              <p className="mt-0.5 leading-relaxed text-foreground">{reasoning}</p>
            </div>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

// =============================================================================
// OUTCOME STRIP - The one line that says where the request stands now
// =============================================================================
function OutcomeStrip({ children }: { children: ReactNode }) {
  return (
    <motion.div
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={{ duration: 0.15 }}
      className="border-t border-border p-4 sm:px-5"
    >
      {children}
    </motion.div>
  );
}

function CountdownDisplay({ value, risk }: { value: number; risk: RiskLevel }) {
  return (
    <OutcomeStrip key="countdown">
      <p className="flex items-baseline gap-3 font-mono font-bold">
        <span className="text-sm text-foreground">Executing in</span>
        <span className={cn("text-3xl leading-none", RISK_CONFIG[risk].text)}>{value}</span>
      </p>
    </OutcomeStrip>
  );
}

function AbortDisplay({ reason }: { reason?: string }) {
  return (
    <OutcomeStrip key="abort">
      <p className="flex items-center gap-2 font-mono text-sm font-bold text-destructive">
        <XCircle className="size-4 shrink-0" aria-hidden="true" />
        LAUNCH ABORTED
      </p>
      {reason && <p className="mt-1 max-w-[65ch] text-sm text-foreground">{reason}</p>}
    </OutcomeStrip>
  );
}

function ExecutingDisplay({ active }: { active: boolean }) {
  return (
    <OutcomeStrip key="executing">
      <p className="flex items-center gap-2 font-mono text-sm font-bold text-foreground">
        <Loader2
          className={cn("size-4 shrink-0", active && "motion-safe:animate-spin")}
          aria-hidden="true"
        />
        Executing command...
      </p>
    </OutcomeStrip>
  );
}

function CompleteDisplay({ command }: { command: string }) {
  return (
    <OutcomeStrip key="complete">
      <p className="flex items-center gap-2 font-mono text-sm font-bold text-green">
        <CheckCircle2 className="size-4 shrink-0" aria-hidden="true" />
        Execution Complete
      </p>
      <p className="mt-1 font-mono text-xs text-muted-foreground [overflow-wrap:anywhere]">
        {command}
      </p>
    </OutcomeStrip>
  );
}

// =============================================================================
// STATUS ROW - Key-value display in launch status panel
// =============================================================================
function StatusRow({
  label,
  value,
  phase,
}: {
  label: string;
  value: string;
  phase: ScenarioPhase;
}) {
  const valueColor =
    value === "EXECUTED"
      ? "text-green"
      : value === "BLOCKED" || value === "DENIED"
        ? "text-destructive"
        : phase === "idle"
          ? "text-muted-foreground"
          : "text-foreground";

  return (
    <div className="flex items-baseline justify-between gap-3 text-xs">
      <span className="text-muted-foreground">{label}</span>
      <span className={cn("text-right font-mono font-bold", valueColor)}>{value}</span>
    </div>
  );
}

// =============================================================================
// PHASE LABEL HELPER
// =============================================================================
function getPhaseLabel(phase: ScenarioPhase): string {
  switch (phase) {
    case "idle":
      return "STANDBY";
    case "initiating":
      return "KEY A TURNED";
    case "reviewing":
      return "AWAITING KEY B";
    case "countdown":
      return "COUNTDOWN";
    case "executing":
      return "EXECUTING";
    case "complete":
      return "COMPLETE";
    case "denied":
      return "DENIED";
    case "aborted":
      return "ABORTED";
    default:
      return "UNKNOWN";
  }
}
