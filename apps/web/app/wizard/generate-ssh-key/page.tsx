"use client";

import { ArrowRight, Key, Lock } from "lucide-react";
import { useRouter } from "next/navigation";
import type { ReactNode } from "react";
import { useCallback, useEffect, useState } from "react";
import { AlertCard, DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import home from "@/components/home/home.module.css";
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
import { StepPage } from "@/components/wizard/step-heading";
import { GenerateSSHKeyHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { privateKey, publicKey, terminal } from "@/lib/page-terms/wizard-setup";
import {
  SSH_FOLDER_PERMISSIONS_COMMAND,
  SSH_FOLDER_PERMISSIONS_WINDOWS_COMMAND,
} from "@/lib/sshCommands";
import { type OperatingSystem, useUserOS } from "@/lib/userOS";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";

const GENERATE_SSH_KEY_COMMAND = [
  "if [ -f ~/.ssh/acfs_ed25519 ]; then",
  "ssh-keygen -y -f ~/.ssh/acfs_ed25519 > ~/.ssh/acfs_ed25519.pub;",
  "else",
  'ssh-keygen -t ed25519 -C "acfs" -f ~/.ssh/acfs_ed25519 -N "";',
  "fi",
].join(" ");

// The empty-passphrase argument must adapt to the PowerShell version: Windows
// PowerShell 5.1 (and pwsh with Legacy argument passing) drops empty-string
// args to native commands, so ssh-keygen needs the literal '""' to receive an
// empty -N argument there. Under pwsh's Standard/Windows argument passing,
// '""' would become a literal two-character passphrase, so an actual empty
// string must be passed instead. The version guard matters: PS 5.1 ignores
// $PSNativeCommandArgumentPassing even if a profile script defines it.
const GENERATE_SSH_KEY_WINDOWS_COMMAND = [
  "if (Test-Path $HOME\\.ssh\\acfs_ed25519) {",
  "ssh-keygen -y -f $HOME\\.ssh\\acfs_ed25519 | Set-Content $HOME\\.ssh\\acfs_ed25519.pub",
  "} else {",
  "$NoPass = if ($PSVersionTable.PSVersion.Major -ge 7 -and (Test-Path variable:PSNativeCommandArgumentPassing) -and $PSNativeCommandArgumentPassing -ne 'Legacy') { '' } else { '\"\"' };",
  'ssh-keygen -t ed25519 -C "acfs" -f $HOME\\.ssh\\acfs_ed25519 -N $NoPass',
  "}",
].join(" ");

const SSH_FOLDER_PATHS: Record<OperatingSystem, string> = {
  mac: "/Users/yourname/.ssh/",
  linux: "/home/yourname/.ssh/",
  windows: "C:\\Users\\yourname\\.ssh\\",
};

const OPEN_TERMINAL_INSTRUCTIONS: Record<OperatingSystem, ReactNode> = {
  mac: (
    <>
      The one you installed, Ghostty or WezTerm. Press <kbd>⌘</kbd> + <kbd>Space</kbd>, type its name and
      press <kbd>Enter</kbd>.
    </>
  ),
  linux: (
    <>
      On most Linux systems <kbd>Ctrl</kbd> + <kbd>Alt</kbd> + <kbd>T</kbd> opens one. It&apos;s also in your
      applications menu.
    </>
  ),
  windows: <>Click Start, type &quot;Terminal&quot; and click Windows Terminal.</>,
};

const PASTE_INSTRUCTIONS: Record<OperatingSystem, ReactNode> = {
  mac: (
    <>
      press <kbd>⌘</kbd> + <kbd>V</kbd>
    </>
  ),
  linux: (
    <>
      press <kbd>Ctrl</kbd> + <kbd>Shift</kbd> + <kbd>V</kbd>
    </>
  ),
  windows: (
    <>
      right-click, or press <kbd>Ctrl</kbd> + <kbd>V</kbd>
    </>
  ),
};

const COPY_OUTPUT_INSTRUCTIONS: Record<OperatingSystem, ReactNode> = {
  mac: (
    <>
      Click it three times to select all of it, then press <kbd>⌘</kbd> + <kbd>C</kbd>.
    </>
  ),
  linux: (
    <>
      Click it three times to select all of it, then press <kbd>Ctrl</kbd> + <kbd>Shift</kbd> +{" "}
      <kbd>C</kbd>.
    </>
  ),
  windows: <>Click it three times to select all of it, then right-click to copy it.</>,
};

export default function GenerateSSHKeyPage() {
  const router = useRouter();
  const [os, , osLoaded] = useUserOS();
  const [isNavigating, setIsNavigating] = useState(false);
  const ready = osLoaded;
  const folderPermissionsCommand =
    os === "windows" ? SSH_FOLDER_PERMISSIONS_WINDOWS_COMMAND : SSH_FOLDER_PERMISSIONS_COMMAND;

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "generate_ssh_key",
    stepNumber: 3,
    stepTitle: "Generate SSH Key",
  });

  // Redirect if no OS selected (after hydration)
  useEffect(() => {
    if (!ready) return;
    if (os === null) {
      // Prerequisite redirect: replace() so Back does not land here again.
      router.replace(withCurrentSearch("/wizard/os-selection"));
    }
  }, [ready, os, router]);

  const handleContinue = useCallback(() => {
    markComplete();
    markStepComplete(3);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/rent-vps"));
  }, [router, markComplete]);

  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: isNavigating,
    loading: isNavigating,
    label: "I saved my public key",
  });

  if (!ready || !os) {
    return (
      <div className="flex items-center justify-center py-12">
        <Key className="h-8 w-8 animate-pulse text-muted-foreground" />
      </div>
    );
  }

  const keyFolder = SSH_FOLDER_PATHS[os];

  return (
    <StepPage heading={<GenerateSSHKeyHeading />}>
      <div className={styles.pair}>
        <div>
          <span>
            <Lock aria-hidden="true" />
          </span>
          <div>
            <p>The lock</p>
            <p>
              Your <Jargon term={publicKey}>public key</Jargon> goes on the server. Anybody may see it.
            </p>
            <code>acfs_ed25519.pub</code>
          </div>
        </div>
        <div>
          <span>
            <Key aria-hidden="true" />
          </span>
          <div>
            <p>The key</p>
            <p>
              Your <Jargon term={privateKey}>private key</Jargon> stays on this computer. Nobody else gets it.
            </p>
            <code>acfs_ed25519</code>
          </div>
        </div>
      </div>

      <section className={styles.section}>
        <h2>
          <b>1</b>Make a place for it
        </h2>
        <p>
          SSH keys live in a hidden folder called <code>.ssh</code>. On your computer that&apos;s{" "}
          <code>{keyFolder}</code>, or <code>{os === "windows" ? "$HOME\\.ssh" : "~/.ssh"}</code> for short.
          If you don&apos;t have it yet, this creates it.
        </p>
        <CommandCard
          command={SSH_FOLDER_PERMISSIONS_COMMAND}
          windowsCommand="if (!(Test-Path $HOME\.ssh)) { New-Item -ItemType Directory -Path $HOME\.ssh | Out-Null }"
          showCheckbox
          persistKey="prepare-ssh-folder"
        />
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Create the key
        </h2>
        <p>
          Run this in your <Jargon term={terminal}>terminal</Jargon>. It&apos;s safe to rerun: if you already
          have this key, you keep it, and only the public half is written again.
        </p>
        <CommandCard
          command={GENERATE_SSH_KEY_COMMAND}
          windowsCommand={GENERATE_SSH_KEY_WINDOWS_COMMAND}
          showCheckbox
          persistKey="generate-ssh-key"
        />
        <p>
          <strong>No prompts expected.</strong> It doesn&apos;t ask for a passphrase or whether to overwrite
          anything. I leave the passphrase out on purpose, because you&apos;d have to type it every time you
          connect.
        </p>
      </section>

      <section className={styles.section}>
        <h2>
          <b>3</b>Save your public key
        </h2>
        <p>
          This prints it. Copy the whole line, which starts with <code>ssh-ed25519</code>, and keep it in a
          notes app.
        </p>
        <CommandCard
          command="cat ~/.ssh/acfs_ed25519.pub"
          windowsCommand="type $HOME\.ssh\acfs_ed25519.pub"
          showCheckbox
          persistKey="copy-ssh-pubkey"
        />
        <OutputPreview title="It looks like this:">
          <p className="whitespace-nowrap">ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGx... acfs</p>
        </OutputPreview>
        <AlertCard variant="warning" title="You may need it once more">
          If you create your VPS with only a password, you&apos;ll paste the public key after the installation.
          Give it to each setup once, not in several steps. If that happens anyway, ACFS skips the copies.
        </AlertCard>
      </section>

      <section className={styles.section}>
        <h2>If it doesn&apos;t work</h2>
        <div>
          <DetailsSection summary="No such file or directory">
            <p>
              The folder is missing. Run part 1 again, or{" "}
              <code>{os === "windows" ? "mkdir $HOME\\.ssh" : "mkdir -p ~/.ssh"}</code>.
            </p>
          </DetailsSection>
          <DetailsSection summary="Permission denied">
            <div className="space-y-4">
              <p>Your computer won&apos;t let you write in the folder. This makes it yours again:</p>
              <CommandCard command={folderPermissionsCommand} runLocation="local" />
              <p>Then create the key again.</p>
            </div>
          </DetailsSection>
          <DetailsSection summary="It says that the file already exists">
            <p>
              Then only part of the command got copied. The whole one from part 2 looks for an old key first
              and never asks to overwrite it. If you have a key you&apos;d like to use instead, that works
              too: save the content of its <code>.pub</code> file.
            </p>
          </DetailsSection>
        </div>
      </section>

      <p className={styles.text}>
        Your keys never leave your computer. This page only shows you what to type, and it can&apos;t see any
        of it. If you want to be sure, read{" "}
        <a
          href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup"
          target="_blank"
          rel="noopener noreferrer"
          className={home.link}
        >
          the source code
          <span className="sr-only"> (opens in new tab)</span>
        </a>
        .
      </p>

      <SimplerGuide>
        <GuideExplain term="an SSH key">
          <p>
            It&apos;s how your server knows that it&apos;s you, without a password. You don&apos;t type it.
            It&apos;s a pair of files on your computer, and the two belong together:
          </p>
          <ul className="mt-4 space-y-3">
            <li>
              <strong>The public key</strong> is like a lock. You put it on your server.
            </li>
            <li>
              <strong>The private key</strong> is the only thing that opens that lock. It never leaves your
              computer, like the key to your house.
            </li>
          </ul>
        </GuideExplain>

        <GuideSection title="Create it, one thing at a time">
          <div className="space-y-6">
            <GuideStep number={1} title="Open your terminal">
              {OPEN_TERMINAL_INSTRUCTIONS[os]}
            </GuideStep>
            <GuideStep number={2} title="Copy the command from part 2">
              Click the white copy button next to the command. Now it&apos;s in your clipboard.
            </GuideStep>
            <GuideStep number={3} title="Paste it and run it">
              Click in the terminal window, then {PASTE_INSTRUCTIONS[os]}. Press <kbd>Enter</kbd>.
            </GuideStep>
            <GuideStep number={4} title="Read what it says">
              <p className="mb-3">The first time, you see something like this:</p>
              <OutputPreview>
                <p>Your identification has been saved in {keyFolder}acfs_ed25519</p>
                <p>Your public key has been saved in {keyFolder}acfs_ed25519.pub</p>
                <p>The key fingerprint is:</p>
                <p>SHA256:xYz123abc... acfs</p>
                <p>The key&apos;s randomart image is:</p>
                <pre>{`+--[ED25519 256]--+
|     .o+*o.      |
|    . o.=o+ .    |
|     . =.= o     |
|      o + = .    |
|     . S o = .   |
|      o + o +    |
|     . = = * o   |
|    . o.=.X.*.   |
|     ..+.o+E=.   |
+----[SHA256]-----+`}</pre>
              </OutputPreview>
              <p className="mt-3">
                The odd little picture means that it worked. If you already had the key, you see almost
                nothing, and that&apos;s fine too.
              </p>
            </GuideStep>
            <GuideStep number={5} title="Check that both files are there">
              <div className="my-3">
                <CommandCard
                  command="ls -la ~/.ssh/acfs_*"
                  windowsCommand="dir $HOME\.ssh\acfs_*"
                  description="List your new key files"
                />
              </div>
              <code>acfs_ed25519</code> is the private one, which stays secret. <code>acfs_ed25519.pub</code>{" "}
              is the public one.
            </GuideStep>
          </div>
        </GuideSection>

        <GuideSection title="Save the public key">
          <div className="space-y-6">
            <GuideStep number={1} title="Run the command from part 3">
              Copy it, paste it into the terminal and press <kbd>Enter</kbd>. A long line appears that starts
              with <code>ssh-ed25519</code> and ends with <code>acfs</code>.
            </GuideStep>
            <GuideStep number={2} title="Copy the whole line">
              {COPY_OUTPUT_INSTRUCTIONS[os]}
            </GuideStep>
            <GuideStep number={3} title="Put it in your notes">
              You don&apos;t need it to create the server, where we&apos;ll use a password. You may need it
              after the installer has finished.
            </GuideStep>
          </div>
        </GuideSection>

        <GuideTip>
          If it says &quot;command not found&quot;, look at where you&apos;re typing. Commands go into the
          terminal, not into your browser or a text editor.
        </GuideTip>

        <GuideCaution>
          Never give anybody your private key, the file without <code>.pub</code> at the end. If somebody asks
          you for it, it&apos;s a scam.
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
        {isNavigating ? "Loading..." : "I saved my public key"}
        <ArrowRight className="size-5" />
      </Button>
    </StepPage>
  );
}
