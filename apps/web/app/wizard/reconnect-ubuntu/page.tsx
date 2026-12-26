"use client";

import { ArrowRight, RefreshCw } from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { DetailsSection } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { Spectrum } from "@/components/home/spectrum";
import { PageLink as Link } from "@/components/page-link";
import { GuideSection, GuideStep, SimplerGuide } from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { ExistingServerReconnect } from "@/components/wizard/existing-server-reconnect";
import { StepHeading, StepPage } from "@/components/wizard/step-heading";
import { ReconnectUbuntuHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { buildKeyRepairCommands, buildSshKeyLoginCommands } from "@/lib/sshCommands";
import { EXISTING_VPS, useCreateVPSChecklist, useSSHUsername, useVPSIP } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";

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
    return (
      <div className="flex items-center justify-center py-12">
        <RefreshCw className="h-8 w-8 animate-spin text-muted-foreground" />
      </div>
    );
  }

  const effectiveUsername = sshUsername.trim() || "ubuntu";
  const continueButton = (
    <Button
      ref={forwardCtaRef}
      data-wizard-primary-cta
      onClick={handleContinue}
      disabled={isNavigating}
      size="xl"
      className="max-sm:w-full"
      disableMotion
    >
      {isNavigating ? "Loading..." : forwardLabel}
      <ArrowRight className="size-5" />
    </Button>
  );

  if (checklist.includes(EXISTING_VPS)) {
    return (
      <StepPage
        heading={
          <StepHeading
            title={
              <>
                Reconnect to your <Spectrum>existing VPS</Spectrum>
              </>
            }
            time="About 1 minute"
          >
            From now on you log in as your ACFS user, with the key you made in step 3.
          </StepHeading>
        }
      >
        <ExistingServerReconnect username={effectiveUsername} host={vpsIP} />
        {continueButton}
      </StepPage>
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
    <StepPage heading={<ReconnectUbuntuHeading username={effectiveUsername} />}>
      <button type="button" className={`${styles.choice} w-full`} onClick={handleSkip} disabled={isNavigating}>
        <span>
          <strong>Skip, I&apos;m already {effectiveUsername}</strong>
          <small>
            If your prompt says <code>{userPrompt}</code>, there&apos;s nothing to do here.
          </small>
        </span>
        <ArrowRight aria-hidden="true" />
      </button>

      <section className={styles.section}>
        <h2>
          <b>1</b>Leave the root session
        </h2>
        <p>
          If your prompt says <code>root@</code>, type <code>exit</code> to close the connection. You&apos;re
          back on your own computer then.
        </p>
        <CommandCard command="exit" description="Close root session" runLocation="vps" />
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Come back as {effectiveUsername}
        </h2>
        <p>
          The <code>-i</code> in this command points to your SSH key, and the installer has told the server to
          accept it. So you should be in right away, <strong>without typing a password</strong>.
        </p>
        <CommandCard
          command={sshCommand}
          windowsCommand={sshCommandWindows}
          description={`Reconnect as ${effectiveUsername}`}
          runLocation="local"
          showCheckbox
          persistKey="reconnect-ubuntu"
        />
        <p>
          It worked if your prompt says <code>{userPrompt}</code> instead of <code>root@</code>. It also looks a
          lot more colorful now: that&apos;s powerlevel10k, which the installer set up for you. It shows the
          name on the right side of the window.
        </p>
      </section>

      <section className={styles.section}>
        <h2>If it doesn&apos;t work</h2>
        <div>
          <DetailsSection summary="It says Permission denied, or asks for a password">
            <div className={`${styles.text} space-y-4`}>
              <p>That means one of two things:</p>
              <ul className="list-disc space-y-2 pl-5">
                <li>
                  <strong>The installer didn&apos;t finish.</strong> It has to complete successfully before the
                  server knows your key.
                </li>
                <li>
                  <strong>You&apos;re using the wrong credentials.</strong> <code>{effectiveUsername}</code> logs
                  in with your SSH key, not with the root password.
                </li>
              </ul>
              <p>
                If you can still sign in as {effectiveUsername} some other way, copy your key into that account.
                This doesn&apos;t ask for the VPS root password:
              </p>
              <CommandCard {...keyRepair.user} />
              <p>If that can&apos;t connect, go through root. This asks for the VPS root password once:</p>
              <CommandCard {...keyRepair.root} />
              <p>Then try the command in part 2 again.</p>
            </div>
          </DetailsSection>
          <DetailsSection summary="It asks me about fonts and what my prompt should look like">
            <p className={styles.text}>
              That&apos;s the Powerlevel10k configuration wizard. Press <kbd>q</kbd> to quit and keep the
              defaults, which is what I&apos;d do for now. When you want to change how your prompt looks, run{" "}
              <code>p10k configure</code>.
            </p>
          </DetailsSection>
        </div>
      </section>

      <SimplerGuide>
        <GuideSection title="Why not stay root?">
          <p>
            Root is the super-admin account, and it can break anything. For everyday work I want you in a normal
            account, so that a routine command can&apos;t do much harm.
          </p>
          <p className="mt-3">
            It&apos;s also nicer. The installer set up the good things, like the colorful prompt, for{" "}
            {effectiveUsername}.
          </p>
        </GuideSection>

        <GuideSection title="Which user am I?">
          <p className="mb-4">Look at your prompt, the text in front of the cursor:</p>
          <dl className={styles.facts}>
            <div>
              <dt>
                <code>root@vps:~#</code>
              </dt>
              <dd>You&apos;re root. A plain prompt for root ends with #.</dd>
            </div>
            <div>
              <dt>
                <code>{userPrompt}vps:~$</code>
              </dt>
              <dd>You&apos;re {effectiveUsername}. A plain prompt for a normal user ends with $.</dd>
            </div>
          </dl>
          <p className="mt-4">
            Still not sure? Type <code>whoami</code> and press <kbd>Enter</kbd>. The answer is the user
            you&apos;re logged in as.
          </p>
        </GuideSection>

        <GuideSection title="Switch, one thing at a time">
          <div className="space-y-6">
            <GuideStep number={1} title="Disconnect">
              Type <code>exit</code> and press <kbd>Enter</kbd>. That closes your connection to the VPS.
            </GuideStep>
            <GuideStep number={2} title={`Connect as ${effectiveUsername}`}>
              Copy the command in part 2, paste it into the same window, and press <kbd>Enter</kbd>.
            </GuideStep>
            <GuideStep number={3} title="Check who you are">
              Look for <code>{userPrompt}</code> in the prompt.
            </GuideStep>
          </div>
        </GuideSection>

        <Link href="/learn/linux-basics" className={styles.choice}>
          <span>
            <strong>New to Linux?</strong>
            <small>My lesson on the basics shows you around the filesystem.</small>
          </span>
          <ArrowRight aria-hidden="true" />
        </Link>
      </SimplerGuide>

      {continueButton}
    </StepPage>
  );
}
