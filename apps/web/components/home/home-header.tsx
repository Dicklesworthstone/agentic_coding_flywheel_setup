"use client";

import { ArrowRight, Menu, Terminal, X } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { PageLink } from "@/components/page-link";
import { cn } from "@/lib/utils";

const LINKS = [
  { href: "/flywheel", label: "Flywheel" },
  { href: "/tldr", label: "Tools" },
  { href: "/learn", label: "Learn" },
  { href: "/#guides", label: "Guides" },
] as const;

const REPO = "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup";
const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-cyan-300";

export function Brand() {
  return (
    <PageLink href="/" aria-label="Agent Flywheel home" className={cn("flex min-h-11 items-center gap-2.5 rounded-xl", focus)}>
      <span className="flex size-9 items-center justify-center rounded-xl bg-linear-to-br from-cyan-300 via-violet-500 to-pink-500 text-white shadow-[0_0_24px_rgb(160_92_255/0.6)]">
        <Terminal className="size-5" strokeWidth={2.5} aria-hidden="true" />
      </span>
      <span className="whitespace-nowrap font-mono text-base font-bold tracking-tight text-white">
        Agent Flywheel
      </span>
    </PageLink>
  );
}

export function HomeHeader() {
  const [open, setOpen] = useState(false);
  const toggle = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key !== "Escape") return;
      setOpen(false);
      toggle.current?.focus();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [open]);

  return (
    <header className="fixed inset-x-0 top-0 z-40 pt-3 pr-[max(0.75rem,env(safe-area-inset-right))] pl-[max(0.75rem,env(safe-area-inset-left))] sm:pt-4 sm:pr-[max(1.5rem,env(safe-area-inset-right))] sm:pl-[max(1.5rem,env(safe-area-inset-left))]">
      <div className="mx-auto max-w-[86rem] rounded-2xl border border-white/10 bg-[#080a1a]/65 shadow-[0_12px_50px_-12px_rgb(0_0_0/0.8)] backdrop-blur-xl">
        <div className="flex h-14 items-center justify-between gap-3 pl-3 pr-2 sm:pl-4">
          <Brand />

          <nav aria-label="Main" className="hidden items-center gap-1 lg:flex">
            {LINKS.map((link) => (
              <PageLink
                key={link.href}
                href={link.href}
                className={cn("flex h-11 items-center rounded-xl px-4 text-[0.9375rem] font-medium text-slate-300 transition hover:bg-white/8 hover:text-white", focus)}
              >
                {link.label}
              </PageLink>
            ))}
            <a
              href={REPO}
              target="_blank"
              rel="noopener noreferrer"
              className={cn("flex h-11 items-center rounded-xl px-4 text-[0.9375rem] font-medium text-slate-300 transition hover:bg-white/8 hover:text-white", focus)}
            >
              GitHub
            </a>
            <PageLink
              href="/wizard/os-selection"
              className={cn("ml-2 flex h-11 items-center gap-2 rounded-xl bg-white px-4 text-[0.9375rem] font-bold text-[#0a0d24] transition hover:shadow-[0_0_30px_rgb(160_92_255/0.7)]", focus)}
            >
              Get Started
              <ArrowRight className="size-4" aria-hidden="true" />
            </PageLink>
          </nav>

          <button
            ref={toggle}
            type="button"
            aria-expanded={open}
            aria-controls="home-menu"
            aria-label="Menu"
            onClick={() => setOpen((value) => !value)}
            className={cn("flex size-11 items-center justify-center rounded-xl text-white hover:bg-white/10 lg:hidden", focus)}
          >
            {open ? <X className="size-5" aria-hidden="true" /> : <Menu className="size-5" aria-hidden="true" />}
          </button>
        </div>

        <nav
          id="home-menu"
          aria-label="Main menu"
          hidden={!open}
          className="max-h-[calc(100dvh-6rem)] overflow-y-auto overscroll-contain border-t border-white/10 p-2 lg:hidden"
        >
          {[...LINKS, { href: REPO, label: "GitHub" }].map((link) => (
            <PageLink
              key={link.href}
              href={link.href}
              onClick={() => setOpen(false)}
              className={cn("flex min-h-12 items-center rounded-xl px-3 text-lg font-medium text-slate-200 active:bg-white/10", focus)}
            >
              {link.label}
            </PageLink>
          ))}
        </nav>
      </div>
    </header>
  );
}
