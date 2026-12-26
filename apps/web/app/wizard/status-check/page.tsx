"use client";

import {
  ArrowRight,
  Bot,
  Cloud,
  type LucideIcon,
  Shield,
  Stethoscope,
  Wrench,
} from "lucide-react";
import { useRouter } from "next/navigation";
import { type ReactNode, useCallback, useEffect, useRef, useState } from "react";
import { AlertCard, DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { WhereAmICheck } from "@/components/connection-check";
import home from "@/components/home/home.module.css";
import { PageLink as Link } from "@/components/page-link";
import {
  GuideCaution,
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { CodeBlock } from "@/components/ui/code-block";
import { StepPage } from "@/components/wizard/step-heading";
import { StatusCheckHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { DOCTOR_COMMAND, useInstallationHealth } from "@/lib/hooks/useInstallationHealth";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { getMissingWizardPrerequisites } from "@/lib/moduleSelection";
import {
  CATEGORY_NAMES,
  getSelectedAgentSignIns,
  getSelectedAuthServices,
  type Service,
  type ServiceCategory,
} from "@/lib/services";
import { formatSshTarget } from "@/lib/sshCommands";
import { withCurrentSearch } from "@/lib/utils";
import { canAccessWizardStep, getCompletedSteps, markStepComplete } from "@/lib/wizardProgress";
import { getNextReachableWizardStep, useWizardForwardNav, validateStep } from "@/lib/wizardSteps";

const QUICK_CHECKS = [
  {
    moduleId: "agents.claude",
    command: "claude --version",
    description: "Claude Code",
  },
  {
    moduleId: "lang.bun",
    command: "bun --version",
    description: "Bun",
  },
  {
    moduleId: "stack.meta_skill",
    command: "ms --version",
    description: "Meta Skill",
  },
  {
    moduleId: "cli.modern",
    command: "which tmux",
    description: "tmux",
  },
];

const AUTH_CATEGORY_ICONS: Record<ServiceCategory, LucideIcon> = {
  access: Shield,
  agent: Bot,
  cloud: Cloud,
  devtools: Wrench,
};

const SIGN_IN_ORDER = ["devtools", "agent", "access", "cloud"] as const;

function getAuthCommandDescription(service: Service): string {
  switch (service.id) {
    case "github":
      return "Sign in to GitHub";
    case "tailscale":
      return "Bring Tailscale up and approve this machine";
    case "codex-cli":
      return "Sign in to Codex with a device code";
    case "antigravity-cli":
      return "Open Antigravity and sign in with Google";
    case "supabase":
      return "Sign in to Supabase with your token";
    case "cloudflare":
      return "Open ~/.zshrc to add your token";
    default:
      return `Sign in to ${service.name}`;
  }
}

function getAuthCheckboxLabel(service: Service): string {
  if (service.id === "cloudflare") {
    // Cloudflare's "command" opens ~/.zshrc in an editor; there is no login.
    return "Optional: I added my token to ~/.zshrc";
  }
  return service.tier === "essential"
    ? "Recommended: I logged in to this tool"
    : "Optional: I logged in to this tool";
}

function getAuthCompletedLabel(service: Service): string {
  if (service.id === "cloudflare") {
    return "Optional token added to ~/.zshrc";
  }
  return service.tier === "essential" ? "Recommended login completed" : "Optional login completed";
}

function OutsideLink({ href, children }: { href: string; children: ReactNode }) {
  return (
    <a href={href} target="_blank" rel="noopener noreferrer" className={home.link}>
      {children}
    </a>
  );
}

interface ServiceSignInProps {
  service: Service;
  tunnelCommand: string;
  tunnelWindowsCommand: string;
  /** The service's own sign-in command. */
  children: ReactNode;
}

/** A sign-in command, with what it needs on a server that has no browser. */
function ServiceSignIn({ service, tunnelCommand, tunnelWindowsCommand, children }: ServiceSignInProps) {
  const heading = <h4 className="text-[1.0625rem] font-bold text-white">{service.name}</h4>;
  switch (service.id) {
    case "codex-cli":
      return (
        <>
          {heading}
          <p className={styles.text}>
            First go to{" "}
            <OutsideLink href="https://chatgpt.com/settings/security">ChatGPT Settings → Security</OutsideLink>{" "}
            and turn on &quot;Device code login&quot;. It may still be in beta. Then run this:
          </p>
          {children}
          <DetailsSection summary="No device code login? Use an SSH tunnel">
            <div className="space-y-4">
              <p>
                The normal Codex login ends at <code>localhost:1455</code>. In your browser that&apos;s your
                laptop, but Codex is waiting on your VPS. A tunnel connects the two. Open it on your laptop:
              </p>
              <CommandCard
                command={tunnelCommand}
                windowsCommand={tunnelWindowsCommand}
                description="Connect with a tunnel for Codex"
                runLocation="local"
              />
              <p>
                In that same SSH session, run <code>codex login</code> and finish in your laptop&apos;s
                browser.
              </p>
            </div>
          </DetailsSection>
        </>
      );
    case "cloudflare":
      return (
        <>
          {heading}
          <p className={styles.text}>
            <code>wrangler login</code> needs a browser on the same machine, so use a token instead. Create
            one under{" "}
            <OutsideLink href="https://dash.cloudflare.com/profile/api-tokens">
              Cloudflare → API Tokens
            </OutsideLink>{" "}
            with the permissions you need, such as Workers and Pages. Then open your shell&apos;s settings:
          </p>
          {children}
          <p className={styles.text}>
            Add these two lines, save, and run <code>source ~/.zshrc</code> or open a new shell:
          </p>
          <CodeBlock
            code={`export CLOUDFLARE_API_TOKEN="your-token-here"\nexport CLOUDFLARE_ACCOUNT_ID="your-account-id"`}
            language="bash"
          />
        </>
      );
    case "supabase":
      return (
        <>
          {heading}
          <p className={styles.text}>
            Create a token under{" "}
            <OutsideLink href="https://supabase.com/dashboard/account/tokens">
              Supabase → Access Tokens
            </OutsideLink>{" "}
            and put it into this command:
          </p>
          {children}
          <p className={styles.text}>
            Or add it to <code>~/.zshrc</code>:
          </p>
          <CodeBlock code={`export SUPABASE_ACCESS_TOKEN="your-token-here"`} language="bash" />
        </>
      );
    case "vercel":
      return (
        <>
          {heading}
          {children}
          <p className={styles.text}>
            Open the address it shows on your laptop and approve. For automation or CI, export{" "}
            <code>VERCEL_TOKEN</code> instead.
          </p>
        </>
      );
    default:
      return children;
  }
}

/** Marks that phones would otherwise draw as emoji. */
const FAIL = "✖\uFE0E FAIL";
const WARN = "⚠\uFE0E WARN";

export default function StatusCheckPage() {
  const router = useRouter();
  const [isNavigating, setIsNavigating] = useState(false);
  const {
    ready,
    vpsIP,
    sshUsername,
    selectedPlan,
    reinstallCommand,
    activeCheckpoint,
    hashFailed,
    completionKey,
    doctorConfirmed,
  } = useInstallationHealth();
  const effectiveVpsIP = vpsIP ?? "";
  const effectiveSSHUsername = sshUsername;
  const reconnectTarget = formatSshTarget(effectiveSSHUsername, effectiveVpsIP);
  const reconnectCommand = `ssh -i ~/.ssh/acfs_ed25519 ${reconnectTarget}`;
  const reconnectWindowsCommand = `ssh -i $HOME\\.ssh\\acfs_ed25519 ${reconnectTarget}`;
  const codexTunnelCommand = `ssh -i ~/.ssh/acfs_ed25519 -L 1455:localhost:1455 ${reconnectTarget}`;
  const codexTunnelWindowsCommand = `ssh -i $HOME\\.ssh\\acfs_ed25519 -L 1455:localhost:1455 ${reconnectTarget}`;
  // Stale registered callbacks cannot advance a newer host or a withdrawn check.
  const currentCompletion = useRef<string | null>(null);
  useEffect(() => {
    currentCompletion.current = doctorConfirmed ? completionKey : null;
    return () => {
      currentCompletion.current = null;
    };
  }, [doctorConfirmed, completionKey]);
  const promptPrefix = `${effectiveSSHUsername}@`;

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "status_check",
    stepNumber: 12,
    stepTitle: "Status Check",
  });

  useEffect(() => {
    if (!ready) return;

    const completedSteps = getCompletedSteps();
    if (!canAccessWizardStep(completedSteps, 12)) {
      const redirectStep = getNextReachableWizardStep(completedSteps);
      router.replace(withCurrentSearch(`/wizard/${redirectStep.slug}`));
      return;
    }

    if (vpsIP === null) {
      router.replace(withCurrentSearch("/wizard/create-vps"));
    }
  }, [ready, router, vpsIP]);

  const handleContinue = useCallback(() => {
    if (
      !ready ||
      !reinstallCommand ||
      isNavigating ||
      !doctorConfirmed ||
      !completionKey ||
      currentCompletion.current !== completionKey
    )
      return;
    const result = validateStep(12);
    if (!result.valid) {
      return;
    }

    markComplete();
    markStepComplete(12);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/launch-onboarding"));
  }, [ready, reinstallCommand, isNavigating, doctorConfirmed, completionKey, router, markComplete]);

  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: isNavigating || !doctorConfirmed,
    loading: isNavigating,
    label: "Everything looks good!",
  });

  const selectedModules = new Set(selectedPlan?.included.map((entry) => entry.id) ?? []);
  const missingPrerequisites = selectedPlan ? getMissingWizardPrerequisites(selectedPlan) : [];
  const quickChecks = QUICK_CHECKS.filter((check) => selectedModules.has(check.moduleId));
  const authServices = getSelectedAuthServices(selectedModules);
  const selectedServices = Object.values(authServices).flat();
  const additionalAgentSignIns = getSelectedAgentSignIns(selectedModules);
  const hasService = (id: string) => selectedServices.some((service) => service.id === id);
  const signInStep = quickChecks.length > 0 ? 4 : 3;

  if (!ready || vpsIP === null) {
    return (
      <div className="flex items-center justify-center py-12">
        <Stethoscope className="h-8 w-8 animate-pulse text-muted-foreground" />
      </div>
    );
  }

  if (!reinstallCommand) {
    return (
      <AlertCard variant="error" title="Status check blocked">
        <p>
          I can&apos;t confirm your server, your installation choices or the command you reviewed, so there
          are no commands here for now.
        </p>
        <Link
          href={withCurrentSearch("/wizard/run-installer")}
          className={`${home.link} inline-flex min-h-11 items-center`}
        >
          Go back to Run Installer and review your installation
        </Link>
      </AlertCard>
    );
  }

  return (
    <StepPage heading={<StatusCheckHeading />}>
      <section className={styles.section}>
        <h2>
          <b>1</b>Connect to your VPS
        </h2>
        <p>
          Everything here runs on your VPS, not on your laptop. Does your prompt start with{" "}
          <code>{promptPrefix}</code>? Then you&apos;re on it. If not, connect first:
        </p>
        <CommandCard
          command={reconnectCommand}
          windowsCommand={reconnectWindowsCommand}
          description="Connect to your VPS"
          runLocation="local"
        />
        <WhereAmICheck />
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Run the doctor
        </h2>
        {missingPrerequisites.length > 0 && (
          <AlertCard variant="warning" title="Is this a fresh VPS?">
            <p>
              This selection does not install {missingPrerequisites.join(", ")}. If you can&apos;t log in
              with your SSH user, or the doctor isn&apos;t there, go back to Run Installer and include the
              guided setup modules. Review and run the new command, reconnect, and run the doctor here.
            </p>
            <p className="mt-3">
              Did this server have ACFS before? Then use the doctor it already has. You still need to run it
              for this installation and read the report.
            </p>
            <Link
              href={withCurrentSearch("/wizard/run-installer")}
              className={`${home.link} mt-1 inline-flex min-h-11 items-center`}
            >
              Review the required setup modules
            </Link>
          </AlertCard>
        )}
        <p>
          It goes through the tools on your VPS and tells you which ones work. This page can&apos;t see your
          VPS, so read the report yourself.
        </p>
        <CommandCard
          command={DOCTOR_COMMAND}
          description="Check your installation"
          runLocation="vps"
          showCheckbox={Boolean(activeCheckpoint)}
          checkboxLabel="I ran acfs doctor for this installation and reviewed the results"
          completedLabel="Doctor run acknowledged for this installation"
          persistKey={activeCheckpoint?.persistKey}
          checkboxId="flywheel-doctor"
        />
        {!activeCheckpoint && (
          <p role={hashFailed ? "alert" : "status"}>
            {hashFailed
              ? "Secure browser hashing failed. You can still run the command, but you can't check it off or continue. Reload this page in a browser with Web Crypto support."
              : "Tying the checkbox to this server and this exact installation..."}
          </p>
        )}
        <OutputPreview title="How to read the report:">
          <p>
            <span className="text-green">✓ PASS</span> it works
          </p>
          <p>
            <span className="text-amber">{WARN}</span> worth a look
          </p>
          <p>
            <span className="text-destructive">{FAIL}</span> missing or broken
          </p>
          <p>
            <span className="text-muted-foreground">○ SKIP</span> not checked
          </p>
        </OutputPreview>
        <p>
          Most problems come with a line that starts with <code>Fix:</code> and says what to do. The doctor
          may also name tools you never chose, so compare what it finds with your own list:
        </p>
        <DetailsSection summary={`Your installation: ${selectedPlan?.selectedCount} modules`}>
          <p className="break-words font-mono text-sm">
            {[...selectedModules].join(", ") || "No modules selected."}
          </p>
          {selectedPlan?.warnings.map((warning, index) => (
            <p key={index} className="mt-3">
              {warning}
            </p>
          ))}
        </DetailsSection>
        <AlertCard variant="warning" title="Something not working?">
          {selectedModules.has("shell.omz") ? (
            <>
              Run <code>source ~/.zshrc</code> to reload your shell&apos;s settings, then run the doctor
              again. Still a lot of red? Don&apos;t go on yet. The guide further down has the fixes.
            </>
          ) : (
            <>
              Log in again as <code>{effectiveSSHUsername}</code> and check the installation log. If
              something is missing that you didn&apos;t choose, that&apos;s no reason to install everything.
            </>
          )}
        </AlertCard>
      </section>

      {quickChecks.length > 0 && (
        <section className={styles.section}>
          <h2>
            <b>3</b>Check a few yourself
          </h2>
          <p>
            Each one answers with a version number or a path. &quot;Command not found&quot; means it
            isn&apos;t there.
          </p>
          <div className="grid gap-4 sm:grid-cols-2">
            {quickChecks.map((check) => (
              <CommandCard
                key={check.moduleId}
                command={check.command}
                description={check.description}
                runLocation="vps"
              />
            ))}
          </div>
          {hasService("claude-code") && (
            <AlertCard variant="warning" title="Claude Code isn't the Claude Desktop app">
              It runs in the terminal on your VPS, and you start it there with <code>claude</code> or{" "}
              <code>cc</code>. If PowerShell or the terminal on your laptop says &quot;command not
              found&quot;, you&apos;re in the wrong window.
            </AlertCard>
          )}
        </section>
      )}

      {selectedServices.length > 0 || additionalAgentSignIns.length > 0 ? (
        <section className={styles.section}>
          <h2>
            <b>{signInStep}</b>Sign in to your tools
          </h2>
          <p>
            Your VPS has no web browser. So a tool shows you an address or a code, and you finish on your
            laptop. If it says &quot;Opening browser...&quot; and nothing happens, that&apos;s normal: open
            the address yourself.
          </p>
          <p>
            You don&apos;t have to sign in to everything today. Start with the selected tools you need now:
          </p>
          <ul className="flex flex-wrap gap-2.5">
            {SIGN_IN_ORDER.flatMap((category) => [
              ...authServices[category].map(({ id, name }) => ({ id, name })),
              ...(category === "agent" ? additionalAgentSignIns : []).map((agent) => ({
                id: agent.moduleId,
                name: agent.displayName,
              })),
            ]).map(({ id, name }) => (
              <li key={id}>
                <a
                  href={`#sign-in-${id}`}
                  className="inline-flex min-h-11 items-center rounded-full border border-white/20 bg-white/5 px-4 font-semibold text-white transition-colors hover:border-primary hover:bg-primary/15 focus-visible:outline-2 focus-visible:outline-offset-3 focus-visible:outline-white"
                >
                  {name}
                </a>
              </li>
            ))}
          </ul>
          <p>
            Only the doctor checkbox is required to continue. The ones below are optional notes for the
            tools you sign in to. They don&apos;t check anything, and skipping a tool doesn&apos;t change
            your installation. Tokens and passwords go into the tool itself, never into a shared team
            profile.
          </p>

          {SIGN_IN_ORDER.map((category) => {
            const services = authServices[category];
            const agents = category === "agent" ? additionalAgentSignIns : [];
            if (services.length === 0 && agents.length === 0) return null;
            const Icon = AUTH_CATEGORY_ICONS[category];

            return (
              <div key={category} className="mt-7 space-y-9">
                <h3 className="mb-5 flex items-center gap-2.5">
                  <Icon className="size-5 text-primary" aria-hidden="true" />
                  {CATEGORY_NAMES[category]}
                </h3>
                {services.map((service) => (
                  <div key={service.id} id={`sign-in-${service.id}`} className="scroll-mt-24 space-y-4">
                    <ServiceSignIn
                      service={service}
                      tunnelCommand={codexTunnelCommand}
                      tunnelWindowsCommand={codexTunnelWindowsCommand}
                    >
                      <CommandCard
                        command={service.postInstallCommand!}
                        description={getAuthCommandDescription(service)}
                        runLocation="vps"
                        showCheckbox={Boolean(activeCheckpoint)}
                        checkboxLabel={getAuthCheckboxLabel(service)}
                        completedLabel={getAuthCompletedLabel(service)}
                        persistKey={
                          activeCheckpoint
                            ? `auth-${service.id}-${activeCheckpoint.persistKey}`
                            : undefined
                        }
                      />
                    </ServiceSignIn>
                  </div>
                ))}
                {agents.map((agent) => (
                  <div key={agent.moduleId} id={`sign-in-${agent.moduleId}`} className="scroll-mt-24 space-y-4">
                    <div>
                      <h4 className="flex flex-wrap items-center gap-x-3 gap-y-1 text-[1.0625rem] font-bold text-white">
                        {agent.displayName}
                        {agent.status === "legacy" && (
                          <span className="rounded-full bg-amber/15 px-2.5 text-sm font-semibold text-amber">
                            Legacy
                          </span>
                        )}
                      </h4>
                      <p className={`${styles.text} mt-3`}>{agent.summary}</p>
                      <a
                        href={agent.docsUrl}
                        target="_blank"
                        rel="noopener noreferrer"
                        className={`${home.link} inline-flex min-h-11 items-center`}
                      >
                        {agent.displayName} documentation
                      </a>
                    </div>
                    {/<[^>]+>/.test(agent.auth) ? (
                      <>
                        <p className={styles.text}>
                          Choose your provider in the documentation, then replace the placeholder before
                          running this on your VPS. The angle brackets aren&apos;t part of the command.
                        </p>
                        <OutputPreview>
                          <p>{agent.auth}</p>
                        </OutputPreview>
                      </>
                    ) : (
                      <CommandCard
                        command={agent.auth}
                        description={`Sign in to ${agent.displayName}`}
                        runLocation="vps"
                        showCheckbox={Boolean(activeCheckpoint)}
                        checkboxLabel={`I've signed in to ${agent.displayName} (optional)`}
                        completedLabel={`${agent.displayName} sign-in noted`}
                        persistKey={
                          activeCheckpoint
                            ? `auth-${agent.moduleId}-${activeCheckpoint.persistKey}`
                            : undefined
                        }
                      />
                    )}
                  </div>
                ))}
              </div>
            );
          })}
        </section>
      ) : (
        <p className={styles.text}>No service sign-ins are mapped to this selected installation.</p>
      )}

      <SimplerGuide>
        <GuideExplain term="the doctor">
          <p>
            A health check for your VPS. A doctor checks your heart, your lungs and your reflexes. This one
            goes through the programming languages, the coding agents and the other tools, and tells you which
            ones work and which ones have a problem.
          </p>
        </GuideExplain>

        <GuideSection title="Run it">
          <div className="space-y-6">
            <GuideStep number={1} title="Make sure you're on your VPS">
              Your prompt should start with <code>{promptPrefix}</code>. If it shows your laptop&apos;s name,
              connect first with the command in part 1.
            </GuideStep>
            <GuideStep number={2} title="Copy the doctor command">
              Click the Copy button on the command in part 2.
            </GuideStep>
            <GuideStep number={3} title="Paste it into your terminal">
              Then press <kbd>Enter</kbd>.
            </GuideStep>
            <GuideStep number={4} title="Read the list">
              A green <code>✓ PASS</code> means it works. A red <code>{FAIL}</code> means something needs your
              attention.
            </GuideStep>
          </div>
        </GuideSection>

        <GuideSection title="What if something failed?">
          <p>Don&apos;t panic. It&apos;s usually one of these:</p>
          <div className="mt-5 space-y-7">
            {selectedModules.has("shell.omz") && (
              <div className="space-y-3">
                <p>
                  <strong>&quot;Command not found&quot;.</strong> Your shell usually hasn&apos;t loaded its
                  settings yet. Run this, then try the doctor again:
                </p>
                <CommandCard command="source ~/.zshrc" runLocation="vps" />
              </div>
            )}
            <div className="space-y-3">
              <p>
                <strong>One tool says FAIL.</strong> Look at the installation log first, and wait until any
                install or upgrade that&apos;s still running has finished. Then run the same installation
                again as root on your VPS. If the log says how to resume, do that. This command doesn&apos;t
                add anything you left out:
              </p>
              <CommandCard command={reinstallCommand} runLocation="vps" />
            </div>
            <p>
              <strong>Nothing works at all.</strong> Check that you&apos;re connected as{" "}
              <code>{effectiveSSHUsername}</code>, not as root. The installer set everything up for that
              user.
            </p>
          </div>
        </GuideSection>

        {selectedServices.length > 0 && (
          <GuideSection title="Sign in to a tool">
            <div className="space-y-6">
              <GuideStep number={1} title="Run its command">
                Pick one you need from the list in part {signInStep}. The tool has to be installed first, so
                look for it in the doctor&apos;s report.
              </GuideStep>
              <GuideStep number={2} title="Finish on your laptop">
                Open the address it shows, type in the code, or create a token, whatever that tool asks for.
                Don&apos;t paste a password or token into this page.
              </GuideStep>
              <GuideStep number={3} title="Go back to the terminal">
                It tells you when you&apos;re signed in. Tick the tool&apos;s checkbox if you want to remember
                that you did it.
              </GuideStep>
            </div>
          </GuideSection>
        )}

        <GuideTip>
          When the tools you need work, tick the doctor&apos;s checkbox and go on. I can&apos;t see the
          report from here, so I take your word for it.
        </GuideTip>

        <GuideCaution>
          If you see a lot of red, don&apos;t go on yet. Try the fixes above, or run the installer again.
          Still stuck? Ask in the{" "}
          <OutsideLink href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues">
            project&apos;s GitHub issues
          </OutsideLink>
          .
        </GuideCaution>

        <div className={styles.choices}>
          <Link href="/learn/welcome" className={styles.choice}>
            <span>
              <strong>New to all this?</strong>
              <small>The Welcome lesson explains what you have now.</small>
            </span>
            <ArrowRight aria-hidden="true" />
          </Link>
          <Link href="/learn/flywheel-loop" className={styles.choice}>
            <span>
              <strong>Want to see how it fits together?</strong>
              <small>The Flywheel Loop lesson connects all the tools.</small>
            </span>
            <ArrowRight aria-hidden="true" />
          </Link>
        </div>
      </SimplerGuide>

      <div className="space-y-4">
        {!doctorConfirmed && (
          <p className={styles.text}>Check off the doctor command above to unlock the final step.</p>
        )}
        <Button
          ref={forwardCtaRef}
          data-wizard-primary-cta
          onClick={handleContinue}
          disabled={isNavigating || !doctorConfirmed}
          size="xl"
          className="max-sm:w-full"
          disableMotion
        >
          {isNavigating ? "Loading..." : "Everything looks good!"}
          <ArrowRight className="size-5" />
        </Button>
      </div>
    </StepPage>
  );
}
