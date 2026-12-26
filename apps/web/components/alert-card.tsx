import { AlertCircle, AlertTriangle, CheckCircle2, ChevronDown, Info, Lightbulb, type LucideIcon } from "lucide-react";
import type { ReactNode } from "react";
import styles from "@/components/wizard/wizard.module.css";
import { cn } from "@/lib/utils";

const ICONS = {
  info: Info,
  success: CheckCircle2,
  warning: AlertTriangle,
  error: AlertCircle,
  tip: Lightbulb,
} satisfies Record<string, LucideIcon>;

interface AlertCardProps {
  variant?: keyof typeof ICONS;
  icon?: LucideIcon;
  title?: string;
  children: ReactNode;
  className?: string;
}

/** Something to notice on a wizard page, in the light of what kind of thing it is. */
export function AlertCard({ variant = "info", icon, title, children, className }: AlertCardProps) {
  const Icon = icon ?? ICONS[variant];
  return (
    <div className={cn(styles.note, className)} data-kind={variant}>
      <Icon aria-hidden="true" />
      <div>
        {title && <p className={styles.noteTitle}>{title}</p>}
        <div>{children}</div>
      </div>
    </div>
  );
}

/** What a terminal shows, for comparing with your own. */
export function OutputPreview({ title, children, className }: { title?: string; children: ReactNode; className?: string }) {
  return (
    <div className={cn(styles.output, className)}>
      {title && (
        <p>
          <CheckCircle2 aria-hidden="true" />
          {title}
        </p>
      )}
      <div tabIndex={0}>{children}</div>
    </div>
  );
}

/** A row that opens. */
export function DetailsSection({
  summary,
  children,
  className,
  defaultOpen = false,
}: {
  summary: string;
  children: ReactNode;
  className?: string;
  defaultOpen?: boolean;
}) {
  return (
    <details className={cn(styles.details, className)} open={defaultOpen}>
      <summary>
        <span>{summary}</span>
        <ChevronDown aria-hidden="true" />
      </summary>
      <div>{children}</div>
    </details>
  );
}
