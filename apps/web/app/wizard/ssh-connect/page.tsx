"use client";

import { ChevronDown } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { type ReactNode, useCallback, useEffect, useState } from "react";
import { AlertCard, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { TwoComputersExplainer } from "@/components/connection-check";
import { DoctorReportPanel } from "@/components/doctor-report-panel";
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
import { ExistingServerReconnect } from "@/components/wizard/existing-server-reconnect";
import { Code, INLINE_LINK, Kbd } from "@/components/wizard/inline";
import { SshRehearsal } from "@/components/wizard/SshRehearsal";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { formatSshHost, formatSshTarget } from "@/lib/commandBuilder";
import { useInstallationHealth } from "@/lib/hooks/useInstallationHealth";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import {
  EXISTING_VPS,
  getInPlaceUbuntuRelease,
  useCreateVPSChecklist,
  useUserOS,
  useVPSIP,
} from "@/lib/userPreferences";
import { cn, withCurrentSearch } from "@/lib/utils";
import { markStepComplete, useWizardForwardNav } from "@/lib/wizardSteps";

interface TroubleshootingItem {
  error: string;
  causes: string[];
  solutions: string[];
}

const TROUBLESHOOTING: TroubleshootingItem[] = [
  {
    error: "Connection refused",
    causes: [
      "VPS is still starting up",
      "SSH service not running on the VPS",
      "Firewall blocking port 22",
    ],
    solutions: [
      "Wait 2-5 minutes for the VPS to fully boot",
      "Check your VPS provider's status page",
      "Use the VPS console in your provider's control panel to check",
    ],
  },
  {
    error: "Connection timed out",
    causes: ["Wrong IP address", "VPS is offline", "Network issue between you and the VPS"],
    solutions: [
      "Double-check the IP address in your provider's control panel",
      "Try pinging the IP: ping YOUR_IP",
      "Check if your VPS is running in the control panel",
    ],
  },
  {
    error: "Permission denied",
    causes: [
      "Wrong password",
      "Password authentication might be disabled",
      "Trying wrong username",
    ],
    solutions: [
      "Double-check the password from your provider",
      "Some providers email the password, so check your inbox",
      "Use root first; if your provider disables root login, connect as ubuntu and run sudo -i before continuing",
    ],
  },
  {
    error: "Host key verification failed",
    causes: [
      "You've connected to this IP before with a different VPS",
      "The server was reinstalled",
    ],
    solutions: ["Remove the old key: ssh-keygen -R YOUR_IP", "Then try connecting again"],
  },
];

function TroubleshootingRow({
  item,
  isExpanded,
  onToggle,
}: {
  item: TroubleshootingItem;
  isExpanded: boolean;
  onToggle: () => void;
}) {
  return (
    <div>
      <button
        type="button"
        onClick={onToggle}
        aria-expanded={isExpanded}
        className="flex min-h-12 w-full items-center justify-between gap-4 rounded-sm py-3 text-left text-sm font-medium text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
      >
        <span>{item.error}</span>
        <ChevronDown
          className={cn(
            "size-4 shrink-0 text-muted-foreground transition-transform duration-200",
            isExpanded && "rotate-180",
          )}
          aria-hidden="true"
        />
      </button>
      {isExpanded && (
        <div className="grid gap-5 pb-6 pt-1 text-sm leading-relaxed sm:grid-cols-2 sm:gap-8">
          <div>
            <p className="font-semibold text-foreground">What to try</p>
            <ul className="mt-1 list-disc space-y-1 pl-5 text-muted-foreground">
              {item.solutions.map((solution) => (
                <li key={solution}>{solution}</li>
              ))}
            </ul>
          </div>
          <div>
            <p className="font-semibold text-foreground">Possible causes</p>
            <ul className="mt-1 list-disc space-y-1 pl-5 text-muted-foreground">
              {item.causes.map((cause) => (
                <li key={cause}>{cause}</li>
              ))}
            </ul>
          </div>
        </div>
      )}
    </div>
  );
}

/** One thing the terminal will show, in order, and what to do about it. */
function Expect({
  number,
  title,
  children,
}: {
  number: number;
  title: string;
  children: ReactNode;
}) {
  return (
    <li className="py-6">
      <h3 className="font-semibold text-foreground">
        <span className="font-mono text-primary">{number}.</span> {title}
      </h3>
      <div className="mt-3 space-y-4 text-muted-foreground">{children}</div>
    </li>
  );
}

function InPlaceInstallation({ release }: { release: string }) {
  const { ready, reinstallCommand, selectedPlan, sshUsername, vpsIP } =
    useInstallationHealth(release);
  if (!ready) {
    return (
      <p role="status" className="text-sm text-muted-foreground">
        Loading your installation choices…
      </p>
    );
  }
  if (!reinstallCommand || !selectedPlan?.selectedCount || !vpsIP) {
    return (
      <AlertCard variant="warning" title="Review the installation choices">
        The current host or selected profile cannot be used for this installation. If a reviewed
        team profile requests a release upgrade, discard it before using the in-place command.
      </AlertCard>
    );
  }
  const modules = new Set(selectedPlan.included.map((entry) => entry.id));
  return (
    <section className="space-y-6">
      <div>
        <h2 id="in-place-install" className={STEP_HEADING}>
          Install ACFS on Ubuntu {release} LTS
        </h2>
        <p className="mt-2 max-w-[62ch] text-muted-foreground">
          This command uses your saved mode, modules, and source revision. The regular installer
          keeps the current Ubuntu release. Run it from the root shell on your VPS.
        </p>
      </div>
      <CommandCard
        command={reinstallCommand}
        description="Install ACFS on the current release"
        runLocation="vps"
      />
      {modules.has("users.ubuntu") && (
        <ExistingServerReconnect username={sshUsername} host={vpsIP} />
      )}
      {modules.has("acfs.doctor") ? (
        <>
          <p className="max-w-[62ch] text-muted-foreground">
            Once installation finishes, check the setup in the target account&apos;s terminal.
          </p>
          <CommandCard
            command="acfs doctor"
            description="Check your installation"
            runLocation="vps"
          />
          <DoctorReportPanel keepUbuntuRelease={release} />
        </>
      ) : (
        <p className="max-w-[62ch] text-muted-foreground">
          Your selection omits ACFS Doctor. Use the verification commands in the installer&apos;s
          final summary.
        </p>
      )}
      {modules.has("acfs.onboard") && (
        <CommandCard
          command="onboard"
          description="Start the terminal tutorial after checking the installation"
          runLocation="vps"
        />
      )}
    </section>
  );
}

export default function SSHConnectPage() {
  const router = useRouter();
  const [vpsIP, , vpsIPLoaded] = useVPSIP();
  const [os, , osLoaded] = useUserOS();
  const [expandedError, setExpandedError] = useState<string | null>(null);
  const [isNavigating, setIsNavigating] = useState(false);
  const [checklist, , checklistLoaded] = useCreateVPSChecklist();
  const ready = vpsIPLoaded && osLoaded && checklistLoaded;
  const inPlaceRelease = getInPlaceUbuntuRelease(checklist);

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "ssh_connect",
    stepNumber: 6,
    stepTitle: "SSH Connect",
  });

  // Redirect if missing required data (after hydration)
  useEffect(() => {
    if (!ready) return;
    // Prerequisite redirects use replace() so Back does not land here again.
    if (vpsIP === null) {
      router.replace(withCurrentSearch("/wizard/create-vps"));
    } else if (os === null) {
      router.replace(withCurrentSearch("/wizard/os-selection"));
    }
  }, [ready, vpsIP, os, router]);

  const handleContinue = useCallback(() => {
    if (!ready || inPlaceRelease) return;
    markComplete();
    markStepComplete(6);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/accounts"));
  }, [router, markComplete, ready, inPlaceRelease]);

  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: !ready || !!inPlaceRelease || isNavigating,
    loading: isNavigating,
    label: inPlaceRelease ? "Follow the in-place installation below" : "I'm connected, continue",
  });

  if (!ready || !vpsIP || !os) {
    return <StepLoading />;
  }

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
        {isNavigating ? "Loading…" : "I'm connected, continue"}
      </Button>
    </div>
  );

  if (checklist.includes(EXISTING_VPS)) {
    return (
      <div className="space-y-10">
        <StepHeader
          step={6}
          time="about 1 minute"
          lead={
            <>
              Open a terminal on your laptop and connect to <strong>{vpsIP}</strong> with the SSH
              command, account, and key you already use for this server.
            </>
          }
        >
          Connect to your existing VPS
        </StepHeader>

        <section className="space-y-4">
          <div>
            <h2 className={STEP_HEADING}>Check that you are root on the right server</h2>
            <p className="mt-2 max-w-[62ch] text-muted-foreground">
              Compare the hostname with your server&apos;s. If you signed in with a sudo account,
              open a root shell for the installation. Keep this session open through the preflight
              check.
            </p>
          </div>
          <CommandCard
            command="hostname"
            description="Confirm this is your VPS"
            runLocation="vps"
          />
          <CommandCard command="sudo -i" description="Become root if needed" runLocation="vps" />
          <CommandCard
            command="whoami"
            description="Confirm the result is root"
            runLocation="vps"
          />
        </section>

        {inPlaceRelease ? <InPlaceInstallation release={inPlaceRelease} /> : continueButton}
      </div>
    );
  }

  // Password-first flow: connect as root with password
  const sshHost = formatSshHost(vpsIP);
  const rootTarget = formatSshTarget("root", vpsIP);
  const ubuntuTarget = formatSshTarget("ubuntu", vpsIP);
  const sshCommand = `ssh ${rootTarget}`;
  const sshCommandWindows = `ssh ${rootTarget}`;
  // Fallback if provider uses ubuntu user
  const sshCommandUbuntu = `ssh ${ubuntuTarget}`;
  const sshCommandUbuntuWindows = `ssh ${ubuntuTarget}`;
  const becomeRootCommand = "sudo -i";

  return (
    <div className="space-y-10">
      <StepHeader
        step={6}
        time="about 1 minute"
        lead={
          <>
            <Jargon term="ssh">SSH</Jargon> links the terminal on your computer to your{" "}
            <Jargon term="vps">VPS</Jargon>. This is the first time you open that link.
          </>
        }
      >
        SSH into your VPS
      </StepHeader>

      {/* Primary command */}
      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>Run this command</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            Open the terminal on your computer, paste this, and press Enter. It connects to{" "}
            <Code>{vpsIP}</Code>.
          </p>
        </div>
        <CommandCard
          command={sshCommand}
          windowsCommand={sshCommandWindows}
          description="Connect as root with password"
          runLocation="local"
          showCheckbox
          persistKey="ssh-connect-root"
        />

        {/* Optional rehearsal of the prompts below, before the real login (bd-hjbld) */}
        <div className="pt-2">
          <p className="mb-3 max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
            Want to rehearse? Try the security question, the invisible password, and the hostname
            check in a pretend terminal first.
          </p>
          <SshRehearsal key={rootTarget} target={rootTarget} host={sshHost} />
        </div>
      </section>

      {/* What the terminal asks, in order */}
      <section>
        <h2 className={STEP_HEADING}>What you&apos;ll see</h2>
        <ol className="mt-4 divide-y divide-border border-y border-border">
          <Expect number={1} title="A security question. Type yes.">
            <OutputPreview>
              <div className="space-y-1">
                <p>
                  The authenticity of host &apos;{sshHost} ({vpsIP})&apos; can&apos;t be
                  established.
                </p>
                <p className="text-muted-foreground">
                  ED25519 key fingerprint is SHA256:xYz123abc456def...
                </p>
                <p>Are you sure you want to continue connecting (yes/no/[fingerprint])?</p>
              </div>
            </OutputPreview>
            <p className="max-w-[62ch]">
              This looks alarming and is completely normal. SSH hasn&apos;t seen this server before
              and is asking whether to remember it. Type the full word <Code>yes</Code> (not just
              &quot;y&quot;), then press Enter.
            </p>
          </Expect>

          <Expect number={2} title="A password prompt. Nothing appears as you type.">
            <OutputPreview>
              <p>{rootTarget}&apos;s password:</p>
            </OutputPreview>
            <p className="max-w-[62ch]">
              Type the password and press Enter. The screen shows no dots and no asterisks while you
              type. It is a security feature, not a bug.
            </p>
            <AlertCard variant="warning" title="Which password to use">
              <p>
                The <strong>VPS root password</strong>: the one you set when creating this VPS, or
                the one your provider emailed you. It is <strong>not</strong> the password you use
                to log in to the OVH or Contabo website.
              </p>
              <p className="mt-2">
                If you can&apos;t find it, check your email or your provider&apos;s control panel
                for the VPS-specific password.
              </p>
            </AlertCard>
          </Expect>

          <Expect number={3} title="A new prompt. You are connected.">
            <OutputPreview>
              <p className="text-green">root@vps:~#</p>
            </OutputPreview>
            <p className="max-w-[62ch]">
              The name after the @ may be your server&apos;s hostname. The &quot;#&quot; at the end
              means you&apos;re logged in as root.
            </p>
          </Expect>
        </ol>
      </section>

      {/* Post-connection verification */}
      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>Verify you&apos;re on the VPS</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            In the same terminal, ask the computer for its name.
          </p>
        </div>
        <CommandCard command="hostname" description="Show this computer's name" runLocation="vps" />
        <OutputPreview title="You should see something like">
          <p className="text-green">vps-12345</p>
        </OutputPreview>
        <p className="max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
          If you see your laptop&apos;s name instead (like &quot;MacBook-Pro&quot; or
          &quot;DESKTOP-ABC123&quot;), you are not connected yet.
        </p>
      </section>

      {/* Fallback to ubuntu */}
      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>
            If &quot;root&quot; is disabled, try ubuntu and become root
          </h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            Skip this if you are already connected. Some providers disable root login. If you get
            &quot;Permission denied&quot; with root, use the ubuntu account, then open a root shell.
          </p>
        </div>
        <CommandCard
          command={sshCommandUbuntu}
          windowsCommand={sshCommandUbuntuWindows}
          description="Connect as ubuntu user (fallback)"
          runLocation="local"
        />
        <CommandCard
          command={becomeRootCommand}
          description="Switch the ubuntu fallback session into a root shell"
          runLocation="vps"
        />
        <p className="max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
          If <Code>{becomeRootCommand}</Code> asks for a password, enter the ubuntu Linux account
          password, not your provider website password or a different root password. If the provider
          only gave you a root password, use the provider console or root SSH path instead. Then
          continue only after your prompt ends with &quot;#&quot;.
        </p>
      </section>

      {/* Two Computers Mental Model - CRITICAL for beginners */}
      <TwoComputersExplainer />

      {/* Troubleshooting */}
      <section>
        <h2 className="font-mono text-base font-bold tracking-tight text-foreground">
          Having trouble? Find your error message
        </h2>
        <div className="mt-3 divide-y divide-border border-y border-border">
          {TROUBLESHOOTING.map((item) => (
            <TroubleshootingRow
              key={item.error}
              item={item}
              isExpanded={expandedError === item.error}
              onToggle={() => setExpandedError((prev) => (prev === item.error ? null : item.error))}
            />
          ))}
        </div>
      </section>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="SSH (Secure Shell)">
            SSH is a way to securely connect to another computer over the internet. It&apos;s like
            making a phone call to your VPS. Once connected, everything you type goes to the VPS,
            not your local computer. When you &quot;SSH into&quot; a computer, you&apos;re
            controlling it remotely through text commands.
          </GuideExplain>

          <GuideSection title="Connect, step by step">
            <div className="space-y-5">
              <GuideStep number={1} title="Open your terminal">
                Open your terminal app (Ghostty, WezTerm, Windows Terminal, or your Linux terminal
                emulator).
              </GuideStep>

              <GuideStep number={2} title="Copy the SSH command">
                Under &quot;Run this command&quot; above, click <strong>Copy</strong> on the right
                side of the box.
              </GuideStep>

              <GuideStep number={3} title="Paste the command">
                Click inside your terminal window, then paste:
                <ul className="mt-2 list-disc space-y-1 pl-5">
                  <li>
                    <strong>Mac:</strong> <Kbd>⌘ V</Kbd>
                  </li>
                  <li>
                    <strong>Linux:</strong> <Kbd>Ctrl Shift V</Kbd>
                  </li>
                  <li>
                    <strong>Windows:</strong> right-click inside the terminal, or <Kbd>Ctrl V</Kbd>
                  </li>
                </ul>
              </GuideStep>

              <GuideStep number={4} title="Press Enter">
                Press the <Kbd>Enter</Kbd> key to run the command.
              </GuideStep>

              <GuideStep number={5} title="Say 'yes' to the security question">
                You&apos;ll see a message about &quot;authenticity of host&quot; and a
                &quot;fingerprint&quot;. This is normal for first-time connections. Type{" "}
                <Kbd>yes</Kbd> (spelled out, not just &quot;y&quot;) and press <Kbd>Enter</Kbd>.
              </GuideStep>

              <GuideStep number={6} title="Enter your password">
                Now it asks for your password. Type the password you set when you created the VPS
                (or the one your provider emailed you). It won&apos;t show as you type. Press Enter
                when you&apos;re done.
              </GuideStep>

              <GuideStep number={7} title="Check that you're connected">
                If it worked, you&apos;ll see a new prompt like <Code>root@vps:~#</Code>. The
                &quot;root@vps&quot; part means you&apos;re now controlling the VPS. If you
                connected as ubuntu instead, run <Code>{becomeRootCommand}</Code> so your prompt
                changes to root before you continue. Everything you type from now on runs on the
                VPS, not your laptop.
              </GuideStep>
            </div>
          </GuideSection>

          <GuideSection title="Reading the new prompt">
            <p>
              After connecting, your terminal looks different because you&apos;re now
              &quot;inside&quot; the VPS:
            </p>
            <ul className="mt-3 list-disc space-y-2 pl-5">
              <li>
                <Code>root@</Code> is your username on the VPS (you&apos;re the admin)
              </li>
              <li>
                <Code>vps</Code> is the VPS hostname (yours might be different)
              </li>
              <li>
                <Code>~</Code> means you&apos;re in your &quot;home&quot; folder
              </li>
              <li>
                <Code>#</Code> means you&apos;re logged in as root (regular users see <Code>$</Code>
                )
              </li>
            </ul>
          </GuideSection>

          <GuideTip>
            To disconnect from the VPS and return to your own computer, type <Code>exit</Code> and
            press Enter. You can always reconnect using the same SSH command.
          </GuideTip>

          <GuideCaution>
            <strong>&quot;Permission denied&quot; error?</strong> Double-check your password. Some
            providers email the password instead of letting you set it, so check your inbox. If root
            login is disabled, use the ubuntu fallback command above and then run{" "}
            <Code>{becomeRootCommand}</Code>.
          </GuideCaution>

          <p className="text-base leading-relaxed text-muted-foreground">
            To learn more, read the{" "}
            <Link href="/learn/ssh-basics" className={INLINE_LINK}>
              SSH &amp; Persistence lesson
            </Link>{" "}
            in the Learning Hub.
          </p>
        </div>
      </SimplerGuide>

      {/* Continue button */}
      {continueButton}
    </div>
  );
}
