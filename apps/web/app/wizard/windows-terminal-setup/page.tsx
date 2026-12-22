"use client";

import { ArrowLeft, Check, Copy } from "lucide-react";
import { useRouter, useSearchParams } from "next/navigation";
import { type ReactNode, Suspense, useCallback, useEffect, useRef, useState } from "react";
import { DetailsSection, OutputPreview } from "@/components/alert-card";
import { GuideExplain, GuideSection, GuideTip, SimplerGuide } from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { CodeBlock } from "@/components/ui/code-block";
import { Code, INLINE_LINK, Kbd } from "@/components/wizard/inline";
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { buildWindowsTerminalProfileSshCommand, formatSshTarget } from "@/lib/commandBuilder";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { useSSHUsername, useVPSIP } from "@/lib/userPreferences";
import { cn, copyTextToClipboard, withCurrentSearch } from "@/lib/utils";
import { ACFS_RECOMMENDED_UBUNTU } from "@/lib/vpsProviders";

/** One numbered step: number and title on a line, everything else under it. */
function SetupStep({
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
      <h3 className="font-mono text-base font-bold tracking-tight text-foreground">
        {number}. {title}
      </h3>
      <div className="mt-2 max-w-[62ch] space-y-2 text-muted-foreground">{children}</div>
    </li>
  );
}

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
    return <StepLoading />;
  }

  return (
    <div className="space-y-10">
      <StepHeader
        time="about 3 minutes"
        lead="Add a profile to Windows Terminal and you can connect to your VPS with a single click, instead of opening PowerShell and typing your SSH command every time."
      >
        Windows Terminal: <span className="whitespace-nowrap">one-click</span> VPS access
      </StepHeader>

      <section>
        <h2 className={STEP_HEADING}>Add the profile</h2>
        <ol className="mt-4 divide-y divide-border border-y border-border">
          <SetupStep number={1} title="Open Windows Terminal settings">
            <p>
              Open Windows Terminal, then press <Kbd>Ctrl</Kbd> + <Kbd>,</Kbd> (comma) to open
              Settings.
            </p>
            <p>
              Or click the dropdown arrow (▼) next to the tab bar and select
              &quot;Settings&quot;.
            </p>
          </SetupStep>

          <SetupStep number={2} title="Add a new profile">
            <p>
              In the left sidebar, scroll down and click{" "}
              <strong className="font-semibold text-foreground">+ Add a new profile</strong>, then
              click <strong className="font-semibold text-foreground">New empty profile</strong>.
            </p>
          </SetupStep>

          <SetupStep number={3} title="Fill in the profile">
            <div className="space-y-6 pt-2">
              <div>
                <p className="mb-2 text-sm font-semibold text-foreground">Command line</p>
                <div className="flex items-stretch overflow-hidden rounded-lg border border-border bg-card">
                  <code
                    className="min-w-0 flex-1 overflow-x-auto whitespace-nowrap px-4 py-4 font-mono text-sm text-foreground scrollbar-hide focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
                    tabIndex={0}
                    role="region"
                    aria-label="Command line for the profile"
                  >
                    {sshCommandLine}
                  </code>
                  <Button
                    variant="ghost"
                    className={cn(
                      "h-auto min-h-13 shrink-0 rounded-none border-l border-border px-4 text-primary hover:text-primary focus-visible:ring-inset focus-visible:ring-offset-0 sm:min-w-26",
                      copied && "text-green hover:text-green",
                    )}
                    onClick={handleCopy}
                    aria-label={copied ? "Copied" : "Copy command line"}
                    disableMotion
                  >
                    {copied ? (
                      <Check className="size-4 text-green" aria-hidden="true" />
                    ) : (
                      <Copy className="size-4" aria-hidden="true" />
                    )}
                    {copied ? "Copied" : "Copy"}
                  </Button>
                </div>
                <p className="mt-2 text-sm">
                  This is your own SSH command, with your VPS IP ({displayIP}) filled in.
                </p>
              </div>
              <div>
                <p className="mb-2 text-sm font-semibold text-foreground">Name</p>
                <CodeBlock code="My VPS" variant="compact" />
                <p className="mt-2 text-sm">
                  Or whatever you prefer, like &quot;ACFS Server&quot; or &quot;Ubuntu VPS&quot;.
                </p>
              </div>
              <div>
                <p className="mb-2 text-sm font-semibold text-foreground">
                  Starting directory (optional)
                </p>
                <CodeBlock code="%USERPROFILE%" variant="compact" />
              </div>
              <div>
                <p className="mb-1 text-sm font-semibold text-foreground">Icon (optional)</p>
                <p className="text-sm">
                  You can pick any icon. The penguin emoji or a cloud works well for a Linux
                  server.
                </p>
              </div>
            </div>
          </SetupStep>

          <SetupStep number={4} title="Save and test">
            <p>
              Click <strong className="font-semibold text-foreground">Save</strong> at the bottom of
              the page.
            </p>
            <p>
              Now click the dropdown arrow (▼) next to your tabs. You should see your new &quot;My
              VPS&quot; profile. Click it to connect.
            </p>
          </SetupStep>
        </ol>
      </section>

      {/* What you'll see */}
      <OutputPreview title="What you should see when you click the profile">
        <div className="space-y-1">
          <p className="text-muted-foreground">
            Connecting to {formatSshTarget(effectiveUsername, displayIP)}...
          </p>
          <p>Welcome to Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS</p>
          <p className="text-green">{effectiveUsername}@vps:~$</p>
        </div>
      </OutputPreview>

      {/* Optional: Make it default */}
      <DetailsSection summary="Optional: make it your default profile">
        <div className="max-w-[68ch] space-y-3 text-sm leading-relaxed text-muted-foreground">
          <p>If you want Windows Terminal to open directly to your VPS every time:</p>
          <ol className="list-decimal space-y-1.5 pl-5">
            <li>Go to Settings → Startup</li>
            <li>Under &quot;Default profile&quot;, select your new &quot;My VPS&quot; profile</li>
            <li>Click Save</li>
          </ol>
        </div>
      </DetailsSection>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="Windows Terminal">
            <p>
              Windows Terminal is Microsoft&apos;s modern terminal app. It&apos;s better than the
              old Command Prompt because it supports tabs, colors, and customization.
            </p>
            <p className="mt-3">
              If you don&apos;t have it installed, you can get it free from the{" "}
              <a
                href="https://apps.microsoft.com/detail/9n0dx20hk701"
                target="_blank"
                rel="noopener noreferrer"
                className={INLINE_LINK}
              >
                Microsoft Store
                <span className="sr-only"> (opens in new tab)</span>
              </a>
              .
            </p>
          </GuideExplain>

          <GuideSection title="If it does not connect">
            <div className="space-y-4">
              <p>
                <strong>&quot;Permission denied&quot;.</strong> Make sure your SSH key file exists
                at <Code>%USERPROFILE%\.ssh\acfs_ed25519</Code>. If you used a different key name,
                update the command line accordingly.
              </p>
              <p>
                <strong>&quot;Connection refused&quot;.</strong> Double-check that your VPS IP (
                {displayIP}) is correct and the server is running.
              </p>
              <p>
                <strong>&quot;Host key verification failed&quot;.</strong> This can happen if you
                rebuilt your VPS. You may need to remove the old key from{" "}
                <Code>%USERPROFILE%\.ssh\known_hosts</Code>.
              </p>
            </div>
          </GuideSection>

          <GuideTip>
            You can create multiple profiles for different servers. Repeat these steps with
            different names and IP addresses.
          </GuideTip>
        </div>
      </SimplerGuide>

      {/* Back button */}
      <Button
        onClick={handleBack}
        variant="outline"
        size="lg"
        className="w-full sm:w-auto"
        disableMotion
      >
        <ArrowLeft aria-hidden="true" />
        Back to previous page
      </Button>
    </div>
  );
}

export default function WindowsTerminalSetupPage() {
  return (
    <Suspense fallback={<StepLoading />}>
      <WindowsTerminalSetupContent />
    </Suspense>
  );
}
