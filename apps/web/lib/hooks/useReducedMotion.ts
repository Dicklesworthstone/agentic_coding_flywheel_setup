"use client";

import { useSyncExternalStore } from "react";

const PREFERS_REDUCED_MOTION_QUERY = "(prefers-reduced-motion: reduce)";

const listeners = new Set<() => void>();
let prefersReduced: boolean | undefined;

function subscribe(callback: () => void) {
  listeners.add(callback);
  return () => {
    listeners.delete(callback);
  };
}

/**
 * One query for the whole page, read once. After that its value comes only from
 * the event: when a render reads `matches` just after the setting has changed,
 * Chrome may never send the event, and every other component misses the change.
 */
function getSnapshot(): boolean {
  if (prefersReduced === undefined) {
    const query = window.matchMedia(PREFERS_REDUCED_MOTION_QUERY);
    prefersReduced = query.matches;
    query.addEventListener("change", (event) => {
      prefersReduced = event.matches;
      for (const tell of [...listeners]) tell();
    });
  }
  return prefersReduced;
}

function getServerSnapshot() {
  return false;
}

/**
 * Hook to detect user's reduced motion preference.
 * Respects the `prefers-reduced-motion` media query for accessibility.
 *
 * @returns boolean - true if user prefers reduced motion
 *
 * @example
 * const prefersReducedMotion = useReducedMotion();
 * const animation = prefersReducedMotion ? {} : { y: [20, 0], opacity: [0, 1] };
 */
export function useReducedMotion(): boolean {
  return useSyncExternalStore(subscribe, getSnapshot, getServerSnapshot);
}

/**
 * Returns animation props that respect reduced motion preferences.
 * Use this to wrap animation objects for accessible animations.
 *
 * @param animation - The animation properties when motion is enabled
 * @returns The animation or an empty object if reduced motion is preferred
 *
 * @example
 * const fadeUp = useAccessibleAnimation({ y: 20, opacity: 0 });
 * <motion.div initial={fadeUp} animate={{ y: 0, opacity: 1 }} />
 */
export function useAccessibleAnimation<T extends object>(animation: T): T | Record<string, never> {
  const prefersReducedMotion = useReducedMotion();
  return prefersReducedMotion ? {} : animation;
}
