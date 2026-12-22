import Link from "next/link";
import { SiteBrand } from "@/components/site/site-header";
import { REPO_URL, SITE_NAV } from "@/lib/site-nav";

const linkClass =
  "inline-flex min-h-9 items-center rounded-sm text-sm text-muted-foreground underline-offset-4 transition-colors hover:text-foreground hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring max-sm:min-h-11";

/** The full site map, so no page is a dead end. */
export function SiteFooter() {
  return (
    <footer className="border-t border-border bg-background">
      <div className="mx-auto grid max-w-6xl gap-x-8 gap-y-10 px-5 py-12 sm:px-8 sm:py-16 lg:grid-cols-[1.4fr_repeat(3,1fr)]">
        <div className="max-w-xs">
          <SiteBrand />
          <p className="mt-3 text-sm leading-relaxed text-muted-foreground">
            Free and open source. Made by{" "}
            <a
              href="https://jeffreyemanuel.com/"
              target="_blank"
              rel="noopener noreferrer"
              className="text-foreground underline decoration-border underline-offset-4 hover:decoration-primary"
            >
              Jeffrey Emanuel
            </a>
            .
          </p>
          <div className="mt-3 flex gap-5">
            <a href={REPO_URL} target="_blank" rel="noopener noreferrer" className={linkClass}>
              GitHub
            </a>
            <a
              href="https://x.com/doodlestein"
              target="_blank"
              rel="noopener noreferrer"
              className={linkClass}
            >
              X
            </a>
          </div>
        </div>

        <div className="grid grid-cols-2 gap-x-6 gap-y-9 sm:grid-cols-3 lg:col-span-3">
          {SITE_NAV.map((group) => (
            <nav
              key={group.title}
              aria-label={`${group.title} pages`}
              // The odd third group runs the full width of a phone in two
              // columns of its own, instead of leaving half the row empty.
              className="max-sm:last:col-span-2"
            >
              <h2 className="font-mono text-xs font-bold text-foreground">{group.title}</h2>
              <ul className="mt-3 max-sm:in-[nav:last-child]:grid max-sm:in-[nav:last-child]:grid-cols-2 max-sm:in-[nav:last-child]:gap-x-6 sm:space-y-0.5">
                {group.links.map((link) => (
                  <li key={link.href}>
                    <Link href={link.href} className={linkClass}>
                      {link.label}
                    </Link>
                  </li>
                ))}
              </ul>
            </nav>
          ))}
        </div>
      </div>
    </footer>
  );
}
