"use client";

/**
 * "Keep waiting or act?" drill for reading installer output (bd-hjbld).
 * Scenarios live in lib/installerOutputDrill.ts and quote install.sh verbatim.
 */

import { ArrowRight, CheckCircle2, ChevronDown, Hand, Hourglass, RotateCcw, SquareTerminal, XCircle } from "lucide-react";
import { useId, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import styles from "@/components/wizard/wizard.module.css";
import {
  INSTALLER_OUTPUT_DRILL,
  isDrillAnswerCorrect,
  type DrillChoice,
  type DrillLineKind,
} from "@/lib/installerOutputDrill";
import { cn } from "@/lib/utils";

const LINE_STYLES: Record<DrillLineKind, string> = {
  step: "text-[#7fa6ff]",
  success: "text-green",
  warning: "text-amber",
  error: "text-destructive",
  failure: "text-destructive",
  info: "text-white",
  ssh: "text-muted-foreground",
  narration: "italic text-muted-foreground",
};

const CHOICE_LABELS: Record<DrillChoice, string> = {
  wait: "Keep waiting",
  act: "I need to act",
};

const CHOICE_ICONS = { wait: Hourglass, act: Hand } satisfies Record<DrillChoice, unknown>;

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
      <button
        type="button"
        className={cn(styles.choice, "w-full")}
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        onClick={() => setOpen((value) => !value)}
      >
        <span className={styles.choiceIcon}>
          <SquareTerminal aria-hidden="true" />
        </span>
        <span>
          <strong>{open ? "Hide the practice questions" : "Practice reading installer output"}</strong>
          <small>{total} quick questions: do you wait, or do something?</small>
        </span>
        <ChevronDown aria-hidden="true" className={open ? "rotate-180" : undefined} />
      </button>

      {open && (
        <div id={panelId} className="space-y-5 pt-6 leading-relaxed">
          <div aria-hidden="true" className="flex gap-1.5">
            {INSTALLER_OUTPUT_DRILL.map((item, i) => {
              const picked = choices[i];
              return (
                <span
                  key={item.id}
                  className={cn(
                    "h-1.5 flex-1 rounded-full transition-colors duration-300",
                    picked === null
                      ? i === index
                        ? "bg-white/70"
                        : "bg-white/15"
                      : isDrillAnswerCorrect(item, picked)
                        ? "bg-green"
                        : "bg-destructive",
                  )}
                />
              );
            })}
          </div>

          {scenario ? (
            <>
              <p className="text-lg font-semibold text-white">
                Question {index + 1} of {total}: keep waiting, or do you need to act?
              </p>
              <div
                role="group"
                aria-label="Installer output"
                className="min-h-24 rounded-2xl border border-white/13 bg-[#04050d] px-4.5 py-4 font-mono text-[0.9375rem]"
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
              <div className="grid gap-3 sm:grid-cols-2">
                {CHOICES.map((option) => {
                  const Icon = CHOICE_ICONS[option];
                  return (
                    <button
                      key={option}
                      type="button"
                      className={cn(styles.choice, choice && "cursor-default", choice && choice !== option && "opacity-55")}
                      aria-pressed={choice === option}
                      aria-disabled={choice !== null}
                      onClick={() => answer(option)}
                    >
                      <span className={styles.choiceIcon}>
                        <Icon aria-hidden="true" />
                      </span>
                      <span>
                        <strong>{CHOICE_LABELS[option]}</strong>
                      </span>
                    </button>
                  );
                })}
              </div>
            </>
          ) : (
            <p className="text-xl font-semibold text-white">
              You got {correct} of {total} right. You&apos;re ready to read the real thing.
            </p>
          )}

          {/* Always rendered so screen readers hear each verdict. */}
          <div aria-live="polite">
            {scenario && choice && (
              <div
                className={styles.note}
                data-kind={isDrillAnswerCorrect(scenario, choice) ? "success" : "error"}
              >
                {isDrillAnswerCorrect(scenario, choice) ? (
                  <CheckCircle2 aria-hidden="true" />
                ) : (
                  <XCircle aria-hidden="true" />
                )}
                <p>
                  <strong>
                    {isDrillAnswerCorrect(scenario, choice)
                      ? "Right."
                      : `Not quite: ${CHOICE_LABELS[scenario.answer].toLowerCase()}.`}
                  </strong>{" "}
                  {scenario.explanation}
                </p>
              </div>
            )}
          </div>

          {scenario && choice && (
            <Button ref={nextRef} type="button" onClick={next}>
              {index + 1 < total ? "Next question" : "See my result"}
              <ArrowRight aria-hidden="true" />
            </Button>
          )}
          {!scenario && (
            <Button ref={startRef} type="button" variant="outline" onClick={restart}>
              <RotateCcw aria-hidden="true" />
              Start over
            </Button>
          )}
        </div>
      )}
    </div>
  );
}
