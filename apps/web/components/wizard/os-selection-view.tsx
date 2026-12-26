"use client";

import { Apple, ArrowRight, Check, Terminal } from "lucide-react";
import type { ReactNode, Ref } from "react";
import home from "@/components/home/home.module.css";
import { Spectrum } from "@/components/home/spectrum";
import { PageLink as Link } from "@/components/page-link";
import { GuideExplain, GuideSection, GuideTip, SimplerGuide } from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { StepHeading } from "@/components/wizard/step-heading";
import styles from "@/components/wizard/wizard.module.css";
import type { OperatingSystem } from "@/lib/userOS";

interface OSCardProps {
  icon: ReactNode;
  title: string;
  description: string;
  selected: boolean;
  detected?: boolean;
  onClick: () => void;
}

function OSCard({ icon, title, description, selected, detected, onClick }: OSCardProps) {
  return (
    <button
      type="button"
      className={styles.choice}
      style={{ touchAction: "manipulation" }}
      data-early-tap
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
      <span className={styles.choiceIcon}>{icon}</span>
      <span>
        <strong>{title}</strong>
        <small>{description}</small>
      </span>
      {selected ? (
        <span className={styles.choiceMark}>
          <Check aria-hidden="true" />
          {detected && <span className="sr-only">Selected</span>}
        </span>
      ) : (
        detected && <em>Detected</em>
      )}
    </button>
  );
}

function WindowsMark() {
  return (
    <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
      <path d="M3 3h8.4v8.4H3zM12.6 3H21v8.4h-8.4zM3 12.6h8.4V21H3zM12.6 12.6H21V21h-8.4z" />
    </svg>
  );
}

interface OSSelectionViewProps {
  selectedOS: OperatingSystem | null;
  detectedOS: OperatingSystem | null;
  isNavigating: boolean;
  onSelect: (os: OperatingSystem) => void;
  onContinue: () => void;
  continueRef?: Ref<HTMLButtonElement>;
}

/**
 * Everything on step 1. It needs nothing that only the browser knows, so the
 * server's HTML has all of it, with no computer picked yet (first-screen.tsx).
 */
export function OSSelectionView({
  selectedOS,
  detectedOS,
  isNavigating,
  onSelect,
  onContinue,
  continueRef,
}: OSSelectionViewProps) {
  const hasDetection = detectedOS !== null;

  return (
    <div className={styles.step}>
      <StepHeading
        title={
          <>
            What computer are <Spectrum>you using?</Spectrum>
          </>
        }
        time="About 30 seconds"
      >
        The commands are a little different on each, so I&apos;ll only show you the ones for yours.
      </StepHeading>

      <div className={styles.body}>
        <div
          data-os-selection
          className={`${styles.choices} mt-10 sm:grid-cols-3`}
          data-tall
          role="radiogroup"
          aria-label="Select your operating system"
          tabIndex={-1}
          style={{ touchAction: "pan-y" }}
        >
          <OSCard
            icon={<Apple aria-hidden="true" />}
            title="Mac"
            description="MacBook, iMac, Mac mini or Mac Studio"
            selected={selectedOS === "mac"}
            detected={detectedOS === "mac"}
            onClick={() => onSelect("mac")}
          />
          <OSCard
            icon={<WindowsMark />}
            title="Windows"
            description="Windows 10 or 11"
            selected={selectedOS === "windows"}
            detected={detectedOS === "windows"}
            onClick={() => onSelect("windows")}
          />
          <OSCard
            icon={<Terminal aria-hidden="true" />}
            title="Linux"
            description="Ubuntu, Debian, Fedora, Arch or another"
            selected={selectedOS === "linux"}
            detected={detectedOS === "linux"}
            onClick={() => onSelect("linux")}
          />
        </div>

        <p className="mt-5 leading-relaxed text-muted-foreground">
          {hasDetection
            ? "I guessed from your browser. If I got it wrong, pick the right one."
            : "On a phone or tablet? Pick the computer you'll use for the next steps."}
        </p>

        <Button
          ref={continueRef}
          data-wizard-primary-cta
          onClick={onContinue}
          disabled={!selectedOS}
          loading={isNavigating}
          loadingText="Loading…"
          size="xl"
          className="mt-8 max-sm:w-full"
          disableMotion
        >
          Continue
          <ArrowRight className="size-5" />
        </Button>

        <SimplerGuide className="mt-14">
          <GuideSection title="What is this asking?">
            <p>
              Which kind of computer you&apos;re sitting at. The steps on a Mac aren&apos;t quite the
              same as the ones on Windows, and I want you to see the right ones.
            </p>
          </GuideSection>

          <GuideExplain term="an operating system">
            <p>
              The main software on your computer, the thing every other program runs on. People
              shorten it to &quot;OS&quot;.
            </p>
            <ul className="mt-4 space-y-3">
              <li>
                <strong>Mac:</strong> any computer made by Apple. You see an Apple logo when it starts.
              </li>
              <li>
                <strong>Windows:</strong> most other computers, from Dell, HP, Lenovo and so on. You see
                four squares when it starts.
              </li>
              <li>
                <strong>Linux:</strong> Ubuntu, Debian, Fedora, Arch and others. If you use one of them,
                you probably know. I&apos;ll skip installing a terminal for you, because you already have one.
              </li>
            </ul>
          </GuideExplain>

          <GuideSection title="How do I know which one I have?">
            <ul className="list-disc space-y-3 pl-5">
              <li>
                <strong>Mac:</strong> there&apos;s a small Apple logo in the top left corner of the screen.
                Click it, then &quot;About This Mac&quot;, and it tells you which macOS you have.
              </li>
              <li>
                <strong>Windows:</strong> there&apos;s a button with four squares in the bar at the bottom
                of the screen, and a key with the same squares near the space bar.
              </li>
              <li>
                <strong>Linux:</strong> open a terminal and type <code className={home.code}>uname -a</code>.
                The answer has the word &quot;Linux&quot; in it.
              </li>
            </ul>
          </GuideSection>

          <GuideTip>
            {hasDetection ? (
              <p>
                The one marked for you is my guess. If it looks right, just click
                &quot;Continue&quot;. If not, click the right one first.
              </p>
            ) : (
              <p>
                Reading this on your phone? Choose the computer you&apos;ll use next, then tap
                &quot;Continue&quot;.
              </p>
            )}
          </GuideTip>
        </SimplerGuide>

        <p className="mt-10 leading-relaxed text-muted-foreground">
          Don&apos;t want to rent a server?{" "}
          <Link href="/local-vm" className={home.link}>
            Set up a local Ubuntu virtual machine
          </Link>{" "}
          on this computer instead. You install everything in its console, with no SSH.
        </p>
      </div>
    </div>
  );
}
