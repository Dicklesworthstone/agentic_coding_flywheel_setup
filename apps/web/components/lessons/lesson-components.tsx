"use client";

import { AlertTriangle, Check, ChevronRight, Copy, Lightbulb, Sparkles } from "lucide-react";
import { Activity, type CSSProperties, type ReactNode, useEffect, useRef, useState } from "react";
import home from "@/components/home/home.module.css";
import {
  CodeBlock as SharedCodeBlock,
  type CodeBlockProps as SharedCodeBlockProps,
} from "@/components/ui/code-block";
import { copyTextToClipboard, handleHorizontalScrollKeyDown } from "@/lib/utils";
import styles from "./lesson.module.css";

interface SectionProps {
  title: string;
  icon?: ReactNode;
  children: ReactNode;
  /** Seconds to wait before it rises into place. */
  delay?: number;
}

export function Section({ title, icon, children, delay = 0 }: SectionProps) {
  return (
    <section className={styles.section} style={{ animationDelay: `${delay}s` }}>
      <h2>
        {icon && <span aria-hidden="true">{icon}</span>}
        <span>{title}</span>
      </h2>
      <div className="space-y-6">
        {/* Always visible. It lets React take the page over one part at a time, so a
            tap while the page loads waits for its own part, not for all of them. */}
        <Activity>{children}</Activity>
      </div>
    </section>
  );
}

interface ParagraphProps {
  children: ReactNode;
  highlight?: boolean;
}

export function Paragraph({ children, highlight }: ParagraphProps) {
  return (
    <p className={`text-lg leading-relaxed ${highlight ? "text-foreground" : "text-[#c6d0ec]"}`}>
      {children}
    </p>
  );
}

export function CodeBlock(props: Omit<SharedCodeBlockProps, "variant" | "copyable">) {
  return <SharedCodeBlock {...props} variant="terminal" copyable />;
}

export function InlineCode({ children }: { children: ReactNode }) {
  return <code className={home.code}>{children}</code>;
}

interface FeatureCardProps {
  icon: ReactNode;
  title: string;
  description: string;
  gradient?: string;
}

export function FeatureCard({
  icon,
  title,
  description,
  gradient = "from-primary/20 to-violet-500/20",
}: FeatureCardProps) {
  return (
    <div className={styles.feature}>
      <div
        className={`flex size-11 items-center justify-center rounded-xl bg-gradient-to-br ${gradient} text-white`}
      >
        {icon}
      </div>
      <div>
        <h3>{title}</h3>
        <p>{description}</p>
      </div>
    </div>
  );
}

export function FeatureGrid({ children }: { children: ReactNode }) {
  return <div className={styles.features}>{children}</div>;
}

const TIPS = {
  tip: { icon: Lightbulb, title: "Tip" },
  warning: { icon: AlertTriangle, title: "Careful" },
  info: { icon: Sparkles, title: "Note" },
};

interface TipBoxProps {
  children: ReactNode;
  variant?: keyof typeof TIPS;
}

export function TipBox({ children, variant = "tip" }: TipBoxProps) {
  const { icon: Icon, title } = TIPS[variant];
  return (
    <div className={styles.tip} data-variant={variant}>
      <Icon aria-hidden="true" />
      <div>
        <strong>{title}</strong>
        <div>{children}</div>
      </div>
    </div>
  );
}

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
    <ul className={styles.commands}>
      {commands.map((cmd, i) => (
        <li key={i}>
          <button type="button" onClick={() => handleCopy(cmd.command, i)}>
            {/* Named "Copy command: $ <command>": a bare aria-label hid which
                command each button copies and dropped the visible text. */}
            <span className="sr-only">{copiedIndex === i ? "Copied: " : "Copy command: "}</span>
            <b>$</b>
            <span>{cmd.command}</span>
            {copiedIndex === i ? (
              <Check data-copied="" strokeWidth={3} aria-hidden="true" />
            ) : (
              <Copy aria-hidden="true" />
            )}
          </button>
          <p>{cmd.description}</p>
        </li>
      ))}
    </ul>
  );
}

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
    <ol className={styles.steps}>
      {steps.map((step, i) => (
        <li key={i}>
          <b aria-hidden="true">{i + 1}</b>
          <div>
            <StepHeading>{step.title}</StepHeading>
            {step.description && <p>{step.description}</p>}
          </div>
        </li>
      ))}
    </ol>
  );
}

interface DiagramBoxProps {
  label: string;
  sublabel?: string;
  icon?: ReactNode;
  gradient?: string;
}

export function DiagramBox({
  label,
  sublabel,
  icon,
  gradient = "from-primary/20 to-violet-500/20",
}: DiagramBoxProps) {
  return (
    <div
      className={`flex flex-col items-center justify-center rounded-2xl bg-gradient-to-br ${gradient} p-4 text-center`}
    >
      {icon && <div className="mb-2 text-white">{icon}</div>}
      <span className="font-bold text-white">{label}</span>
      {sublabel && <span className="mt-0.5 text-sm text-[#c6d0ec]">{sublabel}</span>}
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
      className="overflow-x-auto pb-2 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-primary/60"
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
      <ChevronRight className={`h-6 w-6 text-primary ${direction === "down" ? "rotate-90" : ""}`} />
    </div>
  );
}

export function Highlight({ children }: { children: ReactNode }) {
  return <span className="font-semibold text-primary">{children}</span>;
}

interface BulletListProps {
  items: (string | ReactNode)[];
}

export function BulletList({ items }: BulletListProps) {
  return (
    <ul className={styles.bullets}>
      {items.map((item, i) => (
        <li key={i}>{item}</li>
      ))}
    </ul>
  );
}

export function Divider() {
  return <div className="my-12 h-px bg-gradient-to-r from-white/15 to-transparent" />;
}

export function GoalBanner({ children }: { children: ReactNode }) {
  return (
    <p className={styles.goal}>
      <span>Goal</span>
      {children}
    </p>
  );
}
