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
import { Rich } from "@/components/ui/rich-text";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import type { JargonTerm, PageTerm } from "@/lib/jargon";
import { cn } from "@/lib/utils";

interface JargonProps {
  /** The entry itself, from lib/page-terms, so a page loads only the terms it explains */
  term: PageTerm;
  /** Optional: override the display text (defaults to term.term) */
  children?: ReactNode;
  /** Optional: additional class names */
  className?: string;
}

const isPhone = () => window.matchMedia("(max-width: 768px)").matches;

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

  // Check if we can use portals (client-side only)
  const canUsePortal = typeof document !== "undefined";

  useEffect(() => {
    return () => {
      if (closeTimeoutRef.current) {
        clearTimeout(closeTimeoutRef.current);
      }
    };
  }, []);

  // Decided as it opens rather than on arrival, so a page doesn't render every
  // term on it a second time. While it's open it follows the window.
  const open = useCallback(() => {
    setIsMobile(isPhone());
    setIsOpen(true);
  }, []);
  useEffect(() => {
    if (!isOpen) return;
    const checkMobile = () => setIsMobile(isPhone());
    const closeOnEscape = (e: KeyboardEvent) => {
      if (e.key === "Escape") setIsOpen(false);
    };
    window.addEventListener("resize", checkMobile);
    document.addEventListener("keydown", closeOnEscape);
    return () => {
      window.removeEventListener("resize", checkMobile);
      document.removeEventListener("keydown", closeOnEscape);
    };
  }, [isOpen]);

  // Keep the whole tooltip on screen: above the term when it fits there,
  // otherwise on the side with more room.
  // useLayoutEffect is correct here as we're measuring DOM elements
  useLayoutEffect(() => {
    if (!isOpen || isMobile) return;

    const place = () => {
      const term = triggerRef.current?.getBoundingClientRect();
      const tooltip = tooltipRef.current;
      if (!term || !tooltip) return;

      const gap = 8;
      const edge = 16;
      // The offset sizes leave out the opening animation's scale.
      const { offsetWidth: width, offsetHeight: height } = tooltip;
      const roomBelow = window.innerHeight - term.bottom;
      const position = term.top >= height + gap + edge || term.top >= roomBelow ? "top" : "bottom";
      const left = Math.max(
        edge,
        Math.min(term.left + (term.width - width) / 2, window.innerWidth - width - edge),
      );

      setTooltipLayout({
        position,
        style:
          position === "top"
            ? { left, bottom: window.innerHeight - term.top + gap }
            : { left, top: term.bottom + gap },
      });
    };

    place();
    // Tabbing to a term can scroll the page just after its tooltip opens.
    window.addEventListener("scroll", place, { capture: true, passive: true });
    window.addEventListener("resize", place);
    return () => {
      window.removeEventListener("scroll", place, { capture: true });
      window.removeEventListener("resize", place);
    };
  }, [isOpen, isMobile]);

  const handleMouseEnter = useCallback(() => {
    if (isPhone()) return;
    if (closeTimeoutRef.current) {
      clearTimeout(closeTimeoutRef.current);
    }
    open();
  }, [open]);

  const handleMouseLeave = useCallback(() => {
    if (isPhone()) return;
    closeTimeoutRef.current = setTimeout(() => {
      setIsOpen(false);
    }, 150);
  }, []);

  const handleFocus = useCallback(() => {
    if (isPhone()) return;
    if (closeTimeoutRef.current) {
      clearTimeout(closeTimeoutRef.current);
    }
    open();
  }, [open]);

  const handleBlur = useCallback((e: React.FocusEvent) => {
    if (isPhone()) return;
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
  }, []);

  // Always open on click - supports both mobile tap and desktop keyboard activation
  const handleClick = open;

  const handleClose = useCallback(() => {
    setIsOpen(false);
  }, []);

  const displayText = children || term.term;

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
                data-testid="jargon-definition"
                className="fixed z-50 w-80 max-w-[calc(100vw-2rem)] rounded-2xl bg-[#0f1228]/95 p-5 shadow-[inset_0_1px_0_rgb(255_255_255/0.16),0_1.25rem_3rem_rgb(2_3_10/0.7)] backdrop-blur-xl"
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
                <TooltipContent term={term} termKey={term.key} />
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
          title={term.term}
          showHandle
          closeOnBackdrop
          swipeable={!prefersReducedMotion}
        >
          <SheetContent term={term} termKey={term.key} />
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
    <>
      <p className="font-mono text-lg font-extrabold leading-tight tracking-[-0.05em] text-white">
        {term.term}
      </p>
      <p className="mt-1.5 text-[0.9375rem] leading-relaxed text-[#c6d0ec]">{term.short}</p>
      <Link
        href={glossaryHref}
        className={cn(
          "mt-3 inline-block text-sm font-semibold text-primary underline-offset-4 hover:underline",
          "focus:outline-hidden focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-offset-2 focus-visible:ring-offset-background rounded-sm",
        )}
      >
        More in the glossary →
      </Link>
    </>
  );
}

/**
 * Mobile bottom sheet content
 */
function SheetContent({ term, termKey }: { term: JargonTerm; termKey: string }) {
  const glossaryHref = `/glossary#${encodeURIComponent(termKey)}`;

  return (
    <div className="space-y-6 pb-6 text-base leading-[1.65] text-[#c6d0ec]">
      <div>
        <h3 className="font-mono text-[1.75rem] font-extrabold leading-tight tracking-[-0.06em] text-white">
          {term.term}
        </h3>
        <p className="mt-2 text-lg leading-snug text-white">{term.short}</p>
      </div>

      <p>
        <Rich>{term.long}</Rich>
      </p>

      {term.analogy && (
        <div className="border-l-[3px] border-primary pl-4">
          <h4 className="mb-1 font-semibold text-white">Think of it like this</h4>
          <p>
            <Rich>{term.analogy}</Rich>
          </p>
        </div>
      )}

      {term.why && (
        <div>
          <h4 className="mb-1 font-semibold text-white">Why it matters</h4>
          <p>
            <Rich>{term.why}</Rich>
          </p>
        </div>
      )}

      <Link
        href={glossaryHref}
        className={cn(
          "inline-flex min-h-11 items-center rounded-[0.9rem] bg-white/10 px-4 text-[0.9375rem] font-semibold text-white hover:bg-white/20",
          "focus:outline-hidden focus-visible:ring-2 focus-visible:ring-white",
        )}
      >
        Open it in the glossary →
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
