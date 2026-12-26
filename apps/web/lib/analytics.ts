/**
 * Agent Flywheel Analytics Library
 * Comprehensive GA4 instrumentation for deep user insights
 * Build timestamp: 2025-12-25T17:40:00Z
 */

import { containsIPAddress, looksLikeOpaqueCredential } from "./inputValidation";
import {
  isPrivateWizardPath,
  queryContainsSensitiveState,
  safeGetItem,
  safeGetJSON,
  safeSetItem,
  safeSetJSON,
  stripSensitiveQueryState,
  urlContainsSensitiveState,
} from "./utils";

const TOTAL_STEPS = 13;

// Types for GA4 events
declare global {
  interface Window {
    gtag?: (
      command: "js" | "config" | "event" | "set" | "consent",
      targetId: string | Date,
      config?: Record<string, unknown>,
    ) => void;
  }
}

/**
 * The `gtag` function that queues commands for Google's script. That script
 * acts only on `arguments` objects and silently skips arrays, so this has to
 * stay a plain function that pushes `arguments`.
 */
export function createGtag(dataLayer: unknown[]): NonNullable<Window["gtag"]> {
  return function () {
    // eslint-disable-next-line prefer-rest-params
    dataLayer.push(arguments);
  };
}

function sanitizeGaMeasurementId(value: unknown): string | undefined {
  if (typeof value !== "string") return undefined;

  let cleaned = value.trim();
  if (!cleaned) return undefined;

  // Handle accidental quoting in env var values (common copy/paste mistake).
  if (
    (cleaned.startsWith('"') && cleaned.endsWith('"')) ||
    (cleaned.startsWith("'") && cleaned.endsWith("'"))
  ) {
    cleaned = cleaned.slice(1, -1).trim();
  }

  // Remove common trailing garbage (escaped newlines, whitespace sequences)
  // that can appear from misconfigured env vars or Vercel CLI pulls.
  cleaned = cleaned.replace(/\\n$/, "").replace(/\s+$/, "");

  // Extract valid GA4 measurement ID (G-XXXXXXXXXX).
  // Use extraction rather than strict matching to handle any remaining edge cases.
  const ga4Match = cleaned.match(/^(G-[A-Z0-9]+)/i);
  if (ga4Match) {
    return ga4Match[1];
  }

  return undefined;
}

// Measurement ID from environment (sanitized to prevent script injection / prod crashes)
const GA_MEASUREMENT_ID_RAW = process.env.NEXT_PUBLIC_GA_MEASUREMENT_ID;
export const GA_MEASUREMENT_ID = sanitizeGaMeasurementId(GA_MEASUREMENT_ID_RAW);

type AnalyticsPrivacyWindow = {
  __acfsAnalyticsDocumentTainted?: boolean;
  [key: `ga-disable-${string}`]: boolean | undefined;
};

const analyticsPrivacyBoundaries = new WeakMap<object, number>();
const analyticsPrivacySubscribers = new WeakMap<object, Set<() => void>>();

function notifyAnalyticsPrivacySubscribers(owner: object): void {
  for (const listener of [...(analyticsPrivacySubscribers.get(owner) ?? [])]) listener();
}

/** Subscribe to the actual document boundary, rather than a second React cache. */
export function subscribeAnalyticsPrivacyBoundary(listener: () => void): () => void {
  if (typeof window === "undefined") return () => {};
  const owner = window;
  let subscribers = analyticsPrivacySubscribers.get(owner);
  if (!subscribers) {
    subscribers = new Set();
    analyticsPrivacySubscribers.set(owner, subscribers);
  }
  subscribers.add(listener);
  const activeSubscribers = subscribers;
  return () => {
    activeSubscribers.delete(listener);
  };
}

/** Register only after History guards and initial URL scrubbing are installed. */
export function registerAnalyticsPrivacyBoundary(): () => void {
  if (typeof window === "undefined") return () => {};
  const owner = window;
  analyticsPrivacyBoundaries.set(owner, (analyticsPrivacyBoundaries.get(owner) ?? 0) + 1);
  notifyAnalyticsPrivacySubscribers(owner);
  let released = false;
  return () => {
    if (released) return;
    released = true;
    const count = analyticsPrivacyBoundaries.get(owner) ?? 0;
    analyticsPrivacyBoundaries.set(owner, Math.max(0, count - 1));
    notifyAnalyticsPrivacySubscribers(owner);
  };
}

export function getAnalyticsPrivacyBoundarySnapshot(): boolean {
  return (
    typeof window !== "undefined" &&
    (analyticsPrivacyBoundaries.get(window) ?? 0) > 0 &&
    isAnalyticsPrivacyAllowed()
  );
}

/** SSR and hydration both keep vendor scripts off until the boundary mounts. */
export function getAnalyticsPrivacyBoundaryServerSnapshot(): boolean {
  return false;
}

/** Permanently disable analytics for the lifetime of the current document. */
export function disableAnalyticsForDocument(): void {
  if (typeof window === "undefined") return;
  // TS rejects a direct Window -> AnalyticsPrivacyWindow assertion because of
  // the template-literal index signature; route through unknown as it suggests.
  const analyticsWindow = window as unknown as AnalyticsPrivacyWindow;
  analyticsWindow.__acfsAnalyticsDocumentTainted = true;
  if (GA_MEASUREMENT_ID) {
    analyticsWindow[`ga-disable-${GA_MEASUREMENT_ID}`] = true;
  }
  notifyAnalyticsPrivacySubscribers(window);
}

export function analyticsContextContainsSensitiveState(
  search: string,
  referrer: string,
  currentHref?: string,
): boolean {
  if (queryContainsSensitiveState(search)) return true;
  if (currentHref && urlContainsSensitiveState(currentHref)) return true;
  return Boolean(referrer) && urlContainsSensitiveState(referrer);
}

// Check if analytics is available
export const isAnalyticsPrivacyAllowed = (): boolean => {
  if (typeof window === "undefined") return false;
  const privacyNavigator =
    typeof navigator === "undefined"
      ? undefined
      : (navigator as Navigator & { globalPrivacyControl?: boolean });
  if (
    privacyNavigator?.globalPrivacyControl === true ||
    privacyNavigator?.doNotTrack === "1" ||
    (window as Window & { doNotTrack?: string }).doNotTrack === "1"
  )
    return false;
  if ((window as unknown as AnalyticsPrivacyWindow).__acfsAnalyticsDocumentTainted) return false;
  if (isPrivateWizardPath(window.location?.pathname ?? "")) return false;
  const referrer = typeof document === "undefined" ? "" : document.referrer;
  return !analyticsContextContainsSensitiveState(
    window.location?.search ?? "",
    referrer,
    window.location?.href,
  );
};

export const isAnalyticsEnabled = (): boolean => {
  return getAnalyticsPrivacyBoundarySnapshot() && !!GA_MEASUREMENT_ID && !!window.gtag;
};

export function sanitizeAnalyticsReferrer(value: string): {
  referrer: string;
  domain: string;
} {
  if (!value) return { referrer: "", domain: "" };
  try {
    const parsed = new URL(value);
    if (urlContainsSensitiveState(parsed)) {
      return { referrer: "", domain: "" };
    }
    // Not parsed.origin, which is "null" for an Android app.
    return { referrer: `${parsed.protocol}//${parsed.host}`, domain: parsed.hostname };
  } catch {
    return { referrer: "", domain: "" };
  }
}

const SENSITIVE_ANALYTICS_KEYS = new Set([
  "accesstoken",
  "apikey",
  "credential",
  "host",
  "hostname",
  "ip",
  "password",
  "privatekey",
  "refreshtoken",
  "secret",
  "token",
  "vpsip",
]);

function normalizedAnalyticsKey(key: string): string {
  return key.replace(/[^a-z0-9]/gi, "").toLowerCase();
}

function isSafeGeneratedAnalyticsIdentifier(key: string, value: string): boolean {
  const normalizedKey = normalizedAnalyticsKey(key);
  if (normalizedKey === "userid") {
    return /^user_\d{10,16}_[a-z0-9]{6,16}$/.test(value);
  }
  if (normalizedKey === "funnelid" || normalizedKey === "sessionid") {
    return /^(?:lesson_)?funnel_\d{10,16}_[a-z0-9]{6,16}$/.test(value);
  }
  if (normalizedKey === "metricid") {
    return /^v\d+-[A-Za-z0-9-]{8,100}$/.test(value);
  }
  return false;
}

function analyticsStringIsPrivacySafe(key: string, value: string): boolean {
  if (value.length > 1000) return false;
  if (containsIPAddress(value)) return false;
  if (/-----begin [a-z ]*private key-----/i.test(value)) return false;
  if (/\bbearer\s+\S+/i.test(value)) return false;
  if (isSafeGeneratedAnalyticsIdentifier(key, value)) return true;
  if (looksLikeOpaqueCredential(value)) return false;
  if (/^(?:https?:\/\/|[/?#])/.test(value)) {
    const base =
      typeof window === "undefined" ? "https://analytics.invalid/" : window.location.href;
    if (urlContainsSensitiveState(value, base)) return false;
  }
  return true;
}

/** Validate a complete analytics payload before any browser or server sink. */
export function analyticsPayloadIsPrivacySafe(value: unknown): boolean {
  const seen = new WeakSet<object>();

  const visit = (candidate: unknown, key: string, depth: number): boolean => {
    if (depth > 5) return false;
    if (candidate === null || typeof candidate === "undefined") return true;
    if (typeof candidate === "string") return analyticsStringIsPrivacySafe(key, candidate);
    if (typeof candidate === "number") return Number.isFinite(candidate);
    if (typeof candidate === "boolean") return true;
    if (typeof candidate !== "object") return false;
    if (seen.has(candidate)) return false;
    seen.add(candidate);

    if (Array.isArray(candidate)) {
      return candidate.length <= 100 && candidate.every((entry) => visit(entry, key, depth + 1));
    }
    const prototype = Object.getPrototypeOf(candidate);
    if (prototype !== Object.prototype && prototype !== null) return false;
    const entries = Object.entries(candidate as Record<string, unknown>);
    if (entries.length > 100) return false;
    return entries.every(([property, entry]) => {
      if (!/^[A-Za-z][A-Za-z0-9_]{0,79}$/.test(property)) return false;
      if (SENSITIVE_ANALYTICS_KEYS.has(normalizedAnalyticsKey(property))) return false;
      return visit(entry, property, depth + 1);
    });
  };

  try {
    return visit(value, "", 0);
  } catch {
    return false;
  }
}

const GA_CLIENT_ID_STORAGE_KEY = "ga_client_id";
const MAX_GA_CLIENT_ID_LENGTH = 100;

function isNumericGaClientId(value: string): boolean {
  if (!value || value.length > MAX_GA_CLIENT_ID_LENGTH) return false;
  return /^\d{1,16}\.\d{1,16}$/.test(value);
}

function fnv1a32(input: string): number {
  let hash = 0x811c9dc5;
  for (let i = 0; i < input.length; i++) {
    hash ^= input.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193);
  }
  return hash >>> 0;
}

function randomDigits10(): string {
  const digits = 10;

  try {
    if (typeof crypto !== "undefined" && "getRandomValues" in crypto) {
      const values = new Uint32Array(2);
      crypto.getRandomValues(values);
      // Combine into a 53-bit safe integer (avoid BigInt; TS target < ES2020).
      const combined = (values[0] & 0x001fffff) * 0x100000000 + values[1];
      return (combined % 10_000_000_000).toString().padStart(digits, "0");
    }
  } catch {
    // Fall back to Math.random for older/locked-down environments.
  }

  return Math.floor(Math.random() * 10 ** digits)
    .toString()
    .padStart(digits, "0");
}

function generateNumericClientId(): string {
  const randomPart = randomDigits10();
  const timestampSeconds = Math.floor(Date.now() / 1000);
  return `${randomPart}.${timestampSeconds}`;
}

function normalizeClientId(raw: string): string {
  if (isNumericGaClientId(raw)) return raw;

  // Migrate legacy format: "<timestamp_ms>.<base36>" → "<randomDigits>.<timestamp_seconds>"
  const legacyMatch = /^(\d{1,16})\.([a-z0-9]{1,32})$/i.exec(raw);
  if (legacyMatch) {
    const legacyTimestamp = Number(legacyMatch[1]);
    const legacySuffix = legacyMatch[2];
    if (Number.isSafeInteger(legacyTimestamp) && legacyTimestamp > 0) {
      const timestampSeconds =
        legacyMatch[1].length > 10 ? Math.floor(legacyTimestamp / 1000) : legacyTimestamp;
      const randomPart = (fnv1a32(legacySuffix) % 10 ** 10).toString().padStart(10, "0");
      const migrated = `${randomPart}.${timestampSeconds}`;
      if (isNumericGaClientId(migrated)) return migrated;
    }
  }

  return generateNumericClientId();
}

// Get or create a persistent client ID for server-side tracking
const getClientId = (): string => {
  if (typeof window === "undefined") return "";
  const existing = safeGetItem(GA_CLIENT_ID_STORAGE_KEY);
  const normalized = existing ? normalizeClientId(existing) : generateNumericClientId();
  if (!existing || normalized !== existing) {
    safeSetItem(GA_CLIENT_ID_STORAGE_KEY, normalized);
  }
  return normalized;
};

/**
 * Server-side event tracking via Measurement Protocol
 * Bypasses ad blockers for reliable tracking
 */
export const SERVER_ANALYTICS_EVENT_NAMES = [
  "conversion",
  "lesson_complete",
  "lesson_funnel_complete",
] as const;

export type ServerAnalyticsEventName = (typeof SERVER_ANALYTICS_EVENT_NAMES)[number];

export const SERVER_CONVERSION_VALUES = {
  wizard_start: 0,
  wizard_complete: 100,
  vps_created: 10,
  installer_run: 50,
  learning_hub_started: 0,
  lesson_funnel_complete: 100,
} as const;

export type ServerConversionType = keyof typeof SERVER_CONVERSION_VALUES;

export type ServerAnalyticsEventParams = {
  conversion: {
    conversion_type: ServerConversionType;
    conversion_value: number;
  };
  lesson_complete: {
    lesson_id: number;
    lesson_slug: string;
    completion_percentage: number;
  };
  lesson_funnel_complete: {
    total_time_minutes: number;
    total_lessons: number;
  };
};

export const sendServerEvent = async <TName extends ServerAnalyticsEventName>(
  eventName: TName,
  params: ServerAnalyticsEventParams[TName],
): Promise<void> => {
  if (!getAnalyticsPrivacyBoundarySnapshot()) return;
  if (!GA_MEASUREMENT_ID) return;
  if (!/^[a-z][a-z0-9_]{0,39}$/.test(eventName)) return;
  if (!analyticsPayloadIsPrivacySafe(params ?? {})) return;

  try {
    await fetch("/api/track", {
      method: "POST",
      signal: AbortSignal.timeout(5000),
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        client_id: getClientId(),
        events: [{ name: eventName, params }],
      }),
    });
  } catch {
    // Silently fail - don't disrupt user experience
  }
};

// ============================================================
// Core Event Tracking
// ============================================================

/**
 * Send a custom event to GA4
 */
export const sendEvent = (eventName: string, parameters: Record<string, unknown> = {}): void => {
  if (!isAnalyticsEnabled()) return;
  if (!/^[a-z][a-z0-9_]{0,39}$/.test(eventName)) return;
  if (!analyticsPayloadIsPrivacySafe(parameters)) return;

  window.gtag?.("event", eventName, {
    ...parameters,
    timestamp: new Date().toISOString(),
  });
};

/**
 * Sets persistent user properties in GA4.
 * Useful for user state that doesn't change often (e.g. user tier, preferences).
 */
export const setUserProperties = (properties: Record<string, string | number | boolean>) => {
  if (!isAnalyticsEnabled()) return;
  if (!analyticsPayloadIsPrivacySafe(properties)) return;

  if (window.gtag) {
    window.gtag("set", "user_properties", properties);
  }
};

// ============================================================
// Wizard Step Tracking
// ============================================================

export type WizardStep =
  | "os_selection"
  | "rent_vps"
  | "create_vps"
  | "install_terminal"
  | "generate_ssh_key"
  | "ssh_connect"
  | "accounts"
  | "preflight_check"
  | "verify_key_connection"
  | "reconnect_ubuntu"
  | "run_installer"
  | "status_check"
  | "launch_onboarding"
  | "windows_terminal_setup";

/**
 * Track wizard step views
 */
export const trackWizardStep = (
  step: WizardStep,
  stepNumber: number,
  additionalParams?: Record<string, unknown>,
): void => {
  sendEvent("wizard_step_view", {
    step_name: step,
    step_number: stepNumber,
    ...additionalParams,
  });
};

/**
 * Track wizard step completion
 */
export const trackWizardStepComplete = (
  step: WizardStep,
  stepNumber: number,
  timeSpentSeconds?: number,
): void => {
  sendEvent("wizard_step_complete", {
    step_name: step,
    step_number: stepNumber,
    time_spent_seconds: timeSpentSeconds,
  });
};

/**
 * Track wizard abandonment
 */
export const trackWizardAbandonment = (
  lastStep: WizardStep,
  lastStepNumber: number,
  reason?: string,
): void => {
  sendEvent("wizard_abandoned", {
    last_step: lastStep,
    last_step_number: lastStepNumber,
    abandonment_reason: reason,
  });
};

/**
 * Track wizard completion
 */
export const trackWizardComplete = (totalTimeSeconds: number, stepsCompleted: number): void => {
  sendEvent("wizard_complete", {
    total_time_seconds: totalTimeSeconds,
    steps_completed: stepsCompleted,
  });
};

// ============================================================
// User Engagement Tracking
// ============================================================

/**
 * Track scroll depth milestones
 */
export const trackScrollDepth = (depth: 25 | 50 | 75 | 90 | 100, pagePath: string): void => {
  sendEvent("scroll_depth", {
    depth_percentage: depth,
    page_path: pagePath,
  });
};

/**
 * Track time on page milestones
 */
export const trackTimeOnPage = (seconds: number, pagePath: string): void => {
  sendEvent("time_on_page", {
    seconds_elapsed: seconds,
    page_path: pagePath,
  });
};

/**
 * Track user interactions
 */
export const trackInteraction = (
  interactionType: "click" | "hover" | "focus" | "copy" | "paste",
  elementId: string,
  elementType: string,
  additionalParams?: Record<string, unknown>,
): void => {
  sendEvent("user_interaction", {
    interaction_type: interactionType,
    element_id: elementId,
    element_type: elementType,
    ...additionalParams,
  });
};

// ============================================================
// Feature-Specific Tracking
// ============================================================

/**
 * Track OS selection
 */
export const trackOSSelection = (os: string): void => {
  sendEvent("os_selected", {
    os_name: os,
  });
  setUserProperties({ selected_os: os });
};

/**
 * Track VPS provider selection
 */
export const trackVPSProviderSelection = (provider: string): void => {
  sendEvent("vps_provider_selected", {
    provider_name: provider,
  });
  setUserProperties({ vps_provider: provider });
};

/**
 * Track terminal selection
 */
export const trackTerminalSelection = (terminal: string): void => {
  sendEvent("terminal_selected", {
    terminal_name: terminal,
  });
  setUserProperties({ terminal_app: terminal });
};

/**
 * Track SSH key generation
 */
export const trackSSHKeyGeneration = (keyType: "ed25519" | "rsa", success: boolean): void => {
  sendEvent("ssh_key_generated", {
    key_type: keyType,
    success,
  });
};

/**
 * Track SSH connection attempt
 */
export const trackSSHConnection = (success: boolean, errorType?: string): void => {
  sendEvent("ssh_connection_attempt", {
    success,
    error_type: errorType,
  });
};

/**
 * Track installer command copy
 */
export function commandCopyAnalyticsProperties(command: string): {
  command_length: number;
} {
  return { command_length: command.length };
}

export const trackInstallerCopy = (command: string): void => {
  sendEvent("installer_command_copied", {
    ...commandCopyAnalyticsProperties(command),
  });
};

/**
 * Track installation start
 */
export const trackInstallationStart = (): void => {
  sendEvent("installation_started", {
    start_time: new Date().toISOString(),
  });
};

/**
 * Track installation completion
 */
export const trackInstallationComplete = (durationMinutes: number, success: boolean): void => {
  sendEvent("installation_complete", {
    duration_minutes: durationMinutes,
    success,
  });
};

// ============================================================
// Error Tracking
// ============================================================

/**
 * Track errors
 */
export const trackError = (
  errorType: string,
  errorMessage: string,
  errorStack?: string,
  context?: Record<string, unknown>,
): void => {
  sendEvent("error_occurred", {
    error_type: errorType,
    error_message: errorMessage,
    error_stack: errorStack?.slice(0, 500),
    ...context,
  });
};

/**
 * Track API errors
 */
export const trackAPIError = (endpoint: string, statusCode: number, errorMessage: string): void => {
  sendEvent("api_error", {
    endpoint,
    status_code: statusCode,
    error_message: errorMessage,
  });
};

// ============================================================
// Performance Tracking
// ============================================================

/**
 * Track page load performance
 */
export const trackPagePerformance = (): void => {
  if (typeof window === "undefined" || !window.performance) return;

  const timing = performance.getEntriesByType("navigation")[0] as PerformanceNavigationTiming;

  if (!timing) return;

  const safeTimingMetric = (value: number): number => {
    if (!Number.isFinite(value) || value < 0) return 0;
    return Math.round(value);
  };

  sendEvent("page_performance", {
    dns_lookup_ms: safeTimingMetric(timing.domainLookupEnd - timing.domainLookupStart),
    tcp_connect_ms: safeTimingMetric(timing.connectEnd - timing.connectStart),
    ttfb_ms: safeTimingMetric(timing.responseStart - timing.requestStart),
    dom_interactive_ms: safeTimingMetric(timing.domInteractive - timing.startTime),
    dom_complete_ms: safeTimingMetric(timing.domComplete - timing.startTime),
    load_complete_ms: safeTimingMetric(timing.loadEventEnd - timing.startTime),
  });
};

/**
 * Track Core Web Vitals
 */
export const trackWebVitals = (metric: { name: string; value: number; id: string }): void => {
  sendEvent("web_vitals", {
    metric_name: metric.name,
    metric_value: Math.round(metric.value),
    metric_id: metric.id,
  });
};

// ============================================================
// Outbound Link Tracking
// ============================================================

/**
 * Track outbound link clicks
 */
export const trackOutboundLink = (url: string, linkText: string): void => {
  let linkDomain = "unknown";
  try {
    linkDomain = new URL(url).hostname;
  } catch {
    // Invalid URL, use fallback
  }

  sendEvent("outbound_link_click", {
    link_url: url,
    link_text: linkText,
    link_domain: linkDomain,
  });
};

// ============================================================
// Session & User Tracking
// ============================================================

/**
 * Extract UTM parameters and referrer from current URL
 */
function getAcquisitionData(): {
  utm_source: string;
  utm_medium: string;
  utm_campaign: string;
  utm_term: string;
  utm_content: string;
  referrer: string;
  referrer_domain: string;
  landing_page: string;
} {
  if (typeof window === "undefined") {
    return {
      utm_source: "direct",
      utm_medium: "none",
      utm_campaign: "",
      utm_term: "",
      utm_content: "",
      referrer: "",
      referrer_domain: "",
      landing_page: "",
    };
  }

  const params = new URLSearchParams(stripSensitiveQueryState(window.location.search));
  const sanitizedReferrer = sanitizeAnalyticsReferrer(document.referrer || "");
  const referrer = sanitizedReferrer.referrer;
  const referrerDomain = sanitizedReferrer.domain;

  // Determine source from UTM or referrer
  let source = params.get("utm_source") || "";
  let medium = params.get("utm_medium") || "";

  if (!source && referrer) {
    // Infer source from referrer
    if (referrerDomain.includes("google")) {
      source = "google";
      medium = medium || "organic";
    } else if (referrerDomain.includes("bing")) {
      source = "bing";
      medium = medium || "organic";
    } else if (
      referrerDomain.includes("twitter") ||
      referrerDomain.includes("x.com") ||
      referrerDomain.includes("t.co")
    ) {
      source = "twitter";
      medium = medium || "social";
    } else if (referrerDomain.includes("linkedin")) {
      source = "linkedin";
      medium = medium || "social";
    } else if (referrerDomain.includes("facebook")) {
      source = "facebook";
      medium = medium || "social";
    } else if (referrerDomain.includes("reddit")) {
      source = "reddit";
      medium = medium || "social";
    } else if (referrerDomain.includes("github")) {
      source = "github";
      medium = medium || "referral";
    } else if (
      referrerDomain.includes("news.ycombinator") ||
      referrerDomain.includes("hn.algolia")
    ) {
      source = "hackernews";
      medium = medium || "social";
    } else if (referrerDomain) {
      source = referrerDomain;
      medium = medium || "referral";
    }
  }

  return {
    utm_source: source || "direct",
    utm_medium: medium || "none",
    utm_campaign: params.get("utm_campaign") || "",
    utm_term: params.get("utm_term") || "",
    utm_content: params.get("utm_content") || "",
    referrer,
    referrer_domain: referrerDomain,
    landing_page: window.location.pathname,
  };
}

const FIRST_VISIT_KEY = "acfs_first_visit";
const FIRST_SOURCE_KEY = "acfs_first_source";

interface FirstSourceData {
  source: string;
  medium: string;
  campaign: string;
  landing_page: string;
  referrer?: string;
}

function isIsoTimestamp(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{3})?Z$/.test(value) &&
    Number.isFinite(Date.parse(value))
  );
}

function readFirstSource(): FirstSourceData | null {
  const candidate = safeGetJSON<unknown>(FIRST_SOURCE_KEY);
  if (!candidate || typeof candidate !== "object" || Array.isArray(candidate)) return null;
  const record = candidate as Record<string, unknown>;
  if (
    typeof record.source !== "string" ||
    typeof record.medium !== "string" ||
    typeof record.campaign !== "string" ||
    typeof record.landing_page !== "string" ||
    (typeof record.referrer !== "undefined" && typeof record.referrer !== "string")
  )
    return null;
  const normalized: FirstSourceData = {
    source: record.source,
    medium: record.medium,
    campaign: record.campaign,
    landing_page: record.landing_page,
    ...(typeof record.referrer === "string" ? { referrer: record.referrer } : {}),
  };
  return analyticsPayloadIsPrivacySafe(normalized) ? normalized : null;
}

/**
 * Detect platform from user agent
 */
function detectPlatform(): string {
  if (typeof navigator === "undefined") return "unknown";

  // Phones first: iPhone user agents say "like Mac OS X" and Android ones say
  // "Linux". iPads send a Mac user agent and differ only in having touch.
  const ua = navigator.userAgent;
  if (/iPhone|iPad|iPod/.test(ua)) return "iOS";
  if (ua.includes("Android")) return "Android";
  if (ua.includes("Mac")) return navigator.maxTouchPoints > 1 ? "iOS" : "macOS";
  if (ua.includes("Win")) return "Windows";
  if (ua.includes("Linux")) return "Linux";
  return "unknown";
}

// Per-page-load guard: a document gets exactly one session_start_enhanced,
// even if the tracker component remounts (provider swaps, boundary resets).
let sessionStartTracked = false;

/**
 * Track session start with device info, UTM parameters, and referrer
 */
export const trackSessionStart = (): void => {
  if (typeof window === "undefined") return;
  if (sessionStartTracked) return;
  sessionStartTracked = true;

  const screenWidth = window.screen.width;
  const screenHeight = window.screen.height;
  const devicePixelRatio = window.devicePixelRatio || 1;
  const isTouchDevice = "ontouchstart" in window;
  const acquisition = getAcquisitionData();

  // Check for first visit
  const isFirstVisit = !safeGetItem(FIRST_VISIT_KEY);
  const now = new Date().toISOString();

  if (isFirstVisit) {
    safeSetItem(FIRST_VISIT_KEY, now);
    safeSetJSON(FIRST_SOURCE_KEY, {
      source: acquisition.utm_source,
      medium: acquisition.utm_medium,
      campaign: acquisition.utm_campaign,
      landing_page: acquisition.landing_page,
      referrer: acquisition.referrer,
    });
  }

  // Get first visit data for user properties
  const storedFirstVisitDate = safeGetItem(FIRST_VISIT_KEY);
  const firstVisitDate = isIsoTimestamp(storedFirstVisitDate) ? storedFirstVisitDate : now;
  if (firstVisitDate !== storedFirstVisitDate) {
    safeSetItem(FIRST_VISIT_KEY, firstVisitDate);
  }
  const firstSource = readFirstSource();
  if (!firstSource) {
    safeSetJSON(FIRST_SOURCE_KEY, {
      source: acquisition.utm_source,
      medium: acquisition.utm_medium,
      campaign: acquisition.utm_campaign,
      landing_page: acquisition.landing_page,
      referrer: acquisition.referrer,
    });
  }

  sendEvent("session_start_enhanced", {
    // Device info
    screen_width: screenWidth,
    screen_height: screenHeight,
    device_pixel_ratio: devicePixelRatio,
    is_touch_device: isTouchDevice,
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    language: navigator.language,
    platform: detectPlatform(),
    // Acquisition data
    utm_source: acquisition.utm_source,
    utm_medium: acquisition.utm_medium,
    utm_campaign: acquisition.utm_campaign,
    utm_term: acquisition.utm_term,
    utm_content: acquisition.utm_content,
    referrer: acquisition.referrer,
    referrer_domain: acquisition.referrer_domain,
    landing_page: acquisition.landing_page,
    is_first_visit: isFirstVisit,
  });

  // Check for returning user (use || 0 to handle NaN from corrupted storage)
  const storedVisitCount = Number.parseInt(safeGetItem("acfs_visit_count") || "0", 10);
  const visitCount =
    Number.isSafeInteger(storedVisitCount) && storedVisitCount >= 0 && storedVisitCount < 1_000_000
      ? storedVisitCount + 1
      : 1;
  safeSetItem("acfs_visit_count", String(visitCount));

  // Set comprehensive user properties
  setUserProperties({
    // Visit tracking
    visit_count: visitCount,
    is_returning_user: visitCount > 1,
    // First visit attribution (persists across sessions)
    first_visit_date: firstVisitDate,
    first_traffic_source: firstSource?.source || acquisition.utm_source,
    first_traffic_medium: firstSource?.medium || acquisition.utm_medium,
    first_landing_page: firstSource?.landing_page || acquisition.landing_page,
    // Current session attribution
    latest_traffic_source: acquisition.utm_source,
    latest_traffic_medium: acquisition.utm_medium,
    // UTM parameters
    utm_source: acquisition.utm_source,
    utm_medium: acquisition.utm_medium,
    utm_campaign: acquisition.utm_campaign,
    utm_term: acquisition.utm_term,
    utm_content: acquisition.utm_content,
  });
};

/**
 * Get or create a persistent user ID for cross-session tracking
 */
export const getOrCreateUserId = (): string => {
  if (typeof window === "undefined") return "";

  const storageKey = "acfs_user_id";
  let userId = safeGetItem(storageKey);

  if (!userId || !/^user_\d{10,16}_[a-z0-9]{6,16}$/.test(userId)) {
    userId = `user_${Date.now()}_${randomDigits10()}`;
    safeSetItem(storageKey, userId);

    sendEvent("new_user_created", {
      user_id: userId,
    });
  }

  return userId;
};

// ============================================================
// Conversion Tracking
// ============================================================

/**
 * Track key conversions (dual client + server-side for reliability)
 */
export const trackConversion = (conversionType: ServerConversionType): void => {
  const params = {
    conversion_type: conversionType,
    conversion_value: SERVER_CONVERSION_VALUES[conversionType],
  };

  // Client-side tracking (fast, may be blocked)
  sendEvent("conversion", params);

  // Server-side tracking (reliable, bypasses ad blockers)
  sendServerEvent("conversion", params);
};

// ============================================================
// A/B Test Tracking
// ============================================================

/**
 * Track A/B test variant assignment
 */
export const trackExperimentVariant = (experimentId: string, variantId: string): void => {
  sendEvent("experiment_variant", {
    experiment_id: experimentId,
    variant_id: variantId,
  });

  setUserProperties({
    [`experiment_${experimentId}`]: variantId,
  });
};

// ============================================================
// Funnel Tracking
// ============================================================

const FUNNEL_STORAGE_KEY = "acfs_funnel_data";

interface FunnelData {
  sessionId: string;
  startedAt: string;
  currentStep: number;
  maxStepReached: number;
  stepTimestamps: Record<number, { entered: string; completed?: string }>;
  completedSteps: number[];
  source: string;
  medium: string;
  campaign: string;
}

function getElapsedSecondsSince(timestampIso: string | undefined): number | undefined {
  if (!timestampIso) return undefined;
  const start = new Date(timestampIso).getTime();
  if (!Number.isFinite(start)) return undefined;
  const elapsedSeconds = Math.round((Date.now() - start) / 1000);
  return elapsedSeconds >= 0 ? elapsedSeconds : 0;
}

/**
 * Get or initialize funnel tracking data
 */
export const getFunnelData = (): FunnelData | null => {
  if (typeof window === "undefined") return null;
  const candidate = safeGetJSON<unknown>(FUNNEL_STORAGE_KEY);
  if (!candidate || typeof candidate !== "object" || Array.isArray(candidate)) return null;
  const record = candidate as Record<string, unknown>;
  const expectedFields = new Set([
    "sessionId",
    "startedAt",
    "currentStep",
    "maxStepReached",
    "stepTimestamps",
    "completedSteps",
    "source",
    "medium",
    "campaign",
  ]);
  if (
    Object.keys(record).length !== expectedFields.size ||
    !Object.keys(record).every((field) => expectedFields.has(field)) ||
    typeof record.sessionId !== "string" ||
    !/^funnel_\d{10,16}_[a-z0-9]{6,16}$/.test(record.sessionId) ||
    !isIsoTimestamp(record.startedAt) ||
    !Number.isInteger(record.currentStep) ||
    !Number.isInteger(record.maxStepReached) ||
    (record.currentStep as number) < 0 ||
    (record.currentStep as number) > TOTAL_STEPS ||
    (record.maxStepReached as number) < 0 ||
    (record.maxStepReached as number) > TOTAL_STEPS ||
    (record.currentStep as number) > (record.maxStepReached as number) ||
    !Array.isArray(record.completedSteps) ||
    record.completedSteps.length > TOTAL_STEPS ||
    !record.stepTimestamps ||
    typeof record.stepTimestamps !== "object" ||
    Array.isArray(record.stepTimestamps) ||
    typeof record.source !== "string" ||
    typeof record.medium !== "string" ||
    typeof record.campaign !== "string"
  )
    return null;

  const completedSteps = record.completedSteps as unknown[];
  if (
    !completedSteps.every(
      (step) =>
        Number.isInteger(step) &&
        (step as number) >= 1 &&
        (step as number) <= TOTAL_STEPS &&
        (step as number) <= (record.maxStepReached as number),
    ) ||
    new Set(completedSteps).size !== completedSteps.length
  )
    return null;

  const timestampEntries = Object.entries(record.stepTimestamps as Record<string, unknown>);
  if (timestampEntries.length > TOTAL_STEPS) return null;
  const stepTimestamps: FunnelData["stepTimestamps"] = {};
  for (const [stepId, timestamps] of timestampEntries) {
    if (!/^\d{1,2}$/.test(stepId)) return null;
    const stepNumber = Number(stepId);
    if (stepNumber < 1 || stepNumber > TOTAL_STEPS) return null;
    if (!timestamps || typeof timestamps !== "object" || Array.isArray(timestamps)) return null;
    const values = timestamps as Record<string, unknown>;
    if (
      Object.keys(values).some((field) => field !== "entered" && field !== "completed") ||
      !isIsoTimestamp(values.entered) ||
      (typeof values.completed !== "undefined" && !isIsoTimestamp(values.completed))
    )
      return null;
    stepTimestamps[stepNumber] = {
      entered: values.entered,
      ...(typeof values.completed === "string" ? { completed: values.completed } : {}),
    };
  }

  if (completedSteps.some((step) => !stepTimestamps[step as number]?.completed)) return null;
  if (
    !analyticsPayloadIsPrivacySafe({
      funnel_id: record.sessionId,
      source: record.source,
      medium: record.medium,
      campaign: record.campaign,
    })
  )
    return null;

  return {
    sessionId: record.sessionId,
    startedAt: record.startedAt,
    currentStep: record.currentStep as number,
    maxStepReached: record.maxStepReached as number,
    stepTimestamps,
    completedSteps: completedSteps as number[],
    source: record.source,
    medium: record.medium,
    campaign: record.campaign,
  };
};

/**
 * Initialize a new funnel session
 */
export const initFunnel = (): FunnelData => {
  if (typeof window === "undefined") {
    return {
      sessionId: "",
      startedAt: new Date().toISOString(),
      currentStep: 0,
      maxStepReached: 0,
      stepTimestamps: {},
      completedSteps: [],
      source: "",
      medium: "",
      campaign: "",
    };
  }

  // Parse UTM parameters
  const params = new URLSearchParams(stripSensitiveQueryState(window.location.search));
  const sanitizedReferrer = sanitizeAnalyticsReferrer(document.referrer || "");

  const funnelData: FunnelData = {
    sessionId: `funnel_${Date.now()}_${randomDigits10()}`,
    startedAt: new Date().toISOString(),
    currentStep: 0,
    maxStepReached: 0,
    stepTimestamps: {},
    completedSteps: [],
    source: params.get("utm_source") || sanitizedReferrer.referrer || "direct",
    medium: params.get("utm_medium") || "none",
    campaign: params.get("utm_campaign") || "none",
  };

  safeSetJSON(FUNNEL_STORAGE_KEY, funnelData);

  // Track funnel initiation
  sendEvent("funnel_initiated", {
    funnel_id: funnelData.sessionId,
    source: funnelData.source,
    medium: funnelData.medium,
    campaign: funnelData.campaign,
    referrer: sanitizedReferrer.referrer,
  });

  setUserProperties({
    funnel_source: funnelData.source,
    funnel_medium: funnelData.medium,
    funnel_campaign: funnelData.campaign,
  });

  return funnelData;
};

/**
 * Track entering a funnel step
 */
export const trackFunnelStepEnter = (
  stepNumber: number,
  stepName: string,
  stepTitle: string,
): void => {
  if (typeof window === "undefined") return;
  if (!Number.isInteger(stepNumber) || stepNumber < 1 || stepNumber > TOTAL_STEPS) return;

  let funnelData = getFunnelData();
  if (!funnelData) {
    funnelData = initFunnel();
  }

  const now = new Date().toISOString();
  const previousStep = funnelData.currentStep;
  const isNewMaxStep = stepNumber > funnelData.maxStepReached;

  // Update funnel data
  funnelData.currentStep = stepNumber;
  funnelData.maxStepReached = Math.max(funnelData.maxStepReached, stepNumber);
  funnelData.stepTimestamps[stepNumber] = {
    ...funnelData.stepTimestamps[stepNumber],
    entered: now,
  };

  safeSetJSON(FUNNEL_STORAGE_KEY, funnelData);

  // Calculate time from previous step
  let timeFromPreviousStep: number | undefined;
  if (previousStep > 0) {
    timeFromPreviousStep = getElapsedSecondsSince(funnelData.stepTimestamps[previousStep]?.entered);
  }

  // Track the funnel step entry
  sendEvent("funnel_step_enter", {
    funnel_id: funnelData.sessionId,
    step_number: stepNumber,
    step_name: stepName,
    step_title: stepTitle,
    previous_step: previousStep,
    is_new_max_step: isNewMaxStep,
    max_step_reached: funnelData.maxStepReached,
    time_from_previous_step_seconds: timeFromPreviousStep,
    total_steps: TOTAL_STEPS,
    progress_percentage: TOTAL_STEPS > 0 ? Math.round((stepNumber / TOTAL_STEPS) * 100) : 0,
    is_returning: !isNewMaxStep && stepNumber <= funnelData.maxStepReached,
  });

  // Track as conversion milestone for key steps
  if (stepNumber === 1) {
    sendEvent("funnel_milestone", {
      milestone: "wizard_started",
      funnel_id: funnelData.sessionId,
    });
  } else if (stepNumber === 4) {
    sendEvent("funnel_milestone", {
      milestone: "vps_selection",
      funnel_id: funnelData.sessionId,
    });
  } else if (stepNumber === 9) {
    sendEvent("funnel_milestone", {
      milestone: "installer_step",
      funnel_id: funnelData.sessionId,
    });
  } else if (stepNumber === TOTAL_STEPS) {
    sendEvent("funnel_milestone", {
      milestone: "final_step",
      funnel_id: funnelData.sessionId,
    });
  }
};

/**
 * Track completing a funnel step
 */
export const trackFunnelStepComplete = (
  stepNumber: number,
  stepName: string,
  additionalData?: Record<string, unknown>,
): void => {
  if (typeof window === "undefined") return;
  if (!Number.isInteger(stepNumber) || stepNumber < 1 || stepNumber > TOTAL_STEPS) return;

  const funnelData = getFunnelData();
  if (!funnelData) return;

  const now = new Date().toISOString();

  // Calculate time spent on step
  const timeOnStep = getElapsedSecondsSince(funnelData.stepTimestamps[stepNumber]?.entered);

  // Update funnel data
  if (!funnelData.completedSteps.includes(stepNumber)) {
    funnelData.completedSteps.push(stepNumber);
    funnelData.completedSteps.sort((a, b) => a - b);
  }
  funnelData.stepTimestamps[stepNumber] = {
    ...funnelData.stepTimestamps[stepNumber],
    entered: funnelData.stepTimestamps[stepNumber]?.entered ?? now,
    completed: now,
  };

  safeSetJSON(FUNNEL_STORAGE_KEY, funnelData);

  // Track the completion
  sendEvent("funnel_step_complete", {
    funnel_id: funnelData.sessionId,
    step_number: stepNumber,
    step_name: stepName,
    time_on_step_seconds: timeOnStep,
    completed_steps_count: funnelData.completedSteps.length,
    total_steps: TOTAL_STEPS,
    completion_percentage:
      TOTAL_STEPS > 0 ? Math.round((funnelData.completedSteps.length / TOTAL_STEPS) * 100) : 0,
    ...additionalData,
  });

  // Track step-specific conversions (note: wizard_start is tracked on step 1 entry in useWizardAnalytics)
  if (stepNumber === 5) {
    trackConversion("vps_created");
  } else if (stepNumber === 9) {
    trackConversion("installer_run");
  } else if (stepNumber === TOTAL_STEPS) {
    trackFunnelComplete();
  }
};

/**
 * Track funnel completion
 */
export const trackFunnelComplete = (): void => {
  if (typeof window === "undefined") return;

  const funnelData = getFunnelData();
  if (!funnelData) return;

  const totalTimeSeconds = getElapsedSecondsSince(funnelData.startedAt) ?? 0;
  const totalTimeMinutes = Math.round(totalTimeSeconds / 60);

  sendEvent("funnel_complete", {
    funnel_id: funnelData.sessionId,
    total_time_seconds: totalTimeSeconds,
    total_time_minutes: totalTimeMinutes,
    completed_steps: funnelData.completedSteps.length,
    max_step_reached: funnelData.maxStepReached,
    source: funnelData.source,
    medium: funnelData.medium,
    campaign: funnelData.campaign,
  });

  trackConversion("wizard_complete");

  // Set user property for completed users
  setUserProperties({
    wizard_completed: true,
    wizard_completion_date: new Date().toISOString(),
    wizard_completion_time_minutes: totalTimeMinutes,
  });
};

/**
 * Track funnel drop-off (called on page exit or navigation away)
 */
export const trackFunnelDropoff = (reason?: string): void => {
  if (typeof window === "undefined") return;

  const funnelData = getFunnelData();
  if (!funnelData || funnelData.completedSteps.includes(TOTAL_STEPS)) return;

  const totalTimeSeconds = getElapsedSecondsSince(funnelData.startedAt) ?? 0;

  // Calculate time on current step
  const timeOnCurrentStep = getElapsedSecondsSince(
    funnelData.stepTimestamps[funnelData.currentStep]?.entered,
  );

  sendEvent("funnel_dropoff", {
    funnel_id: funnelData.sessionId,
    dropped_at_step: funnelData.currentStep,
    max_step_reached: funnelData.maxStepReached,
    completed_steps_count: funnelData.completedSteps.length,
    total_time_seconds: totalTimeSeconds,
    time_on_current_step_seconds: timeOnCurrentStep,
    dropoff_reason: reason || "unknown",
    source: funnelData.source,
    medium: funnelData.medium,
  });
};

/**
 * Track CTA clicks on landing page
 */
export const trackLandingCTA = (
  ctaType: "hero_start" | "feature_start" | "footer_start" | "nav_start",
  ctaText: string,
): void => {
  sendEvent("landing_cta_click", {
    cta_type: ctaType,
    cta_text: ctaText,
    page_scroll_depth:
      typeof window !== "undefined"
        ? (() => {
            const scrollableHeight = document.documentElement.scrollHeight - window.innerHeight;
            if (scrollableHeight <= 0) return 0;
            const depth = Math.round((window.scrollY / scrollableHeight) * 100);
            return Math.max(0, Math.min(100, depth));
          })()
        : 0,
  });

  // Initialize funnel on CTA click
  initFunnel();
};

/**
 * Track landing page engagement
 */
export const trackLandingEngagement = (
  engagementType: "feature_view" | "step_preview" | "faq_expand" | "video_play",
  details?: Record<string, unknown>,
): void => {
  sendEvent("landing_engagement", {
    engagement_type: engagementType,
    ...details,
  });
};

// ============================================================
// Learning Hub Funnel Tracking
// ============================================================

const LESSON_FUNNEL_STORAGE_KEY = "acfs_lesson_funnel_data";

interface LessonFunnelData {
  sessionId: string;
  startedAt: string;
  currentLesson: number;
  maxLessonReached: number;
  lessonTimestamps: Record<number, { entered?: string; completed?: string }>;
  completedLessons: number[];
  source: string;
  medium: string;
  campaign: string;
}

/**
 * Get current lesson funnel data from storage
 */
export const getLessonFunnelData = (): LessonFunnelData | null => {
  if (typeof window === "undefined") return null;
  const candidate = safeGetJSON<unknown>(LESSON_FUNNEL_STORAGE_KEY);
  if (!candidate || typeof candidate !== "object" || Array.isArray(candidate)) return null;
  const record = candidate as Record<string, unknown>;
  if (
    typeof record.sessionId !== "string" ||
    !/^(?:lesson_)?funnel_\d{10,16}_[a-z0-9]{6,16}$/.test(record.sessionId) ||
    !isIsoTimestamp(record.startedAt) ||
    !Number.isInteger(record.currentLesson) ||
    !Number.isInteger(record.maxLessonReached) ||
    (record.currentLesson as number) < 0 ||
    (record.maxLessonReached as number) < 0 ||
    (record.currentLesson as number) > 10_000 ||
    (record.maxLessonReached as number) > 10_000 ||
    !Array.isArray(record.completedLessons) ||
    record.completedLessons.length > 10_000 ||
    !record.completedLessons.every(
      (entry) => Number.isInteger(entry) && (entry as number) >= 0 && (entry as number) <= 10_000,
    ) ||
    typeof record.source !== "string" ||
    typeof record.medium !== "string" ||
    typeof record.campaign !== "string" ||
    !record.lessonTimestamps ||
    typeof record.lessonTimestamps !== "object" ||
    Array.isArray(record.lessonTimestamps)
  )
    return null;

  const timestampsAreValid = Object.entries(
    record.lessonTimestamps as Record<string, unknown>,
  ).every(([lessonId, timestamps]) => {
    if (!/^\d{1,5}$/.test(lessonId)) return false;
    if (!timestamps || typeof timestamps !== "object" || Array.isArray(timestamps)) return false;
    const values = timestamps as Record<string, unknown>;
    return (
      (typeof values.entered === "undefined" || isIsoTimestamp(values.entered)) &&
      (typeof values.completed === "undefined" || isIsoTimestamp(values.completed))
    );
  });
  if (!timestampsAreValid) return null;
  if (
    !analyticsPayloadIsPrivacySafe({
      funnel_id: record.sessionId,
      source: record.source,
      medium: record.medium,
      campaign: record.campaign,
    })
  )
    return null;

  return record as unknown as LessonFunnelData;
};

/**
 * Initialize a new lesson funnel session
 */
export const initLessonFunnel = (totalLessons: number): LessonFunnelData => {
  if (typeof window === "undefined") {
    return {
      sessionId: "",
      startedAt: new Date().toISOString(),
      currentLesson: 0,
      maxLessonReached: 0,
      lessonTimestamps: {},
      completedLessons: [],
      source: "",
      medium: "",
      campaign: "",
    };
  }

  // Parse UTM parameters
  const params = new URLSearchParams(stripSensitiveQueryState(window.location.search));
  const sanitizedReferrer = sanitizeAnalyticsReferrer(document.referrer || "");

  const funnelData: LessonFunnelData = {
    sessionId: `lesson_funnel_${Date.now()}_${randomDigits10()}`,
    startedAt: new Date().toISOString(),
    currentLesson: 0,
    maxLessonReached: 0,
    lessonTimestamps: {},
    completedLessons: [],
    source: params.get("utm_source") || sanitizedReferrer.referrer || "direct",
    medium: params.get("utm_medium") || "none",
    campaign: params.get("utm_campaign") || "none",
  };

  safeSetJSON(LESSON_FUNNEL_STORAGE_KEY, funnelData);

  // Track lesson funnel initiation
  sendEvent("lesson_funnel_initiated", {
    funnel_id: funnelData.sessionId,
    source: funnelData.source,
    medium: funnelData.medium,
    campaign: funnelData.campaign,
    referrer: sanitizedReferrer.referrer,
    total_lessons: totalLessons,
  });

  // Track as conversion
  trackConversion("learning_hub_started");

  setUserProperties({
    lesson_funnel_source: funnelData.source,
    lesson_funnel_medium: funnelData.medium,
  });

  return funnelData;
};

/**
 * Track entering a lesson
 */
export const trackLessonEnter = (
  lessonId: number,
  lessonSlug: string,
  lessonTitle: string,
  totalLessons: number,
): void => {
  if (typeof window === "undefined") return;

  let funnelData = getLessonFunnelData();
  if (!funnelData) {
    funnelData = initLessonFunnel(totalLessons);
  }

  const now = new Date().toISOString();
  const previousLesson = funnelData.currentLesson;
  const isNewMaxLesson = lessonId > funnelData.maxLessonReached;

  // Update funnel data
  funnelData.currentLesson = lessonId;
  funnelData.maxLessonReached = Math.max(funnelData.maxLessonReached, lessonId);
  funnelData.lessonTimestamps[lessonId] = {
    ...funnelData.lessonTimestamps[lessonId],
    entered: now,
  };

  safeSetJSON(LESSON_FUNNEL_STORAGE_KEY, funnelData);

  // Calculate time from previous lesson (only if visiting a different lesson)
  let timeFromPreviousLesson: number | undefined;
  if (previousLesson >= 0 && previousLesson !== lessonId) {
    timeFromPreviousLesson = getElapsedSecondsSince(
      funnelData.lessonTimestamps[previousLesson]?.entered,
    );
  }

  // Track the lesson entry
  sendEvent("lesson_view", {
    funnel_id: funnelData.sessionId,
    lesson_id: lessonId,
    lesson_slug: lessonSlug,
    lesson_title: lessonTitle,
    previous_lesson: previousLesson,
    is_new_max_lesson: isNewMaxLesson,
    max_lesson_reached: funnelData.maxLessonReached,
    time_from_previous_lesson_seconds: timeFromPreviousLesson,
    total_lessons: totalLessons,
    progress_percentage: Math.round(((lessonId + 1) / totalLessons) * 100),
    is_returning: !isNewMaxLesson && lessonId <= funnelData.maxLessonReached,
    source: funnelData.source,
    medium: funnelData.medium,
    campaign: funnelData.campaign,
  });

  // Track milestones
  if (lessonId === 0) {
    sendEvent("lesson_milestone", {
      milestone: "learning_started",
      funnel_id: funnelData.sessionId,
    });
  } else if (lessonId === Math.floor(totalLessons / 2)) {
    sendEvent("lesson_milestone", {
      milestone: "halfway_point",
      funnel_id: funnelData.sessionId,
    });
  } else if (lessonId === totalLessons - 1) {
    sendEvent("lesson_milestone", {
      milestone: "final_lesson",
      funnel_id: funnelData.sessionId,
    });
  }
};

/**
 * Track completing a lesson
 */
export const trackLessonComplete = (
  lessonId: number,
  lessonSlug: string,
  lessonTitle: string,
  totalLessons: number,
  additionalData?: Record<string, unknown>,
): void => {
  if (typeof window === "undefined") return;

  const funnelData = getLessonFunnelData();
  if (!funnelData) return;

  const now = new Date().toISOString();

  // Calculate time spent on lesson
  const timeOnLesson = getElapsedSecondsSince(funnelData.lessonTimestamps[lessonId]?.entered);

  // Update funnel data
  if (!funnelData.completedLessons.includes(lessonId)) {
    funnelData.completedLessons.push(lessonId);
    funnelData.completedLessons.sort((a, b) => a - b);
  }
  funnelData.lessonTimestamps[lessonId] = {
    ...funnelData.lessonTimestamps[lessonId],
    completed: now,
  };

  safeSetJSON(LESSON_FUNNEL_STORAGE_KEY, funnelData);

  // Track the completion
  sendEvent("lesson_complete", {
    funnel_id: funnelData.sessionId,
    lesson_id: lessonId,
    lesson_slug: lessonSlug,
    lesson_title: lessonTitle,
    time_on_lesson_seconds: timeOnLesson,
    completed_lessons_count: funnelData.completedLessons.length,
    total_lessons: totalLessons,
    completion_percentage: Math.round((funnelData.completedLessons.length / totalLessons) * 100),
    source: funnelData.source,
    medium: funnelData.medium,
    ...additionalData,
  });

  // Also send server-side for reliability
  sendServerEvent("lesson_complete", {
    lesson_id: lessonId,
    lesson_slug: lessonSlug,
    completion_percentage: Math.round((funnelData.completedLessons.length / totalLessons) * 100),
  });

  // Check for full completion
  if (funnelData.completedLessons.length === totalLessons) {
    trackLessonFunnelComplete(totalLessons);
  }
};

/**
 * Track full lesson funnel completion
 */
export const trackLessonFunnelComplete = (totalLessons: number): void => {
  if (typeof window === "undefined") return;

  const funnelData = getLessonFunnelData();
  if (!funnelData) return;

  const totalTimeSeconds = getElapsedSecondsSince(funnelData.startedAt) ?? 0;

  sendEvent("lesson_funnel_complete", {
    funnel_id: funnelData.sessionId,
    total_time_seconds: totalTimeSeconds,
    total_time_minutes: Math.round(totalTimeSeconds / 60),
    total_lessons: totalLessons,
    lessons_completed: funnelData.completedLessons.length,
    source: funnelData.source,
    medium: funnelData.medium,
  });

  // Track as major conversion with value
  trackConversion("lesson_funnel_complete");

  // Also send server-side for reliability
  sendServerEvent("lesson_funnel_complete", {
    total_time_minutes: Math.round(totalTimeSeconds / 60),
    total_lessons: totalLessons,
  });
};

/**
 * Track lesson funnel dropoff
 */
export const trackLessonDropoff = (reason?: string): void => {
  if (typeof window === "undefined") return;

  const funnelData = getLessonFunnelData();
  if (!funnelData) return;

  const totalTimeSeconds = getElapsedSecondsSince(funnelData.startedAt) ?? 0;

  sendEvent("lesson_funnel_dropoff", {
    funnel_id: funnelData.sessionId,
    dropped_at_lesson: funnelData.currentLesson,
    max_lesson_reached: funnelData.maxLessonReached,
    completed_lessons: funnelData.completedLessons.length,
    time_in_funnel_seconds: totalTimeSeconds,
    dropoff_reason: reason || "unknown",
    source: funnelData.source,
    medium: funnelData.medium,
  });
};

/**
 * Get lesson funnel analytics summary (for debugging)
 */
export const getLessonFunnelSummary = (totalLessons: number): Record<string, unknown> | null => {
  const funnelData = getLessonFunnelData();
  if (!funnelData) return null;

  const startTime = new Date(funnelData.startedAt).getTime();
  const totalTimeSeconds = Math.round((Date.now() - startTime) / 1000);

  return {
    funnelId: funnelData.sessionId,
    currentLesson: funnelData.currentLesson,
    maxLessonReached: funnelData.maxLessonReached,
    completedLessons: funnelData.completedLessons,
    totalTimeMinutes: Math.round(totalTimeSeconds / 60),
    source: funnelData.source,
    completionRate: Math.round((funnelData.completedLessons.length / totalLessons) * 100),
  };
};

// ============================================================
// Debug Mode
// ============================================================

/**
 * Enable debug mode for development
 */
export const enableDebugMode = (): void => {
  if (typeof window === "undefined" || !GA_MEASUREMENT_ID) return;

  // GA4 debug mode
  if (window.gtag) {
    window.gtag("config", GA_MEASUREMENT_ID, {
      debug_mode: true,
    });
  }

  console.log("[Analytics] Debug mode enabled");
};

/**
 * Get funnel analytics summary (for debugging)
 */
export const getFunnelSummary = (): Record<string, unknown> | null => {
  const funnelData = getFunnelData();
  if (!funnelData) return null;

  const startTime = new Date(funnelData.startedAt).getTime();
  const totalTimeSeconds = Math.round((Date.now() - startTime) / 1000);

  return {
    funnelId: funnelData.sessionId,
    currentStep: funnelData.currentStep,
    maxStepReached: funnelData.maxStepReached,
    completedSteps: funnelData.completedSteps,
    totalTimeMinutes: Math.round(totalTimeSeconds / 60),
    source: funnelData.source,
    completionRate: Math.round((funnelData.completedSteps.length / TOTAL_STEPS) * 100),
  };
};
