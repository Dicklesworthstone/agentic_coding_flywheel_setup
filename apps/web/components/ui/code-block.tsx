"use client";

import { Check, Copy } from "lucide-react";
import { type ReactNode, type RefObject, useRef } from "react";
import {
  COPY_FAILURE_MESSAGE,
  COPY_SUCCESS_MESSAGE,
  type CopyFeedbackState,
  type CopyOptions,
  useCopyFeedback,
} from "@/lib/hooks/useCopyFeedback";
import { cn } from "@/lib/utils";

// =============================================================================
// COPY-TO-CLIPBOARD HOOK (compat wrapper over lib/hooks/useCopyFeedback)
// =============================================================================

function useCopyToClipboard(resetMs = 2000) {
  const feedback = useCopyFeedback({ resetMs });
  return {
    copied: feedback.copied,
    failed: feedback.failed,
    state: feedback.state,
    copy: feedback.copy,
  } as const;
}

// =============================================================================
// COPY STATUS — live region shared by every copy affordance
// =============================================================================

/**
 * A single always-mounted `role="status"` live region so screen readers hear
 * "Copied to clipboard", and sighted visitors SEE the failure instruction
 * (the button alone cannot tell them the clipboard was refused).
 */
function CopyStatus({ state, className }: { state: CopyFeedbackState; className?: string }) {
  const failed = state === "failed";
  return (
    <span
      role="status"
      aria-live="polite"
      className={cn(
        failed ? cn("block text-xs font-medium text-destructive", className) : "sr-only",
      )}
    >
      {state === "copied" ? COPY_SUCCESS_MESSAGE : failed ? COPY_FAILURE_MESSAGE : ""}
    </span>
  );
}

// =============================================================================
// COPY BUTTON
// =============================================================================

interface CopyButtonProps {
  text: string;
  className?: string;
  compact?: boolean;
  /**
   * Controlled mode: the parent owns `useCopyFeedback` (so it can place the
   * status message and select the code element on failure). When omitted the
   * button runs its own feedback state and renders its own status region.
   */
  state?: CopyFeedbackState;
  onCopy?: () => void;
  /** Element to select when the copy fails (uncontrolled mode only). */
  selectOnFailureRef?: RefObject<HTMLElement | null>;
}

function CopyButton({
  text,
  className,
  compact = false,
  state: controlledState,
  onCopy,
  selectOnFailureRef,
}: CopyButtonProps) {
  const own = useCopyToClipboard();
  const controlled = controlledState !== undefined;
  const state = controlled ? controlledState : own.state;
  const copied = state === "copied";

  const handleClick = () => {
    if (onCopy) {
      onCopy();
      return;
    }
    const options: CopyOptions = { selectOnFailure: selectOnFailureRef?.current ?? null };
    void own.copy(text, options);
  };

  const button = (
    <button
      type="button"
      onClick={handleClick}
      aria-label={copied ? "Copied!" : "Copy to clipboard"}
      className={cn(
        "inline-flex items-center gap-1.5 rounded-md text-xs font-medium text-muted-foreground transition-colors hover:bg-muted hover:text-foreground",
        // Minimum touch target for mobile (44px in both variants)
        compact ? "min-h-[44px] min-w-[44px] justify-center p-2" : "min-h-11 px-3 py-2",
        // Inset ring: the button usually sits inside a clipped, bordered box
        "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
        className,
      )}
    >
      {copied ? (
        <>
          <Check className="size-4 text-green" aria-hidden="true" />
          {!compact && <span className="text-green">Copied!</span>}
        </>
      ) : (
        <>
          <Copy className="size-4" aria-hidden="true" />
          {!compact && <span>Copy</span>}
        </>
      )}
    </button>
  );

  if (controlled) {
    return button;
  }

  return (
    <>
      {button}
      <CopyStatus state={own.state} className="mt-1" />
    </>
  );
}

// =============================================================================
// CODE BLOCK - Two variants: "terminal" (bordered block) and "compact" (inline-block)
// =============================================================================

/** Languages that need no label: nearly every block on the site is a shell command. */
const UNLABELLED_LANGUAGES = new Set(["bash", "sh", "shell", "zsh", "text"]);

export interface CodeBlockProps {
  /** The code/command text to display */
  code: string;
  /** Programming language, shown above the code unless it is plain shell */
  language?: string;
  /** Filename to display instead of language label */
  filename?: string;
  /** Show line numbers (dropped on phones, where the width is worth more) */
  showLineNumbers?: boolean;
  /** Visual variant: "terminal" for a full bordered block, "compact" for inline muted block */
  variant?: "terminal" | "compact";
  /** Whether to show the copy button (defaults to true) */
  copyable?: boolean;
  /** Additional className */
  className?: string;
  /** Optional children to render instead of code prop (for compact variant) */
  children?: ReactNode;
}

export function CodeBlock({
  code,
  language = "bash",
  filename,
  showLineNumbers = false,
  variant = "terminal",
  copyable = true,
  className,
  children,
}: CodeBlockProps) {
  const displayCode = code.trim();
  const codeRef = useRef<HTMLElement | null>(null);
  const { state, copy } = useCopyFeedback();
  const handleCopy = () => {
    void copy(displayCode, { selectOnFailure: codeRef.current });
  };

  if (variant === "compact") {
    return (
      <div className={cn("relative w-full", className)}>
        <code
          ref={codeRef}
          className="block w-full overflow-x-auto rounded-lg bg-muted px-3 py-2 pr-12 font-mono text-sm"
        >
          {children ?? displayCode}
        </code>
        {copyable && (
          // Always visible: a control that only appears on hover does not
          // exist on a touch screen.
          <div className="absolute right-0 top-1/2 -translate-y-1/2">
            <CopyButton text={displayCode} compact state={state} onCopy={handleCopy} />
          </div>
        )}
        {copyable && <CopyStatus state={state} className="mt-1" />}
      </div>
    );
  }

  // Terminal variant
  const lines = displayCode.split("\n");
  const label = filename ?? (UNLABELLED_LANGUAGES.has(language) ? null : language);
  // In the label row when there is one, so long code keeps the full width;
  // otherwise in a column of its own beside the command.
  const copyButton = copyable && (
    <CopyButton
      text={displayCode}
      compact
      state={state}
      onCopy={handleCopy}
      className="w-12 shrink-0 items-start rounded-none border-l border-border pt-3.5"
    />
  );

  return (
    <div
      className={cn("overflow-hidden rounded-lg border border-border bg-card", className)}
    >
      {label && (
        <div className="flex items-stretch justify-between border-b border-border">
          <p className="min-w-0 self-center px-4 py-2 font-mono text-xs text-muted-foreground [overflow-wrap:anywhere]">
            {label}
          </p>
          {copyButton}
        </div>
      )}

      <div className="flex items-stretch">
        {/* Code content (focusable so long lines can be panned by keyboard) */}
        <div
          className="min-w-0 flex-1 overflow-x-auto px-4 py-3 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
          tabIndex={0}
        >
          {/* overflow-visible: the focusable wrapper above is the one scroll
              region; globals.css otherwise makes every <pre> scroll on its own,
              nesting a second, non-focusable scroller. */}
          <pre
            ref={codeRef as RefObject<HTMLPreElement | null>}
            className="overflow-visible font-mono text-[0.8125rem] leading-[1.7]"
          >
            {lines.map((line, i) => (
              // min-h keeps blank lines: an empty <code> has no height of its own.
              <div key={i} className="flex min-h-[1.7em]">
                {showLineNumbers && (
                  <span
                    aria-hidden="true"
                    className="w-7 shrink-0 select-none pr-3 text-right text-muted-foreground/60 max-sm:hidden"
                  >
                    {i + 1}
                  </span>
                )}
                <code className="text-foreground">
                  {line.startsWith("$") ? (
                    <>
                      <span className="text-green">$</span>
                      {line.slice(1)}
                    </>
                  ) : line.startsWith("#") ? (
                    <span className="text-muted-foreground">{line}</span>
                  ) : (
                    line
                  )}
                </code>
              </div>
            ))}
          </pre>
        </div>
        {!label && copyButton}
      </div>

      {/* Visible only on failure; announced on success. */}
      {copyable && <CopyStatus state={state} className="border-t border-border px-4 py-2" />}
    </div>
  );
}

// =============================================================================
// RE-EXPORT CopyButton / CopyStatus for use in custom layouts
// =============================================================================
export { CopyButton, CopyStatus, useCopyToClipboard };
