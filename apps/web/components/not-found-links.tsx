"use client";

import { ArrowRight, BookOpen, Home, Terminal } from "lucide-react";
import Link from "next/link";

const LINKS = [
  { href: "/", label: "Home", icon: Home },
  { href: "/wizard/os-selection", label: "Setup Wizard", icon: Terminal },
  { href: "/learn", label: "Learning Hub", icon: BookOpen },
] as const;

/**
 * The links of app/not-found.tsx, which Next sends along with every page. As a
 * client component of their own they need one small file. Used directly in that
 * server component, `Link` and the icons bring in the home page's scripts,
 * because Next takes the file list of the first page that has them.
 */
export function NotFoundLinks() {
  return (
    <nav aria-label="Where to go next" className="flex flex-col gap-3 sm:flex-row">
      {LINKS.map(({ href, label, icon: Icon }) => (
        <Link
          key={href}
          href={href}
          className="inline-flex h-12 items-center justify-center gap-2 rounded-xl border border-border/50 bg-card/50 px-5 text-sm font-medium text-foreground transition-colors hover:border-primary/30 hover:bg-card focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background"
        >
          <Icon className="h-4 w-4 text-primary" aria-hidden="true" />
          {label}
          <ArrowRight className="h-4 w-4 text-muted-foreground" aria-hidden="true" />
        </Link>
      ))}
    </nav>
  );
}
