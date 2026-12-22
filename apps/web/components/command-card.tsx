"use client";

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Check, Copy, Monitor, Server } from "lucide-react";
import { useCallback, useEffect, useRef } from "react";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { CopyStatus } from "@/components/ui/code-block";
import { commandCopyAnalyticsProperties, trackInteraction } from "@/lib/analytics";
import { useCopyFeedback } from "@/lib/hooks/useCopyFeedback";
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
 * Which of the two computers this command belongs on. Mixing them up is the
 * most common mistake in the wizard, so it leads the card in words.
 */
function LocationLabel({ location }: { location: "vps" | "local" }) {
  const Icon = location === "vps" ? Server : Monitor;
  return (
    <span className="inline-flex shrink-0 items-baseline gap-2 font-semibold text-foreground">
      <Icon className="size-4 self-center text-muted-foreground" aria-hidden="true" />
      {location === "vps" ? "Run on the server (VPS)" : "Run on your computer"}
    </span>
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
  const codeRef = useRef<HTMLElement | null>(null);
  const queryClient = useQueryClient();

  const [storedOS] = useUserOS();
  const detectedOS = useDetectedOS();
  const os: OS = storedOS ?? detectedOS ?? "mac";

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
  // More than fits beside the Copy button on a 390px phone.
  const isLong = displayCommand.length > 22;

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
    <div
      className={cn(
        "min-w-0 overflow-hidden rounded-lg border border-border bg-card",
        className,
      )}
    >
      {/* Where it runs, then what it does */}
      {(description || runLocation) && (
        <div className="flex flex-wrap items-baseline gap-x-3 gap-y-0.5 border-b border-border px-4 py-2.5 text-sm">
          {runLocation && <LocationLabel location={runLocation} />}
          {description && <p className="min-w-0 text-muted-foreground">{description}</p>}
        </div>
      )}

      <div className={cn("flex items-stretch", isLong && "max-sm:flex-wrap")}>
        {/* The scroller is focusable so keyboard users can pan a long command
            (WCAG 2.1.1). The prompt mark sits outside the region: its text is
            exactly what gets copied. */}
        <span
          className="flex select-none items-start py-4 pl-4 font-mono text-[0.9375rem] text-green"
          aria-hidden="true"
        >
          $
        </span>
        {/* Phones wrap the command, the way a terminal does, because a line cut
            off at the edge reads as the whole command. Wider screens keep it
            on one line and scroll. */}
        <div
          className="flex max-h-56 min-w-0 flex-1 overflow-auto px-3 py-4 scrollbar-hide focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
          tabIndex={0}
          role="region"
          // Unique per card: several cards on a page each make a region
          // landmark, and identical names made them indistinguishable.
          aria-label={`Command: ${displayCommand}`}
        >
          <code
            ref={codeRef}
            className="min-w-0 font-mono text-[0.9375rem] text-foreground max-sm:break-all sm:whitespace-nowrap"
          >
            {displayCommand}
          </code>
        </div>

        {/* At least 44px in both directions, and labelled: an icon alone is
            not an instruction to someone doing this for the first time. */}
        <Button
          variant="ghost"
          className={cn(
            "h-auto min-h-13 shrink-0 rounded-none border-l border-border px-4 text-primary hover:text-primary focus-visible:ring-inset focus-visible:ring-offset-0 sm:min-w-26",
            isLong && "max-sm:min-h-12 max-sm:basis-full max-sm:border-l-0 max-sm:border-t",
            copied && "text-green hover:text-green",
          )}
          onClick={handleCopy}
          // Keeps "Copy" in the name while it says "Copied": success is
          // announced by CopyStatus, and the button still does the same thing.
          aria-label={copied ? "Copied. Copy command again" : "Copy command"}
          disableMotion
        >
          {copied ? (
            <Check className="size-4 text-green" aria-hidden="true" />
          ) : (
            <Copy className="size-4" aria-hidden="true" />
          )}
          {copied ? "Copied" : "Copy"}
        </Button>
      </div>

      {/* Announces "Copied to clipboard"; visible only when the clipboard
          refused the write (the command text is then already selected). */}
      <CopyStatus state={copyState} className="border-t border-border px-4 py-2" />

      {/* Checkbox area. The whole row is the label so the 16px box gets a
          full-width, 44px-tall tap target on phones. */}
      {showCheckbox && (
        <label
          htmlFor={checkboxId || persistKey || "command-completed"}
          className={cn(
            "flex min-h-12 cursor-pointer items-center gap-3 border-t border-border px-4 py-3 text-sm font-medium text-foreground transition-colors hover:bg-muted/60",
            completed && "text-green",
          )}
        >
          <Checkbox
            id={checkboxId || persistKey || "command-completed"}
            data-acfs-completion-key={persistKey}
            disabled={Boolean(completionKey) && completionStatus !== "success"}
            checked={completed}
            onCheckedChange={handleCheckboxChange}
            className="data-[state=checked]:border-green data-[state=checked]:bg-green"
          />
          <span>{completed ? completedLabel : checkboxLabel}</span>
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
        "dark min-w-0 overflow-hidden rounded-lg border border-border bg-background text-foreground",
        className,
      )}
    >
      {/* Header */}
      <div className="flex items-center justify-between border-b border-border pl-4">
        <span className="font-mono text-xs text-muted-foreground">{language}</span>
        <Button
          variant="ghost"
          className="rounded-none border-l border-border px-4 text-primary hover:text-primary focus-visible:ring-inset focus-visible:ring-offset-0"
          onClick={handleCopy}
          disableMotion
        >
          {copied ? (
            <>
              <Check className="size-4 text-green" aria-hidden="true" />
              <span className="text-green">Copied</span>
            </>
          ) : (
            <>
              <Copy className="size-4" aria-hidden="true" />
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

      <CopyStatus state={copyState} className="border-t border-border px-4 py-2" />
    </div>
  );
}
