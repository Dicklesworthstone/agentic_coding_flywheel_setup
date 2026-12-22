"use client";

/**
 * "Keep waiting or act?" drill for reading installer output (bd-hjbld).
 * Scenarios live in lib/installerOutputDrill.ts and quote install.sh verbatim.
 */

import { CheckCircle2, ChevronDown, RotateCcw, XCircle } from "lucide-react";
import { useId, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import {
  INSTALLER_OUTPUT_DRILL,
  isDrillAnswerCorrect,
  type DrillChoice,
  type DrillLineKind,
} from "@/lib/installerOutputDrill";
import { cn } from "@/lib/utils";

const LINE_STYLES: Record<DrillLineKind, string> = {
  step: "text-primary",
  success: "text-green",
  warning: "text-amber",
  error: "text-destructive",
  info: "text-foreground",
  ssh: "text-muted-foreground",
  narration: "italic text-muted-foreground",
};

const CHOICE_LABELS: Record<DrillChoice, string> = {
  wait: "Keep waiting",
  act: "I need to act",
};

const CHOICES: DrillChoice[] = ["wait", "act"];

export function InstallerOutputDrill() {
  const [open, setOpen] = useState(false);
  const [index, setIndex] = useState(0);
  const [choices, setChoices] = useState<Array<DrillChoice | null>>(() =>
    INSTALLER_OUTPUT_DRILL.map(() => null),
  );
  const panelId = useId();
  const nextRef = useRef<HTMLButtonElement>(null);
  const startRef = useRef<HTMLButtonElement>(null);

  const total = INSTALLER_OUTPUT_DRILL.length;
  const scenario = index < total ? INSTALLER_OUTPUT_DRILL[index] : null;
  const choice = scenario ? choices[index] : null;
  const correct = INSTALLER_OUTPUT_DRILL.filter((item, i) => {
    const picked = choices[i];
    return picked !== null && isDrillAnswerCorrect(item, picked);
  }).length;

  const answer = (picked: DrillChoice) => {
    if (choice) return;
    setChoices((current) => current.map((value, i) => (i === index ? picked : value)));
    requestAnimationFrame(() => nextRef.current?.focus());
  };

  const next = () => {
    setIndex((value) => value + 1);
    if (index + 1 >= total) requestAnimationFrame(() => startRef.current?.focus());
  };

  const restart = () => {
    setIndex(0);
    setChoices(INSTALLER_OUTPUT_DRILL.map(() => null));
  };

  return (
    <div>
      <Button
        type="button"
        variant="outline"
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        onClick={() => setOpen((value) => !value)}
        disableMotion
      >
        {open ? "Hide the practice questions" : "Practice reading installer output"}
        <ChevronDown
          aria-hidden="true"
          className={cn("size-4 transition-transform duration-200", open && "rotate-180")}
        />
      </Button>

      {open && (
        <div id={panelId} className="mt-4 space-y-4 rounded-xl border border-border bg-card p-4">
          {scenario ? (
            <>
              <p className="text-sm font-medium text-foreground">
                Question {index + 1} of {total}: keep waiting, or do you need to act?
              </p>
              <div
                role="group"
                aria-label="Installer output"
                className="dark rounded-lg border border-border bg-background p-4 font-mono text-[0.8125rem] leading-relaxed text-foreground"
              >
                {scenario.lines.map((line) => (
                  <p
                    key={line.text}
                    className={cn("whitespace-pre-wrap break-words", LINE_STYLES[line.kind])}
                  >
                    {line.text}
                  </p>
                ))}
              </div>
              <div className="flex flex-wrap gap-2">
                {CHOICES.map((option) => (
                  <Button
                    key={option}
                    type="button"
                    variant="outline"
                    aria-pressed={choice === option}
                    aria-disabled={choice !== null}
                    className={cn(
                      "flex-1 sm:flex-none",
                      choice === option && "border-primary text-primary",
                      choice !== null && choice !== option && "opacity-60",
                    )}
                    onClick={() => answer(option)}
                    disableMotion
                  >
                    {CHOICE_LABELS[option]}
                  </Button>
                ))}
              </div>
            </>
          ) : (
            <p className="text-sm font-medium text-foreground">
              You got {correct} of {total} right. You&apos;re ready to read the real thing.
            </p>
          )}

          {/* Always rendered so screen readers hear each verdict. */}
          <div aria-live="polite" className="max-w-[68ch] text-sm leading-relaxed empty:-mt-4">
            {scenario && choice && (
              <p className="flex gap-2 text-muted-foreground">
                {isDrillAnswerCorrect(scenario, choice) ? (
                  <CheckCircle2 aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-green" />
                ) : (
                  <XCircle aria-hidden="true" className="mt-0.5 size-4 shrink-0 text-destructive" />
                )}
                <span className="min-w-0">
                  <strong className="text-foreground">
                    {isDrillAnswerCorrect(scenario, choice)
                      ? "Right."
                      : `Not quite: ${CHOICE_LABELS[scenario.answer].toLowerCase()}.`}
                  </strong>{" "}
                  {scenario.explanation}
                </span>
              </p>
            )}
          </div>

          {scenario && choice && (
            <Button ref={nextRef} type="button" onClick={next} disableMotion>
              {index + 1 < total ? "Next question" : "See my result"}
            </Button>
          )}
          {!scenario && (
            <Button ref={startRef} type="button" variant="outline" onClick={restart} disableMotion>
              <RotateCcw aria-hidden="true" className="size-4" />
              Start over
            </Button>
          )}
        </div>
      )}
    </div>
  );
}
