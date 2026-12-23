"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, CheckCircle2, Copy, Monitor, Server } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, springs } from "@/components/motion";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { CopyStatus } from "@/components/ui/code-block";
import { commandCopyAnalyticsProperties, trackInteraction } from "@/lib/analytics";
import { useCopyFeedback } from "@/lib/hooks/useCopyFeedback";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { useDetectedOS, useUserOS } from "@/lib/userPreferences";
import { cn, safeGetItem, safeSetItem } from "@/lib/utils";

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

type OS = "mac" | "windows" | "linux";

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

/**
 * Badge showing whether a command runs on VPS or locally
 */
function LocationBadge({ location }: { location: "vps" | "local" }) {
  if (location === "vps") {
    return (
      <div className="inline-flex items-center gap-1.5 text-sm font-semibold text-primary">
        <Server className="h-4 w-4" aria-hidden="true" />
        <span>Run on VPS</span>
      </div>
    );
  }
  return (
    <div className="inline-flex items-center gap-1.5 text-sm font-semibold text-amber">
      <Monitor className="h-4 w-4" aria-hidden="true" />
      <span>Run on your computer</span>
    </div>
  );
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
  // The shimmer starts on click (while the clipboard write is pending) and
  // stays until the "copied" confirmation resets; a failed copy ends it.
  const [copyPending, setCopyPending] = useState(false);
  const copyAnimation = copyPending || copied;
  const codeRef = useRef<HTMLElement | null>(null);
  const queryClient = useQueryClient();

  const [storedOS] = useUserOS();
  const detectedOS = useDetectedOS();
  const os: OS = storedOS ?? detectedOS ?? "mac";
  const prefersReducedMotion = useReducedMotion();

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
    setCopyPending(true);
    const copiedOk = await copy(displayCommand, { selectOnFailure: codeRef.current });
    setCopyPending(false);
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
    <div
      className={cn(
        // No backdrop-blur here: the card's bg-card/50 sits over an opaque
        // page, and launch-onboarding mounts ~30 of these (one compositor
        // layer each on mobile) for no visible gain.
        "group overflow-hidden rounded-2xl border border-border bg-card transition-colors duration-300",
        completed ? "border-green/40 bg-green/5" : "hover:border-primary/50",
        className,
      )}
    >
      {/* Description and Location Badge */}
      {(description || runLocation) && (
        <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 px-4 pt-3.5 sm:px-5">
          {description && <p className="font-medium text-foreground">{description}</p>}
          {runLocation && <LocationBadge location={runLocation} />}
        </div>
      )}

      {/* Command area */}
      <div className="relative flex items-center">
        {/* The scroller is focusable so keyboard users can pan a long command (WCAG 2.1.1). */}
        <div className="relative min-w-0 flex-1">
          <div
            className="overflow-x-auto px-4 py-4 scrollbar-hide focus-visible:rounded-2xl focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-5"
            tabIndex={0}
            role="region"
            // Unique per card: several cards on a page each make a region
            // landmark, and identical names made them indistinguishable.
            aria-label={`Command: ${displayCommand}`}
          >
            <code ref={codeRef} className="whitespace-nowrap font-mono text-[0.9375rem] text-foreground">
              {displayCommand}
            </code>
          </div>
          {/* A long command runs under the button rather than stopping short of it. */}
          <div className="pointer-events-none absolute inset-y-0 right-0 w-8 bg-gradient-to-l from-card to-transparent" />
        </div>

        {/* Copy button - at least 44px each way */}
        <motion.div className="shrink-0 p-1.5" whileTap={{ scale: 0.95 }} transition={springs.snappy}>
          <Button
            variant="ghost"
            className={cn(
              "h-11 min-w-11 bg-foreground/10 px-3.5 font-semibold text-foreground hover:bg-foreground/20 hover:text-foreground active:bg-foreground/25",
              copied && "bg-green/15 text-green hover:bg-green/15 hover:text-green",
            )}
            onClick={handleCopy}
            aria-label={copied ? "Copied!" : "Copy command"}
            disableMotion
          >
            <AnimatePresence mode="wait">
              {copied ? (
                <motion.div
                  key="check"
                  initial={{ scale: 0, rotate: -45 }}
                  animate={{ scale: 1, rotate: 0 }}
                  exit={{ scale: 0, rotate: 45 }}
                  transition={springs.snappy}
                >
                  <Check className="h-4 w-4" />
                </motion.div>
              ) : (
                <motion.div
                  key="copy"
                  initial={{ scale: 0 }}
                  animate={{ scale: 1 }}
                  exit={{ scale: 0 }}
                  transition={springs.snappy}
                >
                  <Copy className="h-4 w-4" />
                </motion.div>
              )}
            </AnimatePresence>
            <span className="hidden sm:inline">{copied ? "Copied" : "Copy"}</span>
          </Button>
        </motion.div>

        {/* Shimmer effect on copy - respects reduced motion preference */}
        <AnimatePresence>
          {copyAnimation && !prefersReducedMotion && (
            <motion.div
              className="pointer-events-none absolute inset-0 bg-gradient-to-r from-transparent via-primary/20 to-transparent"
              initial={{ x: "-100%" }}
              animate={{ x: "100%" }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.5, ease: "easeOut" }}
            />
          )}
        </AnimatePresence>
      </div>

      {/* Announces "Copied to clipboard"; visible only when the clipboard
          refused the write (the command text is then already selected). */}
      <CopyStatus state={copyState} className="border-t border-border/30 px-4 py-2" />

      {/* Checkbox area. The whole row is the label so the 16px box gets a
          full-width, 44px-tall tap target on phones. */}
      {showCheckbox && (
        <label
          htmlFor={checkboxId || persistKey || "command-completed"}
          className={cn(
            "flex min-h-[44px] cursor-pointer items-center gap-3 border-t border-border/30 px-4 py-3 text-sm transition-colors",
            completed ? "bg-green/5 text-green" : "text-muted-foreground hover:text-foreground",
          )}
        >
          <Checkbox
            id={checkboxId || persistKey || "command-completed"}
            data-acfs-completion-key={persistKey}
            disabled={Boolean(completionKey) && completionStatus !== "success"}
            checked={completed}
            onCheckedChange={handleCheckboxChange}
            className={cn("transition", completed && "border-green bg-green text-background")}
          />
          {completed ? (
            <span className="flex items-center gap-2">
              <CheckCircle2 className="h-4 w-4" />
              <span>{completedLabel}</span>
            </span>
          ) : (
            <span>{checkboxLabel}</span>
          )}
        </label>
      )}
    </div>
  );
}

/**
 * A variant of CommandCard specifically for displaying multi-line code blocks
 */
export function CodeBlock({
  code,
  language = "bash",
  className,
}: {
  code: string;
  language?: string;
  className?: string;
}) {
  const { state: copyState, copy } = useCopyFeedback();
  const copied = copyState === "copied";
  const codeRef = useRef<HTMLElement | null>(null);

  const handleCopy = useCallback(async () => {
    const copiedOk = await copy(code, { selectOnFailure: codeRef.current });
    if (!copiedOk) {
      return;
    }
    // Track copy event for analytics
    trackInteraction("copy", `code-block-${language}`, "code-block", {
      code_length: code.length,
      language,
    });
  }, [code, copy, language]);

  return (
    <div
      className={cn(
        // Deliberate dark island: keeps its near-black background in the
        // light theme, so it opts into the `dark` token set (globals.css
        // `.light .dark`) and re-resolves `color`; otherwise the header's
        // text-muted-foreground and the code's text-foreground would be
        // light-theme dark text on a dark box.
        "dark group relative overflow-hidden rounded-xl border border-border/50 bg-[oklch(0.08_0.015_260)] text-foreground",
        className,
      )}
    >
      {/* Header */}
      <div className="flex items-center justify-between border-b border-border/30 bg-muted/20 px-4 py-1">
        <span className="font-mono text-xs text-muted-foreground">{language}</span>
        <Button
          variant="ghost"
          size="sm"
          className="h-11 gap-1.5 px-3 text-xs text-muted-foreground hover:text-foreground"
          onClick={handleCopy}
        >
          {copied ? (
            <>
              <Check className="h-3 w-3 text-green" />
              <span className="text-green">Copied</span>
            </>
          ) : (
            <>
              <Copy className="h-3 w-3" />
              <span>Copy</span>
            </>
          )}
        </Button>
      </div>

      {/* Code content (focusable so long lines can be panned by keyboard) */}
      <pre
        className="overflow-x-auto p-4 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
        tabIndex={0}
      >
        <code ref={codeRef} className="font-mono text-sm leading-relaxed text-foreground">
          {code}
        </code>
      </pre>

      <CopyStatus state={copyState} className="border-t border-border/30 px-4 py-2" />
    </div>
  );
}
