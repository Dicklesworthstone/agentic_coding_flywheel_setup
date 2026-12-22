import type { ReactNode } from "react";
import { TOTAL_STEPS } from "@/lib/wizardSteps";

interface StepHeaderProps {
  /** 1-based step number. Leave it out for the optional detour pages. */
  step?: number;
  /** Plain-words estimate, e.g. "about 2 minutes". */
  time?: string;
  /** One sentence on why this step exists. */
  lead?: ReactNode;
  /** The page title. */
  children: ReactNode;
}

/**
 * The opening of every wizard page: where you are and how long this takes on
 * one line, the title, one sentence of why. This line is the only place the
 * page states the step count, so the layout's chrome does not repeat it.
 */
export function StepHeader({ step, time, lead, children }: StepHeaderProps) {
  return (
    <header>
      {/* pr-32 keeps the line clear of the layout's "Need help?" button. */}
      <p className="text-sm text-muted-foreground md:pr-32">
        {step ? (
          <>
            <span>Step</span> <span>{step}</span> <span>of {TOTAL_STEPS}</span>
          </>
        ) : (
          <span>Optional guide</span>
        )}
        {time && (
          <>
            <span aria-hidden="true" className="mx-2">
              ·
            </span>
            <span>{time}</span>
          </>
        )}
      </p>
      <h1 className="mt-3 text-balance font-mono text-[1.625rem] font-bold leading-[1.15] tracking-[-0.045em] text-foreground sm:text-3xl">
        {children}
      </h1>
      {lead && (
        <div className="mt-3 max-w-[62ch] text-pretty text-base leading-relaxed text-muted-foreground sm:mt-4 sm:text-lg">
          {lead}
        </div>
      )}
    </header>
  );
}

/** Stands in for a page while saved answers are read from the browser. */
export function StepLoading() {
  return (
    <p role="status" className="py-12 text-sm text-muted-foreground">
      Loading this step…
    </p>
  );
}

/** Section title inside a step: one size, used by every page. */
export const STEP_HEADING =
  "font-mono text-xl font-bold leading-tight tracking-[-0.03em] text-foreground";
