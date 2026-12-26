"use client";

import { useDrag } from "@use-gesture/react";
import { AlertCircle, ChevronLeft, ChevronRight } from "lucide-react";
import { usePathname, useRouter } from "next/navigation";
import { useCallback, useContext, useEffect, useMemo, useState } from "react";
import { Brand } from "@/components/home/home-header";
import home from "@/components/home/home.module.css";
import { PageLink as Link } from "@/components/page-link";
import { Stepper, StepperArc, StepperMobile, StepperWheel } from "@/components/stepper";
import { Button } from "@/components/ui/button";
// components/wizard-installation.tsx renders it around this layout.
import "@/components/wizard-installation-provider";
import { HelpPanel } from "@/components/wizard/HelpPanel";
import styles from "@/components/wizard/wizard.module.css";
import { useStepValidation } from "@/lib/hooks/useStepValidation";
import { getUserOS, useUserOS } from "@/lib/userOS";
import {
  getCreateVPSChecklist,
  getInPlaceUbuntuRelease,
  getVPSIP,
  useCreateVPSChecklist,
} from "@/lib/userPreferences";
import { cn, primaryColour, spectrumRgb, withCurrentSearch } from "@/lib/utils";
import { isWizardHeld, repeatEarlyTap, WizardFirstScreenContext } from "@/lib/wizardFirstScreen";
import { useWizardInstallation } from "@/lib/wizardInstallation";
import {
  canAccessWizardStep,
  getCompletedSteps,
  setCompletedSteps,
  useCompletedSteps,
} from "@/lib/wizardProgress";
import {
  getNextReachableWizardStep,
  getStepBySlug,
  WIZARD_STEPS,
  WIZARD_FORWARD_AT_FIRST,
  type WizardForwardAction,
  WizardForwardNavContext,
  type WizardForwardNavRegistry,
} from "@/lib/wizardSteps";

export default function WizardLayout({ children }: { children: React.ReactNode }) {
  // A visitor who came by address already has the wizard around the page, from
  // the server's HTML (components/wizard/first-screen.tsx).
  const alreadyThere = useContext(WizardFirstScreenContext) !== null;
  return alreadyThere ? children : <Wizard>{children}</Wizard>;
}

function Wizard({ children }: { children: React.ReactNode }) {
  const pathname = usePathname();
  const router = useRouter();
  const currentSlug = pathname?.split("/").pop() || "";
  const isBonusRoute = currentSlug === "windows-terminal-setup";

  // Extract current step from URL path
  const currentStep = useMemo(() => {
    const step = getStepBySlug(currentSlug);
    return step?.id ?? 1;
  }, [currentSlug]);
  // The optional guide comes between steps 11 and 12.
  const wheelStep = isBonusRoute ? 11 : currentStep;
  const helpTitle = isBonusRoute ? "Optional guide help" : undefined;

  // The server's HTML shows this layout around the step's heading while the
  // saved choices load (components/wizard/first-screen.tsx). Nothing here acts
  // yet: what a click or a redirect should do depends on those choices.
  const waiting = useWizardInstallation()?.status === "loading";
  // The step the HTML shows, until the visitor goes to another one: the steps
  // before it are done, and the dock names its forward action before it's registered.
  const [stepInHtml, setStepInHtml] = useState(waiting ? pathname : null);
  if (stepInHtml !== null && (stepInHtml !== pathname || (!waiting && isWizardHeld()))) {
    setStepInHtml(null);
  }

  // Linux users skip step 2 (they already have a terminal), so from step 3
  // the previous step is 1. Deriving it from step ids alone sent Back to
  // install-terminal, which immediately bounced forward again — a dead
  // control. useUserOS is the SSR-safe (query-backed) read of the same
  // preference the forward skip below checks with getUserOS().
  const [userOS] = useUserOS();
  const [, , checklistLoaded] = useCreateVPSChecklist();
  // Saved progress can belong to an earlier server. A current choice to keep
  // an existing Ubuntu release must also govern bookmarks and revisited steps.
  // The hook subscribes to changes; the live getter remains authoritative even
  // while an older persisted query is being refreshed.
  const inPlaceRelease = checklistLoaded
    ? getInPlaceUbuntuRelease(getCreateVPSChecklist())
    : null;
  const showStepContent = waiting || isBonusRoute || currentStep <= 6 ||
    (checklistLoaded && inPlaceRelease === null);
  const prevStepId = currentStep === 3 && userOS === "linux" ? 1 : currentStep - 1;
  const prevStep = WIZARD_STEPS.find((s) => s.id === prevStepId);
  const nextStep = WIZARD_STEPS.find((s) => s.id === currentStep + 1);
  const [completedSteps, markCompletedStep] = useCompletedSteps();

  const { validate, showErrors, validationErrors, clearErrors } = useStepValidation();

  // The current step page registers its own forward action here (see
  // useWizardForwardNav). The mobile dock's "Next" delegates to it so the
  // dock and the page's inline Continue are one behavior, not two.
  const [forwardAction, setForwardAction] = useState<WizardForwardAction | null>(null);
  const forwardNavRegistry = useMemo<WizardForwardNavRegistry>(
    () => ({ register: setForwardAction }),
    [],
  );

  useEffect(() => {
    clearErrors();
  }, [pathname, clearErrors]);

  useEffect(() => {
    if (waiting || isBonusRoute) return;
    if (currentStep > 6) {
      if (!checklistLoaded) return;
      if (inPlaceRelease) {
        router.replace(withCurrentSearch("/wizard/ssh-connect"));
        return;
      }
    }

    // Treat known preferences as completing the step that produces them, so a
    // returning visitor (or a `?os=` deep link) is not bounced to step 1 when
    // the completed-steps list is empty: a known OS implies step 1
    // (os-selection), and a stored valid VPS IP implies steps 1-5 (the IP is
    // entered on create-vps, step 5). The IP is never imported from a `?ip=`
    // query parameter (lib/userPreferences.ts scrubs it for privacy), so an
    // OS-known / IP-missing deep link lands on the next reachable step.
    const savedSteps = getCompletedSteps();
    const impliedComplete = new Set(savedSteps);
    if (getUserOS() !== null) {
      impliedComplete.add(1);
    }
    if (getVPSIP() !== null) {
      for (let step = 1; step <= 5; step += 1) {
        impliedComplete.add(step);
      }
    }
    const persistedSteps = [...impliedComplete];
    if (canAccessWizardStep(persistedSteps, currentStep)) {
      // Save the implied steps before this one. The stepper, the Next button
      // and the later pages read the saved list, and a gap in it sends the
      // visitor back to step 1.
      const missing = persistedSteps.filter(
        (step) => step < currentStep && !savedSteps.includes(step),
      );
      if (missing.length > 0) setCompletedSteps([...savedSteps, ...missing]);
      return;
    }

    const redirectStep = getNextReachableWizardStep(persistedSteps);
    router.replace(withCurrentSearch(`/wizard/${redirectStep.slug}`));
  }, [waiting, currentStep, isBonusRoute, router, checklistLoaded, inPlaceRelease]);

  // Check again when navigation is invoked, including a callback registered
  // before a same-tab or cross-tab change to the server's upgrade choice.
  const guardInPlaceNavigation = useCallback(
    (stepId: number) => {
      if (stepId <= 6) return false;
      if (!checklistLoaded) return true;
      if (!getInPlaceUbuntuRelease(getCreateVPSChecklist())) return false;
      router.replace(withCurrentSearch("/wizard/ssh-connect"));
      return true;
    },
    [checklistLoaded, router],
  );

  const handleStepClick = useCallback(
    (stepId: number) => {
      const step = WIZARD_STEPS.find((s) => s.id === stepId);
      if (!step || waiting) return;
      if (guardInPlaceNavigation(stepId)) return;

      // Advancing to the immediate next step completes the current one: the
      // mobile Next button has no other way to record progress, and without
      // this the canAccessWizardStep gate below silently rejects the click.
      const isImmediateNext = stepId === currentStep + 1;
      const reachableSteps = isImmediateNext ? [...completedSteps, currentStep] : completedSteps;

      if (stepId > currentStep) {
        // Locked sidebar steps stay clickable (aria-disabled, not disabled)
        // so a click can explain the gate instead of doing nothing.
        if (!canAccessWizardStep(reachableSteps, stepId)) {
          // Count the current step as in progress so the message names the
          // first step that is still out of reach, not the page they're on.
          const nextReachable = getNextReachableWizardStep([...completedSteps, currentStep]);
          showErrors([
            `Finish the steps in order — step ${nextReachable.id} (${nextReachable.title}) is next.`,
          ]);
          return;
        }

        // Validate the current step before allowing forward navigation.
        // Backward navigation is always allowed (don't block exploration).
        const result = validate(currentStep);
        if (!result.valid) return;
      } else if (!canAccessWizardStep(reachableSteps, stepId)) {
        return;
      }

      if (isImmediateNext) {
        markCompletedStep(currentStep);
      }

      clearErrors();

      // Linux users already have a terminal, so the shared Next button must
      // make the same jump the OS-selection page's own Continue makes:
      // skip step 2 and record it as done so the step gate stays consistent.
      if (currentStep === 1 && stepId === 2 && getUserOS() === "linux") {
        markCompletedStep(2);
        const sshKeyStep = WIZARD_STEPS.find((s) => s.id === 3);
        if (sshKeyStep) {
          router.push(withCurrentSearch(`/wizard/${sshKeyStep.slug}`));
          return;
        }
      }

      router.push(withCurrentSearch(`/wizard/${step.slug}`));
    },
    [waiting, router, currentStep, validate, showErrors, clearErrors, completedSteps, markCompletedStep, guardInPlaceNavigation],
  );

  // Phones showed two forward controls at once: the page's own affirmative
  // button ("I saved my public key") and, ~150px below it, the dock's "Next".
  // The dock now (a) hides its copy while the page button is on screen above
  // the dock, and (b) otherwise repeats the page button's label, so there is
  // one forward action with one name wherever the visitor is on the page.
  const [ctaInView, setCtaInView] = useState(false);
  const forwardCtaEl = forwardAction?.ctaElement ?? null;
  useEffect(() => {
    // State only changes from the observer callback (an IntersectionObserver
    // reports the initial intersection as soon as `observe` is called); a
    // step with no registered button is handled by the `forwardCtaEl &&`
    // guard below rather than by resetting state here.
    if (!forwardCtaEl || typeof IntersectionObserver === "undefined") return;
    const observer = new IntersectionObserver(
      ([entry]) => setCtaInView(entry?.isIntersecting ?? false),
      // The bottom inset is the dock's height: a button hidden under the
      // dock is not "on screen" for this purpose.
      { threshold: 0.5, rootMargin: "0px 0px -168px 0px" },
    );
    observer.observe(forwardCtaEl);
    return () => observer.disconnect();
  }, [forwardCtaEl]);

  const hasNextStep = Boolean(nextStep) && !isBonusRoute && showStepContent;
  const showDockNext = hasNextStep && !(forwardCtaEl && ctaInView);
  const forwardLook =
    forwardAction ?? (stepInHtml !== null ? WIZARD_FORWARD_AT_FIRST[currentStep] : undefined);
  const dockNextLabel = forwardLook?.label ?? "Next";
  const dockNextBlocked = Boolean(forwardLook?.disabled) || Boolean(forwardAction?.loading);
  const handleDockNext = useCallback(() => {
    if (nextStep && guardInPlaceNavigation(nextStep.id)) return;
    if (forwardAction) {
      if (forwardAction.loading) return;
      if (forwardAction.disabled) {
        // Not `disabled`: a greyed button that does nothing explains nothing.
        // The step validator names the blocker and scrolls to it.
        validate(currentStep);
        return;
      }
      forwardAction.onContinue();
      return;
    }
    if (nextStep) handleStepClick(nextStep.id);
  }, [forwardAction, nextStep, handleStepClick, validate, currentStep, guardInPlaceNavigation]);

  // The step from the HTML works from here on, so a button pressed before that counts now.
  const stepWorks = stepInHtml !== null && !waiting &&
    (forwardAction !== null || !WIZARD_FORWARD_AT_FIRST[currentStep]);
  useEffect(() => {
    if (stepWorks) repeatEarlyTap();
  }, [stepWorks]);

  // Swiping the dock's progress strip goes a step back or forward.
  // Swipe-forward runs the same registered forward action as the dock
  // "Next", and honors its disabled/loading state, so there is exactly one
  // forward behavior per step regardless of the control used.
  const bindDockSwipe = useDrag(
    ({ direction: [dx], velocity: [vx], active, movement: [mx] }) => {
      // Only trigger on release with sufficient velocity or distance
      if (active || (Math.abs(vx) <= 0.3 && Math.abs(mx) <= 50)) return;
      if (dx > 0) {
        // Swipe right = go back
        if (prevStep) handleStepClick(prevStep.id);
      } else if (dx < 0) {
        // Swipe left = go forward (also while the page button is on screen)
        if (hasNextStep && !dockNextBlocked) handleDockNext();
      }
    },
    {
      enabled: !isBonusRoute,
      axis: "x",
      filterTaps: true,
      threshold: 10,
      // Prevent the gesture library from calling preventDefault() on touch
      // events, which breaks native scrolling and tap handling on Mobile Safari
      preventScrollAxis: "y",
      pointer: { touch: true },
    },
  );

  return (
    <WizardForwardNavContext.Provider value={forwardNavRegistry}>
      <div
        className={cn("dark", home.page, styles.frame, waiting && styles.waiting)}
        style={primaryColour(spectrumRgb((wheelStep - 1) / (WIZARD_STEPS.length - 1)))}
      >
        <div className={styles.air} aria-hidden="true" />

        <aside className={styles.side}>
          <div className={styles.sideBody}>
            <StepperWheel currentStep={wheelStep} />
            <div className="relative self-start">
              <Brand />
            </div>
            {isBonusRoute ? (
              <p className={styles.detour}>
                An optional extra. The numbered steps go on when you&apos;re done here.
              </p>
            ) : (
              <Stepper
                currentStep={currentStep}
                onStepClick={handleStepClick}
                earlierStepsDone={stepInHtml !== null}
              />
            )}
          </div>
        </aside>

        <main id="main-content" tabIndex={-1} className={styles.main}>
          <StepperArc currentStep={wheelStep} earlierStepsDone={stepInHtml !== null || isBonusRoute} />
          <div className={styles.topBar}>
            <Brand />
            <HelpPanel currentStep={currentStep} title={helpTitle} />
          </div>

          <div className={styles.column}>
            <div className={styles.where}>
              {isBonusRoute ? (
                <p>Optional guide</p>
              ) : (
                <p>
                  <span>Step</span> <span>{currentStep}</span> <span>of {WIZARD_STEPS.length}</span>
                </p>
              )}
              <div className="max-lg:hidden">
                <HelpPanel currentStep={currentStep} title={helpTitle} />
              </div>
            </div>

            {validationErrors.length > 0 && (
              <div role="alert" className={styles.banner}>
                <AlertCircle aria-hidden="true" />
                <div>
                  {validationErrors.map((err) => (
                    <p key={err}>{err}</p>
                  ))}
                </div>
              </div>
            )}

            {showStepContent ? children : (
              <div role="status" className="space-y-3 text-muted-foreground">
                {inPlaceRelease ? (
                  <>
                    <p>Continue with the installation that keeps Ubuntu {inPlaceRelease} LTS.</p>
                    <Link
                      href={withCurrentSearch("/wizard/ssh-connect")}
                      className="inline-flex min-h-11 items-center underline"
                    >
                      Return to your existing VPS installation
                    </Link>
                  </>
                ) : (
                  <p>Loading your server&apos;s installation choices...</p>
                )}
              </div>
            )}

            {/* Forward navigation belongs to the page's own contextual
              Continue button, which sits directly above this row; a second
              "Next" here competed with it. */}
            {!waiting && !isBonusRoute && prevStep && (
              <div className={cn(styles.back, "max-lg:hidden")}>
                <Button variant="ghost" onClick={() => handleStepClick(prevStep.id)} className="-ml-5">
                  <ChevronLeft />
                  {prevStep.title}
                </Button>
              </div>
            )}
          </div>
        </main>

        {!isBonusRoute && (
          <nav aria-label="Wizard step navigation" className={cn(styles.dock, "bottom-nav-safe")}>
            <div className={styles.dockBody}>
              {/* The swipe gesture is bound to the progress strip, not the whole
                dock: with the gesture on the container, touch taps on the
                Back/Next buttons were consumed by the gesture layer and never
                became clicks (Mobile Chrome e2e). */}
              <div
                {...bindDockSwipe()}
                className="select-none"
                style={{ touchAction: "pan-x pan-y" }}
              >
                <StepperMobile
                  currentStep={currentStep}
                  earlierStepsDone={stepInHtml !== null}
                />
              </div>

              {/* "Next" runs the page's registered forward action (validation,
                analytics, special routing included); it only falls back to the
                plain step advance for pages that register nothing. */}
              <div className="flex items-center gap-2">
                <Button
                  variant="outline"
                  data-early-tap
                  onClick={() => prevStep && handleStepClick(prevStep.id)}
                  disabled={!prevStep}
                  // Compact next to a labelled forward action; full width when the
                  // forward control is the page's own button.
                  className={cn("h-12", showDockNext ? "shrink-0" : "w-full")}
                >
                  <ChevronLeft className="-ml-1.5 size-5" />
                  Back
                </Button>
                {showDockNext && (
                  <Button
                    data-early-tap
                    onClick={handleDockNext}
                    aria-disabled={dockNextBlocked || undefined}
                    aria-busy={Boolean(forwardAction?.loading) || undefined}
                    data-testid="wizard-dock-next"
                    // The mirrored label can be long ("I saved my public key"):
                    // let it take the row, constrain the Button's inner content
                    // wrapper so the label can shrink and ellipsize instead of
                    // overflowing (centred overflow clipped both ends of the text).
                    className={cn(
                      "h-12 flex-1 min-w-0 [&>span]:min-w-0 [&>span]:max-w-full",
                      dockNextLabel.length > 20 && "px-3 text-[0.9375rem]",
                      dockNextBlocked && "opacity-60",
                    )}
                  >
                    <span className="min-w-0 truncate">
                      {forwardAction?.loading ? "Loading..." : dockNextLabel}
                    </span>
                    <ChevronRight className="size-5" />
                  </Button>
                )}
              </div>
            </div>
          </nav>
        )}
      </div>
    </WizardForwardNavContext.Provider>
  );
}
