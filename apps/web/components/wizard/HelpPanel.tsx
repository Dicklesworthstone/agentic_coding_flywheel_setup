"use client";

/**
 * HelpPanel: contextual "Need help?" dialog for the wizard.
 *
 * Shows step-specific troubleshooting, tips, and a debug info export.
 * Uses the native <dialog> element for built-in focus trap and Escape handling.
 *
 * @see bd-1yfv
 */

import { Check, ChevronDown, Copy, HelpCircle, X } from "lucide-react";
import Link from "next/link";
import { useCallback, useEffect, useId, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { INLINE_LINK } from "@/components/wizard/inline";
import { getDebugInfo, STEP_HELP, type StepHelp } from "@/lib/stepHelp";
import { copyTextToClipboard } from "@/lib/utils";

const DEFAULT_HELP: StepHelp = {
  commonIssues: [],
  tips: [
    "Make sure you're following the steps in order.",
    "If a command fails, try running it again. Transient errors are common.",
    "Check that you're running commands in the right place (local terminal vs. VPS).",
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

const SECTION_HEADING = "font-mono text-base font-bold tracking-tight text-foreground";

export function HelpPanel({ currentStep, title }: HelpPanelProps) {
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
  const hasIssues = help.commonIssues.length > 0;
  const hasTips = help.tips.length > 0;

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
      // say so, and keep the message until the next attempt. The debug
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
        // Below `sm` the label is hidden and this is an icon-only control in
        // the mobile header, so it takes the 44px icon-button footprint there.
        className="w-11 px-0 text-muted-foreground hover:text-foreground sm:w-auto sm:px-3"
        aria-label="Need help?"
        disableMotion
      >
        <HelpCircle className="size-4" aria-hidden="true" />
        <span className="hidden sm:inline">Need help?</span>
      </Button>

      {/* Dialog */}
      <dialog
        ref={dialogRef}
        aria-labelledby={headingId}
        className="m-auto w-[calc(100%-2rem)] max-w-xl rounded-xl border border-border bg-background p-0 text-left text-foreground backdrop:bg-background/80"
        onClick={(e) => {
          // Close on backdrop click
          if (e.target === dialogRef.current) closeDialog();
        }}
        onClose={() => setIsOpen(false)}
      >
        {isOpen && (
          <div className="flex max-h-[80dvh] flex-col">
            {/* Header */}
            <div className="flex items-center justify-between border-b border-border py-2 pl-5 pr-2 sm:pl-6">
              <h2 id={headingId} className="font-mono text-lg font-bold tracking-tight">
                {dialogTitle}
              </h2>
              <button
                type="button"
                onClick={closeDialog}
                className="flex size-11 items-center justify-center rounded-lg text-muted-foreground transition-colors hover:bg-muted hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
                aria-label="Close"
              >
                <X className="size-4" aria-hidden="true" />
              </button>
            </div>

            {/* Scrollable content */}
            <div className="flex-1 space-y-8 overflow-y-auto overscroll-contain px-5 py-6 sm:px-6">
              {/* Common Issues */}
              {hasIssues && (
                <section>
                  <h3 className={SECTION_HEADING}>Common issues</h3>
                  <div className="mt-3 divide-y divide-border border-y border-border">
                    {help.commonIssues.map((issue) => (
                      <details key={issue.symptom} className="group">
                        <summary className="flex min-h-12 cursor-pointer list-none items-center justify-between gap-4 rounded-sm py-3 text-sm font-medium text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring [&::-webkit-details-marker]:hidden">
                          <span className="min-w-0">{issue.symptom}</span>
                          <ChevronDown
                            className="size-4 shrink-0 text-muted-foreground transition-transform duration-200 group-open:rotate-180"
                            aria-hidden="true"
                          />
                        </summary>
                        <p className="pb-4 text-sm leading-relaxed text-muted-foreground">
                          {issue.solution}
                        </p>
                      </details>
                    ))}
                  </div>
                </section>
              )}

              {/* Tips */}
              {hasTips && (
                <section>
                  <h3 className={SECTION_HEADING}>Tips</h3>
                  <ul className="mt-2 list-disc space-y-2 pl-5 text-sm leading-relaxed text-muted-foreground">
                    {help.tips.map((tip) => (
                      <li key={tip}>{tip}</li>
                    ))}
                  </ul>
                </section>
              )}

              <p className="text-sm leading-relaxed text-muted-foreground">
                Still stuck? The{" "}
                <Link href="/troubleshooting" className={INLINE_LINK}>
                  troubleshooting guide
                </Link>{" "}
                covers SSH, installer, disk-space and agent sign-in problems step by step.
              </p>

              {/* Debug Info */}
              <section className="border-t border-border pt-5">
                <h3 className={SECTION_HEADING}>Asking someone for help?</h3>
                <p className="mb-4 mt-1 text-sm leading-relaxed text-muted-foreground">
                  Send them this debug info, so they can see where you are.
                </p>
                <Button variant="outline" onClick={copyDebugInfo} disableMotion>
                  {copyState === "copied" ? (
                    <>
                      <Check className="size-4 text-green" aria-hidden="true" />
                      Copied
                    </>
                  ) : (
                    <>
                      <Copy className="size-4" aria-hidden="true" />
                      Copy Debug Info
                    </>
                  )}
                </Button>
                {/* Live region: announces the outcome to screen readers and
                  gives a visible failure path when the clipboard is blocked. */}
                <p role="status" className={copyState === "failed" ? "mt-3 text-sm" : "sr-only"}>
                  {copyState === "copied" && (
                    <span className="text-muted-foreground">Copied to clipboard.</span>
                  )}
                  {copyState === "failed" && (
                    <span className="text-destructive">
                      Copy failed. Select the text below and copy it manually.
                    </span>
                  )}
                </p>
                {copyState === "failed" && (
                  <pre className="mt-2 max-h-40 select-all overflow-auto rounded-lg border border-border bg-card px-3 py-2 font-mono text-xs text-foreground">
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
}
