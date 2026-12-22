import type { ReactNode } from "react";
import { cn } from "@/lib/utils";

interface PageIntroProps {
  title: ReactNode;
  /** One or two sentences: what is on this page and when to use it. */
  children?: ReactNode;
  /** Facts, a search box or an action, set beside the title on wide screens. */
  aside?: ReactNode;
  className?: string;
}

/**
 * The opening of every index and reference page: a left-aligned mono title, a
 * plain sentence, and optionally something useful beside them.
 */
export function PageIntro({ title, children, aside, className }: PageIntroProps) {
  return (
    <div
      className={cn(
        "grid gap-x-12 gap-y-8 pb-10 pt-10 sm:pb-12 sm:pt-16",
        aside && "lg:grid-cols-[minmax(0,1fr)_minmax(0,24rem)] lg:items-end",
        className,
      )}
    >
      <div className="min-w-0">
        <h1 className="font-mono text-4xl font-bold leading-[1.1] tracking-[-0.045em] text-foreground">
          {title}
        </h1>
        {children && (
          <div className="mt-4 max-w-2xl text-lg leading-relaxed text-muted-foreground">
            {children}
          </div>
        )}
      </div>
      {aside && <div className="min-w-0">{aside}</div>}
    </div>
  );
}
