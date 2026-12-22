"use client";

import { useRouter } from "next/navigation";
import type { ReactNode } from "react";
import { useCallback, useEffect, useState } from "react";
import { AlertCard, DetailsSection, OutputPreview } from "@/components/alert-card";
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
import { CodeBlock } from "@/components/ui/code-block";
import { Code, INLINE_LINK, Kbd } from "@/components/wizard/inline";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { type OperatingSystem, useUserOS } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { markStepComplete, useWizardForwardNav } from "@/lib/wizardSteps";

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

const OS_DISPLAY_NAMES: Record<OperatingSystem, string> = {
  mac: "Mac",
  linux: "Linux",
  windows: "Windows",
};

const SSH_FOLDER_PATHS: Record<OperatingSystem, string> = {
  mac: "/Users/yourname/.ssh/",
  linux: "/home/yourname/.ssh/",
  windows: "C:\\Users\\yourname\\.ssh\\",
};

const OPEN_TERMINAL_INSTRUCTIONS: Record<OperatingSystem, ReactNode> = {
  mac: (
    <>
      Open the terminal app you installed (Ghostty or WezTerm). You can press <Kbd>⌘ Space</Kbd>,
      type the name, and press Enter.
    </>
  ),
  linux: (
    <>
      Open your terminal emulator. On most Linux distributions, press <Kbd>Ctrl Alt T</Kbd>, or find
      Terminal in your applications menu.
    </>
  ),
  windows: (
    <>
      Open Windows Terminal. Click Start, type &quot;Terminal&quot;, and click on Windows Terminal.
    </>
  ),
};

export default function GenerateSSHKeyPage() {
  const router = useRouter();
  const [os, , osLoaded] = useUserOS();
  const [isNavigating, setIsNavigating] = useState(false);
  const ready = osLoaded;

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
    return <StepLoading />;
  }

  return (
    <div className="space-y-10">
      <StepHeader
        step={3}
        time="about 2 minutes"
        lead={
          <>
            This is the login key for your <Jargon term="vps">VPS</Jargon>. Three commands, all run
            in the terminal on your own computer.
          </>
        }
      >
        Create your SSH key
      </StepHeader>

      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>1. Make sure the SSH folder exists</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            Your key files will be saved in this folder. If it is already there, nothing changes.
          </p>
        </div>
        <CommandCard
          command="mkdir -p ~/.ssh && chmod 700 ~/.ssh"
          windowsCommand="if (!(Test-Path $HOME\\.ssh)) { New-Item -ItemType Directory -Path $HOME\\.ssh | Out-Null }"
          runLocation="local"
          showCheckbox
          persistKey="prepare-ssh-folder"
        />
      </section>

      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>2. Generate or reuse the key</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            This creates a new Ed25519 key with an empty passphrase. It is safe to rerun: if the
            ACFS key already exists, it keeps your private key and refreshes the public key file.
          </p>
        </div>
        <CommandCard
          command={GENERATE_SSH_KEY_COMMAND}
          windowsCommand={GENERATE_SSH_KEY_WINDOWS_COMMAND}
          runLocation="local"
          showCheckbox
          persistKey="generate-ssh-key"
        />
        <p className="max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
          <strong className="text-foreground">No prompts expected:</strong> you should not need to
          answer an overwrite or passphrase question.
        </p>
      </section>

      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>3. Copy your public key</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            This prints one long line that starts with <Code>ssh-ed25519</Code>. Copy all of it and
            save it somewhere safe, like a notes app.
          </p>
        </div>
        <CommandCard
          command="cat ~/.ssh/acfs_ed25519.pub"
          windowsCommand="type $HOME\\.ssh\\acfs_ed25519.pub"
          runLocation="local"
          showCheckbox
          persistKey="copy-ssh-pubkey"
        />
        <AlertCard variant="warning" title="Save your public key for later">
          If your VPS was created with password-only access, you may need it for the follow-up SSH
          key command after installation. Do not paste the same public key into multiple setup steps;
          if that already happened, ACFS skips exact duplicate key lines when it copies server keys.
        </AlertCard>
      </section>

      {/* Reference: consecutive disclosures share their hairlines */}
      <div>
        <DetailsSection summary="How SSH keys work, and where they are stored">
          <div className="space-y-4 text-sm leading-relaxed text-muted-foreground">
            <p>
              You&apos;re creating a <strong className="text-foreground">key pair</strong>: a{" "}
              <Jargon term="private-key">private key</Jargon> (stays on your computer) and a{" "}
              <Jargon term="public-key">public key</Jargon> (safe to share when setting up server
              login). Think of a lock and its key: you share the lock, but only you have the key.
            </p>
            <p>
              Both are files in a folder called <Code>~/.ssh</Code>. On {OS_DISPLAY_NAMES[os]} that
              is <Code>{SSH_FOLDER_PATHS[os]}</Code>. The <Code>~</Code> symbol is shorthand for
              your home folder, and the <Code>.</Code> at the start of the name makes the folder
              hidden, which is normal for config files.
            </p>
          </div>
        </DetailsSection>
        <DetailsSection summary="Can this website see my keys?">
          <p className="text-sm leading-relaxed text-muted-foreground">
            No. Your keys never leave your computer. These commands run entirely on your machine, and
            this website cannot see, access, or store your SSH keys. It only shows you what to type.
            The{" "}
            <a
              href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup"
              target="_blank"
              rel="noopener noreferrer"
              className={INLINE_LINK}
            >
              entire codebase is open source
              <span className="sr-only"> (opens in new tab)</span>
            </a>
            .
          </p>
        </DetailsSection>
        <DetailsSection summary="Having trouble? Common fixes">
          <dl className="space-y-4 text-sm leading-relaxed">
            <div>
              <dt className="font-semibold text-foreground">
                &quot;No such file or directory&quot; error
              </dt>
              <dd className="mt-1 text-muted-foreground">
                Create the .ssh folder first: <Code>mkdir -p ~/.ssh</Code>
              </dd>
            </div>
            <div>
              <dt className="font-semibold text-foreground">&quot;Permission denied&quot; error</dt>
              <dd className="mt-1 text-muted-foreground">
                Fix folder permissions: <Code>chmod 700 ~/.ssh</Code>
              </dd>
            </div>
            <div>
              <dt className="font-semibold text-foreground">Key file already exists</dt>
              <dd className="mt-1 text-muted-foreground">
                If you already have a key, you can use that one. Copy the .pub file content.
              </dd>
            </div>
          </dl>
        </DetailsSection>
      </div>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="an SSH key">
            <p>
              An SSH key is like a special password that lets you securely connect to another
              computer over the internet. Unlike a password you type, it is a pair of files stored
              on your computer:
            </p>
            <ul className="mt-3 list-disc space-y-3 pl-5">
              <li>
                <strong>Private key:</strong> your secret. It stays on your computer and you never
                share it with anyone. It&apos;s like the key to your house.
              </li>
              <li>
                <strong>Public key:</strong> the one you share with your server. It&apos;s like
                giving someone a copy of your lock, so they know it&apos;s really you when you
                connect.
              </li>
            </ul>
          </GuideExplain>

          <GuideSection title="Create the key, step by step">
            <div className="space-y-5">
              <GuideStep number={1} title="Open your terminal">
                {OPEN_TERMINAL_INSTRUCTIONS[os]}
              </GuideStep>

              <GuideStep number={2} title="Copy the command">
                Start with command 1 above. Click <strong>Copy</strong> on the right side of its
                box. This copies the command to your clipboard.
              </GuideStep>

              <GuideStep number={3} title="Paste and run the command">
                <p>Click inside the terminal window to make sure it&apos;s active. Then paste:</p>
                <ul className="mt-2 list-disc space-y-1 pl-5">
                  <li>
                    <strong>Mac:</strong> press <Kbd>⌘ V</Kbd>
                  </li>
                  <li>
                    <strong>Linux:</strong> press <Kbd>Ctrl Shift V</Kbd>
                  </li>
                  <li>
                    <strong>Windows:</strong> right-click inside the terminal, or press{" "}
                    <Kbd>Ctrl V</Kbd>
                  </li>
                </ul>
                <p className="mt-2">
                  Press <Kbd>Enter</Kbd> to run it. Then do the same with command 2.
                </p>
              </GuideStep>

              <GuideStep number={4} title="Let command 2 finish">
                <p>
                  It handles the file path and the empty passphrase for you, and checks for an
                  existing ACFS key before creating anything new.
                </p>
                <div className="mt-4 space-y-2">
                  <OutputPreview title="On your first run, you will see something like">
                    <p className="text-green">
                      Your identification has been saved in /Users/you/.ssh/acfs_ed25519
                    </p>
                    <p className="text-green">
                      Your public key has been saved in /Users/you/.ssh/acfs_ed25519.pub
                    </p>
                    <p className="mt-2 text-muted-foreground">The key fingerprint is:</p>
                    <p className="text-muted-foreground">SHA256:xYz123abc... acfs</p>
                    <p className="mt-2 text-muted-foreground">The key&apos;s randomart image is:</p>
                    <pre className="text-xs text-muted-foreground">{`+--[ED25519 256]--+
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
                  <p>
                    The random-looking pattern means it worked. The paths are where your two key
                    files were saved.
                  </p>
                </div>
                <p className="mt-4">
                  <strong>If you already ran this before,</strong> you may see little or no output.
                  The command rebuilds acfs_ed25519.pub from your existing private key, and it
                  should not ask whether to overwrite your key.
                </p>
              </GuideStep>
            </div>
          </GuideSection>

          <GuideExplain term="Why is there no passphrase?">
            A passphrase would add an extra password you&apos;d have to type every time you connect.
            For a development VPS that you control, this extra security isn&apos;t necessary and
            would slow you down. Your private key file never leaves your computer.
          </GuideExplain>

          <GuideSection title="Check that your key was created">
            <CommandCard
              command="ls -la ~/.ssh/acfs_*"
              windowsCommand="dir $HOME\\.ssh\\acfs_*"
              description="List your new key files"
            />
            <p className="mt-4">You should see two files:</p>
            <ul className="mt-2 list-disc space-y-1 pl-5">
              <li>
                <Code>acfs_ed25519</Code> is your <strong>private key</strong>. Keep it secret.
              </li>
              <li>
                <Code>acfs_ed25519.pub</Code> is your <strong>public key</strong>. This one gets
                shared.
              </li>
            </ul>
          </GuideSection>

          <GuideSection title="Copy your public key, step by step">
            <div className="space-y-5">
              <GuideStep number={1} title="Run command 3">
                It is the one that starts with &quot;cat&quot; or &quot;type&quot;. Click Copy,
                paste it into the terminal, and press Enter.
              </GuideStep>

              <GuideStep number={2} title="Select and copy the output">
                <p>
                  You&apos;ll see a long line of text that starts with <Code>ssh-ed25519</Code>.
                  This is your public key. To copy it:
                </p>
                <ul className="mt-2 list-disc space-y-1 pl-5">
                  <li>
                    <strong>Mac:</strong> triple-click to select the whole line, then{" "}
                    <Kbd>⌘ C</Kbd>
                  </li>
                  <li>
                    <strong>Linux:</strong> triple-click to select the whole line, then{" "}
                    <Kbd>Ctrl Shift C</Kbd>
                  </li>
                  <li>
                    <strong>Windows:</strong> triple-click to select, then right-click to copy
                  </li>
                </ul>
              </GuideStep>

              <GuideStep number={3} title="Save it somewhere safe">
                Open a notes app (Notes on Mac, Notepad on Windows, or any text editor on Linux) and
                paste your public key there. You may need it for the follow-up SSH key command after
                the installer finishes. You won&apos;t need it when creating the VPS; that step uses
                a password.
              </GuideStep>
            </div>
          </GuideSection>

          <GuideTip>
            Your public key looks something like this:
            <div className="my-2">
              <CodeBlock code="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGx... acfs" variant="compact" />
            </div>
            Copy the whole thing, from &quot;ssh-ed25519&quot; to &quot;acfs&quot;.
          </GuideTip>

          <GuideCaution>
            <strong>Never share your private key.</strong> That is the file without &quot;.pub&quot;
            at the end. Only share the public key, the one that ends in &quot;.pub&quot;. If anyone
            asks for your private key, that&apos;s a scam.
          </GuideCaution>

          <GuideSection title="What if something went wrong?">
            <ul className="list-disc space-y-3 pl-5">
              <li>
                <strong>&quot;Command not found&quot;:</strong> make sure you&apos;re in the
                terminal, not in a web browser or text editor.
              </li>
              <li>
                <strong>&quot;Permission denied&quot;:</strong> run this first, then run command 2
                again:
                <div className="mt-2">
                  <CodeBlock code="mkdir -p ~/.ssh && chmod 700 ~/.ssh" variant="compact" />
                </div>
              </li>
              <li>
                <strong>&quot;File already exists&quot;:</strong> make sure you copied the full
                command 2. It checks for an existing private key first and should not ask to
                overwrite it.
              </li>
            </ul>
          </GuideSection>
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
          {isNavigating ? "Loading…" : "I saved my public key"}
        </Button>
      </div>
    </div>
  );
}
