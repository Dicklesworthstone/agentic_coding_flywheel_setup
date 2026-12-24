/**
 * The visitor's operating system: the one they chose, or the one their browser
 * reports. Apart from userPreferences.ts because every command card needs it,
 * and most of those pages need none of the wizard's other choices.
 */

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useSyncExternalStore } from "react";
import {
  emitUserPreferencesUpdate,
  getQueryParam,
  onPreferencesChange,
  setQueryParam,
  usePreferenceSync,
} from "./preferenceStore";
import { safeGetItem, safeSetItem } from "./utils";

export type OperatingSystem = "mac" | "windows" | "linux";

export const OS_KEY = "agent-flywheel-user-os";
const OS_QUERY_KEY = "os";

export const userOSKeys = {
  userOS: ["userPreferences", "os"] as const,
  detectedOS: ["userPreferences", "detectedOS"] as const,
};

/**
 * Get the user's selected operating system from localStorage.
 */
export function getUserOS(): OperatingSystem | null {
  const fromQuery = getQueryParam(OS_QUERY_KEY);
  if (fromQuery === "mac" || fromQuery === "windows" || fromQuery === "linux") {
    return fromQuery;
  }
  const stored = safeGetItem(OS_KEY);
  if (stored === "mac" || stored === "windows" || stored === "linux") {
    return stored;
  }
  return null;
}

/**
 * Save the user's operating system selection to localStorage.
 */
export function setUserOS(os: OperatingSystem): boolean {
  const storedOk = safeSetItem(OS_KEY, os);
  const urlOk = setQueryParam(OS_QUERY_KEY, os);
  if (storedOk || urlOk) {
    emitUserPreferencesUpdate();
  }
  return storedOk || urlOk;
}

/**
 * Detect the user's OS from the browser's user agent.
 * Returns null if detection fails or on server-side.
 */
export function detectOS(): OperatingSystem | null {
  if (typeof window === "undefined") return null;

  const ua = navigator.userAgent.toLowerCase();

  // If the user is on a phone/tablet, we can't reliably infer the OS of the
  // computer they'll use for the terminal/VPS steps. Force an explicit choice.
  if (
    ua.includes("iphone") ||
    ua.includes("ipad") ||
    ua.includes("ipod") ||
    ua.includes("android")
  ) {
    return null;
  }

  if (ua.includes("win")) return "windows";

  // Detect Linux before Mac to avoid false positives
  if (ua.includes("linux") && !ua.includes("android")) return "linux";

  // Avoid mis-detecting iOS user agents that contain "like Mac OS X".
  // iPads send a Mac user agent; no Mac has a touch screen.
  if (ua.includes("mac") && !ua.includes("like mac os x") && !(navigator.maxTouchPoints > 1)) {
    return "mac";
  }
  return null;
}

/**
 * Hook to get and set the user's operating system.
 */
export function useUserOS(): [OperatingSystem | null, (os: OperatingSystem) => void, boolean] {
  const queryClient = useQueryClient();
  usePreferenceSync(userOSKeys.userOS);

  const { data, status } = useQuery({
    queryKey: userOSKeys.userOS,
    queryFn: getUserOS,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setOS = useCallback(
    (newOS: OperatingSystem) => {
      if (setUserOS(newOS)) {
        queryClient.setQueryData(userOSKeys.userOS, getUserOS());
      }
    },
    [queryClient],
  );

  return [data ?? null, setOS, status === "success"];
}

/**
 * Hook to get the detected OS (from user agent).
 * Only runs on client side.
 */
export function useDetectedOS(): OperatingSystem | null {
  const { data: detectedOS } = useQuery({
    queryKey: userOSKeys.detectedOS,
    queryFn: detectOS,
    staleTime: Infinity,
    gcTime: Infinity,
  });

  return detectedOS ?? null;
}

const commandOS = (): OperatingSystem => getUserOS() ?? detectOS() ?? "mac";
const commandOSInHtml = (): OperatingSystem => "mac";

/**
 * The system to show commands for. The server's HTML has the Mac's, so for
 * anyone on a Mac or a phone the commands on a page don't render a second time.
 */
export function useCommandOS(): OperatingSystem {
  return useSyncExternalStore(onPreferencesChange, commandOS, commandOSInHtml);
}
