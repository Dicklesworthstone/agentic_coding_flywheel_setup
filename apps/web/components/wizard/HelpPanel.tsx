"use client";

/**
 * HelpPanel — Contextual "Need help?" dialog for the wizard.
 *
 * Shows step-specific troubleshooting, tips, and a debug info export.
 * Uses the native <dialog> element for built-in focus trap and Escape handling.
 *
 * @see bd-1yfv
 */

import { Check, Copy, HelpCircle, Lightbulb, X } from "lucide-react";
import { memo, useCallback, useEffect, useId, useRef, useState } from "react";
import { DetailsSection } from "@/components/alert-card";
import home from "@/components/home/home.module.css";
import { PageLink as Link } from "@/components/page-link";
import { Button } from "@/components/ui/button";
import styles from "@/components/wizard/wizard.module.css";
import { getDebugInfo, STEP_HELP, type StepHelp } from "@/lib/stepHelp";
import { copyTextToClipboard } from "@/lib/utils";

const DEFAULT_HELP: StepHelp = {
  commonIssues: [],
  tips: [
    "Go through the steps in order, because each one needs what came before it.",
    "If a command fails, run it once more. A short network problem is often all it was.",
    "Check where you're typing. Amber commands run on your computer, cyan ones on the VPS.",
  ],
};

interface HelpPanelProps {
  currentStep: number;
  /**
   * Dialog heading. Defaults to "Step N Help"; the optional bonus route
   * (windows-terminal-setup) passes its own so the panel does not claim to
   * be a numbered step.
   */
  title?: string;
}

type CopyState = "idle" | "copied" | "failed";

export const HelpPanel = memo(function HelpPanel({ currentStep, title }: HelpPanelProps) {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const [copyState, setCopyState] = useState<CopyState>("idle");
  const headingId = useId();
  const dialogTitle = title ?? `Step ${currentStep} Help`;
  // Mount the dialog body only while open: the panel renders above the page
  // content, so keeping the help text permanently in the DOM (hidden inside
  // the closed <dialog>) makes it shadow text queries and selectors that
  // expect the page's own visible content to come first.
  const [isOpen, setIsOpen] = useState(false);
  const copyResetTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (copyResetTimerRef.current) {
        clearTimeout(copyResetTimerRef.current);
      }
    };
  }, []);

  const help = STEP_HELP[currentStep] ?? DEFAULT_HELP;

  const openDialog = useCallback(() => {
    setIsOpen(true);
    dialogRef.current?.showModal();
  }, []);

  const closeDialog = useCallback(() => {
    dialogRef.current?.close();
  }, []);

  const copyDebugInfo = useCallback(async () => {
    const info = getDebugInfo(currentStep);
    const copiedOk = await copyTextToClipboard(info);
    if (copyResetTimerRef.current) {
      clearTimeout(copyResetTimerRef.current);
      copyResetTimerRef.current = null;
    }
    if (!copiedOk) {
      // Clipboard blocked (strict privacy modes, some in-app webviews):
      // say so, and keep the message until the next attempt — the debug
      // text is rendered below so it can be selected and copied by hand.
      setCopyState("failed");
      return;
    }
    setCopyState("copied");
    copyResetTimerRef.current = setTimeout(() => {
      setCopyState("idle");
      copyResetTimerRef.current = null;
    }, 2000);
  }, [currentStep]);

  return (
    <>
      {/* Trigger button */}
      <Button
        variant="ghost"
        onClick={openDialog}
        // Only an icon in the top bar of a phone.
        className="w-11 px-0 sm:w-auto sm:px-4"
        aria-label="Need help?"
      >
        <HelpCircle className="size-5" />
        <span className="hidden sm:inline">Need help?</span>
      </Button>

      {/* Dialog */}
      <dialog
        ref={dialogRef}
        aria-labelledby={headingId}
        className={styles.dialog}
        onClick={(e) => {
          // Close on backdrop click
          if (e.target === dialogRef.current) closeDialog();
        }}
        onClose={() => setIsOpen(false)}
      >
        {isOpen && (
          <div className="flex max-h-[min(85dvh,46rem)] flex-col">
            <div className="flex items-center justify-between gap-4 py-3 pr-3 pl-6 sm:pt-5 sm:pr-5 sm:pl-8">
              <h2 id={headingId}>{dialogTitle}</h2>
              <Button variant="ghost" size="icon" onClick={closeDialog} aria-label="Close">
                <X className="size-5" />
              </Button>
            </div>

            <div className="flex-1 space-y-8 overflow-y-auto overscroll-contain px-6 pt-1 pb-7 sm:px-8 sm:pb-9">
              {help.commonIssues.length > 0 && (
                <div>
                  {help.commonIssues.map((issue) => (
                    <DetailsSection key={issue.symptom} summary={issue.symptom}>
                      <p>{issue.solution}</p>
                    </DetailsSection>
                  ))}
                </div>
              )}

              {help.tips.length > 0 && (
                <ul className="space-y-3">
                  {help.tips.map((tip) => (
                    <li key={tip} className="flex gap-3">
                      <Lightbulb className="mt-0.5 size-5 shrink-0 text-amber" aria-hidden="true" />
                      {tip}
                    </li>
                  ))}
                </ul>
              )}

              <p>
                Still stuck? My{" "}
                <Link href="/troubleshooting" className={home.link}>
                  troubleshooting guide
                </Link>{" "}
                goes through SSH, installer, disk space and agent sign-in problems step by step.
              </p>

              <section className="border-t border-white/14 pt-6">
                <h3>Asking somebody for help?</h3>
                <p className="mt-1 mb-4">Send this along. It says which step and system you&apos;re on.</p>
                <Button variant="outline" onClick={copyDebugInfo}>
                  {copyState === "copied" ? (
                    <>
                      <Check className="text-green" />
                      Copied
                    </>
                  ) : (
                    <>
                      <Copy />
                      Copy Debug Info
                    </>
                  )}
                </Button>
                {/* Live region: announces the outcome to screen readers and
                  gives a visible failure path when the clipboard is blocked. */}
                <p role="status" className={copyState === "failed" ? "mt-3 text-destructive" : "sr-only"}>
                  {copyState === "copied" && "Copied to clipboard."}
                  {copyState === "failed" && "Your browser blocked the copy. Select the text and copy it yourself."}
                </p>
                {copyState === "failed" && (
                  <pre className="mt-3 max-h-40 overflow-auto rounded-xl border border-white/14 bg-black/40 px-4 py-3 font-mono text-sm text-white select-all">
                    {getDebugInfo(currentStep)}
                  </pre>
                )}
              </section>
            </div>
          </div>
        )}
      </dialog>
    </>
  );
});
