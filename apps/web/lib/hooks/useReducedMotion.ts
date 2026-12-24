"use client";

import { useSyncExternalStore } from "react";

const PREFERS_REDUCED_MOTION_QUERY = "(prefers-reduced-motion: reduce)";

let sharedQuery: MediaQueryList | undefined;

/** One for the whole page. Every component that asks does so two or three times as it mounts. */
function getMediaQuery(): MediaQueryList | undefined {
  if (typeof window === "undefined" || typeof window.matchMedia !== "function") return undefined;
  return (sharedQuery ??= window.matchMedia(PREFERS_REDUCED_MOTION_QUERY));
}

function subscribe(callback: () => void) {
  const mediaQuery = getMediaQuery();
  if (!mediaQuery) return () => {};
  const handler = () => callback();

  if (typeof mediaQuery.addEventListener === "function") {
    mediaQuery.addEventListener("change", handler);
    return () => mediaQuery.removeEventListener("change", handler);
  }

  // Deprecated fallback (Safari < 14).
  mediaQuery.addListener(handler);
  return () => mediaQuery.removeListener(handler);
}

function getSnapshot() {
  return getMediaQuery()?.matches ?? false;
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
