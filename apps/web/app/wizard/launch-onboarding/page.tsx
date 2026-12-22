"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { DetailsSection } from "@/components/alert-card";
import { CommandBuilderPanel } from "@/components/command-builder-panel";
import { CodeBlock, CommandCard } from "@/components/command-card";
import { Jargon } from "@/components/jargon";
import {
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { trackConversion } from "@/lib/analytics";
import { formatSshTarget } from "@/lib/commandBuilder";
import { manifestAgents } from "@/lib/generated/manifest-agents";
import {
  useCommandAcknowledgement,
  useInstallationHealth,
} from "@/lib/hooks/useInstallationHealth";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { TOTAL_LESSONS } from "@/lib/lessons";
import { withCurrentSearch } from "@/lib/utils";
import {
  canAccessWizardStep,
  getCompletedSteps,
  getHighestContiguousCompletedStep,
  markStepComplete,
  setCompletedSteps,
  TOTAL_STEPS,
} from "@/lib/wizardSteps";

const CODE =
  "rounded bg-muted px-1.5 py-0.5 font-mono text-[length:max(0.875em,0.75rem)] text-foreground [overflow-wrap:anywhere]";
const LINK =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";
const SUBHEADING = "font-mono text-base font-bold tracking-tight text-foreground";
const LEAD = "mt-2 max-w-[62ch] text-muted-foreground";
const NOTE = "max-w-[68ch] text-sm leading-relaxed text-muted-foreground";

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

/** Short enough to type, so they read as a reference table, not as cards. */
const NAVIGATION_COMMANDS = [
  { command: "cd ~", does: "Go to your home folder" },
  { command: "lsd", does: "List the files here (a prettier version of ls)" },
  { command: "cd /data/projects", does: "Enter a folder, here the one for your projects" },
  { command: "cd ..", does: "Go back up one folder" },
  { command: 'rg "search term"', does: "Search inside every file (ripgrep)" },
  { command: "fd filename", does: "Find files by name" },
  { command: "z proj", does: "Jump to a folder you have visited before (zoxide)" },
  { command: "lazygit", does: "Open a visual interface for Git" },
] as const;

function FirstProjectGuidance({ moduleIds }: { moduleIds: readonly string[] }) {
  const selected = new Set(moduleIds);
  // acfs.doctor supplies the public acfs CLI. A later command-builder draft
  // must not change which tools this acknowledged installation can use.
  if (!selected.has("acfs.doctor")) return null;
  const agents = manifestAgents.filter((agent) => selected.has(agent.moduleId));

  return (
    <section
      className="space-y-8"
      role="region"
      aria-labelledby="first-project-heading"
      data-testid="first-project-guidance"
    >
      <div>
        <h2 id="first-project-heading" className={STEP_HEADING}>
          Create your first working project
        </h2>
        <p className={LEAD}>
          Create a starter with a local Git repository, three tests, project instructions, and a
          first task for your coding agent.
        </p>
      </div>

      <div className="space-y-3">
        <h3 className={SUBHEADING}>1. Open the guide in your VPS terminal</h3>
        <CommandCard
          command="acfs newproj --guided"
          description="Answer the questions, then review the plan"
          runLocation="vps"
        />
        <p className={NOTE}>
          The guide requires Python 3 and Git. Choose a new project name inside an existing parent
          directory; the project directory itself must be absent or empty. Run{" "}
          <code className={CODE}>acfs newproj --help</code> on your VPS to see which starter
          languages your installed version supports.
        </p>
        <div className={NOTE}>
          <p>Your install plan includes the tools to check these starters.</p>
          <ul
            aria-label="Starter toolchains in your install plan"
            className="my-1.5 list-disc space-y-0.5 pl-5"
          >
            <li>Python with the Python 3 standard library</li>
            {STARTER_TOOLCHAINS.filter((tool) => selected.has(tool.moduleId)).map((tool) => (
              <li key={tool.moduleId}>{tool.label}</li>
            ))}
          </ul>
          <p>You can also choose a language whose toolchain you installed separately.</p>
        </div>
      </div>

      <div className="space-y-3">
        <h3 className={SUBHEADING}>2. Review, then choose whether to create</h3>
        <p className={NOTE}>
          Answering the questions creates nothing. At the review prompt,{" "}
          <code className={CODE}>details</code> shows the complete plan,{" "}
          <code className={CODE}>save</code> keeps only a private plan, and{" "}
          <code className={CODE}>create</code> applies it. Press Enter or choose{" "}
          <code className={CODE}>cancel</code> at this prompt to leave without creating files.
        </p>
        <p className={NOTE}>
          GitHub publication defaults to <code className={CODE}>none</code> for a local project.
          Choosing <code className={CODE}>private</code> or <code className={CODE}>public</code>{" "}
          creates a new GitHub repository and pushes the reviewed initial commit using your
          authenticated GitHub CLI. Beads and an existing Agent Mail service are separate optional
          choices.
        </p>
        <p className={NOTE}>
          If creation stops partway through, keep the saved plan and project. Follow the recovery
          command printed by the guide to resume after fixing the reported problem.
        </p>
      </div>

      <div className="space-y-3">
        <h3 className={SUBHEADING}>3. Check the starter and read your first task</h3>
        <p className={NOTE}>
          After creation succeeds, run the exact <code className={CODE}>cd</code> command printed
          for your chosen destination. Then run these commands from that project directory. Creating
          the starter does not run its tests.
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
          <h3 className={SUBHEADING}>4. Start one of your selected coding agents</h3>
          <p className={NOTE}>
            Launch the agent you want to use from the same project directory, sign in if prompted,
            and paste the task from <code className={CODE}>FIRST_AGENT_PROMPT.md</code>.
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
        <p className={NOTE}>
          No coding agent was included in this setup. You can still create the starter and run its
          tests from your terminal.
        </p>
      )}

      <div className="flex flex-wrap items-center gap-x-6 gap-y-2">
        <Button asChild variant="outline" className="w-full sm:w-auto">
          <Link href="/learn/project-bootstrap">Open the project walkthrough</Link>
        </Button>
        <Link
          href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/blob/main/docs/operations/guided-first-project.md"
          target="_blank"
          rel="noopener noreferrer"
          className={`inline-flex min-h-11 items-center text-sm ${LINK}`}
        >
          Full project guide and recovery instructions
        </Link>
      </div>
    </section>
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
    <div className="space-y-12">
      <StepHeader
        step={13}
        lead="Use the commands below for the tools you selected during installation. You can return to the Learning Hub whenever you need a tutorial."
      >
        Continue with your selected setup
      </StepHeader>

      <section className="space-y-3">
        <h2 className={STEP_HEADING}>Reconnect to your VPS</h2>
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
      </section>

      <FirstProjectGuidance moduleIds={moduleIds} />

      {!selected.has("acfs.doctor") && agents.length > 0 && (
        <section className="space-y-3">
          <h2 className={STEP_HEADING}>Open a coding agent</h2>
          <p className="max-w-[62ch] text-muted-foreground">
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
        </section>
      )}

      {selected.has("stack.ntm") && (
        <section className="space-y-3">
          <h2 className={STEP_HEADING}>Keep a session running</h2>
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
        </section>
      )}

      {cloudTools.length > 0 && (
        <section className="space-y-3">
          <h2 className={STEP_HEADING}>Use your cloud tools</h2>
          {cloudTools.map((tool) => (
            <CommandCard
              key={tool.moduleId}
              command={tool.command}
              description={tool.name}
              runLocation="vps"
            />
          ))}
        </section>
      )}

      <section className="space-y-3">
        <h2 className={STEP_HEADING}>Continue learning</h2>
        {selected.has("acfs.onboard") && (
          <CommandCard
            command="onboard"
            description="Open the terminal tutorial"
            runLocation="vps"
          />
        )}
        <Button asChild size="lg" className="w-full sm:w-auto">
          <Link href="/learn" onClick={() => trackConversion("learning_hub_started")}>
            Open Learning Hub
          </Link>
        </Button>
      </section>

      <CommandBuilderPanel />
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
    return <StepLoading />;
  }

  if (!FULL_TUTORIAL_MODULES.every((id) => unlocked.moduleIds.includes(id))) {
    return <SelectedStackGuidance moduleIds={unlocked.moduleIds} userTarget={userTarget} />;
  }

  return (
    <div className="space-y-12">
      <StepHeader
        step={13}
        lead={
          <>
            Your <Jargon term="vps">VPS</Jargon> is now a coding environment ready for{" "}
            <Jargon term="agentic">AI-assisted</Jargon> development. Next, sign in to an AI tool and
            create your first project.
          </>
        }
      >
        You&apos;re all set up
      </StepHeader>

      {/* Authenticate the AI tools */}
      <section className="space-y-8">
        <div>
          <h2 className={STEP_HEADING}>Authenticate the AI tools you plan to use</h2>
          <p className={LEAD}>
            <strong className="font-semibold text-foreground">
              Start with Claude Code so you can begin coding immediately.
            </strong>{" "}
            Codex and Antigravity can wait until you actually plan to use those accounts. If you
            signed in on the previous step, skip ahead.
          </p>
        </div>

        <div>
          <h3 className={`mb-3 ${SUBHEADING}`}>1. Claude Code</h3>
          <CommandCard
            command="claude auth login"
            description="Prints a sign-in URL: open it on your laptop, then paste the code back here."
            runLocation="vps"
          />
          {/* Detailed OAuth flow explanation */}
          <DetailsSection summary="How the sign-in works, step by step" className="border-y-0">
            <div className={NOTE}>
              <ol className="list-decimal space-y-1.5 pl-5">
                <li>
                  The terminal shows a URL like{" "}
                  <code className={CODE}>https://claude.ai/oauth/...</code>
                </li>
                <li>
                  <strong className="text-foreground">Copy that URL</strong> and paste it into your
                  web browser (on your laptop)
                </li>
                <li>Log in to Claude in your browser</li>
                <li>
                  The browser shows a <strong className="text-foreground">code</strong> (like
                  &quot;ABCD-1234&quot;)
                </li>
                <li>
                  <strong className="text-foreground">Copy that code</strong> and paste it back into
                  your <strong className="text-foreground">terminal window</strong> (the same one
                  running Claude)
                </li>
              </ol>
              <p className="mt-3">
                When your browser says &quot;Paste this into Claude Code&quot;, it means the
                terminal window where you typed <code className={CODE}>claude auth login</code>.
              </p>
            </div>
          </DetailsSection>
        </div>

        <div>
          <h3 className={`mb-3 ${SUBHEADING}`}>2. Codex CLI (if using OpenAI)</h3>
          <CommandCard
            command="codex login --device-auth"
            description="Recommended on a VPS. It uses device auth instead of the localhost callback flow."
            runLocation="vps"
          />
        </div>

        <div>
          <h3 className={`mb-3 ${SUBHEADING}`}>3. Antigravity CLI (optional)</h3>
          <CommandCard
            command="agy"
            description="Run agy once and follow the prompts to sign in with your Google account. The model is pinned to Gemini 4 Neon (XHigh)."
            runLocation="vps"
          />
        </div>

        <p className={NOTE}>
          After authenticating, you can use the shortcuts (vibe mode):{" "}
          <code className={CODE}>cc</code> (Claude), <code className={CODE}>cod</code> (Codex),{" "}
          <code className={CODE}>agy</code> (Antigravity).
        </p>
      </section>

      <FirstProjectGuidance moduleIds={unlocked.moduleIds} />

      {/* Learning Hub: the one primary button on the page */}
      <section>
        <h2 className={STEP_HEADING}>Learn the environment</h2>
        <p className={LEAD}>
          {TOTAL_LESSONS} guided lessons cover Linux basics, tmux sessions, AI agents, and advanced
          workflows. Prefer the terminal? Run <code className={CODE}>onboard</code> on your VPS for
          the command-line version.
        </p>
        {/* A real <button> that navigates (like every wizard CTA) rather than a
            <button> nested inside an <a>, which is invalid HTML and two tab stops. */}
        <Button
          size="lg"
          className="mt-5 w-full sm:w-auto"
          disableMotion
          onClick={() => {
            trackConversion("learning_hub_started");
            router.push("/learn");
          }}
        >
          Start Learning Hub
        </Button>
        <p className={`mt-4 ${NOTE}`}>
          Comfortable with the basics already? The{" "}
          <Link href="/workflow" className={LINK}>
            multi-agent workflow
          </Link>{" "}
          covers the &quot;best of all worlds&quot; planning technique and running several agents in
          parallel.
        </p>
      </section>

      {/* Key pattern for ongoing use */}
      <section className="space-y-8">
        <div>
          <h2 className={STEP_HEADING}>Your Daily Workflow</h2>
          <p className={LEAD}>
            Connect, open a session, code, detach. This is also how you get back in after closing
            your terminal.
          </p>
        </div>

        <div className="space-y-3">
          <h3 className={SUBHEADING}>1. Connect to your VPS</h3>
          <CommandCard
            command={`ssh -i ~/.ssh/acfs_ed25519 ${userTarget}`}
            windowsCommand={`ssh -i $HOME\\.ssh\\acfs_ed25519 ${userTarget}`}
            description="Open your terminal app and SSH in"
            runLocation="local"
          />
          <div>
            <DetailsSection summary="Set up a shorter SSH command">
              <div className={`space-y-3 ${NOTE}`}>
                <p>
                  Add this to the <code className={CODE}>~/.ssh/config</code> file on your own
                  computer:
                </p>
                <CodeBlock code={sshConfigSnippet} language="ssh-config" />
                <p>
                  Then just type <code className={CODE}>ssh myserver</code>.
                </p>
              </div>
            </DetailsSection>
            <Link
              href={withCurrentSearch("/wizard/windows-terminal-setup?from=launch-onboarding")}
              className={`mt-2 inline-flex min-h-11 items-center text-sm ${LINK}`}
            >
              Windows user? Set up one-click VPS access
            </Link>
          </div>
        </div>

        <div className="space-y-3">
          <h3 className={SUBHEADING}>2. Resume or create a session</h3>
          <CommandCard command="ntm list" description="See existing sessions" runLocation="vps" />
          <CommandCard
            command="ntm attach myproject"
            description="Resume a session"
            runLocation="vps"
          />
          <CommandCard
            command="ntm create myproject --panes=1"
            description="Or create a new one"
            runLocation="vps"
          />
        </div>

        <div className="space-y-3">
          <h3 className={SUBHEADING}>3. Start coding with AI</h3>
          <CommandCard command="cc" description="Launch Claude Code" runLocation="vps" />
        </div>

        <div className="space-y-3">
          <h3 className={SUBHEADING}>4. When you&apos;re done for the day</h3>
          <p className="max-w-[62ch] text-muted-foreground">
            Press <kbd className={CODE}>Ctrl</kbd> + <kbd className={CODE}>A</kbd>, then{" "}
            <kbd className={CODE}>D</kbd> to detach. Your session keeps running, and tomorrow
            everything is where you left it, including any running Claude sessions.
          </p>
          <CommandCard command="exit" description="Disconnect from the VPS" runLocation="vps" />
        </div>
      </section>

      {/* Filesystem orientation */}
      <section>
        <h2 className={STEP_HEADING}>Finding Your Way Around</h2>
        <p className={LEAD}>
          Your home folder on the VPS is <code className={CODE}>{homeDir}</code>, or just{" "}
          <code className={CODE}>~</code>. A few commands get you around from there.
        </p>
        <dl className="mt-5 divide-y divide-border border-y border-border">
          {NAVIGATION_COMMANDS.map(({ command, does }) => (
            <div
              key={command}
              className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[12rem_minmax(0,1fr)] sm:items-baseline"
            >
              <dt className="font-mono text-[0.9375rem] text-foreground">{command}</dt>
              <dd className="text-sm text-muted-foreground">{does}</dd>
            </div>
          ))}
        </dl>
      </section>

      {/* Personalized command quick-reference */}
      <CommandBuilderPanel />

      <div>
        <DetailsSection summary="First login: you may see a configuration wizard">
          <div className={`space-y-3 ${NOTE}`}>
            <p>
              When you first connect to your VPS after installation, you might see the{" "}
              <strong className="text-foreground">Powerlevel10k configuration wizard</strong>, a
              colorful terminal setup screen.
            </p>
            <p>
              It is optional. Press <kbd className={CODE}>q</kbd> to skip it, or follow the prompts
              to customize how your terminal looks. ACFS already configured sensible defaults, so
              skipping is fine.
            </p>
          </div>
        </DetailsSection>

        {/* Manual editing escape hatch */}
        <DetailsSection summary="How to edit files manually (when AI gets something wrong)">
          <div className="space-y-8">
            <div className="space-y-3">
              <h3 className={SUBHEADING}>Quick edits with nano</h3>
              <p className={NOTE}>For simple fixes, nano is already installed on your VPS.</p>
              <CommandCard
                command="nano hello.py"
                description="Open a file in nano"
                runLocation="vps"
              />
              <ul className={`space-y-2 ${NOTE}`}>
                <li>
                  <kbd className={CODE}>Ctrl</kbd> + <kbd className={CODE}>O</kbd>, then{" "}
                  <kbd className={CODE}>Enter</kbd>: save
                </li>
                <li>
                  <kbd className={CODE}>Ctrl</kbd> + <kbd className={CODE}>X</kbd>: exit
                </li>
                <li>
                  <kbd className={CODE}>Ctrl</kbd> + <kbd className={CODE}>W</kbd>: search
                </li>
              </ul>
            </div>

            <div className="space-y-3">
              <h3 className={SUBHEADING}>A full editor with Cursor (recommended)</h3>
              <p className={NOTE}>
                Cursor is a code editor built around AI, with remote editing like VS Code Remote
                SSH. You edit files directly on your VPS, with syntax highlighting, a file explorer
                and VS Code extensions.
              </p>
              <ol className={`list-decimal space-y-2 pl-5 ${NOTE}`}>
                <li>
                  Download Cursor from{" "}
                  <a
                    href="https://cursor.com"
                    target="_blank"
                    rel="noopener noreferrer"
                    className={LINK}
                  >
                    cursor.com
                  </a>
                </li>
                <li>
                  Open the command palette: <kbd className={CODE}>Cmd</kbd> or{" "}
                  <kbd className={CODE}>Ctrl</kbd> + <kbd className={CODE}>Shift</kbd> +{" "}
                  <kbd className={CODE}>P</kbd>
                </li>
                <li>
                  Search for <span className="font-mono">Remote-SSH: Connect to Host</span>
                </li>
                <li>
                  Connect to{" "}
                  <span className="font-mono [overflow-wrap:anywhere]">{userTarget}</span> (it will
                  use your SSH key)
                </li>
              </ol>
            </div>
          </div>
        </DetailsSection>
      </div>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="What just happened?">
            <p>You&apos;ve finished setting up a cloud development environment. Your VPS now has:</p>
            <ul className="mt-3 space-y-2">
              <li>
                <strong>A better shell (zsh):</strong> a command line with auto-suggestions and
                colors
              </li>
              <li>
                <strong>AI coding assistants:</strong> Claude Code, Codex, and Antigravity CLI are
                ready to help you write code
              </li>
              <li>
                <strong>Development tools:</strong> fast search (ripgrep), a Git interface (
                <Jargon term="lazygit">lazygit</Jargon>), and more
              </li>
              <li>
                <strong>Programming languages:</strong> JavaScript/TypeScript (bun), Python (uv),
                Rust, and Go
              </li>
            </ul>
          </GuideExplain>

          <GuideExplain term="What are tmux and ntm?">
            <p>
              <strong>The problem:</strong> when you SSH into your VPS and then close your laptop or
              lose internet, your terminal session dies. Any running commands stop.
            </p>
            <p className="mt-3">
              <strong>The solution:</strong> <Jargon term="tmux">tmux</Jargon> creates
              &quot;sessions&quot; that keep running on the VPS even when you disconnect.
            </p>
            <p className="mt-3">
              <strong>NTM</strong> (Named Tmux Manager) makes tmux easier. Instead of cryptic
              commands, you get simple ones:
            </p>
            <ul className="mt-2 space-y-2">
              <li>
                <code className={CODE}>ntm create myproject --panes=1</code> starts a new session,
                or reattaches to it
              </li>
              <li>
                <code className={CODE}>ntm attach myproject</code> resumes a session
              </li>
              <li>
                <code className={CODE}>ntm list</code> shows all your sessions
              </li>
            </ul>
            <p className="mt-3">
              This is why you can start a Claude task, close your laptop, go to bed, and come back
              to find it completed.
            </p>
          </GuideExplain>

          <GuideSection title="The tools you will use most">
            <div className="space-y-4">
              <p>
                <strong>cc (Claude Code)</strong> is your main AI coding assistant. Type{" "}
                <code className={CODE}>cc</code> in any project folder and Claude will help you
                write, debug, and improve your code. It can read your files, make changes, and run
                tests.
              </p>
              <p>
                <strong>rg (ripgrep)</strong> searches code. Type{" "}
                <code className={CODE}>rg &quot;searchterm&quot;</code> to find any text across all
                your files.
              </p>
              <p>
                <strong>lazygit</strong> is a visual interface for Git. Type{" "}
                <code className={CODE}>lazygit</code> in any Git repository to stage, commit, push,
                and manage branches without remembering the commands.
              </p>
            </div>
          </GuideSection>

          <GuideSection title="Your first steps">
            <div className="space-y-5">
              <GuideStep number={1} title="Run the onboarding tutorial">
                Type <code className={CODE}>onboard</code> and press Enter. This interactive
                tutorial teaches you the basics of your new environment.
              </GuideStep>

              <GuideStep number={2} title="Create your first project session">
                Type <code className={CODE}>ntm create hello-world --panes=1</code> to create a
                workspace for a test project and open a session inside it (answer yes if it asks to
                create the folder).
              </GuideStep>

              <GuideStep number={3} title="Try Claude Code">
                In your project folder, type <code className={CODE}>cc</code> and ask it to
                &quot;create a simple hello world script in Python&quot;.
              </GuideStep>
            </div>
          </GuideSection>

          <GuideTip>
            <strong>Bookmark this page.</strong> You can come back here to review the basic commands
            at any time.
          </GuideTip>
        </div>
      </SimplerGuide>

      {/* Resources */}
      <p className="flex flex-wrap gap-x-8 text-sm">
        <a
          href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup"
          target="_blank"
          rel="noopener noreferrer"
          className={`inline-flex min-h-11 items-center ${LINK}`}
        >
          Agent Flywheel on GitHub
        </a>
        <a
          href="https://docs.claude.com/en/docs/claude-code/overview"
          target="_blank"
          rel="noopener noreferrer"
          className={`inline-flex min-h-11 items-center ${LINK}`}
        >
          Claude Code documentation
        </a>
      </p>
    </div>
  );
}
