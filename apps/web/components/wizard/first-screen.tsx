"use client";

import { memo, type ReactNode, useLayoutEffect, useMemo, useState } from "react";
import WizardLayout from "@/app/wizard/layout";
import { OSSelectionView } from "@/components/wizard/os-selection-view";
import { WindowsTerminalHeading } from "@/components/wizard/step-heading";
import { StepHeadingFor } from "@/components/wizard/step-headings";
import { useDetectedOS } from "@/lib/userOS";
import { useCheckedServices } from "@/lib/userPreferences";
import { EARLY_TAP_SCRIPT, WizardFirstScreenContext, wizardHoldScript } from "@/lib/wizardFirstScreen";
import { getStepBySlug } from "@/lib/wizardSteps";

const nothing = () => {};

interface WizardFirstScreenProps {
  pathname: string | null;
  /** The saved installation choices are still being read. */
  waiting: boolean;
  /** The step's page, or what the visitor reads while waiting for it. */
  children: ReactNode;
}

/**
 * The wizard for a visitor who came to it by its address. The server's HTML has
 * the wizard around the step and the step's own heading, and both stay on the
 * page when the step itself arrives. The rest of a step holds commands built
 * from the saved choices, so it waits until those are known. Step 1 has no
 * commands and is there in full.
 *
 * `memo`, because the provider around it renders again for every saved choice
 * it reads, and the wizard would each time, just when the step is due.
 */
export const WizardFirstScreen = memo(function WizardFirstScreen({
  pathname,
  waiting,
  children,
}: WizardFirstScreenProps) {
  const slug = pathname?.split("/").pop() ?? "";
  const step = getStepBySlug(slug);

  if (!step) {
    if (!waiting) return children;
    return (
      <main id="main-content" className="mx-auto max-w-2xl p-8" role="status">
        {children}
      </main>
    );
  }

  return (
    <>
      {waiting && (
        <script
          dangerouslySetInnerHTML={{
            __html: EARLY_TAP_SCRIPT + wizardHoldScript(step.id, slug === "windows-terminal-setup"),
          }}
        />
      )}
      <div data-wizard-first-screen={waiting ? "step" : undefined}>
        <WizardLayout>
          <StepContent slug={slug} waiting={waiting}>
            {children}
          </StepContent>
        </WizardLayout>
      </div>
      {waiting && (
        <div data-wizard-first-screen="held" className="mx-auto max-w-2xl p-8" role="status">
          {children}
        </div>
      )}
      <ReadAhead />
    </>
  );
});

/**
 * Reads what only the step needs: with these in the cache it opens complete,
 * instead of dropping its heading again for a moment.
 */
function ReadAhead() {
  useDetectedOS();
  useCheckedServices();
  return null;
}

interface StepContentProps {
  slug: string;
  waiting: boolean;
  children: ReactNode;
}

function StepContent({ slug, waiting, children }: StepContentProps) {
  // The step the HTML shows, until the visitor goes to another one.
  const [arrival, setArrival] = useState(waiting ? slug : null);
  if (arrival !== null && arrival !== slug) setArrival(null);
  // What the step put in the place of its part in the HTML; undefined before it has.
  const [given, setGiven] = useState<ReactNode>(undefined);
  useLayoutEffect(() => {
    // The step has mounted. If it didn't take its heading over, it shows something else.
    // eslint-disable-next-line react-hooks/set-state-in-effect -- before the browser paints
    if (!waiting) setGiven((now) => (now === undefined ? null : now));
  }, [waiting]);

  const arriving = arrival !== null;
  const context = useMemo(() => ({ show: arriving ? setGiven : null }), [arriving]);
  const shown = arriving && given !== null;
  const complete = slug === "os-selection";

  return (
    <WizardFirstScreenContext.Provider value={context}>
      <div
        data-wizard-arrival={arriving || undefined}
        className={shown && !complete ? "space-y-8" : undefined}
      >
        {shown && <FirstPart slug={slug}>{given}</FirstPart>}
        {waiting ? (
          <p
            role="status"
            className={complete ? "sr-only" : "text-sm text-muted-foreground"}
          >
            {children}
          </p>
        ) : (
          children
        )}
      </div>
    </WizardFirstScreenContext.Provider>
  );
}

/** What the HTML has of a step. The step then gives the same element with its own props. */
function FirstPart({ slug, children }: { slug: string; children: ReactNode }) {
  if (slug === "os-selection") {
    return (
      children ?? (
        <OSSelectionView
          selectedOS={null}
          detectedOS={null}
          isNavigating={false}
          onSelect={nothing}
          onContinue={nothing}
        />
      )
    );
  }
  if (slug === "windows-terminal-setup") return children ?? <WindowsTerminalHeading />;
  return <StepHeadingFor slug={slug}>{children}</StepHeadingFor>;
}
