"use client";

import { useRouter } from "next/navigation";
import { useCallback, useMemo, useState } from "react";
import { DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { ConnectionCheck } from "@/components/connection-check";
import { Jargon } from "@/components/jargon";
import {
  GuideCaution,
  GuideExplain,
  GuideSection,
  GuideStep,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Code } from "@/components/wizard/inline";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { buildPreflightCommand, formatSshTarget } from "@/lib/commandBuilder";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { useACFSRef, useVPSIP } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { ACFS_RECOMMENDED_UBUNTU } from "@/lib/vpsProviders";
import { markStepComplete, useWizardForwardNav } from "@/lib/wizardSteps";

const TROUBLESHOOTING = [
  {
    title: "'bash' is not recognized / Get-Date error (Windows)",
    fixes: [
      "You're running this on your Windows computer, not on the VPS",
      "First, connect to your VPS with: ssh root@YOUR_VPS_IP",
      "If root login is disabled, use: ssh ubuntu@YOUR_VPS_IP and then run: sudo -i",
      "If sudo asks for a password, use the ubuntu Linux account password, not the VPS root password or provider website password",
      "If you only have the VPS root password, use the provider console or root SSH path instead",
      "Wait until you see 'root@vps:~#' or similar",
      "Then paste the preflight command",
      "The preflight command only works on the Linux VPS, not on Windows",
    ],
  },
  {
    title: "APT is locked by another process",
    fixes: [
      "Wait 1-2 minutes (auto updates often finish quickly)",
      "If it keeps failing, reboot the VPS, reconnect, and rerun preflight",
      "Optional diagnostic: sudo fuser -v /var/lib/dpkg/lock-frontend || true",
    ],
  },
  {
    title: "Cannot reach github.com (network/firewall)",
    fixes: [
      "Check that your VPS has outbound internet access",
      "Retry in a minute (provider networking sometimes lags)",
      "If on a corporate network, check firewall rules",
    ],
  },
  {
    title: "Insufficient disk space",
    fixes: [
      "Upgrade your VPS storage plan (at least 20GB free is required; 40GB+ recommended)",
      "If you just created the VPS, choose a larger disk size",
    ],
  },
  {
    title: "Unsupported architecture",
    fixes: [
      "Use x86_64 or aarch64 VPS images",
      "Most providers default to x86_64 if not specified",
    ],
  },
];

export default function PreflightCheckPage() {
  const router = useRouter();
  const [vpsIP, , vpsIPLoaded] = useVPSIP();
  const [acfsRef, , acfsRefLoaded] = useACFSRef();
  const [ackPassed, setAckPassed] = useState(false);
  const [ackFailed, setAckFailed] = useState(false);
  const [isNavigating, setIsNavigating] = useState(false);
  const ready = vpsIPLoaded && acfsRefLoaded;

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "preflight_check",
    stepNumber: 8,
    stepTitle: "Pre-Flight Check",
  });

  const displayIP = vpsIP || "YOUR_VPS_IP";
  const rootTarget = formatSshTarget("root", displayIP);
  const ubuntuTarget = formatSshTarget("ubuntu", displayIP);
  const preflightCommand = useMemo(() => buildPreflightCommand(acfsRef), [acfsRef]);

  const canContinue = ackPassed || ackFailed;

  const goNext = useCallback(() => {
    markComplete();
    markStepComplete(8);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/run-installer"));
  }, [router, markComplete]);

  const handleContinue = useCallback(() => {
    if (!canContinue) return;
    goNext();
  }, [canContinue, goNext]);

  const handleSkip = useCallback(() => {
    goNext();
  }, [goNext]);

  // Dock "Next" mirrors "Continue to installer"; the advanced skip stays inline.
  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: !canContinue || isNavigating,
    loading: isNavigating,
    label: "Continue to installer",
  });

  if (!ready) {
    return <StepLoading />;
  }

  return (
    <div className="space-y-10">
      <StepHeader
        step={8}
        time="about 1 minute"
        lead={
          <>
            Before installing, confirm that your <Jargon term="vps">VPS</Jargon> is ready. This
            quick scan checks the OS, disk space, network access, and APT locks.
          </>
        }
      >
        Pre-flight check your VPS
      </StepHeader>

      {/* Command */}
      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>Run this command</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            Use the terminal that is connected to your VPS. Its prompt should look like{" "}
            <Code>root@vps:~#</Code>.
          </p>
        </div>
        <CommandCard
          command={preflightCommand}
          description="ACFS pre-flight validation"
          runLocation="vps"
          showCheckbox
          persistKey="preflight-check"
        />

        {/* Expected output */}
        <OutputPreview title="You should see something like">
          <div className="space-y-1">
            <p className="text-muted-foreground">ACFS Pre-Flight Check</p>
            <p className="text-muted-foreground">---------------------</p>
            <p className="text-green">[✓] Operating System: Ubuntu {ACFS_RECOMMENDED_UBUNTU}</p>
            <p className="text-green">[✓] Architecture: x86_64</p>
            <p className="text-green">[✓] Disk Space: 45GB free</p>
            <p className="text-amber">[!] Warning: Cannot reach https://claude.ai</p>
            <p className="text-muted-foreground">Result: 0 errors, 1 warning</p>
          </div>
        </OutputPreview>
        <p className="max-w-[62ch] text-muted-foreground">
          Yellow warnings are okay; you can still continue. Fix red errors before installing, or the
          installer will likely fail.
        </p>
      </section>

      {/* Proceed acknowledgement */}
      <section>
        <h2 className={STEP_HEADING}>How did it go?</h2>
        <div className="mt-4 divide-y divide-border border-y border-border">
          <label className="flex min-h-13 cursor-pointer items-start gap-3 py-4">
            <Checkbox
              className="mt-0.5"
              checked={ackPassed}
              onCheckedChange={(checked) => {
                const isChecked = checked === true;
                setAckPassed(isChecked);
                if (isChecked) setAckFailed(false);
              }}
            />
            <span className="min-w-0 text-foreground">
              Pre-flight passed (all green, or only warnings)
            </span>
          </label>
          <label className="flex min-h-13 cursor-pointer items-start gap-3 py-4">
            <Checkbox
              className="mt-0.5"
              checked={ackFailed}
              onCheckedChange={(checked) => {
                const isChecked = checked === true;
                setAckFailed(isChecked);
                if (isChecked) setAckPassed(false);
              }}
            />
            <span className="min-w-0 text-foreground">
              I understand some checks failed and I&apos;m choosing to continue
            </span>
          </label>
        </div>
      </section>

      {/* The most common mistake: pasting a server command into the laptop. */}
      <div className="space-y-6">
        <ConnectionCheck
          vpsIP={displayIP}
          sshUser="root"
          useIdentityFile={false}
          showWhereAmI={false}
        />
        <div className="max-w-[68ch] space-y-3 text-sm leading-relaxed text-muted-foreground">
          <p>
            <strong className="text-foreground">On Windows,</strong> errors like{" "}
            <Code>&apos;bash&apos; is not recognized</Code> or{" "}
            <Code>Get-Date : Cannot bind parameter</Code> mean the command ran on your Windows
            computer. Type <Code>ssh {rootTarget}</Code>, enter your VPS password, and then paste
            the preflight command again.
          </p>
          <p>
            If your provider disabled root login, use <Code>ssh {ubuntuTarget}</Code>, then run{" "}
            <Code>sudo -i</Code>. If sudo asks for a password, use the ubuntu Linux account
            password, not the VPS root password or provider website password. If you only have the
            VPS root password, use the provider console or root SSH path instead. Continue only
            after your prompt ends with <Code>#</Code>.
          </p>
        </div>
      </div>

      {/* Troubleshooting */}
      <section>
        <h2 className="font-mono text-base font-bold tracking-tight text-foreground">
          Troubleshooting common failures
        </h2>
        <div className="mt-3">
          {TROUBLESHOOTING.map((item) => (
            <DetailsSection key={item.title} summary={item.title}>
              <ul className="list-disc space-y-1.5 pl-5 text-sm leading-relaxed text-muted-foreground">
                {item.fixes.map((fix) => (
                  <li key={fix}>{fix}</li>
                ))}
              </ul>
            </DetailsSection>
          ))}
        </div>
      </section>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="a pre-flight check">
            A quick diagnostic that confirms your VPS meets the requirements before the full
            install.
          </GuideExplain>

          <GuideSection title="Step by step">
            <div className="space-y-5">
              <GuideStep number={1} title="Copy the command">
                Click Copy, on the right side of the command box above.
              </GuideStep>
              <GuideStep number={2} title="Paste and run">
                Paste it into your terminal (make sure you&apos;re connected to your VPS) and press
                Enter.
              </GuideStep>
              <GuideStep number={3} title="Read the results">
                Green lines are good. Yellow warnings are okay. Red errors should be fixed.
              </GuideStep>
            </div>
          </GuideSection>

          <GuideCaution>
            Warnings mean something might be imperfect but not critical. If you see errors, fix
            those first or use a larger VPS plan.
          </GuideCaution>
        </div>
      </SimplerGuide>

      {/* Actions */}
      <div className="space-y-4">
        {!canContinue && (
          <p id="preflight-continue-hint" className="text-sm text-foreground sm:text-right">
            Tick one of the two boxes under &quot;How did it go?&quot; to continue.
          </p>
        )}
        <div className="flex flex-col-reverse gap-3 sm:flex-row sm:justify-end">
          <Button
            variant="outline"
            size="lg"
            onClick={handleSkip}
            disabled={isNavigating}
            disableMotion
          >
            Skip pre-flight (advanced)
          </Button>
          <Button
            ref={forwardCtaRef}
            data-wizard-primary-cta
            onClick={handleContinue}
            size="lg"
            disabled={!canContinue || isNavigating}
            aria-describedby={!canContinue ? "preflight-continue-hint" : undefined}
            disableMotion
          >
            Continue to installer
          </Button>
        </div>
      </div>
    </div>
  );
}
