import type { ReactNode } from "react";

/** A key to press, inside a sentence. */
export function Kbd({ children }: { children: ReactNode }) {
  return (
    <kbd className="whitespace-nowrap rounded border border-border bg-muted px-1.5 py-0.5 font-mono text-[length:max(0.875em,0.75rem)] text-foreground">
      {children}
    </kbd>
  );
}

/** A command, path or file name inside a sentence. Long ones may wrap. */
export function Code({ children }: { children: ReactNode }) {
  return (
    <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-[length:max(0.875em,0.75rem)] text-foreground [overflow-wrap:anywhere]">
      {children}
    </code>
  );
}

/** Text link inside a wizard page. Shared as a class so it fits <a>, <Link> and <TrackedLink>. */
export const INLINE_LINK =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";
