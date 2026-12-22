"use client";

import { WIZARD_STEPS } from "@/lib/wizardSteps";

// Where each stretch of the wizard happens, by its first step. The steps
// themselves come from the wizard's own list, so this cannot drift from it.
const STAGES = [
  { from: 1, title: "On your computer" },
  { from: 4, title: "Rent the server" },
  { from: 7, title: "Install" },
  { from: 10, title: "Check it and begin" },
] as const;

/** Every wizard step, grouped by where it happens. */
export function SetupSteps() {
  return (
    <ol className="grid gap-x-8 gap-y-8 sm:grid-cols-2 sm:gap-y-10 lg:grid-cols-4">
      {STAGES.map((stage, i) => {
        const end = STAGES[i + 1]?.from ?? WIZARD_STEPS.length + 1;
        const steps = WIZARD_STEPS.filter((step) => step.id >= stage.from && step.id < end);
        return (
          <li key={stage.title} className="border-t-2 border-foreground pt-4">
            <h3 className="font-mono text-base font-bold tracking-tight">{stage.title}</h3>
            {/* Phones get the step names; the wizard explains each one anyway. */}
            <ol start={stage.from} className="mt-3 space-y-2 sm:mt-4 sm:space-y-4">
              {steps.map((step) => (
                <li key={step.id} className="grid grid-cols-[1.75rem_minmax(0,1fr)]">
                  <span aria-hidden="true" className="font-mono text-sm leading-6 text-primary">
                    {step.id}
                  </span>
                  <div>
                    <p className="font-medium leading-6">{step.title}</p>
                    <p className="text-sm leading-relaxed text-muted-foreground max-sm:hidden">
                      {step.description}
                    </p>
                  </div>
                </li>
              ))}
            </ol>
          </li>
        );
      })}
    </ol>
  );
}
