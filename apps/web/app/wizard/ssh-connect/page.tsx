"use client";

import { ArrowRight, Check, Terminal, X } from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { AlertCard, DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { DoctorReportPanel } from "@/components/doctor-report-panel";
import { TwoComputersExplainer } from "@/components/connection-check";
import home from "@/components/home/home.module.css";
import { Spectrum } from "@/components/home/spectrum";
import { PageLink as Link } from "@/components/page-link";
import {
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { ExistingServerReconnect } from "@/components/wizard/existing-server-reconnect";
import { useInstallationHealth } from "@/lib/hooks/useInstallationHealth";
import { SshRehearsal } from "@/components/wizard/SshRehearsal";
import { StepHeading, StepPage } from "@/components/wizard/step-heading";
import { SSHConnectHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { formatSshHost, formatSshTarget } from "@/lib/sshCommands";
import { type OperatingSystem, useUserOS } from "@/lib/userOS";
import { EXISTING_VPS, getInPlaceUbuntuRelease, useCreateVPSChecklist, useVPSIP } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";

const BECOME_ROOT = "sudo -i";
const CURSOR = <span className="animate-pulse">▍</span>;

function Troubleshooting({ host }: { host: string }) {
  return (
    <section className={styles.section}>
      <h2>If you see an error</h2>
      <div>
        <DetailsSection summary="Connection refused">
          <div className={`${styles.text} space-y-3`}>
            <p>
              Your VPS is probably still starting. Wait 2 to 5 minutes and run the command again.
            </p>
            <p>
              If it stays like that, SSH isn&apos;t running on the VPS, or a firewall blocks port 22. Look at your
              provider&apos;s status page, and open the VPS console in its control panel to check.
            </p>
          </div>
        </DetailsSection>
        <DetailsSection summary="Connection timed out">
          <div className={`${styles.text} space-y-3`}>
            <p>
              Nothing answers at that address. Compare it with the one in your provider&apos;s control panel, and
              check there that the VPS is running.
            </p>
            <p>
              If both are right, the problem is in the network between you and the VPS. Try{" "}
              <code>ping {host}</code> to see if you can reach it at all.
            </p>
          </div>
        </DetailsSection>
        <DetailsSection summary="Permission denied">
          <div className={`${styles.text} space-y-3`}>
            <p>
              Usually it&apos;s the password. Check that you&apos;re using the one for the VPS, and look in your
              email, because some providers send it there.
            </p>
            <p>
              Your provider may also have turned off passwords, or signing in as root. Then try the ubuntu account,
              in the part above.
            </p>
          </div>
        </DetailsSection>
        <DetailsSection summary="Host key verification failed">
          <div className="space-y-4">
            <p className={styles.text}>
              Your computer remembers another server at this address. That happens when the VPS was reinstalled, or
              when you had a different one with the same address before. Make it forget the old key, and connect
              again:
            </p>
            <CommandCard
              command={`ssh-keygen -R ${host}`}
              description="Remove the old key for this address"
              runLocation="local"
            />
          </div>
        </DetailsSection>
      </div>
    </section>
  );
}

function HowToPaste({ os }: { os: OperatingSystem }) {
  if (os === "mac") {
    return (
      <>
        <kbd>⌘</kbd> + <kbd>V</kbd>
      </>
    );
  }
  return (
    <>
      {os === "windows" && "a right-click, or "}
      <kbd>Ctrl</kbd> + <kbd>Shift</kbd> + <kbd>V</kbd>
    </>
  );
}

function ConnectGuide({ os }: { os: OperatingSystem }) {
  return (
    <SimplerGuide>
      <GuideExplain term="SSH">
        <p>
          It&apos;s short for Secure Shell. It connects you to another computer over the internet, securely, and then
          you control that computer by typing.
        </p>
      </GuideExplain>

      <GuideSection title="Connect, one thing at a time">
        <div className="space-y-6">
          <GuideStep number={1} title="Open your terminal">
            {os === "linux"
              ? "The terminal app that you always use is fine."
              : os === "mac"
                ? "That's Ghostty, WezTerm, or whichever one you picked in step 2."
                : "That's Windows Terminal, from step 2."}
          </GuideStep>
          <GuideStep number={2} title="Copy the command">
            Click the <strong>Copy</strong> button on the command in part 1.
          </GuideStep>
          <GuideStep number={3} title="Paste it and press Enter">
            Click inside the terminal window and paste with <HowToPaste os={os} />. Then press <kbd>Enter</kbd>.
          </GuideStep>
          <GuideStep number={4} title="Say yes">
            You get a message with &quot;authenticity of host&quot; and &quot;fingerprint&quot; in it. Type{" "}
            <code>yes</code> and press <kbd>Enter</kbd>.
          </GuideStep>
          <GuideStep number={5} title="Type your password">
            It&apos;s the root password of the VPS. You won&apos;t see it while you type. Press <kbd>Enter</kbd> when
            you&apos;ve typed all of it.
          </GuideStep>
          <GuideStep number={6} title="Look at the prompt">
            If it starts with <code>root@</code>, you&apos;re in.
          </GuideStep>
        </div>
      </GuideSection>

      <GuideSection title="How to read the prompt">
        <p className="mb-4">
          Each part of <code>root@vps:~#</code> tells you something:
        </p>
        <dl className={styles.facts}>
          <div>
            <dt>
              <code>root</code>
            </dt>
            <dd>Your user name on the VPS. Root is the admin.</dd>
          </div>
          <div>
            <dt>
              <code>vps</code>
            </dt>
            <dd>The name of the server. Yours is probably called something else.</dd>
          </div>
          <div>
            <dt>
              <code>~</code>
            </dt>
            <dd>The folder you&apos;re in. This sign means your home folder.</dd>
          </div>
          <div>
            <dt>
              <code>#</code>
            </dt>
            <dd>
              You&apos;re root. Other users have a <code>$</code> there.
            </dd>
          </div>
        </dl>
      </GuideSection>

      <GuideTip>
        To leave the VPS, type <code>exit</code> and press <kbd>Enter</kbd>. You&apos;re back on your own computer
        then, and the same SSH command takes you in again.
      </GuideTip>

      <Link href="/learn/ssh-basics" className={styles.choice}>
        <span>
          <strong>Want to know more about SSH?</strong>
          <small>My lesson shows you how to connect securely and stay connected.</small>
        </span>
        <ArrowRight aria-hidden="true" />
      </Link>
    </SimplerGuide>
  );
}

function InPlaceInstallation({ release }: { release: string }) {
  const { ready, reinstallCommand, selectedPlan, sshUsername, vpsIP } = useInstallationHealth(release);
  if (!ready) return <p role="status">Loading your installation choices…</p>;
  if (!reinstallCommand || !selectedPlan?.selectedCount || !vpsIP) {
    return (
      <AlertCard variant="warning" title="Review the installation choices">
        The current host or the selected profile can&apos;t be used for this installation. If you reviewed a team
        profile that requests a release upgrade, discard it before you install in place.
      </AlertCard>
    );
  }
  const modules = new Set(selectedPlan.included.map((entry) => entry.id));
  return (
    <>
      <section className={styles.section}>
        <h2 id="in-place-install">
          <b>3</b>Install ACFS on Ubuntu {release} LTS
        </h2>
        <p>
          This is the regular installer, with the mode, modules and version you chose. It keeps the Ubuntu release you
          have. Run it in the root shell on your VPS.
        </p>
        <CommandCard
          command={reinstallCommand}
          description="Install ACFS on the current release"
          runLocation="vps"
        />
      </section>
      {modules.has("users.ubuntu") && <ExistingServerReconnect username={sshUsername} host={vpsIP} />}
      <section className={styles.section}>
        <h2>Check the installation</h2>
        {modules.has("acfs.doctor") ? (
          <>
            <p>
              When the installer is done, run this as <strong>{sshUsername}</strong>:
            </p>
            <CommandCard command="acfs doctor" description="Check your installation" runLocation="vps" />
            <DoctorReportPanel keepUbuntuRelease={release} />
          </>
        ) : (
          <p>
            You left out ACFS Doctor, so use the commands in the installer&apos;s final summary to check everything.
          </p>
        )}
        {modules.has("acfs.onboard") && (
          <>
            <p>All good? Then start the tutorial:</p>
            <CommandCard
              command="onboard"
              description="Start the terminal tutorial after checking the installation"
              runLocation="vps"
            />
          </>
        )}
      </section>
    </>
  );
}

export default function SSHConnectPage() {
  const router = useRouter();
  const [vpsIP, , vpsIPLoaded] = useVPSIP();
  const [os, , osLoaded] = useUserOS();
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
    return (
      <div className="flex items-center justify-center py-12">
        <Terminal className="h-8 w-8 animate-pulse text-muted-foreground" />
      </div>
    );
  }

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
      {isNavigating ? "Loading..." : "I'm connected, continue"}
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
                Connect to your <Spectrum>existing VPS</Spectrum>
              </>
            }
            time={inPlaceRelease ? "About 1 minute, and 25 to 35 for the installer" : "About 1 minute"}
          >
            You know the way in already, so use the login that you always use.
          </StepHeading>
        }
      >
        <section className={styles.section}>
          <h2>
            <b>1</b>Sign in
          </h2>
          <p>
            Open a terminal on your laptop and connect to <strong>{vpsIP}</strong> with the SSH command, account and
            key you already have for it. Keep that terminal open{" "}
            {inPlaceRelease ? "until everything is installed" : "through the pre-flight check"}. Then ask the server
            for its name, to be sure that it&apos;s the right one:
          </p>
          <CommandCard command="hostname" description="Confirm this is your VPS" runLocation="vps" />
        </section>

        <section className={styles.section}>
          <h2>
            <b>2</b>Become root
          </h2>
          <p>The installation runs as root. If you signed in with a sudo account, open a root shell:</p>
          <CommandCard command={BECOME_ROOT} description="Become root if needed" runLocation="vps" />
          <p>
            This should now answer <code>root</code>:
          </p>
          <CommandCard command="whoami" description="Confirm the result is root" runLocation="vps" />
        </section>

        {inPlaceRelease ? <InPlaceInstallation release={inPlaceRelease} /> : continueButton}
      </StepPage>
    );
  }

  // Password-first flow: connect as root with password
  const sshHost = formatSshHost(vpsIP);
  const rootTarget = formatSshTarget("root", vpsIP);
  // Fallback if provider uses ubuntu user
  const ubuntuTarget = formatSshTarget("ubuntu", vpsIP);

  return (
    <StepPage heading={<SSHConnectHeading />}>
      <section className={styles.section}>
        <h2>You have two computers now</h2>
        <TwoComputersExplainer vpsIP={vpsIP} className="mt-3" />
        {/* Optional rehearsal of the prompts below, before the real login (bd-hjbld) */}
        <SshRehearsal key={rootTarget} target={rootTarget} host={sshHost} />
      </section>

      <section className={styles.section}>
        <h2>
          <b>1</b>Run this command
        </h2>
        <p>
          Open the terminal on your computer, paste this in, and press <kbd>Enter</kbd>. OVH doesn&apos;t let you in
          as root, so if your server is from there,{" "}
          <a href="#sign-in-as-ubuntu" className={home.link}>
            sign in as ubuntu
          </a>{" "}
          instead.
        </p>
        <CommandCard
          command={`ssh ${rootTarget}`}
          description="Connect as root with password"
          runLocation="local"
          showCheckbox
          persistKey="ssh-connect-root"
        />
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Say yes
        </h2>
        <p>
          The first time, you get a scary-looking message. It&apos;s completely normal. SSH hasn&apos;t seen this
          server before, and wants to know if you trust it:
        </p>
        <OutputPreview>
          <p className="text-amber">
            The authenticity of host &apos;{sshHost} ({vpsIP})&apos; can&apos;t be established.
          </p>
          <p className="text-muted-foreground">ED25519 key fingerprint is SHA256:xYz123abc456def...</p>
          <p className="text-amber">
            Are you sure you want to continue connecting (yes/no/[fingerprint])? <span className="text-white">yes{CURSOR}</span>
          </p>
        </OutputPreview>
        <p>
          You do, because it&apos;s yours. Type the whole word <code>yes</code>, not just <code>y</code>, and press{" "}
          <kbd>Enter</kbd>. SSH remembers the server from then on.
        </p>
      </section>

      <section className={styles.section}>
        <h2>
          <b>3</b>Type your password
        </h2>
        <p>Next it asks for the root password of the VPS. Don&apos;t mix up these two:</p>
        <dl className={styles.facts}>
          <div>
            <dt className="flex items-start gap-2">
              <Check aria-hidden="true" className="mt-0.5 size-5 flex-none text-green" strokeWidth={3} />
              The right one
            </dt>
            <dd>
              The root password of this VPS. You set it when you created the VPS, or your provider emailed it to you.
            </dd>
          </div>
          <div>
            <dt className="flex items-start gap-2">
              <X aria-hidden="true" className="mt-0.5 size-5 flex-none text-destructive" strokeWidth={3} />
              The wrong one
            </dt>
            <dd>The password of your account on the website of OVH or Contabo.</dd>
          </div>
        </dl>
        <p>Can&apos;t find it? Look in your email, or in your provider&apos;s control panel.</p>
        <OutputPreview>
          <p>
            {rootTarget}&apos;s password: {CURSOR}
          </p>
        </OutputPreview>
        <AlertCard variant="warning" title="You won't see anything while you type">
          No dots, no stars, nothing. That&apos;s how a terminal keeps a password secret. Just type it and press{" "}
          <kbd>Enter</kbd>.
        </AlertCard>
      </section>

      <section className={styles.section}>
        <h2>
          <b>4</b>Check where you are
        </h2>
        <p>
          You&apos;re connected when your prompt looks like this, with <code>root@</code> and the name of your server.
          The <code>#</code> at the end means that you&apos;re root.
        </p>
        <OutputPreview>
          <p>
            <span className="text-green">root@vps:~#</span> {CURSOR}
          </p>
        </OutputPreview>
        <p>To be sure, ask for the name of the computer you&apos;re on:</p>
        <CommandCard command="hostname" description="Show this computer's name" runLocation="vps" />
        <OutputPreview title="It answers something like:">
          <p>vps-12345</p>
        </OutputPreview>
        <p>
          If it says &quot;MacBook-Pro&quot; or &quot;DESKTOP-ABC123&quot;, or whatever your laptop is called,
          you&apos;re still on your own computer.
        </p>
        <AlertCard variant="success" icon={Check} title="You're in, and this is your VPS now">
          What you type here happens there. <code>ls</code> shows the files on the VPS, and what you install goes on
          the VPS. Your laptop is only the remote control.
        </AlertCard>
      </section>

      <section id="sign-in-as-ubuntu" className={`${styles.section} scroll-mt-24`}>
        <h2>If &quot;root&quot; is disabled, try ubuntu and become root</h2>
        <p>
          Some providers don&apos;t let you sign in as root, and you get &quot;Permission denied&quot;. OVH is one of
          them. Use the ubuntu account instead:
        </p>
        <CommandCard
          command={`ssh ${ubuntuTarget}`}
          description="Connect as ubuntu user (fallback)"
          runLocation="local"
        />
        <p>
          OVH&apos;s email about your new server links to a temporary password for ubuntu. The first time you sign in,
          you have to replace it, and then the connection closes. That&apos;s normal. Run the command again and use your
          new password.
        </p>
        <p>Once you&apos;re in, open a root shell from there:</p>
        <CommandCard
          command={BECOME_ROOT}
          description="Switch the ubuntu fallback session into a root shell"
          runLocation="vps"
        />
        <p>
          If <code>{BECOME_ROOT}</code> asks for a password, it wants the one of the ubuntu account on the VPS, not the
          one for your provider&apos;s website or a separate root password. If a root password is all you got, use the
          console on your provider&apos;s website, or connect as root after all.
        </p>
        <p>
          Either way, <strong>continue only after your prompt ends with</strong> <code>#</code>.
        </p>
      </section>

      <Troubleshooting host={sshHost} />

      <ConnectGuide os={os} />

      {continueButton}
    </StepPage>
  );
}
