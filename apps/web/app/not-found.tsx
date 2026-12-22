import Link from "next/link";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";

const LINKS = [
  { href: "/", label: "Home", hint: "What Agent Flywheel is" },
  { href: "/wizard/os-selection", label: "Setup wizard", hint: "Set up a server, step by step" },
  { href: "/learn", label: "Learning Hub", hint: "Lessons and guides" },
  { href: "/tldr", label: "Tool catalog", hint: "Every tool and the command to type" },
  { href: "/troubleshooting", label: "Troubleshooting", hint: "Fixes for common errors" },
] as const;

/**
 * Branded 404 in the shared chrome. The `main#main-content` landmark lets the
 * layout's skip link land here like on every other route.
 */
export default function NotFound() {
  return (
    <>
      <SiteHeader themeable />
      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 pb-16 sm:px-8 sm:pb-24">
          <PageIntro title="Page not found">
            There is nothing at this address (error 404). It may have moved, or the link you
            followed has a typo.
          </PageIntro>

          <nav aria-label="Where to go next" className="max-w-2xl">
            <ul className="divide-y divide-border border-y border-border">
              {LINKS.map(({ href, label, hint }) => (
                <li key={href}>
                  <Link
                    href={href}
                    className="group grid gap-x-6 rounded-sm py-3.5 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:grid-cols-[12rem_minmax(0,1fr)]"
                  >
                    <span className="font-medium text-primary underline-offset-4 group-hover:underline">
                      {label}
                    </span>
                    <span className="text-muted-foreground">{hint}</span>
                  </Link>
                </li>
              ))}
            </ul>
          </nav>
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
