"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { DetailsSection } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { Jargon } from "@/components/jargon";
import {
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { ExistingServerReconnect } from "@/components/wizard/existing-server-reconnect";
import { Code, INLINE_LINK, Kbd } from "@/components/wizard/inline";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import {
  buildKeyRepairCommands,
  buildSshKeyLoginCommands,
  SSH_KEY_PATH_WINDOWS_POWERSHELL,
} from "@/lib/commandBuilder";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { EXISTING_VPS, useCreateVPSChecklist, useSSHUsername, useVPSIP } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete, useWizardForwardNav } from "@/lib/wizardSteps";

export default function ReconnectUbuntuPage() {
  const router = useRouter();
  const [vpsIP, , vpsIPLoaded] = useVPSIP();
  const [sshUsername, , sshUsernameLoaded] = useSSHUsername();
  const [isNavigating, setIsNavigating] = useState(false);
  const [checklist, , checklistLoaded] = useCreateVPSChecklist();
  const ready = vpsIPLoaded && sshUsernameLoaded && checklistLoaded;

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "reconnect_ubuntu",
    stepNumber: 10,
    stepTitle: "Reconnect as Ubuntu",
  });

  // Redirect if no VPS IP (after hydration)
  useEffect(() => {
    if (!ready) return;
    if (vpsIP === null) {
      // replace, not push: a redirect must not leave a Back-button loop.
      router.replace(withCurrentSearch("/wizard/create-vps"));
    }
  }, [ready, vpsIP, router]);

  const handleContinue = useCallback(() => {
    markComplete();
    markStepComplete(10);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/verify-key-connection"));
  }, [router, markComplete]);

  const handleSkip = useCallback(() => {
    markComplete({ skipped: true });
    markStepComplete(10);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/verify-key-connection"));
  }, [router, markComplete]);

  const forwardLabel = `I'm connected as ${sshUsername.trim() || "ubuntu"}`;
  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: isNavigating,
    loading: isNavigating,
    label: forwardLabel,
  });

  if (!ready || !vpsIP) {
    return <StepLoading />;
  }

  const effectiveUsername = sshUsername.trim() || "ubuntu";
  const continueButton = (
    <div className="flex justify-end">
      <Button
        ref={forwardCtaRef}
        data-wizard-primary-cta
        onClick={handleContinue}
        disabled={isNavigating}
        size="lg"
        className="w-full sm:w-auto"
        disableMotion
      >
        {isNavigating ? "Loading…" : forwardLabel}
      </Button>
    </div>
  );

  if (checklist.includes(EXISTING_VPS)) {
    return (
      <div className="space-y-10">
        <StepHeader
          step={10}
          time="about 1 minute"
          lead={
            <>
              Before you close the admin session you already have, check that the new{" "}
              <Code>{effectiveUsername}</Code> login works.
            </>
          }
        >
          Reconnect to your existing VPS
        </StepHeader>
        <ExistingServerReconnect username={effectiveUsername} host={vpsIP} />
        {continueButton}
      </div>
    );
  }
  const userPrompt = `${effectiveUsername}@`;
  // Both shell dialects come from the command builder: the Windows form is
  // the PowerShell spelling ($HOME), never the %USERPROFILE% form that only
  // works inside a Windows Terminal profile.
  const { command: sshCommand, windowsCommand: sshCommandWindows } = buildSshKeyLoginCommands(
    effectiveUsername,
    vpsIP,
  );
  const keyRepair = buildKeyRepairCommands(effectiveUsername, vpsIP);

  return (
    <div className="space-y-10">
      <StepHeader
        step={10}
        time="about 1 minute"
        lead={
          <>
            If you ran the installer as <Jargon term="root-user">root</Jargon>, reconnect as your
            normal SSH user, <Code>{effectiveUsername}</Code>, to get the full shell.
          </>
        }
      >
        Reconnect with your SSH user
      </StepHeader>

      {/* Already on the right account? */}
      <div className="flex flex-col gap-4 border-y border-border py-4 sm:flex-row sm:items-center sm:justify-between">
        <p className="min-w-0 text-sm leading-relaxed text-muted-foreground">
          <strong className="text-foreground">Already connected as {effectiveUsername}?</strong> If
          your prompt starts with <Code>{userPrompt}</Code>, you can skip this step.
        </p>
        <Button
          variant="outline"
          className="shrink-0"
          onClick={handleSkip}
          disabled={isNavigating}
          disableMotion
        >
          Skip, I&apos;m already {effectiveUsername}
        </Button>
      </div>

      {/* Reconnect steps */}
      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>1. Close the root session</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            Type this in the terminal that is connected to your VPS. It hangs up and puts you back
            on your own computer.
          </p>
        </div>
        <CommandCard command="exit" description="Close root session" runLocation="vps" />
      </section>

      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>2. Reconnect as {effectiveUsername}</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            This command uses your SSH key instead of a password, so you should connect immediately
            without typing one. The installer set this up for you.
          </p>
        </div>
        <CommandCard
          command={sshCommand}
          windowsCommand={sshCommandWindows}
          description={`Reconnect as ${effectiveUsername}`}
          runLocation="local"
          showCheckbox
          persistKey="reconnect-ubuntu"
        />

        {/* Verification */}
        <div>
          <h3 className="text-sm font-semibold text-foreground">You&apos;ll know it worked when</h3>
          <ul className="mt-2 list-disc space-y-1.5 pl-5 text-muted-foreground marker:text-green">
            <li>
              Your prompt shows <Code>{userPrompt}</Code> (not <Code>root@</Code>)
            </li>
            <li>You see the colorful powerlevel10k prompt</li>
          </ul>
        </div>
      </section>

      {/* Help, in the order it can come up */}
      <div>
        <DetailsSection summary="Permission denied, or it asks for a password">
          <div className="space-y-4 text-sm leading-relaxed text-muted-foreground">
            <p>This means one of two things:</p>
            <ol className="max-w-[68ch] list-decimal space-y-2 pl-5">
              <li>
                <strong className="text-foreground">
                  The SSH key wasn&apos;t set up correctly.
                </strong>{" "}
                The installer needs to complete successfully for this to work.
              </li>
              <li>
                <strong className="text-foreground">
                  You&apos;re using the wrong credentials.
                </strong>{" "}
                Your configured SSH user (<Code>{effectiveUsername}</Code>) uses your SSH key, not
                the root password.
              </li>
            </ol>
            <div className="space-y-3 pt-2">
              <p className="font-semibold text-foreground">
                If you can still sign in as {effectiveUsername}, copy your key into that account
                first
              </p>
              <CommandCard {...keyRepair.user} />
              <p>
                This uses the {effectiveUsername} account and does not ask for the VPS root
                password.
              </p>
            </div>
            <div className="space-y-3 pt-2">
              <p className="font-semibold text-foreground">
                If that cannot connect, use the root fallback
              </p>
              <CommandCard {...keyRepair.root} />
              <p>
                This asks for the VPS root password once. Then retry the SSH command in step 2.
              </p>
            </div>
          </div>
        </DetailsSection>

        <DetailsSection summary="A Powerlevel10k configuration wizard opens">
          <div className="max-w-[68ch] space-y-3 text-sm leading-relaxed text-muted-foreground">
            <p>
              The first time you connect, it may ask about fonts and prompt style. Press{" "}
              <Kbd>q</Kbd> to quit and use defaults (recommended for now), or go through it if you
              want to customize how your prompt looks.
            </p>
            <p>
              You can always run <Code>p10k configure</Code> later.
            </p>
          </div>
        </DetailsSection>

        <DetailsSection summary="What is different about this SSH command?">
          <p className="max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
            The <Code>-i ~/.ssh/acfs_ed25519</Code> part (on Windows,{" "}
            <Code>-i {SSH_KEY_PATH_WINDOWS_POWERSHELL}</Code>) tells SSH to use the key you created
            in step 3. SSH keys are more secure than passwords, and there is nothing to type.
          </p>
        </DetailsSection>
      </div>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="Why reconnect with your SSH user?">
            <p>
              During installation, you may have connected as &quot;root&quot;, the super-admin
              account. Your normal SSH user is better from here on, for two reasons:
            </p>
            <p className="mt-3">
              <strong>Safety.</strong> Day-to-day ACFS work should happen from a non-root login
              whenever possible. That keeps routine commands away from the most dangerous account.
            </p>
            <p className="mt-3">
              <strong>Better experience.</strong> The installer set up special features (like the
              colorful prompt) for your configured SSH user.
            </p>
          </GuideExplain>

          <GuideSection title="How do I know which user I am?">
            <p>Look at your terminal prompt:</p>
            <ul className="mt-2 list-disc space-y-2 pl-5">
              <li>
                <Code>root@vps:~#</Code> means you&apos;re logged in as root (note the{" "}
                <strong>#</strong> symbol)
              </li>
              <li>
                <Code>{userPrompt}vps:~$</Code> means you&apos;re logged in as {effectiveUsername}{" "}
                (note the <strong>$</strong> symbol)
              </li>
            </ul>
          </GuideSection>

          <GuideSection title="Switching users, step by step">
            <div className="space-y-5">
              <GuideStep number={1} title="Disconnect from the current session">
                Type <Code>exit</Code> and press Enter. This closes your connection to the VPS.
              </GuideStep>

              <GuideStep number={2} title={`Connect as ${effectiveUsername}`}>
                Copy and paste the SSH command shown above (the one with <Code>{userPrompt}</Code>)
                and press Enter.
              </GuideStep>

              <GuideStep number={3} title="Verify you're using the right user">
                Your prompt should now show <Code>{userPrompt}</Code> at the beginning. It may also
                be more colorful than before.
              </GuideStep>
            </div>
          </GuideSection>

          <GuideTip>
            If you were already connected as {effectiveUsername}, click &quot;Skip&quot; at the top
            of this page. You don&apos;t need to do anything else here.
          </GuideTip>

          <p className="text-base leading-relaxed text-muted-foreground">
            New to Linux?{" "}
            <Link href="/learn/linux-basics" className={INLINE_LINK}>
              Learn the basics of navigating the filesystem
            </Link>
            .
          </p>
        </div>
      </SimplerGuide>

      {continueButton}
    </div>
  );
}
