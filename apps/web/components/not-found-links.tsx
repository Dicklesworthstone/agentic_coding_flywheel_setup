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
    <nav aria-label="Where to go next" className="flex w-full flex-col gap-3 sm:w-auto sm:flex-row">
      {LINKS.map(({ href, label, icon: Icon }, i) => (
        <Link
          key={href}
          href={href}
          className={`inline-flex h-13 items-center justify-center gap-2.5 rounded-2xl px-6 text-base transition focus-visible:outline-2 focus-visible:outline-offset-3 focus-visible:outline-white ${
            i === 0
              ? "bg-linear-to-b from-white to-[#dfe6ff] font-bold text-[#0a0d24] shadow-[0_0_0_2px_var(--primary),0_10px_44px_-8px_rgba(var(--primary-rgb),0.85)] hover:shadow-[0_0_0_3px_var(--primary),0_14px_60px_-4px_var(--primary)]"
              : "border border-white/25 bg-white/5 font-semibold text-white hover:border-white/50 hover:bg-white/12"
          }`}
        >
          <Icon className="size-4.5" aria-hidden="true" />
          {label}
          <ArrowRight className="size-4.5" aria-hidden="true" />
        </Link>
      ))}
    </nav>
  );
}
