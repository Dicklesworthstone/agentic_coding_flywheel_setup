"use client";

import Link from "next/link";
import {
  type CSSProperties,
  type ReactNode,
  useCallback,
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, motion, springs } from "@/components/motion";
import { BottomSheet } from "@/components/ui/bottom-sheet";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { getJargon, type JargonTerm } from "@/lib/jargon";
import { cn } from "@/lib/utils";

interface JargonProps {
  /** The term key to look up in the dictionary */
  term: string;
  /** Optional: override the display text (defaults to term.term) */
  children?: ReactNode;
  /** Optional: additional class names */
  className?: string;
}

/**
 * Jargon component - makes technical terms accessible to beginners.
 *
 * - Desktop: Shows tooltip on hover
 * - Mobile: Shows bottom sheet on tap
 * - Styled with dotted underline to indicate interactivity
 */
export function Jargon({ term, children, className }: JargonProps) {
  const [isOpen, setIsOpen] = useState(false);
  const [isMobile, setIsMobile] = useState(false);
  const [tooltipLayout, setTooltipLayout] = useState<{
    position: "top" | "bottom";
    style: CSSProperties;
  }>({ position: "top", style: {} });
  const triggerRef = useRef<HTMLButtonElement>(null);
  const tooltipRef = useRef<HTMLDivElement>(null);
  const closeTimeoutRef = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const prefersReducedMotion = useReducedMotion();
  const hintId = useId();

  const termKey = term.toLowerCase().replace(/[\s_]+/g, "-");
  const jargonData = getJargon(termKey);

  // Check if we can use portals (client-side only)
  const canUsePortal = typeof document !== "undefined";

  useEffect(() => {
    return () => {
      if (closeTimeoutRef.current) {
        clearTimeout(closeTimeoutRef.current);
      }
    };
  }, []);

  // Detect mobile on mount
  useEffect(() => {
    const checkMobile = () => {
      setIsMobile(window.matchMedia("(max-width: 768px)").matches);
    };
    checkMobile();
    window.addEventListener("resize", checkMobile);
    return () => window.removeEventListener("resize", checkMobile);
  }, []);

  // Calculate tooltip position and style to avoid viewport edges
  // useLayoutEffect is correct here as we're measuring DOM elements
  useLayoutEffect(() => {
    if (!isOpen || !triggerRef.current || isMobile) return;

    const rect = triggerRef.current.getBoundingClientRect();
    const offsetWidth = triggerRef.current.offsetWidth;

    // If near top of viewport, show below
    const position: "top" | "bottom" = rect.top < 200 ? "bottom" : "top";

    // Calculate left position (centered on trigger, clamped to viewport)
    const left = Math.min(
      Math.max(16, rect.left - 140 + offsetWidth / 2),
      Math.max(16, window.innerWidth - 336),
    );

    // Calculate vertical position
    const verticalStyle =
      position === "top" ? { bottom: window.innerHeight - rect.top + 8 } : { top: rect.bottom + 8 };

    setTooltipLayout({ position, style: { left, ...verticalStyle } });
  }, [isOpen, isMobile]);

  const handleMouseEnter = useCallback(() => {
    if (isMobile) return;
    if (closeTimeoutRef.current) {
      clearTimeout(closeTimeoutRef.current);
    }
    setIsOpen(true);
  }, [isMobile]);

  const handleMouseLeave = useCallback(() => {
    if (isMobile) return;
    closeTimeoutRef.current = setTimeout(() => {
      setIsOpen(false);
    }, 150);
  }, [isMobile]);

  const handleFocus = useCallback(() => {
    if (isMobile) return;
    if (closeTimeoutRef.current) {
      clearTimeout(closeTimeoutRef.current);
    }
    setIsOpen(true);
  }, [isMobile]);

  const handleBlur = useCallback(
    (e: React.FocusEvent) => {
      if (isMobile) return;
      if (closeTimeoutRef.current) {
        clearTimeout(closeTimeoutRef.current);
      }
      // Check if focus is moving to an element inside the tooltip
      // If so, don't close immediately - let the user interact with tooltip links
      const relatedTarget = e.relatedTarget as Node | null;
      if (relatedTarget && tooltipRef.current?.contains(relatedTarget)) {
        return;
      }
      // Use a small delay to allow focus to settle (same as mouse leave)
      closeTimeoutRef.current = setTimeout(() => {
        setIsOpen(false);
      }, 150);
    },
    [isMobile],
  );

  const handleClick = useCallback(() => {
    // Always open on click - supports both mobile tap and desktop keyboard activation
    setIsOpen(true);
  }, []);

  const handleClose = useCallback(() => {
    setIsOpen(false);
  }, []);

  if (!jargonData) {
    // If term not found, just render children without styling
    return <>{children || term}</>;
  }

  const displayText = children || jargonData.term;

  return (
    <>
      {/* Trigger */}
      <button
        ref={triggerRef}
        type="button"
        onClick={handleClick}
        onMouseEnter={handleMouseEnter}
        onMouseLeave={handleMouseLeave}
        onFocus={handleFocus}
        onBlur={handleBlur}
        data-testid="jargon-term"
        className={cn(
          "relative inline cursor-help [color:inherit]",
          // Vertical padding grows the hit area to >=24px without touching
          // line layout (vertical padding/margins on an inline box never
          // move neighbouring lines); the negative margin keeps any
          // ancestor `inline-flex`/`block` math unchanged as well.
          "py-1 -my-1",
          // Subtle dotted underline - very gentle visual hint
          "decoration-[1.5px] underline underline-offset-[3px]",
          "decoration-primary/30 decoration-dotted",
          // Hover/active state - slightly more visible
          "transition-colors duration-150",
          "hover:decoration-primary/60 hover:text-primary/90",
          // Focus state for accessibility
          "focus:outline-hidden focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-offset-2 focus-visible:ring-offset-background rounded-sm",
          className,
        )}
        // The visible term is the accessible name (so an <h1> containing a
        // Jargon still reads "Rent a VPS", not "Rent a Learn about VPS");
        // the description carries the affordance instead.
        aria-describedby={hintId}
        aria-expanded={isOpen}
      >
        {displayText}
      </button>
      {/* Description source for aria-describedby. `hidden` keeps it out of
          the surrounding heading/paragraph text while still being readable
          through the reference (accname allows hidden describedby targets). */}
      <span id={hintId} hidden>
        Show definition
      </span>

      {/* Desktop Tooltip - rendered via portal to escape stacking contexts */}
      {canUsePortal &&
        createPortal(
          <AnimatePresence>
            {isOpen && !isMobile && (
              <motion.div
                ref={tooltipRef}
                initial={
                  prefersReducedMotion
                    ? { opacity: 0 }
                    : { opacity: 0, y: tooltipLayout.position === "top" ? 8 : -8, scale: 0.95 }
                }
                animate={prefersReducedMotion ? { opacity: 1 } : { opacity: 1, y: 0, scale: 1 }}
                exit={
                  prefersReducedMotion
                    ? { opacity: 0 }
                    : { opacity: 0, y: tooltipLayout.position === "top" ? 8 : -8, scale: 0.95 }
                }
                transition={prefersReducedMotion ? { duration: 0.12 } : springs.snappy}
                className="fixed z-50 w-80 max-w-[calc(100vw-2rem)] rounded-lg border border-border bg-popover p-4 text-popover-foreground shadow-lg"
                style={tooltipLayout.style}
                onMouseEnter={handleMouseEnter}
                onMouseLeave={handleMouseLeave}
                onBlur={(e: React.FocusEvent) => {
                  // Close tooltip when focus leaves it entirely (not moving to trigger)
                  const relatedTarget = e.relatedTarget as Node | null;
                  if (relatedTarget && triggerRef.current?.contains(relatedTarget)) {
                    return;
                  }
                  if (relatedTarget && tooltipRef.current?.contains(relatedTarget)) {
                    return;
                  }
                  closeTimeoutRef.current = setTimeout(() => {
                    setIsOpen(false);
                  }, 150);
                }}
              >
                <TooltipContent term={jargonData} termKey={termKey} />
              </motion.div>
            )}
          </AnimatePresence>,
          document.body,
        )}

      {/* Mobile Bottom Sheet */}
      {canUsePortal && (
        <BottomSheet
          open={isOpen && isMobile}
          onClose={handleClose}
          title={jargonData.term}
          showHandle
          closeOnBackdrop
          swipeable={!prefersReducedMotion}
        >
          <SheetContent term={jargonData} termKey={termKey} />
        </BottomSheet>
      )}
    </>
  );
}

/**
 * Desktop tooltip content
 */
function TooltipContent({ term, termKey }: { term: JargonTerm; termKey: string }) {
  const glossaryHref = `/glossary#${encodeURIComponent(termKey)}`;

  return (
    <div className="space-y-2">
      <p className="font-semibold text-foreground">{term.term}</p>
      <p className="text-sm leading-relaxed text-muted-foreground">{term.short}</p>
      {term.analogy && (
        <p className="border-t border-border pt-2 text-sm leading-relaxed text-muted-foreground">
          <span className="font-medium text-foreground">Think of it like:</span> {term.analogy}
        </p>
      )}
      <Link
        href={glossaryHref}
        className={cn(
          "inline-block text-sm font-medium text-primary underline-offset-4 hover:underline",
          "focus:outline-hidden focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-offset-2 focus-visible:ring-offset-background rounded-sm",
        )}
      >
        Open in glossary →
      </Link>
    </div>
  );
}

/**
 * Mobile bottom sheet content
 */
function SheetContent({ term, termKey }: { term: JargonTerm; termKey: string }) {
  const glossaryHref = `/glossary#${encodeURIComponent(termKey)}`;

  return (
    <div className="space-y-4">
      <div>
        <h3 id={`jargon-sheet-title-${termKey}`} className="text-xl font-bold text-foreground">
          {term.term}
        </h3>
        <p className="mt-1 leading-relaxed text-foreground">{term.short}</p>
      </div>

      <div className="divide-y divide-border border-t border-border text-sm leading-relaxed text-muted-foreground [&>p]:py-3">
        <p>{term.long}</p>
        {term.why && (
          <p>
            <span className="font-medium text-foreground">Why we use it:</span> {term.why}
          </p>
        )}
        {term.analogy && (
          <p>
            <span className="font-medium text-foreground">Think of it like:</span> {term.analogy}
          </p>
        )}
        {term.related && term.related.length > 0 && (
          <p>
            <span className="font-medium text-foreground">Related:</span> {term.related.join(", ")}
          </p>
        )}
      </div>

      <Link
        href={glossaryHref}
        className={cn(
          "inline-flex min-h-11 items-center text-sm font-medium text-primary underline-offset-4 hover:underline",
          "focus:outline-hidden focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-offset-2 focus-visible:ring-offset-background rounded-sm",
        )}
      >
        View in glossary →
      </Link>
    </div>
  );
}

/**
 * Convenience component for inline jargon that matches surrounding text style
 */
export function JargonInline({ term, children, className }: JargonProps) {
  return (
    <Jargon term={term} className={cn("font-normal", className)}>
      {children}
    </Jargon>
  );
}
