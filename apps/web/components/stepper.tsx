"use client";

import { Check, Circle } from "lucide-react";
import { memo, useCallback } from "react";
import { useUserOS } from "@/lib/userOS";
import { cn } from "@/lib/utils";
import { getHighestContiguousCompletedStep, useCompletedSteps } from "@/lib/wizardProgress";
import { WIZARD_STEPS, type WizardStep } from "@/lib/wizardSteps";

export interface StepperProps {
  /** Current active step (1-indexed) */
  currentStep: number;
  /** Callback when a step is clicked */
  onStepClick?: (step: number) => void;
  /** Show the steps before this one as done until the saved progress is read. */
  earlierStepsDone?: boolean;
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
  showConnector: boolean;
  onClick?: () => void;
}

function StepItem({
  step,
  isActive,
  isCompleted,
  isClickable,
  isSkipped = false,
  showConnector,
  onClick,
}: StepItemProps) {
  const showCompletedState = isCompleted && !isActive;
  // The accessible name is the visible text plus screen-reader-only context
  // (no aria-label), so speech-input users can say what they see (WCAG 2.5.3).
  // Active/completed steps show their state; pending ones only get it here.
  const hiddenState = !isActive && !showCompletedState ? (isClickable ? ", available" : ", locked") : "";

  return (
    // Locked steps use aria-disabled rather than `disabled` so they stay in
    // the Tab order (a keyboard user can still discover the 10 steps ahead)
    // and still fire onClick — the layout answers a locked click with a
    // "finish the steps in order" banner instead of silently ignoring it.
    <button
      type="button"
      data-early-tap
      onClick={onClick}
      aria-disabled={!isClickable || undefined}
      className={cn(
        "group relative flex w-full items-center gap-3 rounded-xl px-3 py-2.5 text-left transition duration-200",
        isActive && "bg-primary/10 shadow-sm",
        isClickable && !isActive && "hover:bg-muted/50",
        !isClickable && "cursor-not-allowed opacity-60",
      )}
      aria-current={isActive ? "step" : undefined}
    >
      {/* Connection line to next step */}
      {showConnector && (
        <div className="absolute left-[22px] top-[42px] h-[calc(100%-16px)] w-px bg-gradient-to-b from-border/50 to-transparent" />
      )}

      {/* Step indicator */}
      <div
        className={cn(
          "relative z-10 flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-sm font-medium transition duration-300",
          showCompletedState && "bg-green text-primary-foreground shadow-sm shadow-green/30",
          isActive &&
            "bg-primary text-primary-foreground shadow-sm shadow-primary/30 animate-glow-pulse",
          !isActive && !showCompletedState && "bg-muted text-muted-foreground",
        )}
      >
        {showCompletedState ? (
          <>
            <Check className="h-4 w-4" strokeWidth={2.5} aria-hidden="true" />
            <span className="sr-only">Step {step.id}:</span>
          </>
        ) : isActive ? (
          <>
            <Circle className="h-3 w-3 fill-current" aria-hidden="true" />
            <span className="sr-only">Step {step.id}:</span>
          </>
        ) : (
          <span className="font-mono text-xs">
            <span className="sr-only">{`Step ${step.id}`}</span>
            <span aria-hidden="true">{step.id}</span>
          </span>
        )}
      </div>

      {/* Step text */}
      <div className="min-w-0 flex-1">
        <div
          className={cn(
            "truncate text-sm font-medium transition-colors",
            isActive && "text-foreground",
            showCompletedState && "text-muted-foreground",
            !isActive && !showCompletedState && "text-muted-foreground",
          )}
        >
          {step.title}
          {hiddenState && <span className="sr-only">{hiddenState}</span>}
        </div>
        {isActive && <div className="mt-0.5 text-xs text-primary">In progress</div>}
        {showCompletedState && (
          <div className="mt-0.5 text-xs text-green">
            {isSkipped ? "Skipped (Linux)" : "Complete"}
          </div>
        )}
      </div>

      {/* Hover effect */}
      {isClickable && !isActive && (
        <div className="absolute inset-0 rounded-xl border border-transparent transition-colors group-hover:border-border/50" />
      )}
    </button>
  );
}

/** The completed steps, or every step before this one while they're still being read. */
function useStepsShownDone(currentStep: number, earlierStepsDone = false): number[] {
  const [completedSteps] = useCompletedSteps();
  if (!earlierStepsDone || completedSteps.length > 0) return completedSteps;
  return WIZARD_STEPS.filter((step) => step.id < currentStep).map((step) => step.id);
}

/**
 * Stepper component for wizard navigation.
 *
 * Shows all wizard steps in a vertical list with:
 * - Current step highlighted with glow
 * - Completed steps with green checkmarks
 * - Connection lines between steps
 * - Click navigation to completed steps only
 *
 * `memo`, like the other parts of the wizard's frame: the layout around them
 * renders again several times as a step opens, and again as its button scrolls by.
 */
export const Stepper = memo(function Stepper({
  currentStep,
  onStepClick,
  earlierStepsDone,
  className,
}: StepperProps) {
  const completedSteps = useStepsShownDone(currentStep, earlierStepsDone);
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
    <nav className={cn("flex flex-col", className)} aria-label="Wizard steps">
      {WIZARD_STEPS.map((step, index) => {
        const isActive = step.id === currentStep;
        const isCompleted = completedSteps.includes(step.id);
        // Must match canAccessWizardStep (the layout's navigation gate):
        // only steps up to the highest CONTIGUOUS completion point + 1 are
        // reachable. A completed step beyond a gap would render clickable
        // here but be silently rejected by the layout's click handler.
        const isClickable = step.id <= highestCompleted + 1;
        const isLastStep = index === WIZARD_STEPS.length - 1;

        return (
          <div key={step.id} className={cn(!isLastStep && "pb-1")}>
            <StepItem
              step={step}
              isActive={isActive}
              isCompleted={isCompleted}
              isClickable={isClickable}
              isSkipped={step.id === 2 && userOS === "linux"}
              showConnector={!isLastStep}
              onClick={() => handleStepClick(step.id)}
            />
          </div>
        );
      })}
    </nav>
  );
});

/**
 * Mobile-friendly bottom navigation version of the stepper: a segmented
 * progress track plus the current step's title and a swipe hint.
 *
 * Purely presentational. The swipe gesture it advertises is bound by the
 * wizard layout to the whole fixed dock (this strip plus the Back/Next row),
 * where swipe-forward runs the same registered forward action as "Next".
 */
export const StepperMobile = memo(function StepperMobile({
  currentStep,
  earlierStepsDone,
  className,
}: Pick<StepperProps, "currentStep" | "earlierStepsDone" | "className">) {
  const completedSteps = useStepsShownDone(currentStep, earlierStepsDone);

  const currentStepData = WIZARD_STEPS.find((s) => s.id === currentStep);

  return (
    <div className={className}>
      {/* Segmented progress track: one segment per step. Thirteen 44px
          tap targets cannot fit in a phone-width dock (steps 10-13 were
          clipped off-screen), so on mobile the track is purely visual and
          navigation is Back/Next, swipe, or the desktop sidebar. */}
      <div
        className="flex h-1.5 w-full gap-1"
        role="progressbar"
        aria-label="Wizard progress"
        aria-valuemin={1}
        aria-valuemax={WIZARD_STEPS.length}
        aria-valuenow={currentStep}
        aria-valuetext={`Step ${currentStep} of ${WIZARD_STEPS.length}`}
      >
        {WIZARD_STEPS.map((step) => {
          const isActive = step.id === currentStep;
          const showCompletedState = completedSteps.includes(step.id) && !isActive;
          return (
            <div
              key={step.id}
              className={cn(
                "h-full flex-1 overflow-hidden rounded-full transition-colors duration-300",
                showCompletedState ? "bg-green" : "bg-muted",
              )}
            >
              {isActive && (
                <div className="animate-dock-fill h-full w-full bg-gradient-to-r from-primary via-magenta to-primary" />
              )}
            </div>
          );
        })}
      </div>

      {/* Current step label, step count, and swipe hint on one line */}
      {currentStepData && (
        <p className="mt-2.5 flex items-baseline justify-between gap-3 text-xs text-muted-foreground">
          <span
            key={currentStepData.id}
            className="animate-dock-title truncate text-sm font-medium text-foreground"
          >
            {currentStepData.title}
          </span>
          <span className="shrink-0 whitespace-nowrap">
            {currentStep}/{WIZARD_STEPS.length}
            <span className="mx-1.5 opacity-50">|</span>
            <span className="opacity-70">Swipe to navigate</span>
          </span>
        </p>
      )}
    </div>
  );
});

export type { WizardStep };
