"use client";

import { Check } from "lucide-react";
import { useCallback } from "react";
import { useUserOS } from "@/lib/userPreferences";
import { cn } from "@/lib/utils";
import {
  getHighestContiguousCompletedStep,
  useCompletedSteps,
  WIZARD_STEPS,
  type WizardStep,
} from "@/lib/wizardSteps";

export interface StepperProps {
  /** Current active step (1-indexed) */
  currentStep: number;
  /** Callback when a step is clicked */
  onStepClick?: (step: number) => void;
  /** Additional class names for the container */
  className?: string;
}

interface StepItemProps {
  step: WizardStep;
  isActive: boolean;
  isCompleted: boolean;
  isClickable: boolean;
  /** Recorded complete because the visitor's OS makes the step unnecessary. */
  isSkipped?: boolean;
  onClick?: () => void;
}

function StepItem({
  step,
  isActive,
  isCompleted,
  isClickable,
  isSkipped = false,
  onClick,
}: StepItemProps) {
  const showCompletedState = isCompleted && !isActive;
  // The accessible name is the visible text plus screen-reader-only context
  // (no aria-label), so speech-input users can say what they see (WCAG 2.5.3).
  const hiddenState = isActive
    ? ""
    : showCompletedState
      ? isSkipped
        ? ""
        : ", complete"
      : isClickable
        ? ", available"
        : ", locked";

  return (
    // Locked steps use aria-disabled rather than `disabled` so they stay in
    // the Tab order (a keyboard user can still discover the 10 steps ahead)
    // and still fire onClick — the layout answers a locked click with a
    // "finish the steps in order" banner instead of silently ignoring it.
    // They keep full text contrast: "not yet" is information, not decoration.
    <button
      type="button"
      onClick={onClick}
      aria-disabled={!isClickable || undefined}
      className={cn(
        "flex min-h-11 w-full items-center gap-3 rounded-md px-2 py-1.5 text-left text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
        isActive ? "bg-muted font-semibold text-foreground" : "text-muted-foreground",
        isClickable && !isActive && "hover:bg-muted/60 hover:text-foreground",
        !isClickable && "cursor-not-allowed",
      )}
      aria-current={isActive ? "step" : undefined}
    >
      <span
        className={cn(
          "flex size-6 shrink-0 items-center justify-center rounded-md font-mono text-xs tabular-nums",
          isActive && "bg-primary font-bold text-primary-foreground",
          showCompletedState && "text-green",
          !isActive && !showCompletedState && "border border-border",
        )}
      >
        <span className="sr-only">{`Step ${step.id}:`}</span>
        {showCompletedState ? (
          <Check className="size-4" strokeWidth={2.5} aria-hidden="true" />
        ) : (
          <span aria-hidden="true">{step.id}</span>
        )}
      </span>

      <span className="min-w-0 flex-1 truncate">
        {step.title}
        {hiddenState && <span className="sr-only">{hiddenState}</span>}
      </span>
      {showCompletedState && isSkipped && (
        <span className="shrink-0 text-xs font-normal">Skipped</span>
      )}
    </button>
  );
}

/**
 * Stepper component for wizard navigation.
 *
 * All 13 steps in one compact list, short enough to fit a laptop screen:
 * a check for finished steps, a solid number for the current one, an outlined
 * number for the rest. Finished steps are clickable; a click on a locked one
 * is explained by the layout.
 */
export function Stepper({ currentStep, onStepClick, className }: StepperProps) {
  const [completedSteps] = useCompletedSteps();
  // Linux users skip step 2 (they already have a terminal); the sidebar
  // labels it as skipped rather than pretending they installed one.
  const [userOS] = useUserOS();
  const highestCompleted = getHighestContiguousCompletedStep(completedSteps);

  const handleStepClick = useCallback(
    (stepId: number) => {
      if (onStepClick) {
        onStepClick(stepId);
      }
    },
    [onStepClick],
  );

  return (
    <nav className={cn("flex flex-col gap-0.5", className)} aria-label="Wizard steps">
      {WIZARD_STEPS.map((step) => (
        <StepItem
          key={step.id}
          step={step}
          isActive={step.id === currentStep}
          isCompleted={completedSteps.includes(step.id)}
          // Must match canAccessWizardStep (the layout's navigation gate):
          // only steps up to the highest CONTIGUOUS completion point + 1 are
          // reachable. A completed step beyond a gap would render clickable
          // here but be silently rejected by the layout's click handler.
          isClickable={step.id <= highestCompleted + 1}
          isSkipped={step.id === 2 && userOS === "linux"}
          onClick={() => handleStepClick(step.id)}
        />
      ))}
    </nav>
  );
}

/**
 * Mobile-friendly bottom navigation version of the stepper: a segmented
 * progress track plus the current step's title and a swipe hint. The step
 * count is only in the track's accessible value: the page itself already says
 * "Step N of 13" at the top.
 *
 * Purely presentational. The swipe gesture it advertises is bound by the
 * wizard layout to the whole fixed dock (this strip plus the Back/Next row),
 * where swipe-forward runs the same registered forward action as "Next".
 */
export function StepperMobile({
  currentStep,
  className,
}: Pick<StepperProps, "currentStep" | "className">) {
  const currentStepData = WIZARD_STEPS.find((s) => s.id === currentStep);

  return (
    <div className={className}>
      {/* Segmented progress track: one segment per step. Thirteen 44px
          tap targets cannot fit in a phone-width dock (steps 10-13 were
          clipped off-screen), so on mobile the track is purely visual and
          navigation is Back/Next, swipe, or the desktop sidebar. One colour:
          filled up to where you are, empty after it. */}
      <div
        className="flex h-1 w-full gap-1"
        role="progressbar"
        aria-label="Wizard progress"
        aria-valuemin={1}
        aria-valuemax={WIZARD_STEPS.length}
        aria-valuenow={currentStep}
        aria-valuetext={`Step ${currentStep} of ${WIZARD_STEPS.length}`}
      >
        {WIZARD_STEPS.map((step) => (
          <div
            key={step.id}
            className={cn(
              "h-full flex-1 rounded-full transition-colors duration-300",
              step.id <= currentStep ? "bg-primary" : "bg-border",
            )}
          />
        ))}
      </div>

      {/* Current step title and swipe hint on one line */}
      {currentStepData && (
        <p className="mt-2 flex items-baseline justify-between gap-3 text-xs text-muted-foreground">
          <span className="truncate text-sm font-medium text-foreground">
            {currentStepData.title}
          </span>
          <span className="shrink-0 whitespace-nowrap">Swipe to navigate</span>
        </p>
      )}
    </div>
  );
}

export type { WizardStep };
