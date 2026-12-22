"use client";

import { ExternalLink } from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useState } from "react";
import { OutputPreview } from "@/components/alert-card";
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
import { Code, Kbd } from "@/components/wizard/inline";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { useUserOS } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete, useWizardForwardNav } from "@/lib/wizardSteps";

interface TerminalLinkProps {
  name: string;
  description: string;
  href: string;
}

function TerminalLink({ name, description, href }: TerminalLinkProps) {
  // Convert name to tracking ID (e.g., "Ghostty" -> "terminal-ghostty")
  const trackingId = `terminal-${name.toLowerCase().replace(/\s+/g, "-")}`;

  return (
    <TrackedLink
      href={href}
      trackingId={trackingId}
      className="group flex items-center justify-between gap-4 rounded-lg border border-border bg-card p-4 transition-colors hover:border-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
    >
      <span className="min-w-0">
        <span className="block font-mono text-lg font-bold tracking-tight text-foreground group-hover:text-primary">
          {name}
          <span className="sr-only"> (opens in new tab)</span>
        </span>
        <span className="mt-0.5 block text-sm text-muted-foreground">{description}</span>
      </span>
      <ExternalLink className="size-4 shrink-0 text-primary" aria-hidden="true" />
    </TrackedLink>
  );
}

// Direct download URLs for Mac terminals
const GHOSTTY_MAC_DMG = "https://release.files.ghostty.org/1.1.3/Ghostty.dmg";
const WEZTERM_MAC_DMG =
  "https://github.com/wez/wezterm/releases/download/20240203-110809-5046fc22/WezTerm-macos-20240203-110809-5046fc22.dmg";

function MacInstall() {
  return (
    <section className="space-y-4">
      <h2 className={STEP_HEADING}>Install Ghostty or WezTerm</h2>
      <div className="grid gap-2 sm:grid-cols-2 sm:gap-4">
        <TerminalLink
          name="Ghostty"
          description="Fast, native terminal"
          href="https://ghostty.org/download"
        />
        <TerminalLink
          name="WezTerm"
          description="GPU-accelerated terminal"
          href="https://wezfurlong.org/wezterm/installation.html"
        />
      </div>
      <p className="max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
        Either one is fine. Open it once after installing to make sure it works. The built-in
        Terminal.app works too; Ghostty and WezTerm are nicer to use. macOS already includes{" "}
        <Jargon term="ssh">SSH</Jargon>, so there is nothing else to install for connecting to your{" "}
        <Jargon term="vps">VPS</Jargon>.
      </p>
    </section>
  );
}

function WindowsInstall() {
  return (
    <section className="space-y-4">
      <h2 className={STEP_HEADING}>Install Windows Terminal</h2>
      <TerminalLink
        name="Windows Terminal"
        description="Microsoft Store (free)"
        href="https://apps.microsoft.com/detail/9n0dx20hk701"
      />
      <p className="text-sm text-muted-foreground">Open it once after installing.</p>
    </section>
  );
}

/** How to paste, per system: the one habit every later step depends on. */
function CopyPasteRows({ os }: { os: "mac" | "windows" }) {
  return (
    <dl className="divide-y divide-border border-y border-border text-sm leading-relaxed">
      <div className="grid gap-x-6 gap-y-1 py-3 sm:grid-cols-[9rem_minmax(0,1fr)]">
        <dt className="font-semibold text-foreground">The prompt</dt>
        <dd className="text-muted-foreground">
          The terminal shows some text ending in <Code>$</Code>, <Code>%</Code>
          {os === "windows" ? (
            <>
              , or <Code>&gt;</Code> (on Windows, <Code>PS C:\Users\You&gt;</Code>)
            </>
          ) : (
            <>
              , or <Code>&gt;</Code>
            </>
          )}
          , then a cursor. That means it is ready. You type after it and press <Kbd>Enter</Kbd>.
        </dd>
      </div>
      <div className="grid gap-x-6 gap-y-1 py-3 sm:grid-cols-[9rem_minmax(0,1fr)]">
        <dt className="font-semibold text-foreground">Copy from here</dt>
        <dd className="text-muted-foreground">Click Copy beside any command in this wizard.</dd>
      </div>
      <div className="grid gap-x-6 gap-y-1 py-3 sm:grid-cols-[9rem_minmax(0,1fr)]">
        <dt className="font-semibold text-foreground">Paste over there</dt>
        <dd className="text-muted-foreground">
          {os === "mac" ? (
            <>
              Press <Kbd>⌘ V</Kbd> in the terminal, or right-click and choose Paste.
            </>
          ) : (
            <>
              Right-click anywhere in the terminal, or press <Kbd>Ctrl Shift V</Kbd>. Careful:{" "}
              <Kbd>Ctrl C</Kbd> in a terminal means &quot;cancel&quot;, not copy.
            </>
          )}
        </dd>
      </div>
    </dl>
  );
}

/**
 * Terminal basics: prompts, copy and paste, and a first command that cannot
 * break anything, so a beginner knows the terminal works before relying on it.
 */
function FirstCommand({ os }: { os: "mac" | "windows" }) {
  return (
    <section className="space-y-4">
      <div>
        <h2 className={STEP_HEADING}>Run your first command</h2>
        <p className="mt-2 max-w-[62ch] text-muted-foreground">
          Open the terminal, paste this, and press Enter. It is harmless: it prints one word.
        </p>
      </div>
      <CommandCard
        command="echo hello"
        description="Print 'hello' to the screen"
        runLocation="local"
        showCheckbox
        persistKey="first-command-echo"
      />
      <OutputPreview title="You should see">
        <p className="text-green">hello</p>
      </OutputPreview>
      <CopyPasteRows os={os} />
      {os === "windows" && (
        <div className="space-y-4 pt-4">
          <div>
            <h2 className={STEP_HEADING}>Check that SSH is available</h2>
            <p className="mt-2 max-w-[62ch] text-muted-foreground">
              <Jargon term="ssh">SSH</Jargon> is how you will connect to your server. Run this in
              Windows Terminal; you should see a version number.
            </p>
          </div>
          <CommandCard
            command="ssh -V"
            description="Check SSH version"
            runLocation="local"
            showCheckbox
            persistKey="verify-ssh-windows"
          />
        </div>
      )}
    </section>
  );
}

function MacGuide() {
  return (
    <SimplerGuide>
      <div className="space-y-8">
        <GuideExplain term="a terminal">
          <p>
            A terminal is a program that lets you type commands to control your computer, instead of
            clicking buttons and icons. Think of it like texting your computer: you type a command,
            press Enter, and the computer does what you asked.
          </p>
          <p className="mt-3">
            You&apos;ll use it to connect to your remote server (
            <Jargon term="vps">VPS</Jargon>) and run programs there.
          </p>
        </GuideExplain>

        <GuideSection title="Download it directly">
          <p>
            These buttons start the download right away. If you can&apos;t decide, take{" "}
            <strong>Ghostty</strong>; it&apos;s fast and simple.
          </p>
          <div className="mt-4 flex flex-col gap-3 sm:flex-row">
            <DirectDownloadButton
              href={GHOSTTY_MAC_DMG}
              filename="Ghostty.dmg"
              label="Download Ghostty"
              sublabel="Recommended"
            />
            <DirectDownloadButton
              href={WEZTERM_MAC_DMG}
              filename="WezTerm.dmg"
              label="Download WezTerm"
              sublabel="Alternative, with more features"
            />
          </div>
        </GuideSection>

        <GuideSection title="Install it, step by step">
          <div className="space-y-5">
            <GuideStep number={1} title="Find the downloaded file">
              <p>
                Look for &quot;Ghostty.dmg&quot; or &quot;WezTerm.dmg&quot; in your browser&apos;s
                downloads and click it to open it.
              </p>
              <p className="mt-2">
                If you don&apos;t see it, open Finder, click &quot;Downloads&quot; in the left
                sidebar, and double-click the .dmg file.
              </p>
            </GuideStep>

            <GuideStep number={2} title="Install the app">
              A new window opens, showing the app icon and an &quot;Applications&quot; folder.{" "}
              <strong>Drag the app icon onto the Applications folder.</strong> This copies the app
              to your computer. Wait for the progress bar to finish.
            </GuideStep>

            <GuideStep number={3} title="Open the app">
              <ul className="list-disc space-y-2 pl-5">
                <li>
                  Press <Kbd>⌘ Space</Kbd> to open Spotlight (the search)
                </li>
                <li>Type &quot;Ghostty&quot; or &quot;WezTerm&quot;</li>
                <li>
                  Press <Kbd>Enter</Kbd> to open it
                </li>
              </ul>
            </GuideStep>

            <GuideStep number={4} title="Allow the app to run, if asked">
              <p>
                Your Mac might say the app is from an &quot;unidentified developer&quot;. This is
                normal for apps downloaded outside the App Store. If it happens:
              </p>
              <ul className="mt-2 list-disc space-y-1 pl-5">
                <li>Click &quot;Cancel&quot; on the popup</li>
                <li>
                  Open <strong>System Settings</strong> from the Apple menu
                </li>
                <li>Click &quot;Privacy &amp; Security&quot;</li>
                <li>Scroll down and click &quot;Open Anyway&quot; next to the app name</li>
              </ul>
            </GuideStep>
          </div>
        </GuideSection>

        <GuideTip>
          It worked if you see a window with a cursor and some text, usually your username and a $
          or % symbol. That&apos;s your terminal. Keep it open; you&apos;ll use it in the next steps.
        </GuideTip>

        <GuideCaution>
          If you see an error or the app won&apos;t open, try the other one. If you downloaded
          Ghostty, try WezTerm instead.
        </GuideCaution>
      </div>
    </SimplerGuide>
  );
}

function WindowsGuide() {
  return (
    <SimplerGuide>
      <div className="space-y-8">
        <GuideExplain term="a terminal">
          <p>
            A terminal is a program that lets you type commands to control your computer, instead of
            clicking buttons and icons. Think of it like texting your computer: you type a command,
            press Enter, and the computer does what you asked.
          </p>
          <p className="mt-3">
            Windows Terminal is Microsoft&apos;s own terminal app. It&apos;s free and does
            everything this setup needs.
          </p>
        </GuideExplain>

        <GuideSection title="Install it, step by step">
          <div className="space-y-5">
            <GuideStep number={1} title="Open the Microsoft Store">
              <ul className="list-disc space-y-2 pl-5">
                <li>
                  Click the <strong>Start button</strong> (the Windows icon at the bottom of the
                  screen), or press the Windows key on your keyboard
                </li>
                <li>
                  Type <strong>&quot;Microsoft Store&quot;</strong>
                </li>
                <li>Click the Microsoft Store app to open it</li>
              </ul>
            </GuideStep>

            <GuideStep number={2} title="Search for Windows Terminal">
              <ul className="list-disc space-y-2 pl-5">
                <li>
                  Click the <strong>search box</strong> at the top of the Store
                </li>
                <li>
                  Type <strong>&quot;Windows Terminal&quot;</strong> and press <Kbd>Enter</Kbd>
                </li>
                <li>
                  Click <strong>&quot;Windows Terminal&quot;</strong> by Microsoft Corporation
                </li>
              </ul>
            </GuideStep>

            <GuideStep number={3} title="Install the app">
              <ul className="list-disc space-y-2 pl-5">
                <li>
                  Click the <strong>blue &quot;Get&quot; or &quot;Install&quot; button</strong>
                </li>
                <li>Wait for it to download and install (this takes 1-2 minutes)</li>
                <li>When it is done, the button changes to &quot;Open&quot;</li>
              </ul>
            </GuideStep>

            <GuideStep number={4} title="Open Windows Terminal">
              Click <strong>&quot;Open&quot;</strong> in the Microsoft Store. Or click Start, type
              &quot;Terminal&quot;, and click Windows Terminal.
            </GuideStep>
          </div>
        </GuideSection>

        <GuideSection title="Check that SSH works">
          <p className="mb-4">Windows 10 and 11 come with SSH already installed. To check:</p>
          <div className="space-y-5">
            <GuideStep number={1} title="Type the command">
              In the Windows Terminal window, type exactly:
              <div className="mt-2">
                <CodeBlock code="ssh -V" variant="compact" />
              </div>
              <p className="mt-2 text-sm">
                That&apos;s &quot;ssh&quot; in lowercase, a space, a dash, and a capital
                &quot;V&quot;.
              </p>
            </GuideStep>

            <GuideStep number={2} title="Press Enter">
              Press the <Kbd>Enter</Kbd> key on your keyboard.
            </GuideStep>

            <GuideStep number={3} title="Check the result">
              <p>
                You should see something like <Code>OpenSSH_for_Windows_8.6p1, LibreSSL 3.4.3</Code>
                . The exact numbers don&apos;t matter, as long as you see &quot;OpenSSH&quot;.
              </p>
            </GuideStep>
          </div>
        </GuideSection>

        <GuideTip>
          If SSH isn&apos;t installed, go to Settings, then Apps, then Optional Features, then Add a
          feature. Search for &quot;OpenSSH Client&quot;, install it, and try the ssh -V command
          again.
        </GuideTip>

        <GuideCaution>
          Make sure you&apos;re typing commands in the Windows Terminal window, not in the search
          bar or a web browser. The terminal has a black background with white or colored text.
        </GuideCaution>
      </div>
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

  // Loading while reading the saved OS or during SSR. Linux users skip this
  // step, so they get the same neutral state rather than a flash of
  // Windows-specific content before the redirect effect runs.
  if (!ready || !os || os === "linux") {
    return <StepLoading />;
  }

  return (
    <div className="space-y-10">
      <StepHeader
        step={2}
        time="about 2 minutes"
        lead="The terminal is the app where you type commands. The rest of this setup happens in it."
      >
        Install a terminal
      </StepHeader>

      {/* OS-specific install */}
      {os === "mac" ? <MacInstall /> : <WindowsInstall />}

      <FirstCommand os={os} />

      {os === "mac" ? <MacGuide /> : <WindowsGuide />}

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
          {isNavigating ? "Loading…" : "I installed it, continue"}
        </Button>
      </div>
    </div>
  );
}
