"use client";

import { ArrowRight, ArrowUpRight, Check, Terminal } from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { AlertCard, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { Jargon } from "@/components/jargon";
import {
  DirectDownloadButton,
  GuideCaution,
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { TrackedLink } from "@/components/tracked-link";
import { Button } from "@/components/ui/button";
import { CodeBlock } from "@/components/ui/code-block";
import { StepPage } from "@/components/wizard/step-heading";
import { InstallTerminalHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { ssh, vps } from "@/lib/page-terms/wizard";
import { useUserOS } from "@/lib/userOS";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";

interface TerminalCardProps {
  name: string;
  description: string;
  href: string;
}

function TerminalCard({ name, description, href }: TerminalCardProps) {
  // Convert name to tracking ID (e.g., "Ghostty" -> "terminal-ghostty")
  const trackingId = `terminal-${name.toLowerCase().replace(/\s+/g, "-")}`;

  return (
    <TrackedLink href={href} trackingId={trackingId} className={styles.choice}>
      <span>
        <strong>
          {name}
          <span className="sr-only"> (opens in new tab)</span>
        </strong>
        <small>{description}</small>
      </span>
      <ArrowUpRight aria-hidden="true" />
    </TrackedLink>
  );
}

// Direct download URLs for Mac terminals
const GHOSTTY_MAC_DMG = "https://release.files.ghostty.org/1.4.0/Ghostty.dmg";
const WEZTERM_MAC_ZIP =
  "https://github.com/wezterm/wezterm/releases/download/20240203-110809-5046fc22/WezTerm-macos-20240203-110809-5046fc22.zip";

function WhatIsATerminal() {
  return (
    <GuideExplain term="a terminal">
      <p>
        A window where you type what you want instead of clicking on it. It&apos;s a bit like texting your
        computer: you type a command, press <kbd>Enter</kbd>, and it does what you asked.
      </p>
      <p className="mt-3">
        You&apos;ll use it to connect to your server (your <Jargon term={vps}>VPS</Jargon>) and to run things
        there.
      </p>
    </GuideExplain>
  );
}

function MacContent() {
  return (
    <section className={styles.section}>
      <h2>
        <b>1</b>Install one of these
      </h2>
      <p>
        I like both. Open the one you pick once, to see that it works. The Terminal app that came with your
        Mac is fine too, just not as nice.
      </p>
      <div className={`${styles.choices} sm:grid-cols-2`}>
        <TerminalCard name="Ghostty" description="Fast and simple" href="https://ghostty.org/download" />
        <TerminalCard
          name="WezTerm"
          description="More features and settings"
          href="https://wezterm.org/install/macos.html"
        />
      </div>
      <AlertCard variant="success" icon={Check} title="SSH is already on your Mac">
        That&apos;s the program that connects you to your <Jargon term={vps}>VPS</Jargon>. macOS comes with{" "}
        <Jargon term={ssh}>SSH</Jargon>, so there&apos;s nothing to install.
      </AlertCard>
    </section>
  );
}

function MacGuide() {
  return (
    <SimplerGuide>
      <WhatIsATerminal />

      <GuideSection title="Download one right here">
        <p className="mb-4">
          Click a button and the download starts. If you don&apos;t know which to take, take{" "}
          <strong>Ghostty</strong>.
        </p>
        <div className="flex flex-col gap-4 sm:flex-row">
          <DirectDownloadButton
            href={GHOSTTY_MAC_DMG}
            filename="Ghostty.dmg"
            label="Download Ghostty"
            sublabel="The one I'd take"
          />
          <DirectDownloadButton
            href={WEZTERM_MAC_ZIP}
            filename="WezTerm.zip"
            label="Download WezTerm"
            sublabel="More features"
          />
        </div>
      </GuideSection>

      <GuideSection title="Install it">
        <div className="space-y-6">
          <GuideStep number={1} title="Open the file you downloaded">
            Your browser shows it in its downloads. It&apos;s called &quot;Ghostty.dmg&quot;, or something
            that starts with &quot;WezTerm&quot; and ends in &quot;.zip&quot;. Click it. If you can&apos;t
            find it, open Finder, click &quot;Downloads&quot; on the left and double-click the file there.
          </GuideStep>
          <GuideStep number={2} title="Drag the app into Applications">
            For Ghostty, a window opens with the app&apos;s icon and an &quot;Applications&quot; folder.{" "}
            <strong>Drag the icon onto the folder.</strong> For WezTerm, you get a new folder with the app
            in it. Drag the app onto &quot;Applications&quot; on the left side of Finder.
          </GuideStep>
          <GuideStep number={3} title="Open the app">
            Press <kbd>⌘</kbd> + <kbd>Space</kbd>, type &quot;Ghostty&quot; or &quot;WezTerm&quot;, and press{" "}
            <kbd>Enter</kbd>.
          </GuideStep>
          <GuideStep number={4} title="Let it run, if your Mac asks">
            Your Mac may stop an app that isn&apos;t from the App Store. If it does:
            <ul className="mt-2 list-disc space-y-1.5 pl-5">
              <li>Close the message.</li>
              <li>
                Click the Apple logo in the top left corner, then <strong>System Settings</strong>.
              </li>
              <li>Click &quot;Privacy &amp; Security&quot;.</li>
              <li>Scroll down and click &quot;Open Anyway&quot; next to the name of the app.</li>
            </ul>
          </GuideStep>
        </div>
      </GuideSection>

      <GuideTip>
        It worked if you see a window with a blinking cursor after a bit of text, often your name and a $ or
        %. That&apos;s your terminal.
      </GuideTip>

      <GuideCaution>
        If one of them won&apos;t open, install the other. Everything here works in both.
      </GuideCaution>
    </SimplerGuide>
  );
}

const CURSOR = <span className="animate-pulse">▍</span>;

/**
 * The first things to do in a terminal: read the prompt, paste, run a command.
 */
function TerminalBasicsSection({ os }: { os: "mac" | "windows" }) {
  return (
    <section className={styles.section}>
      <h2>
        <b>2</b>Try your first command
      </h2>
      <p>
        You&apos;ll copy commands from this page into your terminal all the way through, so try it once now.
        First open the terminal. What you see before the cursor is called the <strong>prompt</strong>, and it
        looks something like one of these:
      </p>
      <OutputPreview>
        <p>
          <span className="text-green">you@computer ~ %</span> {CURSOR}
        </p>
        <p>
          <span className="text-green">you@computer:~$</span> {CURSOR}
        </p>
        {os === "windows" && (
          <p>
            <span className="text-green">PS C:\Users\You&gt;</span> {CURSOR}
          </p>
        )}
      </OutputPreview>
      <p>
        The <code>$</code>, <code>%</code> or <code>&gt;</code> at the end means it&apos;s waiting for you.
        Now copy this command, paste it after the prompt and press <kbd>Enter</kbd>:
      </p>
      <CommandCard
        command="echo hello"
        description="Print 'hello' to the screen"
        showCheckbox
        persistKey="first-command-echo"
      />
      <OutputPreview title="Your terminal answers:">
        <p>hello</p>
      </OutputPreview>
      {os === "mac" ? (
        <p>
          Copy with the button on the command, and paste with <kbd>⌘</kbd> + <kbd>V</kbd> or a right-click.
        </p>
      ) : (
        <AlertCard variant="warning" title="Pasting works differently here">
          Copy with the button on the command. In the terminal, <strong>right-click</strong> to paste, or
          press <kbd>Ctrl</kbd> + <kbd>Shift</kbd> + <kbd>V</kbd>. In a terminal, <kbd>Ctrl</kbd> +{" "}
          <kbd>C</kbd> stops the command that&apos;s running.
        </AlertCard>
      )}
    </section>
  );
}

function WindowsContent() {
  return (
    <section className={styles.section}>
      <h2>
        <b>1</b>Install Windows Terminal
      </h2>
      <p>
        It&apos;s free, from the Microsoft Store. Windows 11 usually has it already: look for
        &quot;Terminal&quot; in the Start menu first.
      </p>
      <div className={styles.choices}>
        <TerminalCard
          name="Windows Terminal"
          description="From Microsoft, free"
          href="https://apps.microsoft.com/detail/9n0dx20hk701"
        />
      </div>
      <p>
        Open it and check that Windows has <Jargon term={ssh}>SSH</Jargon>, the program that connects you to
        your server. This should answer with a version number:
      </p>
      <CommandCard
        command="ssh -V"
        description="Check SSH version"
        showCheckbox
        persistKey="verify-ssh-windows"
      />
    </section>
  );
}

function WindowsGuide() {
  return (
    <SimplerGuide>
      <WhatIsATerminal />

      <GuideSection title="Install it">
        <div className="space-y-6">
          <GuideStep number={1} title="Open the Microsoft Store">
            Press the Windows key on your keyboard, type <strong>&quot;Microsoft Store&quot;</strong>, and
            click it in the list.
          </GuideStep>
          <GuideStep number={2} title="Search for Windows Terminal">
            Click the search box at the top, type <strong>&quot;Windows Terminal&quot;</strong> and press{" "}
            <kbd>Enter</kbd>. Click the one from Microsoft Corporation.
          </GuideStep>
          <GuideStep number={3} title="Install it">
            Click the blue <strong>&quot;Get&quot;</strong> or <strong>&quot;Install&quot;</strong> button.
            It takes a minute or two. When it&apos;s done, the button says &quot;Open&quot;.
          </GuideStep>
          <GuideStep number={4} title="Open it">
            Click <strong>&quot;Open&quot;</strong>. Later you find it in the Start menu when you type
            &quot;Terminal&quot;.
          </GuideStep>
        </div>
      </GuideSection>

      <GuideSection title="Check that SSH works">
        <div className="space-y-6">
          <GuideStep number={1} title="Type this in the terminal">
            <div className="my-2">
              <CodeBlock code="ssh -V" variant="compact" />
            </div>
            That&apos;s &quot;ssh&quot; in lowercase, a space, a dash, and a capital &quot;V&quot;.
          </GuideStep>
          <GuideStep number={2} title="Press Enter and read the answer">
            It looks something like <code>OpenSSH_for_Windows_9.5p1, LibreSSL 3.8.2</code>. The numbers
            don&apos;t matter, as long as it says &quot;OpenSSH&quot;.
          </GuideStep>
        </div>
      </GuideSection>

      <GuideTip>
        No SSH? Turn it on in Settings, under Apps and then Optional features. Add the one called
        &quot;OpenSSH Client&quot; and try <code>ssh -V</code> again.
      </GuideTip>

      <GuideCaution>
        Commands go into the Windows Terminal window, the dark one with a blinking cursor. They don&apos;t
        work in the search bar or in your browser.
      </GuideCaution>
    </SimplerGuide>
  );
}

export default function InstallTerminalPage() {
  const router = useRouter();
  const [os, , osLoaded] = useUserOS();
  const [isNavigating, setIsNavigating] = useState(false);
  const ready = osLoaded;

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "install_terminal",
    stepNumber: 2,
    stepTitle: "Install Terminal",
  });

  // Redirect if no OS selected or if Linux (Linux users skip this step)
  useEffect(() => {
    if (!ready) return;
    // Prerequisite/skip redirects use replace() so the page never becomes a
    // history entry (Back would otherwise bounce straight forward again).
    if (os === null) {
      router.replace(withCurrentSearch("/wizard/os-selection"));
    } else if (os === "linux") {
      // Linux users already have a terminal - skip to SSH key generation
      markStepComplete(2);
      router.replace(withCurrentSearch("/wizard/generate-ssh-key"));
    }
  }, [ready, os, router]);

  const handleContinue = useCallback(() => {
    markComplete({ selected_os: os });
    markStepComplete(2);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/generate-ssh-key"));
  }, [router, os, markComplete]);

  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: isNavigating,
    loading: isNavigating,
    label: "I installed it, continue",
  });

  // While the choice is being read, and for Linux, which goes straight on to step 3.
  if (!ready || !os || os === "linux") {
    return (
      <div className="flex items-center justify-center py-12">
        <Terminal className="h-8 w-8 animate-pulse text-muted-foreground" />
      </div>
    );
  }

  return (
    <StepPage heading={<InstallTerminalHeading />}>
      {os === "mac" ? <MacContent /> : <WindowsContent />}

      <TerminalBasicsSection os={os} />

      {os === "mac" ? <MacGuide /> : <WindowsGuide />}

      <Button
        ref={forwardCtaRef}
        data-wizard-primary-cta
        onClick={handleContinue}
        disabled={isNavigating}
        size="xl"
        className="max-sm:w-full"
        disableMotion
      >
        {isNavigating ? "Loading..." : "I installed it, continue"}
        <ArrowRight className="size-5" />
      </Button>
    </StepPage>
  );
}
