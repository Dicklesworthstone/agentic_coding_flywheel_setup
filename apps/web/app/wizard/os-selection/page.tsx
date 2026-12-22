"use client";

import { Apple, ChevronRight, Monitor, Terminal } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useState } from "react";
import { GuideExplain, GuideSection, GuideTip, SimplerGuide } from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { OpenOnComputer } from "@/components/wizard/open-on-computer";
import { StepHeader } from "@/components/wizard/step-header";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { type OperatingSystem, useDetectedOS, useUserOS } from "@/lib/userPreferences";
import { cn, withCurrentSearch } from "@/lib/utils";
import { markStepComplete, useWizardForwardNav } from "@/lib/wizardSteps";

interface OSOptionProps {
  icon: React.ReactNode;
  title: string;
  description: string;
  selected: boolean;
  detected?: boolean;
  onClick: () => void;
}

/** One radio: a compact row on phones, a column of the three-up group above. */
function OSOption({ icon, title, description, selected, detected, onClick }: OSOptionProps) {
  return (
    <button
      type="button"
      className={cn(
        "relative flex w-full items-center gap-4 rounded-lg border p-4 text-left transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background sm:flex-col sm:items-start sm:gap-6 sm:p-5",
        selected
          ? "border-primary bg-primary/5"
          : "border-border bg-card hover:border-muted-foreground",
      )}
      style={{ touchAction: "manipulation" }}
      onClick={onClick}
      role="radio"
      tabIndex={0}
      onKeyDown={(e) => {
        if (e.key === "Enter" || e.key === " ") {
          e.preventDefault();
          onClick();
        }
      }}
      aria-checked={selected}
    >
      <span className={cn("shrink-0", selected ? "text-primary" : "text-muted-foreground")}>
        {icon}
      </span>

      <span className="min-w-0 flex-1">
        <span className="flex items-baseline gap-2">
          <span className="font-mono text-lg font-bold leading-tight tracking-tight text-foreground">
            {title}
          </span>
          {detected && <span className="text-xs text-muted-foreground">Detected</span>}
        </span>
        <span className="mt-1 block text-sm leading-snug text-muted-foreground">{description}</span>
      </span>

      {/* The radio mark */}
      <span
        aria-hidden="true"
        className={cn(
          "flex size-5 shrink-0 items-center justify-center rounded-full border-2 sm:absolute sm:right-5 sm:top-5",
          selected ? "border-primary" : "border-muted-foreground",
        )}
      >
        {selected && <span className="size-2.5 rounded-full bg-primary" />}
      </span>
    </button>
  );
}

export default function OSSelectionPage() {
  const router = useRouter();
  const [storedOS, setStoredOS] = useUserOS();
  const detectedOS = useDetectedOS();
  const [isNavigating, setIsNavigating] = useState(false);

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "os_selection",
    stepNumber: 1,
    stepTitle: "OS Selection",
  });

  // Use stored OS if available, otherwise use detected OS
  const selectedOS = storedOS ?? detectedOS;
  const hasDetection = detectedOS !== null;

  // Select OS without navigating
  const handleSelectOS = useCallback(
    (os: OperatingSystem) => {
      setStoredOS(os);
    },
    [setStoredOS],
  );

  // Navigate only when Continue is clicked
  const handleContinue = useCallback(() => {
    if (selectedOS) {
      // Confirm the selection explicitly so subsequent steps can rely on it.
      setStoredOS(selectedOS);
      markComplete({ selected_os: selectedOS });
      markStepComplete(1);
      setIsNavigating(true);

      // Linux users already have a terminal and SSH - skip to SSH key generation
      if (selectedOS === "linux") {
        // Also mark install-terminal step as complete since Linux users skip it
        markStepComplete(2);
        router.push(withCurrentSearch("/wizard/generate-ssh-key"));
      } else {
        router.push(withCurrentSearch("/wizard/install-terminal"));
      }
    }
  }, [selectedOS, router, markComplete, setStoredOS]);

  // The mobile dock's "Next" runs this same handler (Linux skip included).
  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: !selectedOS || isNavigating,
    loading: isNavigating,
    label: "Continue",
  });

  return (
    <div className="space-y-8">
      <StepHeader
        step={1}
        time="about 30 seconds"
        lead="Pick the one you will use for the setup. The commands differ a little between them."
      >
        What computer are you using?
      </StepHeader>

      <div className="space-y-4">
        <div
          data-os-selection
          className="grid gap-2 sm:grid-cols-3 sm:gap-4"
          role="radiogroup"
          aria-label="Select your operating system"
          tabIndex={-1}
          style={{ touchAction: "pan-y" }}
        >
          <OSOption
            icon={<Apple className="size-6 sm:size-7" aria-hidden="true" />}
            title="Mac"
            description="MacBook, iMac, Mac Mini, Mac Studio"
            selected={selectedOS === "mac"}
            detected={detectedOS === "mac"}
            onClick={() => handleSelectOS("mac")}
          />
          <OSOption
            icon={<Monitor className="size-6 sm:size-7" aria-hidden="true" />}
            title="Windows"
            description="Windows 10 or Windows 11"
            selected={selectedOS === "windows"}
            detected={detectedOS === "windows"}
            onClick={() => handleSelectOS("windows")}
          />
          <OSOption
            icon={<Terminal className="size-6 sm:size-7" aria-hidden="true" />}
            title="Linux"
            description="Ubuntu, Debian, Fedora, Arch, etc."
            selected={selectedOS === "linux"}
            detected={detectedOS === "linux"}
            onClick={() => handleSelectOS("linux")}
          />
        </div>
        {hasDetection && (
          <p className="text-sm text-muted-foreground">
            Guessed from your browser. If it is wrong, pick the right one.
          </p>
        )}
      </div>

      <OpenOnComputer />

      <div>
        <h2 className="font-semibold text-foreground">Don&apos;t want to rent a server?</h2>
        <p className="mt-1 max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
          <Link
            href="/local-vm"
            className="font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
          >
            Set up a local Ubuntu virtual machine
          </Link>{" "}
          on your computer instead, and follow the installation in its console. That route needs no
          VPS rental and no SSH connection.
        </p>
      </div>

      {/* Simpler Guide for beginners */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideSection title="What is this asking?">
            <p>
              Different computers need slightly different steps. Tell the wizard which kind you
              have and it shows only the instructions that match.
            </p>
          </GuideSection>

          <GuideExplain term="an operating system">
            <p>
              An operating system (or &quot;OS&quot;) is the main software that runs your computer.
              Everything else runs on top of it.
            </p>
            <ul className="mt-3 space-y-3">
              <li>
                <strong>Mac</strong> means Apple computers: MacBook, iMac, Mac Mini, Mac Studio. If
                you see an Apple logo when your computer starts, you have a Mac.
              </li>
              <li>
                <strong>Windows</strong> is on most other computers (Dell, HP, Lenovo, and so on).
                If you see four colored squares when your computer starts, you have Windows.
              </li>
              <li>
                <strong>Linux</strong> means Ubuntu, Debian, Fedora, Arch, or another distribution.
                If you run it, you probably already know. Choosing Linux skips the terminal
                installation step, because you already have one.
              </li>
            </ul>
          </GuideExplain>

          <GuideSection title="How do I know which one I have?">
            <ul className="list-disc space-y-3 pl-5">
              <li>
                <strong>Mac:</strong> Look at the top-left corner of your screen. If there is an
                Apple logo, click it and choose &quot;About This Mac&quot;. It will say something
                like &quot;macOS Sonoma&quot; or &quot;macOS Ventura&quot;.
              </li>
              <li>
                <strong>Windows:</strong> Look along the bottom of your screen for an icon of four
                squares. You can also press the Windows key on your keyboard, between Ctrl and Alt.
              </li>
              <li>
                <strong>Linux:</strong> Open a terminal and type{" "}
                <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-[0.875em] text-foreground">
                  uname -a
                </code>
                . You&apos;ll see &quot;Linux&quot; in the output.
              </li>
            </ul>
          </GuideSection>

          <GuideTip>
            {hasDetection ? (
              <>
                The wizard tries to detect your computer automatically. If the marked one looks
                right, click &quot;Continue&quot;. If it looks wrong, click the right one first.
              </>
            ) : (
              <>
                If you&apos;re reading this on your phone, choose the computer you&apos;ll use
                next, then click &quot;Continue&quot;.
              </>
            )}
          </GuideTip>
        </div>
      </SimplerGuide>

      {/* Continue button */}
      <div className="flex justify-end">
        <Button
          ref={forwardCtaRef}
          data-wizard-primary-cta
          onClick={handleContinue}
          disabled={!selectedOS}
          loading={isNavigating}
          loadingText="Loading…"
          size="lg"
          className="w-full sm:w-auto"
          disableMotion
        >
          Continue
          <ChevronRight className="size-4" aria-hidden="true" />
        </Button>
      </div>
    </div>
  );
}
