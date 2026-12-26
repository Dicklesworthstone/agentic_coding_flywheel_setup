"use client";

import { Check } from "lucide-react";
import dynamic from "next/dynamic";
import { type CSSProperties, memo, type ReactNode, useRef, useState } from "react";
import type { WheelState } from "@/components/home/wheel-stage";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import styles from "@/components/wizard/wizard.module.css";
import { useUserOS } from "@/lib/userOS";
import { cn, spectrumRgb } from "@/lib/utils";
import { getHighestContiguousCompletedStep, useCompletedSteps } from "@/lib/wizardProgress";
import { WIZARD_STEPS, type WizardStep } from "@/lib/wizardSteps";

// A failed download leaves the still picture up.
const ProgressWheel = dynamic(
  () => import("@/components/wizard/progress-wheel").catch(() => ({ default: () => null })),
  { ssr: false },
);

export interface StepperProps {
  /** Current active step (1-indexed) */
  currentStep: number;
  /** Callback when a step is clicked */
  onStepClick?: (step: number) => void;
  /** Show the steps before this one as done until the saved progress is read. */
  earlierStepsDone?: boolean;
}

/** How far along the rim a step is from the middle one, as a share of the wheel's radius. */
const alongRim = (index: number) => (index - (WIZARD_STEPS.length - 1) / 2) * 0.075;
/** The angle between the middle step and the last. */
const SWEEP = Math.asin(alongRim(WIZARD_STEPS.length - 1));

/** A step's own colour, and its place on the wheel (wizard.module.css). */
const PLACES = WIZARD_STEPS.map(
  (_, i) =>
    ({
      "--row-rgb": spectrumRgb(i / (WIZARD_STEPS.length - 1)),
      "--i": i,
      "--cos": Math.sqrt(1 - alongRim(i) ** 2).toFixed(4),
    }) as CSSProperties,
);

/** The completed steps, or every step before this one while they're still being read. */
function useStepsShownDone(currentStep: number, earlierStepsDone = false): number[] {
  const [completedSteps] = useCompletedSteps();
  if (!earlierStepsDone || completedSteps.length > 0) return completedSteps;
  return WIZARD_STEPS.filter((step) => step.id < currentStep).map((step) => step.id);
}

interface WheelViewProps {
  className?: string;
  currentStep: number;
  /** Which way the steps are from the hub, in radians. */
  facing: number;
  /** What lies on the rim. */
  children?: ReactNode;
}

/** The wheel behind the steps. A still picture until WebGL is there, and without it. */
function WheelView({ className, currentStep, facing, children }: WheelViewProps) {
  const outline = useRef<HTMLDivElement>(null);
  const [wheel, setWheel] = useState<WheelState>("off");

  return (
    <div className={className} style={{ "--at": currentStep - 1 } as CSSProperties} aria-hidden="true">
      <div ref={outline} className={cn(styles.disc, wheel !== "off" && styles.live)}>
        <i />
        <i />
      </div>
      <ErrorBoundary fallback={<></>}>
        <ProgressWheel
          className={cn(styles.wheel, wheel === "off" && styles.wheelOff, wheel === "spinning" && styles.wheelLive)}
          outline={outline}
          facing={facing}
          sweep={SWEEP}
          step={currentStep}
          steps={WIZARD_STEPS.length}
          onState={setWheel}
        />
      </ErrorBoundary>
      <div className={styles.ahead} />
      {children}
    </div>
  );
}

interface StepItemProps {
  step: WizardStep;
  isActive: boolean;
  isCompleted: boolean;
  isClickable: boolean;
  /** Recorded complete because the visitor's OS makes the step unnecessary. */
  isSkipped: boolean;
  onClick?: (step: number) => void;
}

function StepItem({ step, isActive, isCompleted, isClickable, isSkipped, onClick }: StepItemProps) {
  const showDone = isCompleted && !isActive;
  // The accessible name is the visible text plus screen-reader-only context
  // (no aria-label), so speech-input users can say what they see (WCAG 2.5.3).
  const state = isActive ? "" : isSkipped && showDone ? "" : showDone ? ", done" : isClickable ? ", available" : ", locked";

  return (
    // Locked steps use aria-disabled rather than `disabled` so they stay in
    // the Tab order (a keyboard user can still discover the 10 steps ahead)
    // and still fire onClick: the layout answers a locked click with a
    // "finish the steps in order" banner instead of silently ignoring it.
    <button
      type="button"
      data-early-tap
      data-done={showDone || undefined}
      onClick={() => onClick?.(step.id)}
      aria-disabled={!isClickable || undefined}
      aria-current={isActive ? "step" : undefined}
      className={styles.stop}
    >
      <span className={styles.lamp}>
        <span>
          <span className="sr-only">{`Step ${step.id}: `}</span>
          {showDone ? <Check aria-hidden="true" /> : <span aria-hidden="true">{step.id}</span>}
        </span>
      </span>
      <span>
        {step.title}
        {isSkipped && showDone && <small>Skipped (Linux)</small>}
        {state && <span className="sr-only">{state}</span>}
      </span>
    </button>
  );
}

/**
 * The wizard's steps, on the rim of a flywheel that fills the side of the page.
 * What you've done is lit; the wheel turns a little faster with every step.
 *
 * `memo`, like the other parts of the wizard's frame: the layout around them
 * renders again several times as a step opens, and again as its button scrolls by.
 */
export const Stepper = memo(function Stepper({ currentStep, onStepClick, earlierStepsDone }: StepperProps) {
  const completedSteps = useStepsShownDone(currentStep, earlierStepsDone);
  // Linux users skip step 2 (they already have a terminal); the list
  // labels it as skipped rather than pretending they installed one.
  const [userOS] = useUserOS();
  const highestCompleted = getHighestContiguousCompletedStep(completedSteps);

  return (
    <nav className={styles.steps} aria-label="Wizard steps">
      <ol>
        {WIZARD_STEPS.map((step, i) => (
          <li key={step.id} style={PLACES[i]}>
            <StepItem
              step={step}
              isActive={step.id === currentStep}
              isCompleted={completedSteps.includes(step.id)}
              // Must match canAccessWizardStep (the layout's navigation gate):
              // only steps up to the highest CONTIGUOUS completion point + 1 are
              // reachable. A completed step beyond a gap would render clickable
              // here but be silently rejected by the layout's click handler.
              isClickable={step.id <= highestCompleted + 1}
              isSkipped={step.id === 2 && userOS === "linux"}
              onClick={onStepClick}
            />
          </li>
        ))}
      </ol>
    </nav>
  );
});

/** The wheel at the side of the page, behind `Stepper`. */
export const StepperWheel = memo(function StepperWheel({ currentStep }: Pick<StepperProps, "currentStep">) {
  return <WheelView className={styles.view} currentStep={currentStep} facing={0} />;
});

/** The same wheel for a small screen: its rim passes over the top of the page, with the steps along it. */
export const StepperArc = memo(function StepperArc({
  currentStep,
  earlierStepsDone,
}: Pick<StepperProps, "currentStep" | "earlierStepsDone">) {
  const completedSteps = useStepsShownDone(currentStep, earlierStepsDone);
  return (
    <WheelView className={styles.arc} currentStep={currentStep} facing={Math.PI / 2}>
      <div className={styles.arcSteps}>
        {WIZARD_STEPS.map((step, i) => (
          <span
            key={step.id}
            className={styles.lamp}
            style={PLACES[i]}
            data-now={step.id === currentStep || undefined}
            data-done={(completedSteps.includes(step.id) && step.id !== currentStep) || undefined}
          >
            <span>{step.id === currentStep && step.id}</span>
          </span>
        ))}
      </div>
    </WheelView>
  );
});

/**
 * Where you are, in the bar at the foot of a small screen: a dash for each step
 * and the name of this one. Thirteen things to tap don't fit beside each other
 * there, so going to another step is up to Back, Next and swiping, which the
 * wizard's layout binds to this strip.
 */
export const StepperMobile = memo(function StepperMobile({
  currentStep,
  earlierStepsDone,
}: Pick<StepperProps, "currentStep" | "earlierStepsDone">) {
  const completedSteps = useStepsShownDone(currentStep, earlierStepsDone);
  const step = WIZARD_STEPS.find((s) => s.id === currentStep);

  return (
    <>
      <div
        className={styles.track}
        role="progressbar"
        aria-label="Wizard progress"
        aria-valuemin={1}
        aria-valuemax={WIZARD_STEPS.length}
        aria-valuenow={currentStep}
        aria-valuetext={`Step ${currentStep} of ${WIZARD_STEPS.length}`}
      >
        {WIZARD_STEPS.map(({ id }, i) => (
          <div
            key={id}
            style={PLACES[i]}
            data-now={id === currentStep || undefined}
            data-done={(completedSteps.includes(id) && id !== currentStep) || undefined}
          >
            {id === currentStep && <div className="animate-dock-fill" />}
          </div>
        ))}
      </div>
      {step && (
        <p className={styles.dockLabel}>
          <span key={step.id} className="animate-dock-title">
            {step.title}
          </span>
          <span>
            {currentStep}/{WIZARD_STEPS.length}
          </span>
        </p>
      )}
    </>
  );
});
