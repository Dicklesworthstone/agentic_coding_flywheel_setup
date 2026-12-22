"use client";

import { ArrowRight, Check, ChevronDown, Download, TriangleAlert } from "lucide-react";
import { type ReactNode, useCallback, useState } from "react";
import { AnimatePresence, motion, springs } from "@/components/motion";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";

interface SimplerGuideProps {
  children: ReactNode;
  className?: string;
}

/**
 * "Make it simpler for me" disclosure: the same step told slowly, with every
 * word explained. One quiet ruled row until it is opened.
 */
export function SimplerGuide({ children, className }: SimplerGuideProps) {
  const [isOpen, setIsOpen] = useState(false);

  const toggle = useCallback(() => setIsOpen((prev) => !prev), []);

  return (
    <div className={cn("border-y border-border", className)}>
      <button
        type="button"
        onClick={toggle}
        className="group flex w-full items-center justify-between gap-4 rounded-sm py-4 text-left focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
        aria-expanded={isOpen}
      >
        <span className="min-w-0">
          <span className="block font-mono text-base font-bold tracking-tight text-foreground group-hover:text-primary">
            Make it simpler for me
          </span>
          <span className="mt-0.5 block text-sm text-muted-foreground">
            {isOpen
              ? "Click to collapse"
              : "Never done this before? Read the slow version, with every term explained."}
          </span>
        </span>
        <ChevronDown
          className={cn(
            "size-5 shrink-0 text-muted-foreground transition-transform duration-200",
            isOpen && "rotate-180",
          )}
          aria-hidden="true"
        />
      </button>

      {/* Expandable content */}
      <AnimatePresence initial={false}>
        {isOpen && (
          <motion.div
            initial={{ height: 0, opacity: 0 }}
            animate={{ height: "auto", opacity: 1 }}
            exit={{ height: 0, opacity: 0 }}
            transition={springs.smooth}
            className="overflow-hidden"
          >
            <div className="max-w-[68ch] pb-8 pt-3">{children}</div>
          </motion.div>
        )}
      </AnimatePresence>
    </div>
  );
}

/** Body text shared by every block in the guide: full-size, not fine print. */
const guideBody = "text-base leading-relaxed text-muted-foreground [&_strong]:text-foreground";

/**
 * A titled section within the simpler guide.
 */
export function GuideSection({
  title,
  children,
  className,
}: {
  title: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <div className={cn("space-y-3", className)}>
      <h3 className="font-mono text-base font-bold tracking-tight text-foreground">{title}</h3>
      <div className={guideBody}>{children}</div>
    </div>
  );
}

/**
 * A numbered step within the guide.
 */
export function GuideStep({
  number,
  title,
  children,
  className,
}: {
  number: number;
  title: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <div className={cn("flex gap-3 sm:gap-4", className)}>
      <span className="w-6 shrink-0 font-mono text-base font-bold leading-relaxed text-primary">
        {number}.
      </span>
      <div className="min-w-0 flex-1 space-y-1">
        <p className="text-base font-semibold leading-relaxed text-foreground">{title}</p>
        <div className={guideBody}>{children}</div>
      </div>
    </div>
  );
}

/**
 * A checklist item showing what the user should see/do.
 */
export function GuideCheck({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <div className={cn("flex items-start gap-3", className)}>
      <Check className="mt-1 size-4 shrink-0 text-green" aria-hidden="true" />
      <span className={guideBody}>{children}</span>
    </div>
  );
}

/**
 * A plain-language definition. `term` is a noun phrase ("a VPS") or, when it
 * already ends in a question mark, the whole heading.
 */
export function GuideExplain({
  term,
  children,
  className,
}: {
  term: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <div className={cn("space-y-3", className)}>
      <p className="font-mono text-base font-bold tracking-tight text-foreground">
        {term.endsWith("?") ? term : `What is ${term}?`}
      </p>
      <div className={guideBody}>{children}</div>
    </div>
  );
}

/**
 * An arrow pointing to the next action.
 */
export function GuideArrow({ children }: { children: ReactNode }) {
  return (
    <div className="flex items-center gap-2 text-base">
      <ArrowRight className="size-4 shrink-0 text-primary" aria-hidden="true" />
      <span className="font-medium text-foreground">{children}</span>
    </div>
  );
}

/**
 * Direct download button that immediately starts a download.
 * Used when we know the user's OS and can provide the correct installer.
 */
export function DirectDownloadButton({
  href,
  filename,
  label,
  sublabel,
  className,
}: {
  href: string;
  filename: string;
  label: string;
  sublabel?: string;
  className?: string;
}) {
  const handleClick = useCallback(() => {
    // Create a temporary link and trigger download
    const link = document.createElement("a");
    link.href = href;
    link.download = filename;
    link.target = "_blank";
    link.rel = "noopener noreferrer";
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
  }, [href, filename]);

  return (
    <Button
      variant="default"
      size="lg"
      className={cn("h-auto min-h-14 whitespace-normal py-3", className)}
      onClick={handleClick}
    >
      <Download className="size-5" aria-hidden="true" />
      <span className="text-left leading-tight">
        <span className="block text-base font-semibold">{label}</span>
        {sublabel && <span className="mt-0.5 block text-xs font-normal">{sublabel}</span>}
      </span>
    </Button>
  );
}

/**
 * A warning for beginners: the one coloured mark inside the guide.
 */
export function GuideCaution({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <div className={cn("flex gap-3 border-t border-border pt-5", className)}>
      <TriangleAlert className="mt-1 size-5 shrink-0 text-amber" aria-hidden="true" />
      <div className="min-w-0">
        <p className="text-base font-semibold text-foreground">Important</p>
        <div className={cn("mt-1", guideBody)}>{children}</div>
      </div>
    </div>
  );
}

/**
 * A tip for beginners, set off by a rule rather than a box.
 */
export function GuideTip({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <div className={cn("border-t border-border pt-5", className)}>
      <p className="text-base font-semibold text-foreground">Tip</p>
      <div className={cn("mt-1", guideBody)}>{children}</div>
    </div>
  );
}
