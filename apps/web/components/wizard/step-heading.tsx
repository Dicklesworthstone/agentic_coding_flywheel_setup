"use client";

import { Clock } from "lucide-react";
import type { ReactNode } from "react";
import { Spectrum } from "@/components/home/spectrum";
import styles from "@/components/wizard/wizard.module.css";
import { cn } from "@/lib/utils";
import { useShownByFirstScreen } from "@/lib/wizardFirstScreen";

interface StepHeadingProps {
  title: ReactNode;
  /** How long the step takes. */
  time: string;
  /** One or two sentences on what the step is for. */
  children: ReactNode;
}

/**
 * A wizard step: its heading, which the server's HTML already shows when the
 * visitor came by address (first-screen.tsx), and the rest, which then fades
 * in on its own (`data-step-rest` in globals.css).
 */
export function StepPage({ heading, children }: { heading: ReactNode; children: ReactNode }) {
  const headingShown = useShownByFirstScreen(heading);
  return (
    <div className={cn(styles.step, "space-y-10")}>
      {!headingShown && heading}
      <div data-step-rest className={cn(styles.body, "space-y-10")}>
        {children}
      </div>
    </div>
  );
}

export function StepHeading({ title, time, children }: StepHeadingProps) {
  return (
    <div className={styles.heading}>
      <h1>{title}</h1>
      <p className={styles.lede}>{children}</p>
      <p className={styles.time}>
        <Clock aria-hidden="true" />
        <span>{time}</span>
      </p>
    </div>
  );
}

/** The optional guide between steps 11 and 12. */
export function WindowsTerminalHeading() {
  return (
    <StepHeading
      title={
        <>
          Your VPS, <Spectrum>one click away</Spectrum>
        </>
      }
      time="About 3 minutes. Optional, but you'll be glad you did it."
    >
      Give Windows Terminal a profile for your VPS, and you connect with a single click from then on.
    </StepHeading>
  );
}
