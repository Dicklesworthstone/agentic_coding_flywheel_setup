"use client";

import { type LucideIcon, Terminal } from "lucide-react";
import type { ReactNode } from "react";
import { useShownByFirstScreen } from "@/lib/wizardFirstScreen";

interface StepHeadingProps {
  icon: LucideIcon;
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
    <div className="space-y-8">
      {!headingShown && heading}
      <div data-step-rest className="space-y-8">
        {children}
      </div>
    </div>
  );
}

export function StepHeading({ icon: Icon, title, time, children }: StepHeadingProps) {
  return (
    <div className="space-y-2">
      <div className="flex items-center gap-3">
        <div className="flex h-10 w-10 items-center justify-center rounded-xl bg-primary/20">
          <Icon className="h-5 w-5 text-primary" />
        </div>
        <div>
          <h1 className="bg-gradient-to-r from-foreground via-foreground to-muted-foreground bg-clip-text text-2xl font-bold tracking-tight text-transparent sm:text-3xl">
            {title}
          </h1>
          <p className="text-sm text-muted-foreground">{time}</p>
        </div>
      </div>
      <p className="text-muted-foreground">{children}</p>
    </div>
  );
}

/** The optional guide between steps 11 and 12. */
export function WindowsTerminalHeading() {
  return (
    <StepHeading
      icon={Terminal}
      title="Windows Terminal: One-Click VPS Access"
      time="~3 min (optional but very helpful)"
    >
      Set up a custom profile in Windows Terminal so you can connect to your VPS with a single
      click.
    </StepHeading>
  );
}
