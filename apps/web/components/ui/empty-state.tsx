import type { LucideIcon } from "lucide-react";
import { cn } from "@/lib/utils";

interface EmptyStateProps {
  /** Icon to display */
  icon: LucideIcon;
  /** Main title */
  title: string;
  /** Description text */
  description: string;
  /** Optional action button/element */
  action?: React.ReactNode;
  /** Variant for different contexts */
  variant?: "default" | "compact" | "inline";
  /** Additional className */
  className?: string;
  /** Optional class overrides */
  iconContainerClassName?: string;
  iconClassName?: string;
  titleClassName?: string;
  descriptionClassName?: string;
}

const VARIANT_PADDING = {
  default: "py-16",
  compact: "py-10",
  inline: "py-6",
};

/**
 * EmptyState - what a list says when it has nothing to show (zero search
 * results, an empty list): what happened, and the way out.
 */
export function EmptyState({
  icon: Icon,
  title,
  description,
  action,
  variant = "default",
  className,
  iconContainerClassName,
  iconClassName,
  titleClassName,
  descriptionClassName,
}: EmptyStateProps) {
  return (
    <div
      className={cn(
        "flex flex-col items-center justify-center text-center",
        VARIANT_PADDING[variant],
        className,
      )}
    >
      <div className={cn("mb-3 flex items-center justify-center", iconContainerClassName)}>
        <Icon
          className={cn("size-6 text-muted-foreground", iconClassName)}
          strokeWidth={1.75}
          aria-hidden="true"
        />
      </div>

      <h3
        className={cn(
          "font-mono font-bold tracking-tight text-foreground",
          variant === "default" && "text-lg",
          variant === "compact" && "text-base",
          variant === "inline" && "text-sm",
          titleClassName,
        )}
      >
        {title}
      </h3>

      <p
        className={cn(
          "mt-2 max-w-sm text-sm text-muted-foreground",
          variant === "inline" && "text-xs",
          descriptionClassName,
        )}
      >
        {description}
      </p>

      {action && <div className="mt-6">{action}</div>}
    </div>
  );
}
