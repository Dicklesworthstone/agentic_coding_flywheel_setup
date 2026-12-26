"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { type ComponentProps, useEffect, useImperativeHandle, useRef, useState } from "react";
import { isPrivateWizardPath } from "@/lib/utils";

/** Fetching one of these ahead takes 140 to 220 KB; no other page takes 90. */
const LARGE_PAGES: readonly string[] = ["/core-flywheel", "/complete-guide"];

/** How long a link has to stay in view to count as "at-rest". */
const REST_MS = 1000;

interface PageLinkProps extends Omit<ComponentProps<typeof Link>, "href" | "prefetch"> {
  href: string;
  /**
   * When to fetch the page ahead of the click: as soon as the link is near (the
   * default), or once it has stayed in view for a second or the mouse, a finger
   * or the focus is on it. The second is for large pages, where it's the default,
   * and for links that come by the dozen: scrolling past then fetches nothing.
   */
  ahead?: "in-view" | "at-rest" | "never";
}

/** Next's link, but it doesn't fetch what the click won't use. */
export function PageLink({ href, ref, ahead, onClick, onPointerEnter, onFocus, ...props }: PageLinkProps) {
  const path = href.split(/[?#]/, 1)[0];
  const here = usePathname();
  // Into and out of the wizard is always a page load (analytics-provider.tsx).
  const isUnused = path === here || isPrivateWizardPath(path) !== isPrivateWizardPath(here);
  const when = isUnused ? "never" : (ahead ?? (LARGE_PAGES.includes(path) ? "at-rest" : "in-view"));

  const link = useRef<HTMLAnchorElement>(null);
  useImperativeHandle(ref, () => link.current as HTMLAnchorElement);
  const [isWanted, setIsWanted] = useState(false);

  useEffect(() => {
    if (when !== "at-rest" || isWanted || !link.current) return;
    let timer: number | undefined;
    const observer = new IntersectionObserver((entries) => {
      window.clearTimeout(timer);
      if (entries[entries.length - 1].isIntersecting) timer = window.setTimeout(() => setIsWanted(true), REST_MS);
    });
    observer.observe(link.current);
    return () => {
      window.clearTimeout(timer);
      observer.disconnect();
    };
  }, [when, isWanted]);

  return (
    <Link
      {...props}
      ref={link}
      href={href}
      // `true`, because a click while the page is still on its way then waits
      // for it. With `null`, Next would fetch it all a second time.
      prefetch={when === "in-view" ? null : when === "at-rest" && isWanted}
      onClick={(event) => {
        onClick?.(event);
        // Next leaves you where you are when a link leads to the page you're on.
        const opensElsewhere = event.metaKey || event.ctrlKey || event.shiftKey || event.altKey;
        if (href === here && !opensElsewhere) window.scrollTo(0, 0);
      }}
      onPointerEnter={(event) => {
        onPointerEnter?.(event);
        // A finger enters when it lands, a little before the click.
        if (when === "at-rest") setIsWanted(true);
      }}
      onFocus={(event) => {
        onFocus?.(event);
        if (when === "at-rest" && event.currentTarget.matches(":focus-visible")) setIsWanted(true);
      }}
    />
  );
}
