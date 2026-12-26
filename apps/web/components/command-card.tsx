"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, Copy, Monitor, Server } from "lucide-react";
import { useCallback, useEffect, useRef } from "react";
import { Checkbox } from "@/components/ui/checkbox";
import { CopyStatus } from "@/components/ui/code-block";
import { commandCopyAnalyticsProperties, trackInteraction } from "@/lib/analytics";
import { useCopyFeedback } from "@/lib/hooks/useCopyFeedback";
import { useCommandOS } from "@/lib/userOS";
import { cn, safeGetItem, safeSetItem } from "@/lib/utils";
import styles from "./command-card.module.css";

export interface CommandCardProps {
  /** The default command to display */
  command: string;
  /** Mac-specific command (if different from default) */
  macCommand?: string;
  /** Windows-specific command (if different from default) */
  windowsCommand?: string;
  /** Description text shown above the command */
  description?: string;
  /** Whether to show the "I ran this" checkbox */
  showCheckbox?: boolean;
  /** Label shown next to an incomplete checkbox */
  checkboxLabel?: string;
  /** Label shown after the checkbox is marked complete */
  completedLabel?: string;
  /** Unique ID for persisting checkbox state in localStorage */
  persistKey?: string;
  /** Stable accessible control ID when persistKey is a context-bound digest. */
  checkboxId?: string;
  /** Callback when checkbox is checked */
  onComplete?: () => void;
  /** Where the command should be run - "vps" or "local" (your computer) */
  runLocation?: "vps" | "local";
  /** Additional class names */
  className?: string;
}

type CheckedState = boolean | "indeterminate";

const COMPLETION_KEY_PREFIX = "acfs-command-";
export const COMMAND_COMPLETION_CHANGED_EVENT = "acfs:command-completion-changed";

type CommandCompletionChangedDetail = {
  key: string;
  completed: boolean;
};

// Query keys for TanStack Query
export const commandCompletionKeys = {
  completion: (key: string) => ["commandCompletion", key] as const,
};

function getCompletionKey(persistKey: string | undefined): string | null {
  return persistKey ? `${COMPLETION_KEY_PREFIX}${persistKey}` : null;
}

function getCompletionFromStorage(key: string | null): boolean {
  if (!key) return false;
  return safeGetItem(key) === "true";
}

function emitCommandCompletionChanged(key: string, completed: boolean): void {
  if (typeof window === "undefined") return;
  window.dispatchEvent(
    new CustomEvent<CommandCompletionChangedDetail>(COMMAND_COMPLETION_CHANGED_EVENT, {
      detail: { key, completed },
    }),
  );
}

function setCompletionInStorage(key: string, completed: boolean): void {
  safeSetItem(key, completed ? "true" : "false");
  emitCommandCompletionChanged(key, completed);
}

export function CommandCard({
  command,
  macCommand,
  windowsCommand,
  description,
  showCheckbox = false,
  checkboxLabel = "I ran this command",
  completedLabel = "Command completed",
  persistKey,
  checkboxId,
  onComplete,
  runLocation,
  className,
}: CommandCardProps) {
  const { state: copyState, copy } = useCopyFeedback();
  const copied = copyState === "copied";
  const codeRef = useRef<HTMLElement | null>(null);
  const queryClient = useQueryClient();

  const os = useCommandOS();

  // Use TanStack Query for completion state
  const completionKey = getCompletionKey(persistKey);

  const { data: completed = false, status: completionStatus } = useQuery({
    queryKey: completionKey ? commandCompletionKeys.completion(completionKey) : ["disabled"],
    queryFn: () => getCompletionFromStorage(completionKey),
    enabled: !!completionKey,
    staleTime: Infinity,
    gcTime: Infinity,
  });

  useEffect(() => {
    if (!completionKey || typeof window === "undefined") return;

    const queryKey = commandCompletionKeys.completion(completionKey);
    const syncCompletion = (nextCompleted: boolean) => {
      queryClient.setQueryData(queryKey, nextCompleted);
    };

    const handleCompletionChanged = (event: Event) => {
      const customEvent = event as CustomEvent<CommandCompletionChangedDetail>;
      if (customEvent.detail?.key !== completionKey) return;
      if (typeof customEvent.detail.completed !== "boolean") return;
      syncCompletion(customEvent.detail.completed);
    };

    const handleStorage = (event: StorageEvent) => {
      if (event.key !== completionKey && event.key !== null) return;
      // Read current storage, not an older queued cross-tab event payload.
      syncCompletion(getCompletionFromStorage(completionKey));
    };

    window.addEventListener(
      COMMAND_COMPLETION_CHANGED_EVENT,
      handleCompletionChanged as EventListener,
    );
    window.addEventListener("storage", handleStorage);

    return () => {
      window.removeEventListener(
        COMMAND_COMPLETION_CHANGED_EVENT,
        handleCompletionChanged as EventListener,
      );
      window.removeEventListener("storage", handleStorage);
    };
  }, [completionKey, queryClient]);

  // Get the appropriate command for the current OS
  const displayCommand = (() => {
    if (os === "mac" && macCommand) return macCommand;
    if (os === "windows" && windowsCommand) return windowsCommand;
    return command;
  })();

  const handleCopy = useCallback(async () => {
    const copiedOk = await copy(displayCommand, { selectOnFailure: codeRef.current });
    if (!copiedOk) {
      return;
    }
    // Track copy event for analytics
    trackInteraction("copy", persistKey || "command-card", "command", {
      ...commandCopyAnalyticsProperties(displayCommand),
      run_location: runLocation,
      os,
    });
  }, [copy, displayCommand, persistKey, runLocation, os]);

  const handleCheckboxChange = useCallback(
    (checked: CheckedState) => {
      if (completionKey && completionStatus !== "success") return;
      const isChecked = checked === true;
      // This is a synchronous local acknowledgement, not a network mutation.
      // An async onSuccess can run after a different host/command is rendered
      // and mistakenly update that newer context's query or continuation.
      if (completionKey) {
        setCompletionInStorage(completionKey, isChecked);
        queryClient.setQueryData(commandCompletionKeys.completion(completionKey), isChecked);
      }
      if (isChecked) onComplete?.();
    },
    [completionKey, completionStatus, queryClient, onComplete],
  );

  return (
    <div className={cn(styles.command, className)} data-on={runLocation} data-done={completed || undefined}>
      {(description || runLocation) && (
        <div className={styles.top}>
          {description && <p>{description}</p>}
          {runLocation && (
            <span>
              {runLocation === "vps" ? <Server aria-hidden="true" /> : <Monitor aria-hidden="true" />}
              {runLocation === "vps" ? "Run on VPS" : "Run on your computer"}
            </span>
          )}
        </div>
      )}

      <div className={styles.line}>
        {/* The scroller is focusable so keyboard users can pan a long command (WCAG 2.1.1). */}
        <div
          className={styles.text}
          tabIndex={0}
          role="region"
          // Unique per card: several cards on a page each make a region
          // landmark, and identical names made them indistinguishable.
          aria-label={`Command: ${displayCommand}`}
        >
          <code ref={codeRef} className={styles.code}>
            {displayCommand}
          </code>
        </div>

        <button
          type="button"
          className={styles.copy}
          onClick={handleCopy}
          data-copied={copied || undefined}
          aria-label={copied ? "Copied!" : "Copy command"}
        >
          {copied ? <Check key="check" aria-hidden="true" /> : <Copy key="copy" aria-hidden="true" />}
          <span>{copied ? "Copied" : "Copy"}</span>
        </button>
      </div>

      {/* Announces "Copied to clipboard"; visible only when the clipboard
          refused the write (the command text is then already selected). */}
      <CopyStatus state={copyState} className="px-4.5 pb-3.5 text-sm" />

      {showCheckbox && (
        <label htmlFor={checkboxId || persistKey || "command-completed"} className={styles.check}>
          <Checkbox
            id={checkboxId || persistKey || "command-completed"}
            data-acfs-completion-key={persistKey}
            disabled={Boolean(completionKey) && completionStatus !== "success"}
            checked={completed}
            onCheckedChange={handleCheckboxChange}
          />
          <span>{completed ? completedLabel : checkboxLabel}</span>
        </label>
      )}
    </div>
  );
}
