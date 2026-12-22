"use client";

import { AlertTriangle, Check, ChevronRight, Copy } from "lucide-react";
import { type CSSProperties, type ReactNode, useEffect, useRef, useState } from "react";
import {
  CodeBlock as SharedCodeBlock,
  type CodeBlockProps as SharedCodeBlockProps,
} from "@/components/ui/code-block";
import { LESSONS } from "@/lib/lessons";
import { cn, copyTextToClipboard, handleHorizontalScrollKeyDown } from "@/lib/utils";

/*
 * The shared vocabulary of the 65 lessons. A lesson is a page to read, so these
 * are type, space and hairlines: nothing here fades in, glows or lifts. Some
 * props (icon, gradient, delay) are still accepted because every lesson passes
 * them, but they are no longer drawn.
 */

// =============================================================================
// SECTION - One titled part of a lesson
// =============================================================================
interface SectionProps {
  title: string;
  /** Not drawn. */
  icon?: ReactNode;
  children: ReactNode;
  /** Not used: sections are visible without waiting for an entrance. */
  delay?: number;
}

// The vertical margins of Section and Divider collapse into each other, so a
// lesson keeps one rhythm whether or not it puts a rule between its sections.
export function Section({ title, children }: SectionProps) {
  return (
    <section className="my-10 first:mt-0 sm:my-12">
      <h2 className="mb-5 font-mono text-2xl font-bold leading-tight tracking-[-0.04em] text-foreground">
        {title}
      </h2>
      <div className="space-y-5">{children}</div>
    </section>
  );
}

// =============================================================================
// PARAGRAPH - Body text, held to a readable measure
// =============================================================================
interface ParagraphProps {
  children: ReactNode;
  highlight?: boolean;
}

export function Paragraph({ children, highlight }: ParagraphProps) {
  return (
    <p
      className={cn(
        "max-w-[65ch] text-base leading-[1.7]",
        highlight ? "text-foreground" : "text-secondary-foreground",
      )}
    >
      {children}
    </p>
  );
}

// =============================================================================
// CODE BLOCK - Re-exported from shared ui/code-block
// =============================================================================
export function CodeBlock(props: Omit<SharedCodeBlockProps, "variant" | "copyable">) {
  return <SharedCodeBlock {...props} variant="terminal" copyable />;
}

// =============================================================================
// INLINE CODE - Small code snippets
// =============================================================================
export function InlineCode({ children }: { children: ReactNode }) {
  return (
    // max(): stays at the 12px floor when it sits inside small text.
    <code className="rounded-sm bg-muted px-1.5 py-0.5 font-mono text-[length:max(0.75rem,0.88em)] text-foreground">
      {children}
    </code>
  );
}

// =============================================================================
// FEATURE LIST - Names and what they do, as ruled entries
// =============================================================================
interface FeatureCardProps {
  /** Not drawn. */
  icon: ReactNode;
  title: string;
  description: string;
  /** Not drawn. */
  gradient?: string;
}

export function FeatureCard({ title, description }: FeatureCardProps) {
  return (
    <div className="min-w-0 border-t border-border py-4">
      <h3 className="font-semibold leading-snug text-foreground">{title}</h3>
      <p className="mt-1 text-[0.9375rem] leading-relaxed text-muted-foreground">{description}</p>
    </div>
  );
}

export function FeatureGrid({ children }: { children: ReactNode }) {
  return <div className="grid gap-x-10 sm:grid-cols-2">{children}</div>;
}

// =============================================================================
// TIP BOX - An aside
// =============================================================================
interface TipBoxProps {
  children: ReactNode;
  variant?: "tip" | "warning" | "info";
}

const TIP_TITLE = { tip: "Tip", warning: "Warning", info: "Note" } as const;

export function TipBox({ children, variant = "tip" }: TipBoxProps) {
  const isWarning = variant === "warning";
  return (
    <div
      className={cn(
        "rounded-lg border bg-card px-4 py-3.5 sm:px-5 sm:py-4",
        isWarning ? "border-amber/50" : "border-border",
      )}
    >
      <p
        className={cn(
          "flex items-center gap-2 font-mono text-sm font-bold",
          isWarning ? "text-amber" : "text-foreground",
        )}
      >
        {isWarning && <AlertTriangle className="size-4 shrink-0" aria-hidden="true" />}
        {TIP_TITLE[variant]}
      </p>
      <div className="mt-1.5 leading-relaxed text-secondary-foreground">{children}</div>
    </div>
  );
}

// =============================================================================
// COMMAND LIST - Commands to copy, each with what it does
// =============================================================================
interface Command {
  command: string;
  description: string;
}

interface CommandListProps {
  commands: Command[];
}

export function CommandList({ commands }: CommandListProps) {
  const [copiedIndex, setCopiedIndex] = useState<number | null>(null);
  const copyTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (copyTimerRef.current) {
        clearTimeout(copyTimerRef.current);
      }
    };
  }, []);

  const handleCopy = async (command: string, index: number) => {
    const copiedOk = await copyTextToClipboard(command);
    if (!copiedOk) {
      return;
    }
    if (copyTimerRef.current) {
      clearTimeout(copyTimerRef.current);
    }
    setCopiedIndex(index);
    copyTimerRef.current = setTimeout(() => {
      setCopiedIndex(null);
      copyTimerRef.current = null;
    }, 2000);
  };

  return (
    <ul className="divide-y divide-border overflow-hidden rounded-lg border border-border">
      {commands.map((cmd, i) => (
        <li key={i} className="grid sm:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]">
          <button
            type="button"
            onClick={() => handleCopy(cmd.command, i)}
            className="flex min-h-11 min-w-0 items-start gap-2 bg-card py-2.5 pl-4 pr-3 text-left font-mono text-[0.8125rem] leading-6 text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
          >
            {/* Named "Copy command: $ <command>": a bare aria-label hid which
                command each button copies and dropped the visible text. */}
            <span className="sr-only">{copiedIndex === i ? "Copied: " : "Copy command: "}</span>
            <span className="text-green">$</span>
            <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">{cmd.command}</span>
            {copiedIndex === i ? (
              <Check className="mt-1 size-4 shrink-0 text-green" aria-hidden="true" />
            ) : (
              <Copy className="mt-1 size-4 shrink-0 text-muted-foreground" aria-hidden="true" />
            )}
          </button>
          <p className="px-4 py-2.5 text-sm leading-6 text-muted-foreground max-sm:border-t max-sm:border-border/50 max-sm:pt-2 sm:border-l sm:border-border">
            {cmd.description}
          </p>
        </li>
      ))}
    </ul>
  );
}

// =============================================================================
// STEP LIST - Numbered steps
// =============================================================================
interface Step {
  title: string;
  description?: string;
}

interface StepListProps {
  steps: Step[];
  /**
   * Heading level for each step title. Steps normally sit directly under a
   * <Section> (h2), so the default is h3; pass 4 when nested under an h3.
   */
  headingLevel?: 3 | 4;
}

export function StepList({ steps, headingLevel = 3 }: StepListProps) {
  const StepHeading = headingLevel === 4 ? "h4" : "h3";
  return (
    <ol className="space-y-4">
      {steps.map((step, i) => (
        <li key={i} className="grid grid-cols-[2rem_minmax(0,1fr)]">
          <span aria-hidden="true" className="font-mono text-sm leading-6 text-primary">
            {i + 1}
          </span>
          <div>
            <StepHeading className="font-semibold leading-6 text-foreground">{step.title}</StepHeading>
            {step.description && (
              <p className="mt-0.5 text-[0.9375rem] leading-relaxed text-muted-foreground">
                {step.description}
              </p>
            )}
          </div>
        </li>
      ))}
    </ol>
  );
}

// =============================================================================
// DIAGRAM - Visual architecture diagram
// =============================================================================
interface DiagramBoxProps {
  label: string;
  sublabel?: string;
  icon?: ReactNode;
  /** Not drawn. */
  gradient?: string;
}

export function DiagramBox({ label, sublabel, icon }: DiagramBoxProps) {
  return (
    <div className="flex flex-col items-center justify-center rounded-lg border border-border bg-card p-4 text-center">
      {icon && <div className="mb-2 text-muted-foreground">{icon}</div>}
      <span className="text-sm font-semibold text-foreground">{label}</span>
      {sublabel && <span className="mt-1 text-xs text-muted-foreground">{sublabel}</span>}
    </div>
  );
}

/**
 * Keeps a fixed-layout SVG diagram readable in any narrow container. The
 * diagram keeps `minWidth` (its viewBox width) inside a labelled,
 * keyboard-focusable horizontal scroll region, instead of shrinking every
 * label to a few pixels (bd-k3qa5).
 */
export function DiagramScroller({
  label,
  minWidth,
  children,
}: {
  label: string;
  minWidth: number;
  children: ReactNode;
}) {
  return (
    <div
      className="scroll-fade overflow-x-auto pb-2 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
      tabIndex={0}
      onKeyDown={handleHorizontalScrollKeyDown}
      role="region"
      aria-label={`${label} (scrolls sideways when needed)`}
    >
      <div
        className="min-w-[var(--diagram-min-width)]"
        style={{ "--diagram-min-width": `${minWidth}px` } as CSSProperties}
      >
        {children}
      </div>
    </div>
  );
}

export function DiagramArrow({ direction = "right" }: { direction?: "right" | "down" }) {
  return (
    <div className={`flex items-center justify-center ${direction === "down" ? "py-2" : "px-2"}`}>
      <ChevronRight
        className={`h-6 w-6 text-muted-foreground ${direction === "down" ? "rotate-90" : ""}`}
      />
    </div>
  );
}

// =============================================================================
// HIGHLIGHT TEXT - Readable lesson emphasis
// =============================================================================
export function Highlight({ children }: { children: ReactNode }) {
  return <span className="font-semibold text-foreground">{children}</span>;
}

// =============================================================================
// BULLET LIST - Styled bullet points
// =============================================================================
interface BulletListProps {
  items: (string | ReactNode)[];
}

export function BulletList({ items }: BulletListProps) {
  return (
    <ul className="max-w-[65ch] space-y-2">
      {items.map((item, i) => (
        <li key={i} className="flex items-start gap-3 leading-[1.7]">
          <span
            aria-hidden="true"
            className="mt-[0.7em] size-1.5 shrink-0 rounded-full bg-muted-foreground"
          />
          <span className="min-w-0 text-secondary-foreground">{item}</span>
        </li>
      ))}
    </ul>
  );
}

// =============================================================================
// DIVIDER - A hairline between sections
// =============================================================================
export function Divider() {
  return <hr className="my-10 border-border sm:my-12" />;
}

// =============================================================================
// GOAL BANNER - What the reader can do at the end of the lesson
// =============================================================================
interface GoalBannerProps {
  children: ReactNode;
}

const comparable = (text: string) => text.toLowerCase().replace(/[^a-z0-9 ]/g, "").trim();
const LESSON_LEDES = new Set(LESSONS.map((lesson) => comparable(lesson.description)));

export function GoalBanner({ children }: GoalBannerProps) {
  // The page header already prints the lesson's description; do not say the
  // same sentence twice in a row.
  if (typeof children === "string" && LESSON_LEDES.has(comparable(children))) return null;

  return (
    <p className="mb-10 max-w-[65ch] text-base leading-[1.7] text-secondary-foreground sm:mb-12">
      <span className="font-semibold text-foreground">Goal: </span>
      {children}
    </p>
  );
}
