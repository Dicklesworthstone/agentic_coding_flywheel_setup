"use client";

import {
  AlertCircle,
  AlertTriangle,
  CheckCircle2,
  ChevronDown,
  Info,
  type LucideIcon,
  X,
} from "lucide-react";
import * as React from "react";
import { AnimatePresence, motion as m } from "@/components/motion";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn } from "@/lib/utils";

type AlertVariant = "info" | "success" | "warning" | "error" | "tip" | "magic";

interface AlertCardProps {
  variant?: AlertVariant;
  icon?: LucideIcon;
  title?: string;
  children: React.ReactNode;
  className?: string;
  /** Whether the alert can be dismissed */
  dismissible?: boolean;
  /** Callback when dismissed */
  onDismiss?: () => void;
  /** Auto-dismiss after this many milliseconds (0 = no auto-dismiss) */
  autoDismissMs?: number;
  /** Whether to show countdown progress bar when auto-dismissing */
  showProgress?: boolean;
}

const variantStyles: Record<
  AlertVariant,
  { container: string; icon: string; defaultIcon: LucideIcon }
> = {
  // Only a warning or an error gets a box and a tint. Everything else is a
  // plain note, so a page can carry several without burying the one thing to
  // do. Colours go through the theme tokens (text-green, border-amber/50, …)
  // so the light theme gets its re-tuned, darker accents instead of the
  // dark-only oklch literals that sat at ~1.5:1 on a white card.
  info: { container: "", icon: "text-muted-foreground", defaultIcon: Info },
  success: { container: "", icon: "text-green", defaultIcon: CheckCircle2 },
  warning: {
    container: "rounded-lg border border-amber/50 bg-amber/5 p-4",
    icon: "text-amber",
    defaultIcon: AlertTriangle,
  },
  error: {
    container: "rounded-lg border border-destructive/50 bg-destructive/5 p-4",
    icon: "text-destructive",
    defaultIcon: AlertCircle,
  },
  tip: { container: "", icon: "text-muted-foreground", defaultIcon: Info },
  magic: { container: "", icon: "text-muted-foreground", defaultIcon: Info },
};

/**
 * A short aside: a note, a confirmation, a warning or an error.
 */
export function AlertCard({
  variant = "info",
  icon,
  title,
  children,
  className,
  dismissible = false,
  onDismiss,
  autoDismissMs = 0,
  showProgress = false,
}: AlertCardProps) {
  const styles = variantStyles[variant];
  const IconComponent = icon || styles.defaultIcon;
  const prefersReducedMotion = useReducedMotion();
  const [dismissed, setDismissed] = React.useState(false);

  const handleDismiss = React.useCallback(() => {
    if (dismissed) return;
    setDismissed(true);
    onDismiss?.();
  }, [dismissed, onDismiss]);

  React.useEffect(() => {
    if (!autoDismissMs || autoDismissMs <= 0 || dismissed) return;
    const timeout = window.setTimeout(() => {
      handleDismiss();
    }, autoDismissMs);
    return () => window.clearTimeout(timeout);
  }, [autoDismissMs, dismissed, handleDismiss]);

  const showProgressBar = showProgress && autoDismissMs > 0;

  return (
    <AnimatePresence initial={false}>
      {!dismissed && (
        <m.div
          className={cn("relative", styles.container, dismissible && "pr-14", className)}
          exit={prefersReducedMotion ? {} : { opacity: 0 }}
          transition={{ duration: prefersReducedMotion ? 0 : 0.15 }}
        >
          {dismissible && (
            <button
              type="button"
              onClick={handleDismiss}
              className="absolute right-1 top-1 flex size-11 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
              aria-label="Dismiss alert"
            >
              <X className="size-4" aria-hidden="true" />
            </button>
          )}

          {showProgressBar && (
            <div
              className={cn(
                "pointer-events-none absolute inset-x-0 bottom-0 h-1 overflow-hidden",
                styles.icon,
              )}
            >
              <div className="absolute inset-0 bg-current/15" />
              <m.div
                className="h-full bg-current/45"
                initial={{ width: "100%" }}
                animate={{ width: "0%" }}
                transition={
                  prefersReducedMotion
                    ? { duration: 0 }
                    : { duration: autoDismissMs / 1000, ease: "linear" }
                }
              />
            </div>
          )}

          <div className="flex gap-3">
            <IconComponent
              className={cn("mt-0.5 size-5 shrink-0", styles.icon)}
              aria-hidden="true"
            />
            <div className="min-w-0 max-w-[68ch] flex-1 space-y-1">
              {title && <p className="font-semibold text-foreground">{title}</p>}
              <div className="text-sm leading-relaxed text-muted-foreground [&_strong]:text-foreground">
                {children}
              </div>
            </div>
          </div>
        </m.div>
      )}
    </AnimatePresence>
  );
}

/**
 * What the terminal should print, under a plain label.
 */
export function OutputPreview({
  title,
  children,
  className,
}: {
  title?: string;
  children: React.ReactNode;
  className?: string;
}) {
  return (
    <div className={className}>
      {title && <p className="mb-2 text-sm font-semibold text-foreground">{title}</p>}
      {/* The terminal box is a deliberate dark island: it keeps its near-black
          background in the light theme, so it opts into the `dark` token set
          (globals.css `.light .dark`) and re-resolves `color`; otherwise the
          token-coloured children (text-muted-foreground / text-foreground)
          would render light-theme dark text on a dark box. */}
      <div
        className="dark overflow-x-auto rounded-lg border border-border bg-background p-4 font-mono text-[0.8125rem] leading-relaxed text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
        tabIndex={0}
      >
        {children}
      </div>
    </div>
  );
}

/**
 * A ruled disclosure row. Consecutive rows share one hairline, so a list of
 * them reads as a list and not as a stack of boxes.
 */
export function DetailsSection({
  summary,
  children,
  className,
  defaultOpen = false,
}: {
  summary: string;
  children: React.ReactNode;
  className?: string;
  defaultOpen?: boolean;
}) {
  return (
    <details
      className={cn("group border-y border-border [&+details]:border-t-0", className)}
      open={defaultOpen}
    >
      <summary className="flex min-h-12 cursor-pointer list-none items-center justify-between gap-4 rounded-sm py-3 text-sm font-medium text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring [&::-webkit-details-marker]:hidden">
        <span className="min-w-0">{summary}</span>
        <ChevronDown
          className="size-4 shrink-0 text-muted-foreground transition-transform duration-200 group-open:rotate-180"
          aria-hidden="true"
        />
      </summary>
      <div className="pb-6 pt-1">{children}</div>
    </details>
  );
}
