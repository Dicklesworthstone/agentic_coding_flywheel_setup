"use client";

import { ArrowRight, Menu, Terminal } from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useCallback, useState } from "react";
import { BottomSheet } from "@/components/ui/bottom-sheet";
import { Button } from "@/components/ui/button";
import { ThemeToggle } from "@/components/ui/theme-toggle";
import { PRIMARY_NAV, REPO_URL, SITE_NAV } from "@/lib/site-nav";
import { cn } from "@/lib/utils";

const focusRing =
  "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background";

/** Mark plus name. The mark is the shell prompt the whole product lives in. */
export function SiteBrand({ className }: { className?: string }) {
  return (
    <Link
      href="/"
      className={cn(
        "inline-flex min-h-11 items-center gap-2.5 rounded-md font-mono text-[0.9375rem] font-bold tracking-tight text-foreground",
        focusRing,
        className,
      )}
    >
      <span className="flex size-7 items-center justify-center rounded-md bg-primary text-primary-foreground">
        <Terminal className="size-4" strokeWidth={2.5} aria-hidden="true" />
      </span>
      <span className="whitespace-nowrap">Agent Flywheel</span>
    </Link>
  );
}

function isCurrent(pathname: string, href: string) {
  return pathname === href || (href === "/learn" && pathname.startsWith("/learn/"));
}

interface SiteHeaderProps {
  /**
   * Stay at the top while scrolling. Turn off on pages that pin a bar of their
   * own to the top edge.
   */
  sticky?: boolean;
  /** Show the theme control. Only pages built on theme tokens should. */
  themeable?: boolean;
  /** Hide the "Get started" button, e.g. where the hero already leads with it. */
  hideCta?: boolean;
  className?: string;
}

/**
 * The one header for every page outside the wizard, the lessons and the
 * long-form guides (those three carry their own reading chrome).
 */
export function SiteHeader({
  sticky = true,
  themeable = false,
  hideCta = false,
  className,
}: SiteHeaderProps) {
  const pathname = usePathname();
  const [menuOpen, setMenuOpen] = useState(false);
  const closeMenu = useCallback(() => setMenuOpen(false), []);

  return (
    <div
      className={cn(
        "z-30 border-b border-border bg-background",
        sticky ? "sticky top-0" : "relative",
        className,
      )}
    >
      <nav
        aria-label="Site"
        className="mx-auto flex h-16 max-w-6xl items-center gap-2 px-5 sm:px-8"
      >
        <SiteBrand />

        <ul className="ml-6 hidden items-center lg:flex">
          {PRIMARY_NAV.map(({ href, label }) => {
            const current = isCurrent(pathname, href);
            return (
              <li key={href}>
                <Link
                  href={href}
                  aria-current={current ? "page" : undefined}
                  className={cn(
                    "relative inline-flex h-16 items-center px-3.5 text-sm font-medium transition-colors",
                    "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                    current
                      ? "text-foreground after:absolute after:inset-x-3.5 after:-bottom-px after:h-0.5 after:bg-primary"
                      : "text-muted-foreground hover:text-foreground",
                  )}
                >
                  {label}
                </Link>
              </li>
            );
          })}
        </ul>

        <div className="ml-auto flex items-center gap-1 sm:gap-2">
          <a
            href={REPO_URL}
            target="_blank"
            rel="noopener noreferrer"
            className={cn(
              "hidden h-11 items-center rounded-md px-3 text-sm font-medium text-muted-foreground transition-colors hover:text-foreground sm:inline-flex",
              focusRing,
            )}
          >
            GitHub
          </a>
          {themeable && <ThemeToggle className="rounded-md" />}
          {!hideCta && (
            <Button asChild size="sm" className="max-sm:hidden">
              <Link href="/wizard/os-selection">Get started</Link>
            </Button>
          )}
          <button
            type="button"
            onClick={() => setMenuOpen(true)}
            aria-haspopup="dialog"
            aria-expanded={menuOpen}
            className={cn(
              "-mr-2 inline-flex size-11 items-center justify-center rounded-md text-foreground transition-colors hover:bg-muted lg:hidden",
              focusRing,
            )}
          >
            <Menu className="size-5" aria-hidden="true" />
            <span className="sr-only">Menu</span>
          </button>
        </div>
      </nav>

      <BottomSheet open={menuOpen} onClose={closeMenu} title="Site menu">
        <div className="pb-4">
          {/* The first thing a thumb reaches is the thing most people came for. */}
          <Link
            href="/wizard/os-selection"
            onClick={closeMenu}
            className={cn(
              "flex min-h-14 items-center justify-between rounded-lg bg-primary px-5 font-semibold text-primary-foreground",
              focusRing,
            )}
          >
            Get started
            <ArrowRight className="size-5" aria-hidden="true" />
          </Link>

          {SITE_NAV.map((group) => (
            <section key={group.title} aria-label={group.title} className="mt-7">
              <h2 className="font-mono text-xs font-bold text-muted-foreground">{group.title}</h2>
              <ul className="mt-1 divide-y divide-border">
                {group.links.map((link) => {
                  const current = pathname === link.href;
                  return (
                    <li key={link.href}>
                      <Link
                        href={link.href}
                        onClick={closeMenu}
                        aria-current={current ? "page" : undefined}
                        className="block rounded-md py-3 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
                      >
                        <span className={cn("block font-medium", current && "text-primary")}>
                          {link.label}
                        </span>
                        <span className="block text-sm text-muted-foreground">{link.hint}</span>
                      </Link>
                    </li>
                  );
                })}
              </ul>
            </section>
          ))}

          <a
            href={REPO_URL}
            target="_blank"
            rel="noopener noreferrer"
            className="mt-6 inline-flex min-h-11 items-center text-sm font-medium text-primary underline-offset-4 hover:underline"
          >
            Source on GitHub
          </a>
        </div>
      </BottomSheet>
    </div>
  );
}
