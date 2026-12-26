"use client";

import { ArrowRight, ArrowUpRight, BookOpen, Check, RefreshCw } from "lucide-react";
import { useRouter } from "next/navigation";
import { type CSSProperties, type ReactNode, useEffect, useState } from "react";
import { DetailsSection } from "@/components/alert-card";
import { CommandBuilderPanel } from "@/components/command-builder-panel";
import { CommandCard } from "@/components/command-card";
import home from "@/components/home/home.module.css";
import { Spectrum } from "@/components/home/spectrum";
import { Jargon } from "@/components/jargon";
import { PageLink as Link } from "@/components/page-link";
import { GuideExplain, GuideSection, GuideStep, GuideTip, SimplerGuide } from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { CodeBlock } from "@/components/ui/code-block";
import styles from "@/components/wizard/wizard.module.css";
import { trackConversion } from "@/lib/analytics";
import { COMPLETE_GUIDE_MODELS } from "@/lib/complete-guide";
import { type ManifestAgent, manifestAgents } from "@/lib/generated/manifest-agents";
import {
  useCommandAcknowledgement,
  useInstallationHealth,
} from "@/lib/hooks/useInstallationHealth";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { vps } from "@/lib/page-terms/wizard";
import { agentic, git, lazygit, ntm, ripgrep, tmux } from "@/lib/page-terms/wizard-launch";
import { formatSshTarget } from "@/lib/sshCommands";
import { spectrumRgb, withCurrentSearch } from "@/lib/utils";
import {
  canAccessWizardStep,
  getCompletedSteps,
  getHighestContiguousCompletedStep,
  markStepComplete,
  setCompletedSteps,
} from "@/lib/wizardProgress";
import { TOTAL_STEPS } from "@/lib/wizardStepList";
import finish from "./finish.module.css";

// Written out, because lib/lessons would bring the text of every lesson with it.
// progressPersistence.test.ts checks it.
const TOTAL_LESSONS = 65;

/** Custom properties for finish.module.css. */
const vars = (values: Record<`--${string}`, string | number>) => values as CSSProperties;

const LIGHTS = Array.from({ length: TOTAL_STEPS }, (_, i) =>
  vars({ "--i": i, "--c": spectrumRgb(i / (TOTAL_STEPS - 1)) }),
);

const SPARKS = Array.from({ length: 30 }, (_, i) =>
  vars({
    "--a": `${i * 12 + ((i * 7) % 9)}deg`,
    "--d": `${10 + ((i * 53) % 15)}rem`,
    "--t": `${900 + ((i * 137) % 700)}ms`,
    "--c": spectrumRgb(((i * 5) % 30) / 29),
  }),
);

const CONFETTI = Array.from({ length: 56 }, (_, i) => {
  const seed = i + 1;
  return vars({
    "--x": `${(seed * 37) % 100}%`,
    "--s": `${8 + ((seed * 13) % 8)}px`,
    "--c": `rgb(${spectrumRgb(((seed * 11) % 21) / 20)})`,
    "--t": `${2600 + ((seed * 101) % 1700)}ms`,
    "--wait": `${800 + ((seed * 97) % 1200)}ms`,
    "--w": `${((seed * 29) % 24) - 12}vw`,
    "--r": `${1 + ((seed * 17) % 30) / 10}turn`,
  });
});

/** The end of the wizard: every step's light is on, and the wheel turns. */
function Finish({ title, children }: { title: ReactNode; children: ReactNode }) {
  return (
    <div className={finish.finish}>
      <div className={finish.confetti} aria-hidden="true">
        {CONFETTI.map((style, i) => (
          <i key={i} style={style} />
        ))}
      </div>
      <div className={finish.wheel} aria-hidden="true">
        <div className={finish.rays} />
        <div className={finish.sparks}>
          {SPARKS.map((style, i) => (
            <b key={i} style={style} />
          ))}
        </div>
        <div className={finish.rim}>
          {LIGHTS.map((style, i) => (
            <i key={i} style={style} />
          ))}
        </div>
        <div className={finish.hub}>
          <Check />
        </div>
      </div>
      <h1>{title}</h1>
      <p>{children}</p>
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

/** A link to another page or site, as a card. */
function Destination({
  href,
  title,
  outside,
  children,
}: {
  href: string;
  title: string;
  outside?: boolean;
  children: ReactNode;
}) {
  const inner = (
    <>
      <span>
        <strong>{title}</strong>
        <small>{children}</small>
      </span>
      {outside ? <ArrowUpRight aria-hidden="true" /> : <ArrowRight aria-hidden="true" />}
    </>
  );
  return outside ? (
    <a href={href} target="_blank" rel="noopener noreferrer" className={styles.choice}>
      {inner}
    </a>
  ) : (
    <Link href={href} className={styles.choice}>
      {inner}
    </Link>
  );
}

function AgentCommands({ agents }: { agents: readonly ManifestAgent[] }) {
  return (
    <div className="grid gap-4 sm:grid-cols-2">
      {agents.map((agent) => (
        <CommandCard
          key={agent.moduleId}
          command={agent.cli}
          description={agent.displayName}
          runLocation="vps"
        />
      ))}
    </div>
  );
}

function FirstProjectGuidance({ moduleIds, step }: { moduleIds: readonly string[]; step?: number }) {
  const selected = new Set(moduleIds);
  // acfs.doctor supplies the public acfs CLI. A later command-builder draft
  // must not change which tools this acknowledged installation can use.
  if (!selected.has("acfs.doctor")) return null;
  const agents = manifestAgents.filter((agent) => selected.has(agent.moduleId));

  return (
    <section
      className={styles.section}
      aria-labelledby="first-project-heading"
      data-testid="first-project-guidance"
    >
      <h2 id="first-project-heading">
        {step && <b>{step}</b>}Create your first working project
      </h2>
      <p>
        You get a starter with its own Git repository, three tests, instructions for your agents, and a first
        task to give them.
      </p>

      <h3 className="mt-3">Answer a few questions</h3>
      <CommandCard
        command="acfs newproj --guided"
        description="Answer the questions, then review the plan"
        runLocation="vps"
      />
      <p>
        It needs Python 3 and Git. Give the project a new name inside a folder that already exists: the
        project directory itself must be absent or empty.
      </p>
      <div className={styles.text}>
        <p>Your install plan includes the tools to check these starters:</p>
        <ul aria-label="Starter toolchains in your install plan" className="my-2 list-disc space-y-1 pl-5">
          <li>Python with the Python 3 standard library</li>
          {STARTER_TOOLCHAINS.filter((tool) => selected.has(tool.moduleId)).map((tool) => (
            <li key={tool.moduleId}>{tool.label}</li>
          ))}
        </ul>
        <p>
          You can also pick a language whose tools you installed yourself. To see every starter your version
          has, run <code>acfs newproj --help</code> on your VPS.
        </p>
      </div>

      <h3 className="mt-3">Review the plan</h3>
      <p>Answering the questions creates nothing. At the end you choose what happens:</p>
      <dl className={styles.facts}>
        <div>
          <dt>
            <code>details</code>
          </dt>
          <dd>Shows the whole plan.</dd>
        </div>
        <div>
          <dt>
            <code>create</code>
          </dt>
          <dd>Creates the project.</dd>
        </div>
        <div>
          <dt>
            <code>save</code>
          </dt>
          <dd>Keeps a private copy of the plan and creates nothing else.</dd>
        </div>
        <div>
          <dt>
            <code>cancel</code>, or just <kbd>Enter</kbd>
          </dt>
          <dd>Leaves without creating any files.</dd>
        </div>
      </dl>
      <p>
        GitHub publication defaults to <code>none</code>, so the project stays on your VPS. With{" "}
        <code>private</code> or <code>public</code>, it creates a new GitHub repository and pushes the first
        commit you reviewed, using the GitHub CLI you signed in to. Beads and an existing Agent Mail service
        are separate options.
      </p>
      <p>
        If it stops partway, keep the saved plan and the project. Fix the problem it reports, then run the
        recovery command it prints.
      </p>

      <h3 className="mt-3">Check it and read your first task</h3>
      <p>
        Run the exact <code>cd</code> command it prints at the end. Then run these two from that directory.
        Creating the starter does not run its tests.
      </p>
      <CommandCard
        command="sh scripts/check.sh"
        description="Run the starter's tests"
        runLocation="vps"
      />
      <CommandCard
        command="cat FIRST_AGENT_PROMPT.md"
        description="Read the first task"
        runLocation="vps"
      />

      {agents.length > 0 ? (
        <>
          <h3 className="mt-3">Give it to an agent</h3>
          <p>
            In the same directory, start the agent you want. Sign in if it asks, then paste the task from{" "}
            <code>FIRST_AGENT_PROMPT.md</code>.
          </p>
          <AgentCommands agents={agents} />
        </>
      ) : (
        <p>
          No coding agent was included in this setup. You can still create the starter and run its tests from
          your terminal.
        </p>
      )}

      <div className={`${styles.choices} mt-3 sm:grid-cols-2`}>
        <Destination href="/learn/project-bootstrap" title="Project walkthrough">
          The lesson that goes through it with you
        </Destination>
        <Destination
          href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/blob/main/docs/operations/guided-first-project.md"
          title="Full project guide"
          outside
        >
          With the recovery instructions, on GitHub
        </Destination>
      </div>
    </section>
  );
}

function ConnectCommand({ userTarget }: { userTarget: string }) {
  return (
    <CommandCard
      command={`ssh -i ~/.ssh/acfs_ed25519 ${userTarget}`}
      windowsCommand={`ssh -i $HOME\\.ssh\\acfs_ed25519 ${userTarget}`}
      description="Connect to your VPS"
      runLocation="local"
    />
  );
}

function SessionCommands() {
  return (
    <>
      <CommandCard command="ntm list" description="See your sessions" runLocation="vps" />
      <CommandCard command="ntm attach myproject" description="Go back to one" runLocation="vps" />
      <CommandCard
        command="ntm create myproject --panes=1"
        description="Or start one (if it's there already, you go back to it)"
        runLocation="vps"
      />
    </>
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
    <div className={styles.step}>
      <Finish
        title={
          <>
            Continue with <Spectrum>your selected setup</Spectrum>
          </>
        }
      >
        That was the last step. Here are the commands for the tools you chose.
      </Finish>

      <div className={`${styles.body} mt-16 space-y-10`}>
        <section className={styles.section}>
          <h2>Reconnect to your VPS</h2>
          <ConnectCommand userTarget={userTarget} />
          {selected.has("acfs.doctor") && (
            <CommandCard
              command="acfs doctor"
              description="Check your installation"
              runLocation="vps"
            />
          )}
        </section>
        <FirstProjectGuidance moduleIds={moduleIds} />
        {!selected.has("acfs.doctor") && agents.length > 0 && (
          <section className={styles.section}>
            <h2>Open a coding agent</h2>
            <p>Start the one you want from your project directory, and sign in if it asks.</p>
            <AgentCommands agents={agents} />
          </section>
        )}
        {selected.has("stack.ntm") && (
          <section className={styles.section}>
            <h2>Keep a session running</h2>
            <p>A session goes on running on your VPS when you disconnect.</p>
            <SessionCommands />
          </section>
        )}
        {cloudTools.length > 0 && (
          <section className={styles.section}>
            <h2>Use your cloud tools</h2>
            <div className="grid gap-4 sm:grid-cols-2">
              {cloudTools.map((tool) => (
                <CommandCard
                  key={tool.moduleId}
                  command={tool.command}
                  description={tool.name}
                  runLocation="vps"
                />
              ))}
            </div>
          </section>
        )}
        <section className={styles.section}>
          <h2>Continue learning</h2>
          <p>The Learning Hub has {TOTAL_LESSONS} lessons, there whenever you want one.</p>
          {selected.has("acfs.onboard") && (
            <CommandCard
              command="onboard"
              description="Or take the tutorial in your terminal"
              runLocation="vps"
            />
          )}
          <Button asChild size="xl" className="max-sm:w-full sm:justify-self-start">
            <Link href="/learn" onClick={() => trackConversion("learning_hub_started")}>
              Open Learning Hub
              <ArrowRight className="size-5" />
            </Link>
          </Button>
        </section>
        <div className="pt-6">
          <CommandBuilderPanel />
        </div>
      </div>
    </div>
  );
}

/** One part of a day, on the line that runs down it. */
function DayPart({ number, title, children }: { number: number; title: string; children: ReactNode }) {
  return (
    <li style={vars({ "--c": spectrumRgb((number - 1) / 3) })}>
      <b aria-hidden="true">{number}</b>
      <h3>{title}</h3>
      {children}
    </li>
  );
}

function Command({ name, children }: { name: string; children: ReactNode }) {
  return (
    <div>
      <dt>
        <code>{name}</code>
      </dt>
      <dd>{children}</dd>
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
    const timer = setTimeout(() => {
      // A phone arrives a few pixels down, at the end of what's still a short
      // page. From there Chrome's scroll anchoring goes along when the content
      // comes in above it, and the visitor would miss the finish.
      window.scrollTo(0, 0);
      setUnlocked({
        key: completionKey,
        host: vpsIP,
        username: sshUsername,
        moduleIds: selectedPlan.included.map((entry) => entry.id),
      });
    }, 0);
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
    <div className={styles.step}>
      <Finish
        title={
          <>
            Congratulations! <Spectrum>You&apos;re all set up!</Spectrum>
          </>
        }
      >
        Your <Jargon term={vps}>VPS</Jargon> is ready for <Jargon term={agentic}>agentic</Jargon> coding. Do
        these three things first. The rest of this page is for whenever you need it.
      </Finish>

      <div className={`${styles.body} mt-16 space-y-10`}>
        <section className={styles.section}>
          <h2>
            <b>1</b>Authenticate the AI tools you plan to use
          </h2>
          <p>
            Start with Claude Code, and you can begin coding right away. Codex and Antigravity can wait until
            you want to use them.
          </p>
          <h3 className="mt-3">Claude Code</h3>
          <CommandCard command="claude auth login" description="Sign in to Claude" runLocation="vps" />
          <ol className={`${styles.text} list-decimal space-y-2 pl-6`}>
            <li>
              It shows a long web address, something like <code>claude.ai/oauth/...</code>. Copy it
              and open it in the browser on your laptop.
            </li>
            <li>Log in there. The browser then shows you a code.</li>
            <li>
              Copy the code and paste it into the same terminal window. That&apos;s what &quot;Paste this into
              Claude Code&quot; means.
            </li>
          </ol>
          <h3 className="mt-3">Codex CLI, if you use OpenAI</h3>
          <CommandCard
            command="codex login --device-auth"
            description="Sign in to Codex with a device code"
            runLocation="vps"
          />
          <h3 className="mt-3">Antigravity CLI (optional)</h3>
          <CommandCard
            command="agy"
            description="Run it once and sign in with your Google account"
            runLocation="vps"
          />
          <p>
            It always runs {COMPLETE_GUIDE_MODELS.antigravity}: I&apos;ve pinned the model for you.
          </p>
          <p>
            From now on, you start them with <code>cc</code> for Claude Code, <code>cod</code> for Codex and{" "}
            <code>agy</code> for Antigravity. In vibe mode they work without asking you for permission each time.
          </p>
        </section>

        <FirstProjectGuidance moduleIds={unlocked.moduleIds} step={2} />

        <section className={styles.section}>
          <h2>
            <b>3</b>Learn the rest as you go
          </h2>
          <p>
            I wrote {TOTAL_LESSONS} lessons, from the Linux basics and tmux sessions to working with many
            agents at once. Prefer the terminal? Run <code>onboard</code> on your VPS for the tutorial there.
          </p>
          {/* A real <button> that navigates (like every wizard CTA) rather than a
              <button> nested inside an <a>, which is invalid HTML and two tab stops. */}
          <Button
            size="xl"
            className="mt-2 max-sm:w-full sm:justify-self-start"
            onClick={() => {
              trackConversion("learning_hub_started");
              // Leaving the wizard is a page load anyway (analytics-provider.tsx),
              // and the router would first fetch and render /learn here.
              // eslint-disable-next-line @next/next/no-location-assign-relative-destination
              window.location.assign("/learn");
            }}
          >
            <BookOpen className="size-5" />
            Start Learning Hub
          </Button>
        </section>

        <section className={styles.section}>
          <h2>Your Daily Workflow</h2>
          <p>
            Connect, open your session, code, detach. It&apos;s also how you get back in when you&apos;ve
            closed your terminal.
          </p>
          <ol className={`${finish.day} mt-4`}>
            <DayPart number={1} title="Connect">
              <p>Open your terminal app (Ghostty, WezTerm or Windows Terminal) and run this:</p>
              <ConnectCommand userTarget={userTarget} />
            </DayPart>
            <DayPart number={2} title="Open your session">
              <p>
                <Jargon term={ntm}>NTM</Jargon> keeps your work in <Jargon term={tmux}>tmux</Jargon> sessions.
                They go on running on your VPS when you disconnect, with the agents in them.
              </p>
              <SessionCommands />
            </DayPart>
            <DayPart number={3} title="Code">
              <CommandCard command="cc" description="Start Claude Code" runLocation="vps" />
            </DayPart>
            <DayPart number={4} title="Stop for the day">
              <p>
                Press <kbd>Ctrl</kbd> + <kbd>A</kbd>, let go, and press <kbd>D</kbd>. That detaches you from
                the session. Then disconnect:
              </p>
              <CommandCard command="exit" description="Disconnect from your VPS" runLocation="vps" />
              <p>Tomorrow everything is exactly where you left it.</p>
            </DayPart>
          </ol>
        </section>

        <section className={styles.section}>
          <h2>Finding Your Way Around</h2>
          <p>
            Your home folder is <code>{homeDir}</code>, or <code>~</code> for short. Projects go into{" "}
            <code>/data/projects</code>.
          </p>
          <dl className={styles.facts}>
            <Command name="cd ~">Go to your home folder.</Command>
            <Command name="cd /data/projects">Go into a folder.</Command>
            <Command name="cd ..">Go back up.</Command>
            <Command name="lsd">
              List what&apos;s in the folder. It&apos;s a prettier <code>ls</code>, with icons.
            </Command>
            <Command name="z proj">
              Jump to a folder you&apos;ve been to before. Part of its name is enough.
            </Command>
            <Command name="fd filename">Find files by name.</Command>
            <Command name={'rg "search term"'}>
              Search inside your files with <Jargon term={ripgrep}>ripgrep</Jargon>.
            </Command>
            <Command name="lazygit">
              <Jargon term={lazygit}>Lazygit</Jargon> shows <Jargon term={git}>Git</Jargon> on one screen, so
              you don&apos;t have to remember its commands.
            </Command>
          </dl>
        </section>

        <section className={styles.section}>
          <h2>Good to know</h2>
          <div>
            <DetailsSection summary="Connect with a shorter command">
              <div className="space-y-4">
                <p>
                  Add this to the file <code>~/.ssh/config</code> on your laptop:
                </p>
                <CodeBlock code={sshConfigSnippet} language="ssh-config" />
                <p>
                  From then on, <code>ssh myserver</code> is all you type.
                </p>
              </div>
            </DetailsSection>
            <DetailsSection summary="Fix a file by hand with nano">
              <div className="space-y-4">
                <p>When an agent gets something small wrong, this is the quickest way. Nano is already there:</p>
                <CommandCard command="nano hello.py" description="Open a file in nano" runLocation="vps" />
                <ul className="space-y-2">
                  <li>
                    <kbd>Ctrl</kbd> + <kbd>O</kbd>, then <kbd>Enter</kbd> to save
                  </li>
                  <li>
                    <kbd>Ctrl</kbd> + <kbd>X</kbd> to exit
                  </li>
                  <li>
                    <kbd>Ctrl</kbd> + <kbd>W</kbd> to search
                  </li>
                </ul>
              </div>
            </DetailsSection>
            <DetailsSection summary="Edit your files in Cursor">
              <div className="space-y-4">
                <p>
                  If you want a full editor, I recommend this one. It&apos;s built on VS Code, so your
                  extensions work, and you edit the files on your VPS as if they were on your laptop.
                </p>
                <ol className="list-decimal space-y-2 pl-6">
                  <li>
                    Get it from{" "}
                    <a href="https://cursor.com" target="_blank" rel="noopener noreferrer" className={home.link}>
                      cursor.com
                    </a>
                    .
                  </li>
                  <li>
                    Press <kbd>Cmd</kbd> or <kbd>Ctrl</kbd> + <kbd>Shift</kbd> + <kbd>P</kbd> to open the
                    command palette.
                  </li>
                  <li>
                    Search for <code>Remote-SSH: Connect to Host</code>.
                  </li>
                  <li>
                    Connect to <code>{userTarget}</code>. It uses your SSH key.
                  </li>
                </ol>
              </div>
            </DetailsSection>
            <DetailsSection summary="A Powerlevel10k setup screen appears">
              <p>
                It asks how your prompt should look. You don&apos;t need it, because I&apos;ve set that up
                already. Press <kbd>q</kbd> to skip it, or follow it if you&apos;d like something else.
              </p>
            </DetailsSection>
          </div>
          <div className={`${styles.choices} mt-3 sm:grid-cols-2`}>
            <div className="grid sm:col-span-2">
              <Destination
                href={withCurrentSearch("/wizard/windows-terminal-setup?from=launch-onboarding")}
                title="Windows user? Set up one-click VPS access"
              >
                With a Windows Terminal profile, one click connects you.
              </Destination>
            </div>
            <Destination
              href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup"
              title="Agent Flywheel on GitHub"
              outside
            >
              The installer and everything around it
            </Destination>
            <Destination
              href="https://docs.claude.com/en/docs/claude-code/overview"
              title="Claude Code documentation"
              outside
            >
              From Anthropic
            </Destination>
          </div>
        </section>

        <div className="pt-6">
          <CommandBuilderPanel />
        </div>

        <SimplerGuide>
          <GuideSection title="What did I just set up?">
            <p>A computer in the cloud with everything you need to build software. It has:</p>
            <ul className="mt-3 list-disc space-y-2 pl-5">
              <li>
                <strong>A better shell (zsh).</strong> It suggests commands as you type, and it has colors.
              </li>
              <li>
                <strong>Coding agents.</strong> Claude Code, Codex and Antigravity write code for you.
              </li>
              <li>
                <strong>Development tools.</strong> Fast search with ripgrep, Git with lazygit, and more.
              </li>
              <li>
                <strong>Programming languages.</strong> JavaScript and TypeScript (with Bun), Python (with
                uv), Rust and Go.
              </li>
            </ul>
          </GuideSection>

          <GuideExplain term="a tmux session">
            <p>
              Normally, when you close your laptop or lose your connection, everything you started over SSH
              stops. A tmux session keeps running on the VPS. So you can give Claude a task, close your laptop,
              go to bed, and find it finished in the morning.
            </p>
            <p className="mt-3">
              NTM (Named Tmux Manager) makes tmux easier. You give a session a name, and then you list, create
              and attach with the three commands above.
            </p>
          </GuideExplain>

          <GuideSection title="Your first steps">
            <div className="space-y-6">
              <GuideStep number={1} title="Take the tutorial">
                Type <code>onboard</code> and press <kbd>Enter</kbd>. It teaches you the basics, right there
                in the terminal.
              </GuideStep>
              <GuideStep number={2} title="Create a session for a test project">
                Type <code>ntm create hello-world --panes=1</code>. If it asks whether to create the folder,
                say yes. You&apos;re now in a session in that folder.
              </GuideStep>
              <GuideStep number={3} title="Try Claude Code">
                Type <code>cc</code> and ask it to &quot;create a simple hello world script in Python&quot;.
                It can read your files, change them and run your tests, so tell it what you want in plain
                words.
              </GuideStep>
            </div>
          </GuideSection>

          <GuideTip>Bookmark this page. You can always come back for the commands.</GuideTip>
        </SimplerGuide>

        <section className={styles.section}>
          <h2>Ready for many agents at once?</h2>
          <p>
            When the basics feel easy, this is where it gets really good. You&apos;ll run many agents in
            parallel, plan with the &quot;best of all worlds&quot; technique, and let a swarm build features
            while you sleep.
          </p>
          <div className="mt-2 flex flex-col gap-4 sm:flex-row">
            <Button asChild size="xl">
              <Link href="/workflow">
                See the full workflow
                <ArrowRight className="size-5" />
              </Link>
            </Button>
            <Button asChild variant="outline" size="xl">
              <Link href="/learn" onClick={() => trackConversion("learning_hub_started")}>
                Start with the basics
              </Link>
            </Button>
          </div>
        </section>

        <p className={`${finish.last} pt-8`}>Happy coding! Your flywheel is ready to spin.</p>
      </div>
    </div>
  );
}
