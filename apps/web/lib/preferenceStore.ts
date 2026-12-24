/**
 * How a preference is kept: in localStorage, in this document when storage is
 * blocked, or in the page's URL, and how React hears that it changed. What each
 * preference means is in userOS.ts and userPreferences.ts.
 */

import { useQueryClient } from "@tanstack/react-query";
import { useEffect } from "react";
import { safeGetItem, safeSetItem, stripSensitiveQueryState } from "./utils";

const USER_PREFERENCES_EVENT = "acfs:user-preferences-updated";
const volatileJSONPreferences = new WeakMap<
  object,
  Map<string, { storedSnapshot: string | null; serialized: string }>
>();

/**
 * Private choices must remain readable by validators, not just React's cache.
 * A failed durable write is retained only in this browser document, never in
 * navigation URLs. A different stored snapshot supersedes that local fallback.
 */
export function getPrivateJSONPreference(key: string): unknown {
  const stored = safeGetItem(key);
  if (typeof window !== "undefined") {
    const fallbacks = volatileJSONPreferences.get(window);
    const fallback = fallbacks?.get(key);
    if (fallback) {
      if (fallback.storedSnapshot === stored) {
        return JSON.parse(fallback.serialized);
      }
      fallbacks?.delete(key);
    }
  }
  try {
    return stored === null ? null : JSON.parse(stored);
  } catch {
    return null;
  }
}

/** Success means available in this document; a fallback does not survive reload. */
export function setPrivateJSONPreference(key: string, value: unknown): boolean {
  if (typeof window === "undefined") return false;
  try {
    const serialized = JSON.stringify(value);
    if (serialized === undefined) return false;
    const storedSnapshot = safeGetItem(key);
    if (safeSetItem(key, serialized)) {
      volatileJSONPreferences.get(window)?.delete(key);
    } else {
      let fallbacks = volatileJSONPreferences.get(window);
      if (!fallbacks) {
        fallbacks = new Map();
        volatileJSONPreferences.set(window, fallbacks);
      }
      fallbacks.set(key, { storedSnapshot, serialized });
    }
    return true;
  } catch {
    return false;
  }
}

export function getQueryParam(key: string): string | null {
  if (typeof window === "undefined") return null;
  try {
    return new URLSearchParams(window.location.search).get(key);
  } catch {
    return null;
  }
}

export function setQueryParam(key: string, value: string | null): boolean {
  if (typeof window === "undefined") return false;
  try {
    const url = new URL(window.location.href);
    url.search = stripSensitiveQueryState(url.search);
    // An empty ref is an explicit clear override; null removes the override.
    if (value === null) {
      url.searchParams.delete(key);
    } else {
      url.searchParams.set(key, value);
    }
    window.history.replaceState(window.history.state, "", url.toString());
    return true;
  } catch {
    return false;
  }
}

export function emitUserPreferencesUpdate() {
  if (typeof window === "undefined") return;
  window.dispatchEvent(new Event(USER_PREFERENCES_EVENT));
}

/** Calls back whenever a preference may have changed: here, in another tab, or in the URL. */
export function onPreferencesChange(listener: (event: Event) => void): () => void {
  const types = [USER_PREFERENCES_EVENT, "storage", "popstate"];
  for (const type of types) window.addEventListener(type, listener);
  return () => {
    for (const type of types) window.removeEventListener(type, listener);
  };
}

/**
 * Subscribes a TanStack Query to external writes (other tabs, imperative setters).
 * Invalidates the query whenever localStorage or URL params change externally.
 */
export function usePreferenceSync(queryKey: readonly string[]) {
  const queryClient = useQueryClient();
  useEffect(() => {
    if (typeof window === "undefined") return;
    return onPreferencesChange((event) => {
      if (event.type === "storage") {
        const changedKey = (event as StorageEvent).key;
        if (changedKey === null) {
          volatileJSONPreferences.delete(window);
        } else {
          volatileJSONPreferences.get(window)?.delete(changedKey);
        }
      }
      queryClient.invalidateQueries({ queryKey });
    });
  }, [queryClient, queryKey]);
}
