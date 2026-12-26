"use client";

import { ArrowRight, KeyRound, Terminal } from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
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
import { StepPage } from "@/components/wizard/step-heading";
import { VerifyKeyConnectionHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import {
  buildKeyRepairCommands,
  buildSshKeyLoginCommands,
  SSH_KEY_PERMISSIONS_COMMAND,
  SSH_KEY_PERMISSIONS_WINDOWS_COMMAND,
} from "@/lib/sshCommands";
import { useSSHUsername, useVPSIP } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";

export default function VerifyKeyConnectionPage() {
  const router = useRouter();
  const [vpsIP, , vpsIPLoaded] = useVPSIP();
  const [sshUsername, , sshUsernameLoaded] = useSSHUsername();
  const [isNavigating, setIsNavigating] = useState(false);
  const ready = vpsIPLoaded && sshUsernameLoaded;

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "verify_key_connection",
    stepNumber: 11,
    stepTitle: "Verify Key Connection",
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
    markStepComplete(11);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/status-check"));
  }, [router, markComplete]);

  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: isNavigating,
    loading: isNavigating,
    label: "My key works, continue",
  });

  if (!ready || !vpsIP) {
    return (
      <div className="flex items-center justify-center py-12">
        <KeyRound className="h-8 w-8 animate-pulse text-muted-foreground" />
      </div>
    );
  }

  const effectiveUsername = sshUsername.trim() || "ubuntu";
  const userPrompt = `${effectiveUsername}@`;
  // Both shell dialects come from the command builder: the Windows form is
  // the PowerShell spelling ($HOME), never the %USERPROFILE% form that only
  // works inside a Windows Terminal profile.
  const { command: sshKeyCommand, windowsCommand: sshKeyCommandWindows } = buildSshKeyLoginCommands(
    effectiveUsername,
    vpsIP,
  );
  const keyRepair = buildKeyRepairCommands(effectiveUsername, vpsIP);

  return (
    <StepPage heading={<VerifyKeyConnectionHeading />}>
      <section className={styles.section}>
        <h2>
          <b>1</b>Disconnect
        </h2>
        <p>Leave your server, so that you&apos;re back on your own computer.</p>
        <CommandCard command="exit" description="Close the current session" runLocation="vps" />
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Come back in with your key
        </h2>
        <p>This is how you&apos;ll connect from now on.</p>
        <CommandCard
          command={sshKeyCommand}
          windowsCommand={sshKeyCommandWindows}
          description="Key-based login (no password)"
          runLocation="local"
          showCheckbox
          persistKey="verify-key-connection"
        />
        <OutputPreview title="It works if nothing asked for a password, and you see your user name again:">
          <p>
            <span className="text-green">{userPrompt}vps:~$</span>
          </p>
        </OutputPreview>
      </section>

      <Link
        href={withCurrentSearch("/wizard/windows-terminal-setup?from=verify-key-connection")}
        className={styles.choice}
      >
        <span className={styles.choiceIcon}>
          <Terminal aria-hidden="true" />
        </span>
        <span>
          <strong>Windows user? Set up one-click VPS access</strong>
          <small>Give Windows Terminal a profile for your server. It takes about 3 minutes.</small>
        </span>
        <ArrowRight aria-hidden="true" />
      </Link>

      <section className={styles.section}>
        <h2>If it doesn&apos;t work</h2>
        <div>
          <DetailsSection summary="It still asks for a password">
            <div className="space-y-4">
              <p>
                Then your server doesn&apos;t have your public key yet. If you can still sign in as{" "}
                {effectiveUsername}, copy it there with this. It doesn&apos;t need the root password.
              </p>
              <CommandCard {...keyRepair.user} />
              <p>
                If that can&apos;t connect, go through root. It asks for the root password of your VPS once.
                If the key is there already, it isn&apos;t added a second time.
              </p>
              <CommandCard {...keyRepair.root} />
            </div>
          </DetailsSection>
          <DetailsSection summary="Permission denied (publickey)">
            <div className="space-y-4">
              <p>Other people on your computer may be able to read your key file, and SSH refuses that. Fix it with:</p>
              <CommandCard
                command={SSH_KEY_PERMISSIONS_COMMAND}
                windowsCommand={SSH_KEY_PERMISSIONS_WINDOWS_COMMAND}
                runLocation="local"
              />
            </div>
          </DetailsSection>
          <DetailsSection summary="Connection refused">
            <p>Your server is probably still starting up again. Wait a minute or two and try once more.</p>
          </DetailsSection>
        </div>
      </section>

      <SimplerGuide>
        <GuideExplain term="key-based login">
          <p>
            Your server has your public key, the lock. Your computer has the private key that fits it. When
            you connect, your computer shows that it has the right one, and you&apos;re in. That&apos;s faster
            than a password, and much harder to break into.
          </p>
        </GuideExplain>

        <GuideSection title="One thing at a time">
          <div className="space-y-6">
            <GuideStep number={1} title="Leave the server">
              Type <code>exit</code> and press <kbd>Enter</kbd>.
            </GuideStep>
            <GuideStep number={2} title="Connect with your key">
              Copy the SSH command from part 2, the one with <code>-i</code> in it. Paste it and press{" "}
              <kbd>Enter</kbd>. Nothing should ask you for a password.
            </GuideStep>
            <GuideStep number={3} title="Look at the prompt">
              It has <code>{userPrompt}</code> in it, and a <code>$</code> at the end.
            </GuideStep>
          </div>
        </GuideSection>

        <GuideTip>
          If it does ask for a password, fix that now. It takes a minute here, and saves you a lot of trouble
          later.
        </GuideTip>

        <GuideCaution>
          Do you have more than one key? The one from step 3 is <code>~/.ssh/acfs_ed25519</code>.
        </GuideCaution>
      </SimplerGuide>

      <Button
        ref={forwardCtaRef}
        data-wizard-primary-cta
        onClick={handleContinue}
        disabled={isNavigating}
        size="xl"
        className="max-sm:w-full"
        disableMotion
      >
        {isNavigating ? "Loading..." : "My key works, continue"}
        <ArrowRight className="size-5" />
      </Button>
    </StepPage>
  );
}
