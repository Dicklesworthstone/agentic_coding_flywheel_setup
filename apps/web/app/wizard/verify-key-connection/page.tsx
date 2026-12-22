"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { DetailsSection } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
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
import { Code, INLINE_LINK } from "@/components/wizard/inline";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { buildKeyRepairCommands, buildSshKeyLoginCommands } from "@/lib/commandBuilder";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { useSSHUsername, useVPSIP } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete, useWizardForwardNav } from "@/lib/wizardSteps";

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
    return <StepLoading />;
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
    <div className="space-y-10">
      <StepHeader
        step={11}
        time="about 1 minute"
        lead={
          <>
            Check that the installer set up your <Jargon term="ssh">SSH</Jargon> key correctly, so
            you never need the password again.
          </>
        }
      >
        Verify <span className="whitespace-nowrap">key-based</span> connection
      </StepHeader>

      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>1. Disconnect</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            Exit your current SSH session to return to your local terminal.
          </p>
        </div>
        <CommandCard command="exit" description="Close the current session" runLocation="vps" />
      </section>

      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>2. Reconnect using your SSH key</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            Connect without a password prompt, using the key you generated earlier.
          </p>
        </div>
        <CommandCard
          command={sshKeyCommand}
          windowsCommand={sshKeyCommandWindows}
          description="Key-based login (no password)"
          runLocation="local"
          showCheckbox
          persistKey="verify-key-connection"
        />

        {/* Success indicator */}
        <div>
          <h3 className="text-sm font-semibold text-foreground">You&apos;ll know it worked when</h3>
          <ul className="mt-2 list-disc space-y-1.5 pl-5 text-muted-foreground marker:text-green">
            <li>You were not asked for a password</li>
            <li>
              Your prompt shows <Code>{userPrompt}vps:~$</Code>
            </li>
          </ul>
        </div>
      </section>

      {/* Troubleshooting */}
      <section>
        <h2 className="font-mono text-base font-bold tracking-tight text-foreground">
          If something goes wrong
        </h2>
        <div className="mt-3">
          <DetailsSection summary="It still asks for a password">
            <div className="space-y-4 text-sm leading-relaxed text-muted-foreground">
              <div className="space-y-3">
                <p className="max-w-[68ch]">
                  If you can still sign in as {effectiveUsername}, copy your local ACFS public key
                  into that account:
                </p>
                <CommandCard {...keyRepair.user} />
                <p>
                  This uses the {effectiveUsername} account and does not ask for the VPS root
                  password.
                </p>
              </div>
              <div className="space-y-3 pt-2">
                <p>If that cannot connect, use the root fallback:</p>
                <CommandCard {...keyRepair.root} />
                <p className="max-w-[68ch]">
                  This asks for the VPS root password once. ACFS skips exact duplicate public key
                  lines on reruns.
                </p>
              </div>
            </div>
          </DetailsSection>
          <DetailsSection summary="Permission denied (publickey)">
            <div className="space-y-3 text-sm leading-relaxed text-muted-foreground">
              <p>Your key file permissions may be too open. Fix with:</p>
              <CommandCard command="chmod 600 ~/.ssh/acfs_ed25519" runLocation="local" />
            </div>
          </DetailsSection>
          <DetailsSection summary="Connection refused">
            <p className="text-sm leading-relaxed text-muted-foreground">
              Your VPS might still be rebooting. Wait 1-2 minutes and try again.
            </p>
          </DetailsSection>
        </div>
      </section>

      {/* Windows Terminal tip */}
      <p className="max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
        <Link
          href={withCurrentSearch("/wizard/windows-terminal-setup?from=verify-key-connection")}
          className={INLINE_LINK}
        >
          Windows user? Set up one-click VPS access
        </Link>
        . It creates a Windows Terminal profile that connects to your VPS with a single click.
      </p>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="key-based authentication">
            Instead of typing a password, your computer proves it has a secret key that matches the
            public key stored on your VPS. It&apos;s faster and more secure than passwords.
          </GuideExplain>

          <GuideSection title="Step by step">
            <div className="space-y-5">
              <GuideStep number={1} title="Exit the current session">
                Type <Code>exit</Code> and press Enter to return to your local terminal.
              </GuideStep>

              <GuideStep number={2} title="Reconnect with your key">
                Paste the SSH command above (the one with <Code>-i</Code>) and press Enter. You
                should not be asked for a password.
              </GuideStep>

              <GuideStep number={3} title="Confirm the prompt">
                Look for <Code>{userPrompt}</Code> and a <Code>$</Code> at the end.
              </GuideStep>
            </div>
          </GuideSection>

          <GuideTip>
            If you see a password prompt, stop and fix it now. It saves you login trouble later.
          </GuideTip>

          <GuideCaution>
            <strong>Using a different key?</strong> Make sure you&apos;re pointing to the same key
            you created earlier: <Code>~/.ssh/acfs_ed25519</Code>.
          </GuideCaution>
        </div>
      </SimplerGuide>

      {/* Continue button */}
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
          {isNavigating ? "Loading…" : "My key works, continue"}
        </Button>
      </div>
    </div>
  );
}
