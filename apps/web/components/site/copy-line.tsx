"use client";

import { Check, Copy } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { cn, copyTextToClipboard } from "@/lib/utils";

interface CopyLineProps {
  command: string;
  /** What is being copied, for the button's name: "Copy install command". */
  label: string;
  className?: string;
}

/**
 * One shell command and a copy button, in a single quiet row. The command
 * scrolls sideways rather than wrapping, so what is shown is what is pasted.
 */
export function CopyLine({ command, label, className }: CopyLineProps) {
  const [copied, setCopied] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(
    () => () => {
      if (timer.current) clearTimeout(timer.current);
    },
    [],
  );

  const copy = useCallback(async () => {
    if (!(await copyTextToClipboard(command))) return;
    setCopied(true);
    if (timer.current) clearTimeout(timer.current);
    timer.current = setTimeout(() => setCopied(false), 2000);
  }, [command]);

  return (
    <div
      className={cn(
        "flex items-stretch overflow-hidden rounded-lg border border-border bg-card font-mono text-[0.8125rem]",
        className,
      )}
    >
      <code
        tabIndex={0}
        role="region"
        aria-label={label}
        className="scrollbar-hide min-w-0 flex-1 overflow-x-auto whitespace-nowrap py-3 pl-4 pr-3 text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
      >
        <span className="select-none text-green" aria-hidden="true">
          ${" "}
        </span>
        {command}
      </code>
      <button
        type="button"
        onClick={copy}
        aria-label={`Copy ${label.toLowerCase()}`}
        className="inline-flex min-h-11 w-12 shrink-0 items-center justify-center border-l border-border text-muted-foreground transition-colors hover:bg-muted hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
      >
        {copied ? (
          <Check className="size-4 text-green" aria-hidden="true" />
        ) : (
          <Copy className="size-4" aria-hidden="true" />
        )}
      </button>
      <span role="status" aria-live="polite" className="sr-only">
        {copied ? "Copied" : ""}
      </span>
    </div>
  );
}
