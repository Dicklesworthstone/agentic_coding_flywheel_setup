"use client";

import { ArrowLeft, Check, Copy, Plus, RefreshCw, Save } from "lucide-react";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useRef, useState } from "react";
import { DetailsSection, OutputPreview } from "@/components/alert-card";
import home from "@/components/home/home.module.css";
import { GuideExplain, GuideTip, SimplerGuide } from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { CodeBlock } from "@/components/ui/code-block";
import { StepPage, WindowsTerminalHeading } from "@/components/wizard/step-heading";
import styles from "@/components/wizard/wizard.module.css";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { buildWindowsTerminalProfileSshCommand } from "@/lib/sshCommands";
import { useSSHUsername, useVPSIP } from "@/lib/userPreferences";
import { copyTextToClipboard, withCurrentSearch } from "@/lib/utils";
import { ACFS_RECOMMENDED_UBUNTU } from "@/lib/vpsProviders";

function WindowsTerminalSetupContent() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const [vpsIP, , vpsIPLoaded] = useVPSIP();
  const [sshUsername, , sshUsernameLoaded] = useSSHUsername();
  const [copied, setCopied] = useState(false);
  const copyResetTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const ready = vpsIPLoaded && sshUsernameLoaded;

  // Analytics tracking for this wizard step
  useWizardAnalytics({
    step: "windows_terminal_setup",
    stepNumber: 0, // Bonus/optional step
    stepTitle: "Windows Terminal Setup",
  });

  // Redirect if no VPS IP (after hydration)
  useEffect(() => {
    if (!ready) return;
    if (vpsIP === null) {
      // Prerequisite redirect: replace() so Back does not land here again.
      router.replace(withCurrentSearch("/wizard/create-vps"));
    }
  }, [ready, vpsIP, router]);

  useEffect(() => {
    return () => {
      if (copyResetTimerRef.current) {
        clearTimeout(copyResetTimerRef.current);
      }
    };
  }, []);

  const buildFallbackHref = useCallback((path: string) => {
    if (typeof window === "undefined") return path;

    const params = new URLSearchParams(window.location.search);
    params.delete("from");

    const search = params.toString();
    return search ? `${path}?${search}` : path;
  }, []);

  const handleBack = useCallback(() => {
    const fromParam = searchParams?.get("from") ?? null;
    const hasUsableHistory = typeof window !== "undefined" && window.history.length > 1;

    let sameOriginReferrer = false;
    if (typeof window !== "undefined" && document.referrer) {
      try {
        sameOriginReferrer = new URL(document.referrer).origin === window.location.origin;
      } catch {
        sameOriginReferrer = false;
      }
    }

    // If they came from another page in our app, go back
    if (fromParam !== null && hasUsableHistory && sameOriginReferrer) {
      router.back();
      return;
    }

    const fallbackPath =
      fromParam === "launch-onboarding"
        ? "/wizard/launch-onboarding"
        : "/wizard/verify-key-connection";
    router.push(buildFallbackHref(fallbackPath));
  }, [buildFallbackHref, router, searchParams]);

  const displayIP = vpsIP || "YOUR_VPS_IP";
  const effectiveUsername = sshUsername.trim() || "ubuntu";
  // Use %USERPROFILE% (not $HOME): the Windows Terminal profile `commandline`
  // context does not expand PowerShell's $HOME before launching ssh, so the key
  // path would be passed literally and OpenSSH would fall back to password auth
  // (#302). %USERPROFILE% is expanded by Windows in this context.
  const sshCommandLine = buildWindowsTerminalProfileSshCommand(effectiveUsername, displayIP);

  const handleCopy = async () => {
    const copiedOk = await copyTextToClipboard(sshCommandLine);
    if (!copiedOk) {
      return;
    }
    setCopied(true);
    if (copyResetTimerRef.current) {
      clearTimeout(copyResetTimerRef.current);
    }
    copyResetTimerRef.current = setTimeout(() => {
      setCopied(false);
      copyResetTimerRef.current = null;
    }, 2000);
  };

  if (!ready || !vpsIP) {
    return (
      <div className="flex items-center justify-center py-12">
        <RefreshCw className="h-8 w-8 animate-spin text-muted-foreground" />
      </div>
    );
  }

  return (
    <StepPage heading={<WindowsTerminalHeading />}>
      <section className={styles.section}>
        <h2>
          <b>1</b>Open the settings
        </h2>
        <p>
          In Windows Terminal, press <kbd>Ctrl</kbd> + <kbd>,</kbd> (that&apos;s a comma). Or click the small
          arrow next to the tabs and select <strong>Settings</strong>.
        </p>
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Add a profile
        </h2>
        <p>
          In the left sidebar, scroll down and click{" "}
          <strong className="whitespace-nowrap">
            <Plus className="-mt-0.5 inline size-4" aria-hidden="true" /> Add a new profile
          </strong>
          . Then click <strong>New empty profile</strong>.
        </p>
      </section>

      <section className={styles.section}>
        <h2>
          <b>3</b>Fill it in
        </h2>
        <dl className={styles.facts}>
          <div>
            <dt>Name</dt>
            <dd>
              <CodeBlock code="My VPS" variant="compact" />
              <p className="mt-2">Or whatever you like, for example &quot;ACFS Server&quot;.</p>
            </dd>
          </div>
          <div>
            <dt>Command line</dt>
            <dd>
              <div className="flex items-start rounded-lg bg-muted">
                <code className="min-w-0 flex-1 px-3 py-2.5 font-mono text-sm wrap-anywhere">
                  {sshCommandLine}
                </code>
                <Button
                  variant="ghost"
                  size="icon"
                  className="shrink-0"
                  onClick={handleCopy}
                  aria-label={copied ? "Copied" : "Copy command line"}
                >
                  {copied ? <Check className="size-5 text-green" /> : <Copy className="size-5" />}
                </Button>
              </div>
              <p className="mt-2">This is your own SSH command, with the address of your VPS in it.</p>
            </dd>
          </div>
          <div>
            <dt>Starting directory</dt>
            <dd>
              <CodeBlock code="%USERPROFILE%" variant="compact" />
              <p className="mt-2">Optional.</p>
            </dd>
          </div>
          <div>
            <dt>Icon</dt>
            <dd>Optional, and any will do. A penguin or a cloud emoji suits a Linux server.</dd>
          </div>
        </dl>
      </section>

      <section className={styles.section}>
        <h2>
          <b>4</b>Save it and try it
        </h2>
        <p>
          Click{" "}
          <strong className="whitespace-nowrap">
            <Save className="-mt-0.5 inline size-4" aria-hidden="true" /> Save
          </strong>{" "}
          at the bottom of the page. Then click the small arrow next to your tabs again: &quot;My VPS&quot; is in
          the list now. Click it, and you&apos;re connected.
        </p>
        <OutputPreview title="You see something like this:">
          <p>Welcome to Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS</p>
          <p className="text-green">{effectiveUsername}@vps:~$</p>
        </OutputPreview>
      </section>

      <section className={styles.section}>
        <h2>Make it the default, if you like</h2>
        <p>
          Then Windows Terminal connects to your VPS every time you open it. In the settings, click{" "}
          <strong>Startup</strong>, pick &quot;My VPS&quot; under <strong>Default profile</strong>, and click{" "}
          <strong>Save</strong>.
        </p>
      </section>

      <section className={styles.section}>
        <h2>If it doesn&apos;t connect</h2>
        <div>
          <DetailsSection summary="Permission denied">
            <p className={styles.text}>
              Your SSH key should be at <code>%USERPROFILE%\.ssh\acfs_ed25519</code>. If you gave it a different
              name, change the command line to match.
            </p>
          </DetailsSection>
          <DetailsSection summary="Connection refused">
            <p className={styles.text}>
              Check that <code>{displayIP}</code> really is the address of your VPS, and that the server is
              running.
            </p>
          </DetailsSection>
          <DetailsSection summary="Host key verification failed">
            <p className={styles.text}>
              This can happen after you rebuild your VPS, because it has a new key then. Remove the old one from{" "}
              <code>%USERPROFILE%\.ssh\known_hosts</code>.
            </p>
          </DetailsSection>
        </div>
      </section>

      <SimplerGuide>
        <GuideExplain term="Windows Terminal">
          Microsoft&apos;s modern terminal app. It&apos;s better than the old Command Prompt: it has tabs and
          colors, and you can set it up the way you like. If you don&apos;t have it yet, it&apos;s free in the{" "}
          <a
            href="https://apps.microsoft.com/detail/9n0dx20hk701"
            target="_blank"
            rel="noopener noreferrer"
            className={home.link}
          >
            Microsoft Store<span className="sr-only"> (opens in new tab)</span>
          </a>
          .
        </GuideExplain>

        <GuideTip>
          You can make a profile for every server you have. Do the same again, with another name and another
          address.
        </GuideTip>
      </SimplerGuide>

      <Button onClick={handleBack} variant="outline" size="xl" className="max-sm:w-full" disableMotion>
        <ArrowLeft className="size-5" />
        Back to previous page
      </Button>
    </StepPage>
  );
}

export default function WindowsTerminalSetupPage() {
  return (
    <Suspense
      fallback={
        <div className="flex items-center justify-center py-12">
          <RefreshCw className="h-8 w-8 animate-spin text-muted-foreground" />
        </div>
      }
    >
      <WindowsTerminalSetupContent />
    </Suspense>
  );
}
