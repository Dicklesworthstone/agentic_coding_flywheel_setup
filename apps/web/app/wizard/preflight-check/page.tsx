"use client";

import { ArrowRight, ShieldCheck } from "lucide-react";
import { useRouter } from "next/navigation";
import { type ReactNode, useCallback, useMemo, useState } from "react";
import { DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { ConnectionCheck } from "@/components/connection-check";
import { GuideExplain, GuideSection, GuideStep, SimplerGuide } from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { StepPage } from "@/components/wizard/step-heading";
import { PreflightCheckHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { buildPreflightCommand } from "@/lib/commandBuilder";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { formatSshTarget } from "@/lib/sshCommands";
import { useACFSRef, useVPSIP } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { ACFS_RECOMMENDED_UBUNTU } from "@/lib/vpsProviders";
import { markStepComplete } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";

const TROUBLESHOOTING: { title: string; fix: ReactNode }[] = [
  {
    title: "Windows says 'bash' is not recognized, or Get-Date : Cannot bind parameter",
    fix: (
      <p>
        Then the command ran on your Windows computer, and it only works on the VPS. Connect first, as in part
        1. Wait until you see <code>root@vps:~#</code> or something like it, and then paste the command again.
      </p>
    ),
  },
  {
    title: "APT is locked by another process",
    fix: (
      <>
        <p>
          Wait a minute or two and run the check again. It&apos;s usually Ubuntu updating itself, and that
          often finishes quickly. If it stays locked, reboot the VPS, reconnect, and run the check once more.
        </p>
        <p>
          To see what holds the lock: <code>sudo fuser -v /var/lib/dpkg/lock-frontend || true</code>
        </p>
      </>
    ),
  },
  {
    title: "Cannot reach github.com",
    fix: (
      <p>
        Your VPS needs outbound internet access. Try again in a minute first, because a provider&apos;s network
        sometimes lags on a new server. On a corporate network, check the firewall rules.
      </p>
    ),
  },
  {
    title: "Not enough disk space",
    fix: (
      <p>
        You need at least 20 GB free, and I recommend 40 GB or more. Upgrade the storage of your VPS, or, if
        you only just created it, make a new one with a larger disk.
      </p>
    ),
  },
  {
    title: "Unsupported architecture",
    fix: (
      <p>
        Use a VPS image for x86_64 or aarch64. Most providers give you x86_64 if you don&apos;t specify one.
      </p>
    ),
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
  const ubuntuTarget = formatSshTarget("ubuntu", displayIP);
  const preflightCommand = useMemo(
    () => buildPreflightCommand(acfsRef),
    [acfsRef],
  );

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
    return (
      <div
        className="flex items-center justify-center py-12"
        role="status"
        aria-label="Loading pre-flight settings"
      >
        <ShieldCheck className="h-8 w-8 animate-pulse text-muted-foreground" />
      </div>
    );
  }

  return (
    <StepPage heading={<PreflightCheckHeading />}>
      <section className={styles.section}>
        <h2>
          <b>1</b>Connect to your VPS
        </h2>
        <ConnectionCheck
          vpsIP={displayIP}
          sshUser="root"
          useIdentityFile={false}
          showExplainer
          showWhereAmI
        />
        <p>
          If your provider disabled root login, use <code>ssh {ubuntuTarget}</code> and then run{" "}
          <span className="whitespace-nowrap">
            <code>sudo -i</code>.
          </span>{" "}
          When sudo asks for a password, it wants the ubuntu Linux account password, not the VPS root password or
          the one for your provider&apos;s website. If you only have the VPS root password, use the provider
          console or root SSH path instead.
        </p>
        <p>
          <strong>
            Continue only after your prompt ends with <code>#</code>
          </strong>
          . That&apos;s how you know that you&apos;re root on the VPS.
        </p>
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Run the check
        </h2>
        <p>
          It looks at the Ubuntu version, the disk space and the network, and whether anything else is using
          APT, the program that installs packages on Ubuntu.
        </p>
        <CommandCard
          command={preflightCommand}
          description="ACFS pre-flight validation"
          runLocation="vps"
          showCheckbox
          persistKey="preflight-check"
        />
        <OutputPreview title="Expected output (example)">
          <p>ACFS Pre-Flight Check</p>
          <p className="text-muted-foreground">=====================</p>
          <p className="text-green">[✓] Operating System: Ubuntu {ACFS_RECOMMENDED_UBUNTU}</p>
          <p className="text-green">[✓] Architecture: x86_64 (AMD64)</p>
          <p className="text-green">[✓] Disk Space: 45GB free</p>
          <p className="text-amber">[!] Running as root</p>
          <p className="text-amber">Result: 1 warning(s)</p>
        </OutputPreview>
        <p>
          <strong>Yellow warnings are fine</strong>, and you&apos;ll get at least the one about running as root.
          Fix anything <strong>red</strong> before you go on, or the installer will likely fail.
        </p>
      </section>

      <section className={styles.section}>
        <h2>If something is wrong</h2>
        <div>
          {TROUBLESHOOTING.map((item) => (
            <DetailsSection key={item.title} summary={item.title}>
              <div className={`${styles.text} space-y-3`}>{item.fix}</div>
            </DetailsSection>
          ))}
        </div>
      </section>

      <SimplerGuide>
        <GuideExplain term="a pre-flight check">
          A quick look at your VPS, to confirm that it has what the installer needs. Finding a problem now is a
          lot easier than finding it halfway through the install.
        </GuideExplain>

        <GuideSection title="One thing at a time">
          <div className="space-y-6">
            <GuideStep number={1} title="Copy the command">
              Click the copy button on the command in part 2.
            </GuideStep>
            <GuideStep number={2} title="Paste it and press Enter">
              It goes into the terminal window that&apos;s connected to your VPS.
            </GuideStep>
            <GuideStep number={3} title="Read the results">
              Green lines are good. Yellow ones are not perfect, but not critical either. For a red one, open
              the row above with the same words and do what it says.
            </GuideStep>
          </div>
        </GuideSection>
      </SimplerGuide>

      <section className={styles.section}>
        <h2>
          <b>3</b>How did it go?
        </h2>
        <div className={`${styles.choices} sm:grid-cols-2`}>
          <label className={styles.choice} data-chosen={ackPassed || undefined}>
            <Checkbox
              checked={ackPassed}
              onCheckedChange={(checked) => {
                const isChecked = checked === true;
                setAckPassed(isChecked);
                if (isChecked) setAckFailed(false);
              }}
            />
            <span>
              <strong>Pre-flight passed</strong>
              <small>All green, or only warnings</small>
            </span>
          </label>
          <label className={styles.choice} data-chosen={ackFailed || undefined}>
            <Checkbox
              checked={ackFailed}
              onCheckedChange={(checked) => {
                const isChecked = checked === true;
                setAckFailed(isChecked);
                if (isChecked) setAckPassed(false);
              }}
            />
            <span>
              <strong>Some checks failed</strong>
              <small>I understand, and I&apos;m choosing to continue</small>
            </span>
          </label>
        </div>
        {!canContinue && <p id="preflight-continue-hint">Tick one of the two to continue.</p>}
        <div className="flex flex-col gap-3 sm:flex-row sm:items-center">
          <Button
            ref={forwardCtaRef}
            data-wizard-primary-cta
            onClick={handleContinue}
            disabled={!canContinue || isNavigating}
            aria-describedby={!canContinue ? "preflight-continue-hint" : undefined}
            size="xl"
            className="max-sm:w-full"
            disableMotion
          >
            {isNavigating ? "Loading..." : "Continue to installer"}
            <ArrowRight className="size-5" />
          </Button>
          <Button variant="ghost" size="xl" onClick={handleSkip} disabled={isNavigating}>
            Skip pre-flight (advanced)
          </Button>
        </div>
      </section>
    </StepPage>
  );
}
