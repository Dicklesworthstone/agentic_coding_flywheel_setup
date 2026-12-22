"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useRef, useState } from "react";
import { AlertCard, DetailsSection, OutputPreview } from "@/components/alert-card";
import { CodeBlock, CommandCard } from "@/components/command-card";
import { WhereAmICheck } from "@/components/connection-check";
import { Jargon } from "@/components/jargon";
import {
  GuideCaution,
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { formatSshTarget } from "@/lib/commandBuilder";
import { DOCTOR_COMMAND, useInstallationHealth } from "@/lib/hooks/useInstallationHealth";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { getMissingWizardPrerequisites } from "@/lib/moduleSelection";
import {
  CATEGORY_NAMES,
  getSelectedAgentSignIns,
  getSelectedAuthServices,
  type Service,
} from "@/lib/services";
import { withCurrentSearch } from "@/lib/utils";
import {
  canAccessWizardStep,
  getCompletedSteps,
  getNextReachableWizardStep,
  markStepComplete,
  useWizardForwardNav,
  validateStep,
} from "@/lib/wizardSteps";

const QUICK_CHECKS = [
  {
    moduleId: "agents.claude",
    command: "claude --version",
    tool: "Claude Code",
  },
  {
    moduleId: "lang.bun",
    command: "bun --version",
    tool: "bun",
  },
  {
    moduleId: "stack.meta_skill",
    command: "ms --version",
    tool: "Meta Skill",
  },
  {
    moduleId: "cli.modern",
    command: "which tmux",
    tool: "tmux",
  },
];

const CODE =
  "rounded bg-muted px-1.5 py-0.5 font-mono text-[length:max(0.875em,0.75rem)] text-foreground [overflow-wrap:anywhere]";
const LINK =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function getAuthCommandDescription(service: Service): string {
  switch (service.id) {
    case "github":
      return "Authenticate GitHub CLI";
    case "tailscale":
      return "Bring Tailscale up and approve this machine";
    case "codex-cli":
      return "Authenticate Codex with device auth";
    case "antigravity-cli":
      return "Open Antigravity and complete Google auth";
    case "vercel":
      return "Start Vercel's device login flow";
    case "supabase":
      return "Authenticate Supabase with an access token";
    case "cloudflare":
      return "Set your Cloudflare API token";
    default:
      return `Log in to ${service.name}`;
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

/** The extra steps a few tools need on a server with no browser. */
function HeadlessNote({
  serviceId,
  tunnelCommand,
  tunnelWindowsCommand,
}: {
  serviceId: string;
  tunnelCommand: string;
  tunnelWindowsCommand: string;
}) {
  const body = "max-w-[68ch] space-y-3 text-sm leading-relaxed text-muted-foreground";

  switch (serviceId) {
    case "claude-code":
      return (
        <DetailsSection summary="Claude Code is not the Claude Desktop app" className="border-y-0">
          <div className={body}>
            <p>
              Claude Desktop is an app you download to your computer. Claude Code is a command-line
              tool selected for <strong className="text-foreground">your VPS</strong>. After
              verifying its installation, SSH into your VPS first, then run{" "}
              <code className={CODE}>claude</code> or <code className={CODE}>cc</code>.
            </p>
            <p>
              If you&apos;re seeing &quot;command not found&quot; in PowerShell or Terminal on your
              laptop, the command ran on the wrong computer.
            </p>
          </div>
        </DetailsSection>
      );
    case "codex-cli":
      return (
        <DetailsSection summary="Codex needs one setting changed first" className="border-y-0">
          <div className={body}>
            <p>
              Codex requires extra steps because its OAuth callback expects{" "}
              <code className={CODE}>localhost:1455</code>, which doesn&apos;t work on a remote VPS.
            </p>
            <p className="font-semibold text-foreground">Option 1: device auth (recommended)</p>
            <ol className="list-decimal space-y-1.5 pl-5">
              <li>
                Go to{" "}
                <a
                  href="https://chatgpt.com/settings/security"
                  target="_blank"
                  rel="noopener noreferrer"
                  className={LINK}
                >
                  ChatGPT Settings → Security
                </a>
              </li>
              <li>Enable &quot;Device code login&quot; (may be in beta)</li>
              <li>
                Then run <code className={CODE}>codex login --device-auth</code>
              </li>
            </ol>
            <p className="font-semibold text-foreground">Option 2: SSH tunnel</p>
            <ol className="list-decimal space-y-1.5 pl-5">
              <li>On your laptop, open the SSH tunnel shown below</li>
              <li>
                In that SSH session (on the VPS), run <code className={CODE}>codex login</code>
              </li>
              <li>The OAuth redirect will reach your VPS through the tunnel</li>
            </ol>
            <CommandCard
              command={tunnelCommand}
              windowsCommand={tunnelWindowsCommand}
              runLocation="local"
            />
          </div>
        </DetailsSection>
      );
    case "cloudflare":
      return (
        <DetailsSection
          summary="Cloudflare: use an API token instead of wrangler login"
          className="border-y-0"
        >
          <div className={body}>
            <p>
              Wrangler requires a browser for <code className={CODE}>wrangler login</code>, which
              doesn&apos;t work on a headless VPS. Use an API token:
            </p>
            <ol className="list-decimal space-y-1.5 pl-5">
              <li>
                Go to{" "}
                <a
                  href="https://dash.cloudflare.com/profile/api-tokens"
                  target="_blank"
                  rel="noopener noreferrer"
                  className={LINK}
                >
                  Cloudflare → API Tokens
                </a>
              </li>
              <li>Create a token with the permissions you need (e.g., Workers, Pages)</li>
              <li>
                Add it to your <code className={CODE}>~/.zshrc</code>:
              </li>
            </ol>
            <CodeBlock
              code={`export CLOUDFLARE_API_TOKEN="your-token-here"\nexport CLOUDFLARE_ACCOUNT_ID="your-account-id"`}
              language="bash"
            />
            <p>
              Then run <code className={CODE}>source ~/.zshrc</code> or start a new shell.
            </p>
          </div>
        </DetailsSection>
      );
    case "supabase":
      return (
        <DetailsSection summary="Supabase: create an access token first" className="border-y-0">
          <div className={body}>
            <ol className="list-decimal space-y-1.5 pl-5">
              <li>
                Go to{" "}
                <a
                  href="https://supabase.com/dashboard/account/tokens"
                  target="_blank"
                  rel="noopener noreferrer"
                  className={LINK}
                >
                  Supabase → Access Tokens
                </a>
              </li>
              <li>
                Create a token, then add it to <code className={CODE}>~/.zshrc</code>:
              </li>
            </ol>
            <CodeBlock code={`export SUPABASE_ACCESS_TOKEN="your-token-here"`} language="bash" />
          </div>
        </DetailsSection>
      );
    case "vercel":
      return (
        <DetailsSection summary="Vercel: approve the login on your laptop" className="border-y-0">
          <div className={body}>
            <ol className="list-decimal space-y-1.5 pl-5">
              <li>
                Run <code className={CODE}>vercel login</code> on the VPS
              </li>
              <li>Open the device-login URL on your laptop and approve the prompt</li>
              <li>
                If you need automation or CI auth, export <code className={CODE}>VERCEL_TOKEN</code>{" "}
                instead of using the interactive flow
              </li>
            </ol>
          </div>
        </DetailsSection>
      );
    default:
      return null;
  }
}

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

  if (!ready || vpsIP === null) {
    return <StepLoading />;
  }

  if (!reinstallCommand) {
    return (
      <AlertCard variant="error" title="Status check blocked">
        <p>
          The current host, installation choices, or reviewed command cannot be validated. No
          recovery or authentication commands are available.
        </p>
        <Link
          href={withCurrentSearch("/wizard/run-installer")}
          className={`inline-flex min-h-11 items-center ${LINK}`}
        >
          Return to Run Installer and review the selected installation
        </Link>
      </AlertCard>
    );
  }

  return (
    <div className="space-y-10">
      <StepHeader
        step={12}
        time="about 1 minute"
        lead={
          <>
            Verify that everything installed correctly on your <Jargon term="vps">VPS</Jargon>.
          </>
        }
      >
        Agent Flywheel status check
      </StepHeader>

      {/* Doctor command */}
      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>Run the doctor command</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            Use the terminal that is connected to your VPS, not one on your laptop. Its prompt
            should start with <code className={CODE}>{promptPrefix}</code>.
          </p>
        </div>
        {missingPrerequisites.length > 0 && (
          <AlertCard variant="warning" title="Missing setup tools on a fresh VPS?">
            <p>
              This selection does not install {missingPrerequisites.join(", ")}. If the SSH account
              or <code className={CODE}>acfs doctor</code> is unavailable, return to Run Installer
              and explicitly include the guided setup modules. Review and run that updated command,
              reconnect, then run Doctor here.
            </p>
            <p className="mt-2">
              On an existing ACFS host, you can use the working Doctor already installed. You still
              need to run it for this exact installation and review its results below.
            </p>
            <Link
              href={withCurrentSearch("/wizard/run-installer")}
              className={`inline-flex min-h-11 items-center ${LINK}`}
            >
              Review the required setup modules
            </Link>
          </AlertCard>
        )}
        <CommandCard
          command={DOCTOR_COMMAND}
          description="Run Agent Flywheel health check"
          runLocation="vps"
          showCheckbox={Boolean(activeCheckpoint)}
          checkboxLabel="I ran acfs doctor for this installation and reviewed the results"
          completedLabel="Doctor run acknowledged for this installation"
          persistKey={activeCheckpoint?.persistKey}
          checkboxId="flywheel-doctor"
        />
        {!activeCheckpoint && (
          <p role={hashFailed ? "alert" : "status"} className="text-sm text-muted-foreground">
            {hashFailed
              ? "Secure browser hashing failed. The command remains available, but completion is blocked; reload in a browser with Web Crypto support."
              : "Binding the acknowledgement to this host and exact installation…"}
          </p>
        )}

        {/* Expected output */}
        <OutputPreview title="How to read the report">
          <div className="space-y-1">
            <p className="text-muted-foreground">Agent Flywheel Doctor - System Health Check</p>
            <p className="text-muted-foreground">{"=".repeat(32)}</p>
            <p className="text-green">✔ A passing check reports what worked on the VPS.</p>
            <p className="text-destructive">
              ✘ Investigate failures affecting your selected modules.
            </p>
          </div>
        </OutputPreview>
        <div className="max-w-[68ch] space-y-2 text-sm leading-relaxed text-muted-foreground">
          <p>
            <strong className="text-foreground">Something not working?</strong>{" "}
            {selectedModules.has("shell.omz") ? (
              <>
                Try running <code className={CODE}>source ~/.zshrc</code> to reload your shell
                config, then try the doctor again.
              </>
            ) : (
              <>
                Open a fresh login shell as the configured user and check the installation log. A
                missing tool outside your selection is not permission to install everything.
              </>
            )}
          </p>
          <p>
            This page knows your selected plan, not what succeeded remotely; it does not collect or
            verify results from your VPS. The doctor may report tools outside a narrow selection, so
            compare its findings with the selected modules below.
          </p>
        </div>
      </section>

      {/* If the terminal is not where it should be */}
      <div>
        <DetailsSection summary="Not connected to your VPS? Reconnect first">
          <div className="space-y-3 text-sm leading-relaxed text-muted-foreground">
            <p>If you&apos;re in PowerShell or Terminal on your laptop, run your SSH command:</p>
            <CommandCard
              command={reconnectCommand}
              windowsCommand={reconnectWindowsCommand}
              runLocation="local"
            />
            <p>
              Once you see <code className={CODE}>{promptPrefix}</code> in your prompt, you&apos;re
              ready.
            </p>
          </div>
        </DetailsSection>
        <WhereAmICheck className="border-t-0" />
        <DetailsSection
          summary={`Selected installation: ${selectedPlan?.selectedCount} modules`}
          className="border-t-0"
        >
          <p className="font-mono text-[0.8125rem] leading-relaxed text-muted-foreground [overflow-wrap:anywhere]">
            {[...selectedModules].join(", ") || "No modules selected."}
          </p>
          {selectedPlan?.warnings.map((warning, index) => (
            <p key={index} className="mt-2 text-sm text-muted-foreground">
              {warning}
            </p>
          ))}
        </DetailsSection>
      </div>

      {/* Quick spot checks */}
      {quickChecks.length > 0 && (
        <section>
          <h2 className={STEP_HEADING}>Quick spot checks</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            These commands cover tools in your selected plan, including dependencies. Each one
            should print a version number or a path.
          </p>
          <div className="mt-4 grid gap-3 lg:grid-cols-2">
            {quickChecks.map((check) => (
              <CommandCard
                key={check.moduleId}
                command={check.command}
                description={check.tool}
                runLocation="vps"
              />
            ))}
          </div>
        </section>
      )}

      {/* Authenticate your services */}
      {selectedServices.length > 0 || additionalAgentSignIns.length > 0 ? (
        <section className="space-y-8">
          <div>
            <h2 className={STEP_HEADING}>Sign in to your tools</h2>
            <p className="mt-2 max-w-[62ch] text-muted-foreground">
              Your VPS doesn&apos;t have a web browser, so signing in happens in two places:
            </p>
            <ol className="mt-3 max-w-[62ch] list-decimal space-y-1.5 pl-5 text-muted-foreground">
              <li>On the VPS, run the login command below for a tool you intend to use.</li>
              <li>
                Agent CLIs usually print a URL or device code. Open it in the browser on your
                laptop. Cloud CLIs may instead ask for an access token, which you create there.
              </li>
              <li>Return to your terminal and finish the prompt.</li>
            </ol>
            <p className="mt-3 max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
              If you see &quot;Opening browser...&quot; but nothing happens, that&apos;s normal.
              Open the URL manually on your laptop.
            </p>
          </div>

          <div className="border-y border-border py-5 text-sm leading-relaxed text-muted-foreground">
            <p className="font-semibold text-foreground">
              You don&apos;t need to log into everything right now
            </p>
            <p className="mt-1">Start with the selected tools you need now:</p>
            <ul className="mt-1 flex flex-wrap gap-x-5 gap-y-1 text-foreground">
              {selectedServices.map((service) => (
                <li key={service.id}>{service.name}</li>
              ))}
              {additionalAgentSignIns.map((agent) => (
                <li key={agent.moduleId}>{agent.displayName}</li>
              ))}
            </ul>
            <p className="mt-3 max-w-[68ch]">
              Only the doctor checkbox is required to continue. The login checkboxes below are
              optional notes for the tools you decide to authenticate now. They do not verify a
              login, and skipping one does not change the installation plan.
            </p>
          </div>

          {/* Auth commands grouped by category */}
          {(["devtools", "agent", "access", "cloud"] as const).map((category) => {
            const services = authServices[category];
            const agents = category === "agent" ? additionalAgentSignIns : [];
            if (services.length === 0 && agents.length === 0) return null;

            return (
              <div key={category} className="space-y-3">
                <h3 className="font-mono text-base font-bold tracking-tight text-foreground">
                  {CATEGORY_NAMES[category]}
                </h3>
                {services.map((service) => (
                  <div key={service.id}>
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
                    <HeadlessNote
                      serviceId={service.id}
                      tunnelCommand={codexTunnelCommand}
                      tunnelWindowsCommand={codexTunnelWindowsCommand}
                    />
                  </div>
                ))}
                {agents.map((agent) => (
                  <div key={agent.moduleId} className="mt-6 space-y-3 border-t border-border pt-5">
                    <div>
                      <h4 className="flex flex-wrap items-baseline gap-x-3 font-semibold text-foreground">
                        {agent.displayName}
                        {agent.status === "legacy" && (
                          <span className="text-sm font-medium text-amber">Legacy</span>
                        )}
                      </h4>
                      <p className="mt-1 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
                        {agent.summary}
                      </p>
                      <a
                        href={agent.docsUrl}
                        target="_blank"
                        rel="noopener noreferrer"
                        className={`inline-flex min-h-11 items-center text-sm ${LINK}`}
                      >
                        {agent.displayName} documentation
                      </a>
                    </div>
                    {/<[^>]+>/.test(agent.auth) ? (
                      <div className="space-y-3 text-sm leading-relaxed text-muted-foreground">
                        <p className="max-w-[68ch]">
                          Choose your provider in the agent&apos;s documentation, then replace the
                          placeholder before running this command on the VPS. The angle brackets are
                          not part of the command.
                        </p>
                        <pre className="dark overflow-x-auto rounded-lg border border-border bg-background p-4 font-mono text-foreground">
                          <code>{agent.auth}</code>
                        </pre>
                      </div>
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
          <p className="max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
            Only services from the selected modules are shown. Credentials belong in each
            tool&apos;s normal login flow, never in a shared team profile.
          </p>
        </section>
      ) : (
        <p className="text-sm text-muted-foreground">
          No service sign-ins are mapped to this selected installation.
        </p>
      )}

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="What is the 'doctor' command?">
            <p>
              It is a health checkup for your VPS. A doctor checks your heart, lungs, and reflexes;
              this command checks that all the software tools were installed correctly.
            </p>
            <p className="mt-3">
              It goes through a list of tools (programming languages, coding assistants, utilities)
              and reports which ones are working and which ones might have problems.
            </p>
          </GuideExplain>

          <GuideSection title="Running the doctor, step by step">
            <div className="space-y-5">
              <GuideStep number={1} title="Make sure you're connected to your VPS">
                Your terminal should show <code className={CODE}>{promptPrefix}</code> at the
                beginning of your prompt. If it shows your laptop&apos;s name, you need to SSH in
                first.
              </GuideStep>

              <GuideStep number={2} title="Copy the doctor command">
                Click Copy, on the right side of the first command box above.
              </GuideStep>

              <GuideStep number={3} title="Paste and run">
                Paste the command in your terminal and press <kbd className={CODE}>Enter</kbd>.
              </GuideStep>

              <GuideStep number={4} title="Read the results">
                You&apos;ll see a list with checkmarks (✔) or X marks (✘):
                <ul className="mt-2 space-y-1">
                  <li>
                    <span className="text-green">✔ Green checkmark</span>: working correctly
                  </li>
                  <li>
                    <span className="text-destructive">✘ Red X</span>: something needs attention
                  </li>
                </ul>
              </GuideStep>
            </div>
          </GuideSection>

          {quickChecks.length > 0 && (
            <GuideSection title="What the quick spot checks do">
              <p>They are simple commands you can run to double-check specific tools:</p>
              <ul className="mt-3 space-y-2">
                {quickChecks.map((check) => (
                  <li key={check.moduleId}>
                    <code className={CODE}>{check.command}</code> checks that {check.tool} is
                    installed. Read the actual terminal output.
                  </li>
                ))}
              </ul>
            </GuideSection>
          )}

          <GuideSection title="What if something failed?">
            <div className="space-y-6">
              {selectedModules.has("shell.omz") && (
                <div className="space-y-3">
                  <p>
                    <strong>&quot;Command not found&quot;.</strong> This usually means your shell
                    config hasn&apos;t loaded yet. Run this command to reload it, then try the
                    doctor command again.
                  </p>
                  <CommandCard command="source ~/.zshrc" runLocation="vps" />
                </div>
              )}

              <div className="space-y-3">
                <p>
                  <strong>A specific tool shows ✘.</strong> Inspect the log first and wait for any
                  active install or upgrade to finish. Then retry this exact selection in the
                  intended VPS root shell, following any resume instructions from the log. This
                  command does not add excluded modules:
                </p>
                <CommandCard command={reinstallCommand} runLocation="vps" />
              </div>

              <p>
                <strong>Nothing works at all.</strong> Make sure you&apos;re connected as the{" "}
                <code className={CODE}>{effectiveSSHUsername}</code> user (not root). The installer
                set up tools for that configured account specifically.
              </p>
            </div>
          </GuideSection>

          {selectedServices.length > 0 && (
            <GuideSection title="Signing in to your services">
              <p>
                The services you signed up for need to be connected to your VPS. Some tools open a
                browser flow on your laptop, while others use device-code auth or access tokens that
                work cleanly on a headless VPS.
              </p>
              <div className="mt-4 space-y-5">
                <GuideStep number={1} title="Run the login command">
                  Use a command from the selected service list above after verifying that CLI is
                  installed. Excluded services are not prerequisites for continuing.
                </GuideStep>

                <GuideStep number={2} title="Finish the matching auth flow">
                  Follow the instructions for that specific tool. You might open a URL in your
                  laptop&apos;s browser, complete a device-code flow, or supply a provider token
                  through its documented login method. Do not paste credentials into this page or a
                  team profile.
                </GuideStep>

                <GuideStep number={3} title="Return to the terminal">
                  Once you&apos;ve logged in, the terminal will confirm the connection. If you
                  authenticate optional tools now, use their checkboxes as notes. They do not block
                  the final step.
                </GuideStep>
              </div>
            </GuideSection>
          )}

          <GuideTip>
            Review failures and warnings against the selected installation. Once the tools you need
            are working, acknowledge this doctor run and continue. The browser does not inspect the
            remote report or certify its results.
          </GuideTip>

          <GuideCaution>
            <strong>If you see many red X marks,</strong> don&apos;t continue yet. Try the
            troubleshooting steps above, or re-run the installer. If problems persist, you can ask
            for help in the project&apos;s GitHub issues.
          </GuideCaution>

          <div className="space-y-2 text-base leading-relaxed text-muted-foreground">
            <p>
              New to this environment? The{" "}
              <Link href="/learn/welcome" className={LINK}>
                Welcome lesson
              </Link>{" "}
              explains what you now have.
            </p>
            <p>
              Ready for the full workflow? The{" "}
              <Link href="/learn/flywheel-loop" className={LINK}>
                Flywheel Loop lesson
              </Link>{" "}
              connects all the tools.
            </p>
          </div>
        </div>
      </SimplerGuide>

      {/* Continue button */}
      <div className="flex flex-col gap-4 sm:items-end">
        {!doctorConfirmed && (
          <p className="text-sm text-muted-foreground">
            Check off the doctor command above to unlock the final step.
          </p>
        )}
        <Button
          ref={forwardCtaRef}
          data-wizard-primary-cta
          onClick={handleContinue}
          disabled={isNavigating || !doctorConfirmed}
          size="lg"
          className="w-full sm:w-auto"
          disableMotion
        >
          {isNavigating ? "Loading…" : "Everything looks good!"}
        </Button>
      </div>
    </div>
  );
}
