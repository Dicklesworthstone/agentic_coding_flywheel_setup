"use client";

import {
  ArrowRight,
  BookOpen,
  ExternalLink,
  FolderOpen,
  FolderPlus,
  GraduationCap,
  PartyPopper,
  RefreshCw,
  Sparkles,
  Terminal,
} from "lucide-react";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { AlertCard } from "@/components/alert-card";
import { CommandBuilderPanel } from "@/components/command-builder-panel";
import { CodeBlock, CommandCard } from "@/components/command-card";
import { Jargon } from "@/components/jargon";
import { PageLink as Link } from "@/components/page-link";
import {
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { trackConversion } from "@/lib/analytics";
import { manifestAgents } from "@/lib/generated/manifest-agents";
import {
  useCommandAcknowledgement,
  useInstallationHealth,
} from "@/lib/hooks/useInstallationHealth";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { vps } from "@/lib/page-terms/wizard";
import { agentic, git, lazygit, ntm, ripgrep, tmux } from "@/lib/page-terms/wizard-launch";
import { formatSshTarget } from "@/lib/sshCommands";
import { withCurrentSearch } from "@/lib/utils";
import {
  canAccessWizardStep,
  getCompletedSteps,
  getHighestContiguousCompletedStep,
  markStepComplete,
  setCompletedSteps,
} from "@/lib/wizardProgress";
import { TOTAL_STEPS } from "@/lib/wizardStepList";

// Written out, because lib/lessons would bring the text of every lesson with it.
// progressPersistence.test.ts checks it.
const TOTAL_LESSONS = 65;

// Confetti colors
const CONFETTI_COLORS = [
  "oklch(0.75 0.18 195)", // cyan
  "oklch(0.78 0.16 75)", // amber
  "oklch(0.7 0.2 330)", // magenta
  "oklch(0.72 0.19 145)", // green
];

interface ConfettiParticleData {
  id: number;
  delay: number;
  left: number;
  color: string;
  size: number;
  rotation: number;
  duration: number;
  isRound: boolean;
}

const CONFETTI_PARTICLES: ConfettiParticleData[] = Array.from({ length: 50 }, (_, i) => {
  const seed = i + 1;

  return {
    id: i,
    delay: (seed * 97) % 1000,
    left: (seed * 37) % 100,
    color: CONFETTI_COLORS[seed % CONFETTI_COLORS.length],
    size: 6 + ((seed * 13) % 7),
    rotation: (seed * 137) % 360,
    duration: 2500 + ((seed * 101) % 1500),
    isRound: seed % 3 === 0,
  };
});

// Confetti particle component - all random values passed as props for deterministic rendering
function ConfettiParticle({
  delay,
  left,
  color,
  size,
  rotation,
  duration,
  isRound,
}: Omit<ConfettiParticleData, "id">) {
  return (
    <div
      className="pointer-events-none fixed animate-confetti-fall"
      style={{
        left: `${left}%`,
        top: "-20px",
        animationDelay: `${delay}ms`,
        animationDuration: `${duration}ms`,
      }}
    >
      <div
        style={{
          width: size,
          height: size,
          backgroundColor: color,
          transform: `rotate(${rotation}deg)`,
          borderRadius: isRound ? "50%" : "2px",
        }}
      />
    </div>
  );
}

// The full beginner guide contains commands and inline examples for this toolset.
const FULL_TUTORIAL_MODULES = [
  "base.system",
  "users.ubuntu",
  "base.filesystem",
  "acfs.doctor",
  "acfs.onboard",
  "agents.claude",
  "agents.codex",
  "agents.antigravity",
  "stack.ntm",
  "cli.modern",
  "shell.zsh",
  "shell.login",
  "shell.omz",
  "tools.lazygit",
  "tools.zoxide",
  "lang.bun",
  "lang.uv",
  "lang.rust",
  "lang.go",
] as const;

const STARTER_TOOLCHAINS = [
  { moduleId: "lang.bun", label: "TypeScript with Bun" },
  { moduleId: "lang.rust", label: "Rust with Cargo" },
  { moduleId: "lang.go", label: "Go with the Go toolchain" },
] as const;

function FirstProjectGuidance({ moduleIds }: { moduleIds: readonly string[] }) {
  const selected = new Set(moduleIds);
  // acfs.doctor supplies the public acfs CLI. A later command-builder draft
  // must not change which tools this acknowledged installation can use.
  if (!selected.has("acfs.doctor")) return null;
  const agents = manifestAgents.filter((agent) => selected.has(agent.moduleId));

  return (
    <Card
      className="space-y-6 border-primary/30 bg-primary/5 p-6"
      role="region"
      aria-labelledby="first-project-heading"
      data-testid="first-project-guidance"
    >
      <div className="space-y-3">
        <div className="flex items-center gap-2">
          <FolderPlus className="h-5 w-5 text-primary" />
          <h2 id="first-project-heading" className="text-xl font-semibold">
            Create your first working project
          </h2>
        </div>
        <p className="text-muted-foreground">
          Create a starter with a local Git repository, three tests, project instructions,
          and a first task for your coding agent.
        </p>
      </div>

      <div className="space-y-3">
        <h3 className="font-medium">1. Open the guide in your VPS terminal</h3>
        <CommandCard
          command="acfs newproj --guided"
          description="Answer the questions interactively, then review the plan"
          runLocation="vps"
        />
        <p className="text-sm text-muted-foreground">
          The guide requires Python 3 and Git. Choose a new project name inside an existing
          parent directory; the project directory itself must be absent or empty.
          Run <code>acfs newproj --help</code> on your VPS to see which starter languages
          your installed version supports.
        </p>
        <div className="space-y-1 text-sm text-muted-foreground">
          <p>Your install plan includes the tools to check these starters.</p>
          <ul aria-label="Starter toolchains in your install plan" className="list-disc pl-5">
            <li>Python with the Python 3 standard library</li>
            {STARTER_TOOLCHAINS.filter((tool) => selected.has(tool.moduleId)).map((tool) => (
              <li key={tool.moduleId}>{tool.label}</li>
            ))}
          </ul>
          <p>You can also choose a language whose toolchain you installed separately.</p>
        </div>
      </div>

      <div className="space-y-3">
        <h3 className="font-medium">2. Review, then choose whether to create</h3>
        <p className="text-sm text-muted-foreground">
          Answering the questions creates nothing. At the review prompt, <code>details</code>{" "}
          shows the complete plan, <code>save</code> keeps only a private plan, and{" "}
          <code>create</code> applies it. Press Enter or choose <code>cancel</code> at this
          prompt to leave without creating files.
        </p>
        <p className="text-sm text-muted-foreground">
          GitHub publication defaults to <code>none</code> for a local project. Choosing{" "}
          <code>private</code> or <code>public</code> creates a new GitHub repository and
          pushes the reviewed initial commit using your authenticated GitHub CLI.
          Beads and an existing Agent Mail service are separate optional choices.
        </p>
        <p className="text-sm text-muted-foreground">
          If creation stops partway through, keep the saved plan and project. Follow the
          recovery command printed by the guide to resume after fixing the reported problem.
        </p>
      </div>

      <div className="space-y-3">
        <h3 className="font-medium">3. Check the starter and read your first task</h3>
        <p className="text-sm text-muted-foreground">
          After creation succeeds, run the exact <code>cd</code> command printed for your
          chosen destination. Then run these commands from that project directory.
          Creating the starter does not run its tests.
        </p>
        <CommandCard
          command="sh scripts/check.sh"
          description="Run the starter tests from your new project"
          runLocation="vps"
        />
        <CommandCard
          command="cat FIRST_AGENT_PROMPT.md"
          description="Read the first task before giving it to an agent"
          runLocation="vps"
        />
      </div>

      {agents.length > 0 ? (
        <div className="space-y-3">
          <h3 className="font-medium">4. Start one of your selected coding agents</h3>
          <p className="text-sm text-muted-foreground">
            Launch the agent you want to use from the same project directory, sign in if
            prompted, and paste the task from <code>FIRST_AGENT_PROMPT.md</code>.
          </p>
          {agents.map((agent) => (
            <CommandCard
              key={agent.moduleId}
              command={agent.cli}
              description={agent.displayName}
              runLocation="vps"
            />
          ))}
        </div>
      ) : (
        <p className="text-sm text-muted-foreground">
          No coding agent was included in this setup. You can still create the starter and
          run its tests from your terminal.
        </p>
      )}
      <Button asChild className="w-full sm:w-auto">
        <Link href="/learn/project-bootstrap">
          Open the project walkthrough
          <ArrowRight className="ml-2 h-4 w-4" />
        </Link>
      </Button>
      <Link
        href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/blob/main/docs/operations/guided-first-project.md"
        target="_blank"
        rel="noopener noreferrer"
        className="inline-flex min-h-11 items-center gap-2 text-sm text-primary underline"
      >
        Full project guide and recovery instructions
        <ExternalLink className="h-4 w-4" />
      </Link>
    </Card>
  );
}

function SelectedStackGuidance({
  moduleIds,
  userTarget,
}: {
  moduleIds: readonly string[];
  userTarget: string;
}) {
  const selected = new Set(moduleIds);
  const agents = manifestAgents.filter((agent) => selected.has(agent.moduleId));
  const cloudTools = [
    { moduleId: "cloud.wrangler", name: "Cloudflare Wrangler", command: "wrangler --help" },
    { moduleId: "cloud.supabase", name: "Supabase", command: "supabase --help" },
    { moduleId: "cloud.vercel", name: "Vercel", command: "vercel --help" },
  ].filter((tool) => selected.has(tool.moduleId));

  return (
    <div className="space-y-8">
      <div className="space-y-3">
        <h1 className="text-3xl font-bold tracking-tight">Continue with your selected setup</h1>
        <p className="text-muted-foreground">
          Use the commands below for the tools you selected during installation. You can return to
          the Learning Hub whenever you need a tutorial.
        </p>
      </div>
      <CommandBuilderPanel />
      <Card className="space-y-4 p-6">
        <h2 className="text-xl font-semibold">Reconnect to your VPS</h2>
        <CommandCard
          command={`ssh -i ~/.ssh/acfs_ed25519 ${userTarget}`}
          windowsCommand={`ssh -i $HOME\\.ssh\\acfs_ed25519 ${userTarget}`}
          description="Connect from your laptop"
          runLocation="local"
        />
        {selected.has("acfs.doctor") && (
          <CommandCard
            command="acfs doctor"
            description="Review installation health"
            runLocation="vps"
          />
        )}
      </Card>
      <FirstProjectGuidance moduleIds={moduleIds} />
      {!selected.has("acfs.doctor") && agents.length > 0 && (
        <Card className="space-y-4 p-6">
          <h2 className="text-xl font-semibold">Open a coding agent</h2>
          <p className="text-muted-foreground">
            Open the agent you plan to use from your project directory and complete its sign-in
            prompts if needed.
          </p>
          {agents.map((agent) => (
            <CommandCard
              key={agent.moduleId}
              command={agent.cli}
              description={agent.displayName}
              runLocation="vps"
            />
          ))}
        </Card>
      )}
      {selected.has("stack.ntm") && (
        <Card className="space-y-4 p-6">
          <h2 className="text-xl font-semibold">Keep a session running</h2>
          <CommandCard command="ntm list" description="See existing sessions" runLocation="vps" />
          <CommandCard
            command="ntm create myproject --panes=1"
            description="Create a project session (reattaches if it already exists)"
            runLocation="vps"
          />
          <CommandCard
            command="ntm attach myproject"
            description="Return to that session"
            runLocation="vps"
          />
        </Card>
      )}
      {cloudTools.length > 0 && (
        <Card className="space-y-4 p-6">
          <h2 className="text-xl font-semibold">Use your cloud tools</h2>
          {cloudTools.map((tool) => (
            <CommandCard
              key={tool.moduleId}
              command={tool.command}
              description={tool.name}
              runLocation="vps"
            />
          ))}
        </Card>
      )}
      <Card className="space-y-4 p-6">
        <h2 className="text-xl font-semibold">Continue learning</h2>
        <Button asChild>
          <Link href="/learn" onClick={() => trackConversion("learning_hub_started")}>
            <BookOpen className="mr-2 h-4 w-4" />
            Open Learning Hub
          </Link>
        </Button>
        {selected.has("acfs.onboard") && (
          <CommandCard
            command="onboard"
            description="Open the terminal tutorial"
            runLocation="vps"
          />
        )}
      </Card>
    </div>
  );
}

export default function LaunchOnboardingStep() {
  const router = useRouter();
  const [unlocked, setUnlocked] = useState<{
    key: string;
    host: string;
    username: string;
    moduleIds: string[];
  } | null>(null);

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "launch_onboarding",
    stepNumber: 13,
    stepTitle: "Launch Onboarding",
  });

  // Re-derive the exact doctor context after the previous page unmounts.
  // Shared forward-navigation validators intentionally require a rendered
  // control, so calling validateStep(12) here would cause a redirect loop.
  const {
    ready: settingsReady,
    loading,
    vpsIP,
    sshUsername,
    doctorConfirmed,
    completionKey,
    selectedPlan,
  } = useInstallationHealth();
  const ready = settingsReady && !loading;
  // Entry needs the exact verified checkpoint. After that, the Command Builder
  // below may change mode/user/ref/profile (and so the live checkpoint) without
  // un-verifying the machine this visit unlocked; a changed host or a revoked
  // acknowledgement still re-gates.
  const { acknowledged: unlockedAcknowledged, status: unlockedStatus } =
    useCommandAcknowledgement(unlocked?.key ?? null);
  const retained =
    settingsReady &&
    unlocked !== null &&
    unlocked.host === vpsIP &&
    unlockedStatus === "success" &&
    unlockedAcknowledged;
  const displayIP = vpsIP && vpsIP.trim() ? vpsIP : "YOUR_VPS_IP";
  const effectiveUsername = (unlocked?.username ?? sshUsername).trim() || "ubuntu";
  const userTarget = formatSshTarget(effectiveUsername, displayIP);
  const homeDir = effectiveUsername === "root" ? "/root" : `/home/${effectiveUsername}`;
  const sshConfigSnippet = `Host myserver\n    HostName ${displayIP}\n    User ${effectiveUsername}\n    IdentityFile ~/.ssh/acfs_ed25519`;

  // Only persist full completion when the user actually reached the final step
  // through the normal flow. A direct visit/bookmark should not unlock the wizard.
  useEffect(() => {
    if (!ready || retained) return;

    const completedSteps = getCompletedSteps();
    const highestCompleted = getHighestContiguousCompletedStep(completedSteps);
    const canAccess =
      canAccessWizardStep(completedSteps, 13) && highestCompleted >= 12 && doctorConfirmed;

    if (!canAccess || completionKey === null || !vpsIP || !selectedPlan?.ok) {
      router.replace(withCurrentSearch("/wizard/status-check"));
      return;
    }

    markComplete({ wizard_completed: true });
    markStepComplete(13);
    const allSteps = Array.from({ length: TOTAL_STEPS }, (_, i) => i + 1);
    setCompletedSteps(allSteps);
    // Use setTimeout to avoid the ESLint set-state-in-effect rule, since
    // this unlock is logically part of the navigation guard check above.
    const timer = setTimeout(
      () => setUnlocked({
        key: completionKey,
        host: vpsIP,
        username: sshUsername,
        moduleIds: selectedPlan.included.map((entry) => entry.id),
      }),
      0,
    );
    return () => clearTimeout(timer);
  }, [markComplete, ready, retained, router, doctorConfirmed, completionKey, vpsIP, sshUsername, selectedPlan]);

  if (!retained || unlocked === null) {
    return (
      <div className="flex items-center justify-center py-12">
        <RefreshCw className="h-8 w-8 animate-spin text-muted-foreground" />
      </div>
    );
  }

  if (!FULL_TUTORIAL_MODULES.every((id) => unlocked.moduleIds.includes(id))) {
    return <SelectedStackGuidance moduleIds={unlocked.moduleIds} userTarget={userTarget} />;
  }

  return (
    <div className="space-y-8">
      {/* Confetti */}
      <div className="pointer-events-none fixed inset-0 z-50 overflow-hidden" aria-hidden="true">
        {CONFETTI_PARTICLES.map((p) => (
          <ConfettiParticle
            key={p.id}
            delay={p.delay}
            left={p.left}
            color={p.color}
            size={p.size}
            rotation={p.rotation}
            duration={p.duration}
            isRound={p.isRound}
          />
        ))}
      </div>

      {/* Celebration header */}
      <div className="space-y-4 text-center">
        <div className="flex justify-center">
          <div className="relative rounded-full bg-green/20 p-4 shadow-lg shadow-green/30">
            <PartyPopper className="h-12 w-12 text-green" />
            <Sparkles className="absolute -right-1 -top-1 h-6 w-6 text-amber animate-pulse" />
          </div>
        </div>
        <h1 className="bg-gradient-to-r from-green via-primary to-magenta bg-clip-text text-3xl font-bold tracking-tight text-transparent">
          Congratulations! You&apos;re all set up!
        </h1>
        <p className="text-lg text-muted-foreground">
          Your <Jargon term={vps}>VPS</Jargon> is now a powerful coding environment ready for{" "}
          <Jargon term={agentic}>AI-assisted</Jargon> development.
        </p>
      </div>

      {/* Powerlevel10k Configuration Warning */}
      <AlertCard variant="warning" title="First login: You may see a configuration wizard">
        <div className="space-y-2 text-sm">
          <p>
            When you first connect to your VPS after installation, you might see the{" "}
            <strong className="text-foreground">Powerlevel10k configuration wizard</strong> — a
            colorful terminal setup screen.
          </p>
          <p className="text-muted-foreground">
            <strong className="text-foreground">Don&apos;t worry, this is optional!</strong> You can
            press <kbd className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">q</kbd> to skip
            it, or follow the prompts to customize your terminal appearance. ACFS already configured
            sensible defaults, so skipping is perfectly fine.
          </p>
        </div>
      </AlertCard>

      {/* Personalized command quick-reference */}
      <CommandBuilderPanel />

      {/* Important: Authenticate the AI tools you plan to use */}
      <Card className="border-amber/30 bg-amber/8 p-6">
        <div className="space-y-4">
          <div className="flex items-center gap-3">
            <Sparkles className="h-6 w-6 text-amber" />
            <h2 className="text-xl font-semibold">
              First: Authenticate the AI tools you plan to use
            </h2>
          </div>
          <p className="text-muted-foreground">
            <strong className="text-foreground">
              Start with Claude Code so you can begin coding immediately.
            </strong>{" "}
            Codex and Antigravity can wait until you actually plan to use those accounts.
          </p>
          <div className="space-y-3">
            <div className="flex gap-3">
              <div className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-amber text-background font-bold text-sm">
                1
              </div>
              <div className="space-y-3">
                <p className="font-medium">Claude Code</p>
                <CommandCard
                  command="claude auth login"
                  description="Prints a sign-in URL: open it on your laptop, then paste the code back here."
                  runLocation="vps"
                />
                {/* Detailed OAuth flow explanation */}
                <div className="rounded-lg border border-amber/30 bg-amber/5 p-3 text-sm space-y-2">
                  <p className="font-medium text-amber">How the authentication works:</p>
                  <ol className="list-decimal list-inside space-y-1 text-muted-foreground">
                    <li>
                      The terminal shows a URL like{" "}
                      <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">
                        https://claude.ai/oauth/...
                      </code>
                    </li>
                    <li>
                      <strong className="text-foreground">Copy that URL</strong> and paste it into
                      your web browser (on your laptop)
                    </li>
                    <li>Log in to Claude in your browser</li>
                    <li>
                      The browser shows a <strong className="text-foreground">code</strong> (like
                      &quot;ABCD-1234&quot;)
                    </li>
                    <li>
                      <strong className="text-foreground">Copy that code</strong> and paste it back
                      into your <strong className="text-foreground">terminal window</strong> (the
                      same one running Claude)
                    </li>
                  </ol>
                  <p className="text-xs text-muted-foreground mt-2">
                    When your browser says &quot;Paste this into Claude Code&quot; — that means
                    paste the code into the terminal window where you typed{" "}
                    <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">
                      claude auth login
                    </code>
                    .
                  </p>
                </div>
              </div>
            </div>
            <div className="flex gap-3">
              <div className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-amber text-background font-bold text-sm">
                2
              </div>
              <div>
                <p className="font-medium">Codex CLI (if using OpenAI)</p>
                <CommandCard
                  command="codex login --device-auth"
                  description="Recommended on a VPS. It uses device auth instead of the localhost callback flow."
                  runLocation="vps"
                />
              </div>
            </div>
            <div className="flex gap-3">
              <div className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-amber text-background font-bold text-sm">
                3
              </div>
              <div>
                <p className="font-medium">Antigravity CLI (optional)</p>
                <CommandCard
                  command="agy"
                  description="Run agy once and follow the prompts to sign in with your Google account. The model is pinned to Gemini 4 Neon (XHigh)."
                  runLocation="vps"
                />
              </div>
            </div>
          </div>
          <GuideTip>
            After authenticating, you can use the shortcuts (vibe mode):{" "}
            <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">cc</code> (Claude),{" "}
            <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">cod</code> (Codex),{" "}
            <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">agy</code>{" "}
            (Antigravity).
          </GuideTip>
        </div>
      </Card>

      <FirstProjectGuidance moduleIds={unlocked.moduleIds} />

      {/* Learning Hub CTA - Primary */}
      <Card className="border-primary/20 bg-primary/5 p-6">
        <div className="space-y-4">
          <div className="flex items-center gap-3">
            <GraduationCap className="h-6 w-6 text-primary" />
            <h2 className="text-xl font-semibold">Continue Your Learning Journey</h2>
          </div>
          <p className="text-muted-foreground">
            Master your new environment with {TOTAL_LESSONS} guided lessons covering Linux basics,
            tmux sessions, AI agents, and advanced workflows.
          </p>
          {/* A real <button> that navigates (like every wizard CTA) rather than a
              <button> nested inside an <a>, which is invalid HTML and two tab stops. */}
          <Button
            size="lg"
            className="w-full sm:w-auto"
            onClick={() => {
              trackConversion("learning_hub_started");
              // Leaving the wizard is a page load anyway (analytics-provider.tsx),
              // and the router would first fetch and render /learn here.
              // eslint-disable-next-line @next/next/no-location-assign-relative-destination
              window.location.assign("/learn");
            }}
          >
            <BookOpen className="mr-2 h-4 w-4" />
            Start Learning Hub
          </Button>
          <div className="flex items-center gap-2 pt-2 text-sm text-muted-foreground">
            <Terminal className="h-4 w-4" />
            <span>
              Prefer the terminal? Run{" "}
              <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">onboard</code> for
              the CLI version.
            </span>
          </div>
        </div>
      </Card>

      {/* Your Daily Workflow - Key pattern for ongoing use */}
      <Card className="border-amber/30 bg-amber/5 p-6">
        <div className="space-y-4">
          <div className="flex items-center gap-2">
            <RefreshCw className="h-5 w-5 text-amber" />
            <h2 className="text-xl font-semibold">Your Daily Workflow</h2>
          </div>
          <p className="text-muted-foreground">
            Here&apos;s what working with your VPS looks like day-to-day:
          </p>
        </div>

        <div className="mt-6 space-y-6">
          <div className="flex gap-4">
            <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-amber text-background font-bold">
              1
            </div>
            <div className="space-y-2">
              <h3 className="font-medium">Connect to your VPS</h3>
              <CommandCard
                command={`ssh -i ~/.ssh/acfs_ed25519 ${userTarget}`}
                windowsCommand={`ssh -i $HOME\\.ssh\\acfs_ed25519 ${userTarget}`}
                runLocation="local"
              />
              <p className="text-sm text-muted-foreground">Open your terminal and SSH in.</p>
            </div>
          </div>

          <div className="flex gap-4">
            <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-amber text-background font-bold">
              2
            </div>
            <div className="space-y-2">
              <h3 className="font-medium">Resume or create a session</h3>
              <div className="space-y-2">
                <CommandCard
                  command="ntm list"
                  description="See existing sessions"
                  runLocation="vps"
                />
              </div>
              <div className="flex flex-col gap-2 sm:flex-row sm:gap-4">
                <div className="flex-1">
                  <CommandCard
                    command="ntm attach myproject"
                    description="Resume a session"
                    runLocation="vps"
                  />
                </div>
                <div className="flex-1">
                  <CommandCard
                    command="ntm create myproject --panes=1"
                    description="Or create new"
                    runLocation="vps"
                  />
                </div>
              </div>
            </div>
          </div>

          <div className="flex gap-4">
            <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-amber text-background font-bold">
              3
            </div>
            <div className="space-y-2">
              <h3 className="font-medium">Start coding with AI</h3>
              <CommandCard command="cc" description="Launch Claude Code" runLocation="vps" />
            </div>
          </div>

          <div className="flex gap-4">
            <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-amber text-background font-bold">
              4
            </div>
            <div className="space-y-2">
              <h3 className="font-medium">When you&apos;re done for the day</h3>
              <div className="flex flex-col gap-3 sm:flex-row sm:gap-4">
                <div className="flex-1 rounded-lg border border-border/50 bg-card/50 p-3">
                  <p className="text-sm text-muted-foreground mb-2">Detach from session:</p>
                  <div className="flex items-center gap-1.5">
                    <kbd className="rounded bg-muted px-2 py-1 font-mono text-sm">Ctrl</kbd>
                    <span className="text-muted-foreground">+</span>
                    <kbd className="rounded bg-muted px-2 py-1 font-mono text-sm">A</kbd>
                    <span className="text-muted-foreground mx-1">then</span>
                    <kbd className="rounded bg-muted px-2 py-1 font-mono text-sm">D</kbd>
                  </div>
                </div>
                <div className="flex-1">
                  <CommandCard command="exit" description="Disconnect from VPS" runLocation="vps" />
                </div>
              </div>
              <p className="text-sm text-muted-foreground">
                Your session keeps running! Come back tomorrow and everything is exactly where you
                left it.
              </p>
            </div>
          </div>
        </div>

        <div className="mt-6 rounded-lg border border-amber/30 bg-amber/10 p-4 text-center">
          <p className="text-sm font-medium">
            💡 <strong>Remember:</strong> Connect → Session → Code → Detach
          </p>
        </div>
      </Card>

      {/* Finding Your Way Around - Filesystem orientation */}
      <Card className="border-magenta/30 bg-magenta/5 p-6">
        <div className="flex items-center gap-2 mb-4">
          <FolderOpen className="h-5 w-5 text-magenta" />
          <h2 className="text-xl font-semibold">Finding Your Way Around</h2>
        </div>

        <div className="space-y-4">
          <div className="space-y-2">
            <p className="font-medium">Your home folder</p>
            <p className="text-sm text-muted-foreground">
              Everything you create lives in{" "}
              <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">{homeDir}</code>{" "}
              (or just <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">~</code>).
            </p>
            <CommandCard command="cd ~" description="Go to your home folder" runLocation="vps" />
          </div>

          <div className="space-y-2">
            <p className="font-medium">See what&apos;s here</p>
            <CommandCard command="lsd" description="List files (with icons!)" runLocation="vps" />
            <p className="text-sm text-muted-foreground">
              We installed{" "}
              <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">lsd</code> — a
              prettier version of{" "}
              <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">ls</code>.
            </p>
          </div>

          <div className="space-y-2">
            <p className="font-medium">Navigate into a folder</p>
            <div className="flex flex-col gap-2 sm:flex-row sm:gap-4">
              <div className="flex-1">
                <CommandCard
                  command="cd /data/projects"
                  description="Enter a folder"
                  runLocation="vps"
                />
              </div>
              <div className="flex-1">
                <CommandCard command="cd .." description="Go back up" runLocation="vps" />
              </div>
            </div>
          </div>

          <div className="space-y-2">
            <p className="font-medium">Find files fast</p>
            <div className="flex flex-col gap-2 sm:flex-row sm:gap-4">
              <div className="flex-1">
                <CommandCard
                  command='rg "search term"'
                  description="Search file contents"
                  runLocation="vps"
                />
              </div>
              <div className="flex-1">
                <CommandCard
                  command="fd filename"
                  description="Find files by name"
                  runLocation="vps"
                />
              </div>
            </div>
          </div>

          <GuideTip>
            Pro tip: Use <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">z</code>{" "}
            (zoxide) to jump to folders you&apos;ve visited before. Just type{" "}
            <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">z proj</code> to jump
            to your projects folder!
          </GuideTip>
        </div>
      </Card>

      {/* Getting Back In */}
      <Card className="border-primary/30 bg-primary/5 p-6">
        <div className="flex items-center gap-3 mb-4">
          <Terminal className="h-6 w-6 text-primary" />
          <h2 className="text-xl font-semibold">Getting Back In</h2>
        </div>

        <p className="text-muted-foreground mb-4">
          Closed your terminal? Here&apos;s how to reconnect:
        </p>

        <div className="space-y-4">
          <div>
            <h3 className="font-medium">1. Open your terminal app</h3>
            <p className="text-sm text-muted-foreground">Ghostty, WezTerm, or Windows Terminal</p>
          </div>

          <div>
            <h3 className="font-medium">2. Connect to your VPS</h3>
            <CommandCard
              command={`ssh -i ~/.ssh/acfs_ed25519 ${userTarget}`}
              windowsCommand={`ssh -i $HOME\\.ssh\\acfs_ed25519 ${userTarget}`}
              runLocation="local"
            />
          </div>

          <div className="space-y-2">
            <h3 className="font-medium">3. Resume your session (if using NTM)</h3>
            <CommandCard command="ntm list" description="See your sessions" runLocation="vps" />
            <CommandCard
              command="ntm attach myproject"
              description="Resume a session"
              runLocation="vps"
            />
            <p className="text-sm text-muted-foreground mt-2">
              This brings back exactly where you left off — including any running Claude sessions!
            </p>
          </div>
        </div>

        {/* SSH Config tip */}
        <details className="mt-6 group">
          <summary className="cursor-pointer font-medium text-primary hover:text-primary/80 transition-colors rounded focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring">
            💡 Pro tip: Set up SSH config for easier access
          </summary>
          <div className="mt-4 space-y-4 pl-6 border-l-2 border-primary/30">
            <p className="text-sm text-muted-foreground">
              Add this to your local{" "}
              <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">
                ~/.ssh/config
              </code>{" "}
              file:
            </p>
            <CodeBlock code={sshConfigSnippet} language="ssh-config" />
            <p className="text-sm text-muted-foreground">
              Then just type:{" "}
              <code className="rounded bg-muted px-2 py-1 font-mono text-xs">ssh myserver</code>
            </p>
          </div>
        </details>

        {/* Windows Terminal tip */}
        <div className="mt-6 rounded-lg border border-primary/30 bg-primary/10 p-4">
          <Link
            href={withCurrentSearch("/wizard/windows-terminal-setup?from=launch-onboarding")}
            className="flex items-start gap-3"
          >
            <Terminal className="mt-0.5 h-5 w-5 text-primary" />
            <div>
              <p className="font-medium text-foreground">
                Windows User? Set up one-click VPS access
              </p>
              <p className="text-sm text-muted-foreground">
                Create a Windows Terminal profile to connect to your VPS with a single click →
              </p>
            </div>
          </Link>
        </div>
      </Card>

      {/* What you can do now */}
      <div className="space-y-4">
        <h2 className="text-xl font-semibold">What you can do now</h2>
        <div className="grid gap-4 sm:grid-cols-2">
          <Card className="p-4">
            <h3 className="mb-2 font-medium">Start Claude Code</h3>
            <p className="mb-3 text-sm text-muted-foreground">Launch your AI coding assistant</p>
            <code className="rounded bg-muted px-2 py-1 text-sm">cc</code>
          </Card>
          <Card className="p-4">
            <h3 className="mb-2 font-medium">
              Use <Jargon term={tmux}>tmux</Jargon> with <Jargon term={ntm}>ntm</Jargon>
            </h3>
            <p className="mb-3 text-sm text-muted-foreground">Manage terminal sessions</p>
            <code className="rounded bg-muted px-2 py-1 text-sm">ntm create myproject --panes=1</code>
          </Card>
          <Card className="p-4">
            <h3 className="mb-2 font-medium">
              Search with <Jargon term={ripgrep}>ripgrep</Jargon>
            </h3>
            <p className="mb-3 text-sm text-muted-foreground">Fast code search</p>
            <code className="rounded bg-muted px-2 py-1 text-sm">rg &quot;pattern&quot;</code>
          </Card>
          <Card className="p-4">
            <h3 className="mb-2 font-medium">
              <Jargon term={git}>Git</Jargon> with <Jargon term={lazygit}>lazygit</Jargon>
            </h3>
            <p className="mb-3 text-sm text-muted-foreground">Visual git interface</p>
            <code className="rounded bg-muted px-2 py-1 text-sm">lazygit</code>
          </Card>
        </div>
      </div>

      {/* Manual editing escape hatch */}
      <Card className="border-border/50 bg-card/50 p-4 backdrop-blur-sm">
        <details className="group">
          <summary className="cursor-pointer font-semibold text-foreground hover:text-primary transition-colors rounded focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring">
            How to edit files manually (when AI gets something wrong)
          </summary>
          <div className="mt-4 space-y-6 pl-4 border-l-2 border-primary/20">
            <div>
              <h3 className="font-medium">Quick edits with nano</h3>
              <p className="mt-2 text-sm text-muted-foreground">
                For simple fixes, nano is already installed on your VPS:
              </p>
              <CommandCard
                command="nano hello.py"
                description="Open a file in nano"
                runLocation="vps"
              />
              <p className="mt-3 text-sm text-muted-foreground">Nano shortcuts:</p>
              <ul className="mt-2 list-disc list-inside space-y-1 text-sm text-muted-foreground">
                <li>
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">Ctrl</kbd> +{" "}
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">O</kbd>, then{" "}
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">Enter</kbd> — Save
                </li>
                <li>
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">Ctrl</kbd> +{" "}
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">X</kbd> — Exit
                </li>
                <li>
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">Ctrl</kbd> +{" "}
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">W</kbd> — Search
                </li>
              </ul>
            </div>

            <div>
              <h3 className="font-medium">Full IDE with Cursor (recommended)</h3>
              <p className="mt-2 text-sm text-muted-foreground">
                Cursor is an AI-native code editor with great remote editing support (like VS Code
                Remote SSH).
              </p>
              <ol className="mt-2 list-decimal list-inside space-y-1 text-sm text-muted-foreground">
                <li>
                  Download Cursor from{" "}
                  <a
                    href="https://cursor.com"
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex min-h-6 items-center gap-1 font-medium text-primary hover:underline"
                  >
                    cursor.com
                    <ExternalLink className="h-3 w-3" />
                  </a>
                </li>
                <li>
                  Open the command palette:{" "}
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">Cmd</kbd>/
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">Ctrl</kbd> +{" "}
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">Shift</kbd> +{" "}
                  <kbd className="rounded bg-muted px-1 py-0.5 font-mono text-xs">P</kbd>
                </li>
                <li>
                  Search: <span className="font-mono">Remote-SSH: Connect to Host</span>
                </li>
                <li>
                  Connect to <span className="font-mono">{userTarget}</span> (it will use your SSH
                  key)
                </li>
              </ol>
              <GuideTip className="mt-4">
                Cursor is built on VS Code, so extensions work the same way — including Remote SSH.
                You get a full IDE experience (syntax highlighting, file explorer, extensions) while
                editing files directly on your VPS.
              </GuideTip>
            </div>
          </div>
        </details>
      </Card>

      {/* Resources */}
      <Card className="p-4">
        <div className="flex items-start gap-3">
          <BookOpen className="mt-0.5 h-5 w-5 text-muted-foreground" />
          <div>
            <h3 className="font-medium">Learn more</h3>
            <ul className="mt-2 space-y-1 text-sm">
              <li>
                <a
                  href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex min-h-6 items-center gap-1 text-primary hover:underline"
                >
                  Agent Flywheel GitHub Repository
                  <ExternalLink className="h-3 w-3" />
                </a>
              </li>
              <li>
                <a
                  href="https://docs.claude.com/en/docs/claude-code/overview"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex min-h-6 items-center gap-1 text-primary hover:underline"
                >
                  Claude Code Documentation
                  <ExternalLink className="h-3 w-3" />
                </a>
              </li>
            </ul>
          </div>
        </div>
      </Card>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-6">
          <GuideExplain term="What just happened?">
            You&apos;ve just finished setting up a professional-grade cloud development environment!
            Your VPS now has:
            <ul className="mt-3 space-y-2">
              <li>
                <strong>A powerful shell (zsh):</strong> A modern command-line interface with
                auto-suggestions and beautiful colors
              </li>
              <li>
                <strong>AI coding assistants:</strong> Claude Code, Codex, and Antigravity CLI are
                ready to help you write code
              </li>
              <li>
                <strong>Development tools:</strong> Fast search (ripgrep), git interface (lazygit),
                and more
              </li>
              <li>
                <strong>Programming languages:</strong> JavaScript/TypeScript (bun), Python (uv),
                Rust, and Go
              </li>
            </ul>
          </GuideExplain>

          <GuideExplain term="What is tmux and ntm?">
            <p>
              <strong>The problem:</strong> When you SSH into your VPS and then close your laptop or
              lose internet, your terminal session dies. Any running commands stop.
            </p>
            <p className="mt-3">
              <strong>The solution:</strong> <Jargon term={tmux}>tmux</Jargon> creates
              &quot;sessions&quot; that keep running on the VPS even when you disconnect. Your
              processes continue regardless of your connection state.
            </p>
            <p className="mt-3">
              <strong>NTM</strong> (Named Tmux Manager) makes tmux easier. Instead of cryptic
              commands, you get simple ones:
            </p>
            <ul className="mt-2 list-disc list-inside space-y-1 text-sm text-muted-foreground">
              <li>
                <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">
                  ntm create myproject --panes=1
                </code>{" "}
                — Start a new session (or reattach to it)
              </li>
              <li>
                <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">
                  ntm attach myproject
                </code>{" "}
                — Resume a session
              </li>
              <li>
                <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">ntm list</code> —
                See all your sessions
              </li>
            </ul>
            <p className="mt-3 text-sm">
              This is why you can start a Claude task, close your laptop, go to bed, and come back
              to find it completed. The session keeps running on the VPS.
            </p>
          </GuideExplain>

          <GuideSection title="Understanding the Tools">
            <div className="space-y-4">
              <div>
                <p className="font-medium text-foreground">cc (Claude Code)</p>
                <p className="text-sm text-muted-foreground">
                  This is your primary AI coding assistant. Type{" "}
                  <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">cc</code>{" "}
                  in any project folder and Claude will help you write, debug, and improve your
                  code. It can read your files, make changes, run tests, and more.
                </p>
              </div>
              <div>
                <p className="font-medium text-foreground">ntm (Named Tmux Manager)</p>
                <p className="text-sm text-muted-foreground">
                  This manages your terminal &quot;sessions&quot;. When you run{" "}
                  <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">
                    ntm create myproject --panes=1
                  </code>
                  , it creates a persistent workspace that stays running even if you disconnect.
                  Perfect for long-running tasks!
                </p>
              </div>
              <div>
                <p className="font-medium text-foreground">rg (ripgrep)</p>
                <p className="text-sm text-muted-foreground">
                  Ultra-fast code search. Type{" "}
                  <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">
                    rg &quot;searchterm&quot;
                  </code>{" "}
                  to find any text across all your files in milliseconds. Essential for navigating
                  large codebases.
                </p>
              </div>
              <div>
                <p className="font-medium text-foreground">lazygit</p>
                <p className="text-sm text-muted-foreground">
                  A visual interface for Git. Much easier than remembering git commands! Type{" "}
                  <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">lazygit</code>{" "}
                  in any git repository to stage, commit, push, and manage branches visually.
                </p>
              </div>
            </div>
          </GuideSection>

          <GuideSection title="Your First Steps">
            <div className="space-y-4">
              <GuideStep number={1} title="Run the onboarding tutorial">
                Type <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">onboard</code>{" "}
                and press Enter. This interactive tutorial teaches you the basics of your new
                environment.
              </GuideStep>

              <GuideStep number={2} title="Create your first project session">
                Type{" "}
                <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">
                  ntm create hello-world --panes=1
                </code>{" "}
                to create a dedicated workspace for a test project and open a session inside it
                (answer yes if it asks to create the folder).
              </GuideStep>

              <GuideStep number={3} title="Try Claude Code">
                In your project folder, type{" "}
                <code className="rounded bg-muted px-1 py-0.5 font-mono text-xs">cc</code>{" "}
                and ask it to &quot;create a simple hello world script in Python&quot;. Watch the
                magic happen!
              </GuideStep>
            </div>
          </GuideSection>

          <GuideTip>
            <strong>Bookmark this page!</strong> You can always come back here to review the basic
            commands. Once you&apos;re comfortable with these basics, continue to Part Two to learn
            the advanced multi-agent workflow that makes this setup truly powerful.
          </GuideTip>
        </div>
      </SimplerGuide>

      {/* Continue to Part Two */}
      <Card className="border-2 border-magenta/30 bg-gradient-to-r from-magenta/5 to-primary/5 p-6">
        <div className="space-y-4">
          <div className="flex items-center gap-3">
            <Sparkles className="h-6 w-6 text-magenta" />
            <h2 className="text-xl font-semibold">Ready for the Advanced Workflow?</h2>
          </div>
          <p className="text-muted-foreground">
            After completing the Learning Hub basics, dive into the powerful multi-agent workflow
            that lets you build production-ready software at incredible speed. You&apos;ll learn how
            to orchestrate multiple AI agents working in parallel, use the &quot;best of all
            worlds&quot; planning technique, and run agent swarms that build features while you
            sleep.
          </p>
          <div className="flex flex-col gap-3 sm:flex-row">
            <Button asChild variant="outline" size="lg" className="w-full sm:w-auto">
              <Link href="/learn" onClick={() => trackConversion("learning_hub_started")}>
                <BookOpen className="mr-2 h-4 w-4" />
                Start with Basics
              </Link>
            </Button>
            <Button asChild size="lg" className="w-full sm:w-auto">
              <Link href="/workflow">
                Skip to Advanced
                <ArrowRight className="ml-2 h-4 w-4" />
              </Link>
            </Button>
          </div>
        </div>
      </Card>

      {/* Final message */}
      <div className="rounded-lg border-2 border-dashed border-primary/30 p-6 text-center">
        <p className="text-lg font-medium">Happy coding!</p>
        <p className="mt-1 text-muted-foreground">Your agentic coding flywheel is ready to spin.</p>
      </div>
    </div>
  );
}
