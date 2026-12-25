"use client";

import { useEffect } from "react";

/** What the script of a page that a link leads to leaves here, see next.config.ts. */
interface PageAhead {
  /** The page's addresses, as a regular expression. */
  path: string;
  /** Each runs one of the modules the page is made of. */
  parts: VoidFunction[];
}

declare global {
  interface Window {
    pagesAhead?: PageAhead[] | { push(page: PageAhead): void };
  }
}

/** How long nobody has to have scrolled, typed or tapped. */
const QUIET_MS = 300;
/** When to take a break. A single part can take longer. */
const SLICE_MS = 4;

/**
 * Runs the pages that links in view lead to, so that a tap doesn't have to wait
 * for it: a few parts at a time while the visitor does nothing, or at once when
 * they're about to follow the link.
 */
export function PagesAhead() {
  useEffect(() => {
    const waiting: PageAhead[] = [];
    let isPlanned = false;
    let busyAt = 0;

    const isQuiet = () => document.readyState === "complete" && performance.now() - busyAt >= QUIET_MS;
    // Not every Safari has requestIdleCallback.
    const whenIdle = (run: VoidFunction) =>
      typeof requestIdleCallback === "function" ? requestIdleCallback(run) : window.setTimeout(run, 30);
    const whenQuiet = () => window.setTimeout(() => (isQuiet() ? whenIdle(work) : whenQuiet()), QUIET_MS);

    const work = () => {
      if (!isQuiet()) {
        whenQuiet();
        return;
      }
      const start = performance.now();
      try {
        while (waiting.length > 0 && performance.now() - start < SLICE_MS) {
          const run = waiting[0].parts.shift();
          if (run) run();
          else waiting.shift();
        }
      } finally {
        isPlanned = waiting.length > 0;
        if (isPlanned) whenIdle(work);
      }
    };
    const push = (page: PageAhead) => {
      waiting.push(page);
      if (!isPlanned) whenQuiet();
      isPlanned = true;
    };

    const early = window.pagesAhead;
    window.pagesAhead = { push };
    if (Array.isArray(early)) early.forEach(push);

    const noteBusy = () => {
      busyAt = performance.now();
    };
    const runIfMeant = (event: Event) => {
      // A finger that comes across a link is scrolling.
      if (event.type === "pointerover" && (event as PointerEvent).pointerType === "touch") return;
      const link = waiting.length > 0 && event.target instanceof Element && event.target.closest("a");
      if (!link) return;
      for (const page of waiting.filter(({ path }) => new RegExp(`^${path}$`).test(link.pathname))) {
        waiting.splice(waiting.indexOf(page), 1);
        for (const run of page.parts) run();
      }
    };
    const listeners = new AbortController();
    const options = { capture: true, passive: true, signal: listeners.signal };
    for (const type of ["scroll", "keydown", "pointerdown"]) window.addEventListener(type, noteBusy, options);
    for (const type of ["pointerdown", "pointerover", "focusin"]) window.addEventListener(type, runIfMeant, options);
    return () => listeners.abort();
  }, []);

  return null;
}
