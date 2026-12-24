/**
 * User Preferences Storage
 *
 * Handles localStorage persistence of user choices during the wizard.
 * Uses TanStack Query for React state management with localStorage persistence.
 */

import { type QueryClient, useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useEffect, useMemo, useState } from "react";
import {
  type ManifestSelectionProfileId,
  manifestSelectionProfiles,
} from "./generated/manifest-modules";
import { isValidIP, normalizeGitRef, normalizeSSHUsername } from "./inputValidation";
import { getGuidedModuleSelection, type ModuleSelectionInput } from "./moduleSelection";
import {
  safeGetItem,
  safeSetItem,
  stripSensitiveQueryState,
  urlContainsSensitiveState,
} from "./utils";
import {
  ACFS_RECOMMENDED_UBUNTU,
  VPS_PROVIDERS,
  VPS_UBUNTU_IMAGE_OPTIONS,
  validateUbuntuImage,
  type WorkloadId,
} from "./vpsProviders";
import { useInstallationPreference, useWizardInstallation } from "./wizardInstallation";

export { isValidIP, normalizeGitRef, normalizeSSHUsername } from "./inputValidation";

export type OperatingSystem = "mac" | "windows" | "linux";
export type InstallMode = "vibe" | "safe";
export type ModuleSelectionProfileId = ManifestSelectionProfileId;

export interface VPSReadinessSelection {
  providerId: string;
  planName: string;
  ubuntuVersion: string;
  region: string;
  targetAgents: number;
  workloadId: WorkloadId;
}

export const OS_KEY = "agent-flywheel-user-os";
export const VPS_IP_KEY = "agent-flywheel-vps-ip";
const INSTALL_MODE_KEY = "agent-flywheel-install-mode";
export const SSH_USERNAME_KEY = "agent-flywheel-ssh-username";
const MODULE_PROFILE_KEY = "agent-flywheel-module-profile";
export const WIZARD_SETUP_PROFILE_KEY = "agent-flywheel-wizard-setup-profile";
export const ACFS_REF_KEY = "agent-flywheel-acfs-ref";
export const CREATE_VPS_CHECKLIST_KEY = "agent-flywheel-create-vps-checklist";
export const VPS_READINESS_SELECTION_KEY = "agent-flywheel-vps-readiness-selection";
const CHECKED_SERVICES_KEY = "agent-flywheel-checked-services";
export const CREATE_VPS_REQUIRED_CHECKLIST_ITEMS = [
  "ubuntu",
  "region",
  "password",
  "created",
] as const;
export const EXISTING_VPS = "existing-vps";
export const EXISTING_VPS_ADMIN = "existing-admin-access";
export type CreateVPSChecklistItemId = (typeof CREATE_VPS_REQUIRED_CHECKLIST_ITEMS)[number];

const OS_QUERY_KEY = "os";
const VPS_IP_QUERY_KEY = "ip";
const INSTALL_MODE_QUERY_KEY = "mode";
const SSH_USERNAME_QUERY_KEY = "user";
const MODULE_PROFILE_QUERY_KEY = "profile";
const ACFS_REF_QUERY_KEY = "ref";
const WIZARD_SETUP_QUERY_KEY = "setup";
const USER_PREFERENCES_EVENT = "acfs:user-preferences-updated";
const WORKLOAD_IDS: readonly WorkloadId[] = ["light", "standard", "heavy"];
const MIN_TARGET_AGENTS = 5;
const MAX_TARGET_AGENTS = 50;
const TARGET_AGENT_STEP = 5;
const volatileVPSIPs = new WeakMap<object, string>();
const volatileJSONPreferences = new WeakMap<
  object,
  Map<string, { storedSnapshot: string | null; serialized: string }>
>();

/**
 * Private choices must remain readable by validators, not just React's cache.
 * A failed durable write is retained only in this browser document, never in
 * navigation URLs. A different stored snapshot supersedes that local fallback.
 */
function getPrivateJSONPreference(key: string): unknown {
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
function setPrivateJSONPreference(key: string, value: unknown): boolean {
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

function normalizeStringList(values: unknown): string[] {
  if (!Array.isArray(values)) {
    return [];
  }

  const validValues = values.filter((value): value is string => typeof value === "string");
  return Array.from(new Set(validValues));
}

function normalizePreferenceString(value: unknown, fallback: string): string {
  return typeof value === "string" && value.trim() ? value.trim() : fallback;
}

function normalizeTargetAgents(value: unknown): number {
  if (typeof value !== "number" || !Number.isFinite(value)) return 10;
  const steppedValue = Math.round(value / TARGET_AGENT_STEP) * TARGET_AGENT_STEP;
  return Math.min(MAX_TARGET_AGENTS, Math.max(MIN_TARGET_AGENTS, steppedValue));
}

function normalizeWorkloadId(value: unknown): WorkloadId {
  return WORKLOAD_IDS.includes(value as WorkloadId) ? (value as WorkloadId) : "standard";
}

/** Restore host facts without silently upgrading an image, plan, or region. */
export function normalizeVPSReadinessSelection(value: unknown): VPSReadinessSelection | null {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    return null;
  }

  const record = value as Partial<Record<keyof VPSReadinessSelection, unknown>>;
  const requestedProviderId = normalizePreferenceString(record.providerId, "other");
  const provider = VPS_PROVIDERS.find(
    (candidate) => candidate.id.toLowerCase() === requestedProviderId.toLowerCase(),
  );
  const requestedPlanName = normalizePreferenceString(record.planName, "custom plan");
  const plan = provider
    ? [provider.recommended, provider.budget].find(
        (candidate) => candidate.name.toLowerCase() === requestedPlanName.toLowerCase(),
      )
    : undefined;
  const requestedRegion = normalizePreferenceString(record.region, "not-listed");
  const normalizedRequestedRegion = requestedRegion.toLowerCase();
  const region = provider?.regionOptions.find(
    (candidate) =>
      candidate.id.toLowerCase() === normalizedRequestedRegion ||
      candidate.aliases.some((alias) => alias.toLowerCase() === normalizedRequestedRegion),
  );
  const requestedUbuntuVersion = normalizePreferenceString(record.ubuntuVersion, "unknown");
  // The purchase menu is not a migration map. Keep recognizable old images so
  // lifecycle checks can reject them, and never fabricate an OS after redaction
  // or a missing/invalid value. Validate the whole label before extracting it.
  const ubuntuVersion =
    validateUbuntuImage(requestedUbuntuVersion).status === "unknown"
      ? "unknown"
      : (requestedUbuntuVersion.match(/\d{2}\.(?:04|10)/)?.[0] ?? "unknown");

  return {
    providerId: provider?.id ?? "other",
    planName: plan?.name ?? "custom plan",
    ubuntuVersion,
    region: region?.id ?? "not-listed",
    targetAgents: normalizeTargetAgents(record.targetAgents),
    workloadId: normalizeWorkloadId(record.workloadId),
  };
}

function getQueryParam(key: string): string | null {
  if (typeof window === "undefined") return null;
  try {
    return new URLSearchParams(window.location.search).get(key);
  } catch {
    return null;
  }
}

function setQueryParam(key: string, value: string | null): boolean {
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

function emitUserPreferencesUpdate() {
  if (typeof window === "undefined") return;
  window.dispatchEvent(new Event(USER_PREFERENCES_EVENT));
}

/**
 * Subscribes a TanStack Query to external writes (other tabs, imperative setters).
 * Invalidates the query whenever localStorage or URL params change externally.
 */
function usePreferenceSync(queryKey: readonly string[]) {
  const queryClient = useQueryClient();
  useEffect(() => {
    if (typeof window === "undefined") return;
    const invalidate = (event: Event) => {
      if (event.type === "storage") {
        const changedKey = (event as StorageEvent).key;
        if (changedKey === null) {
          volatileJSONPreferences.delete(window);
        } else {
          volatileJSONPreferences.get(window)?.delete(changedKey);
        }
      }
      queryClient.invalidateQueries({ queryKey });
    };
    window.addEventListener(USER_PREFERENCES_EVENT, invalidate);
    window.addEventListener("storage", invalidate);
    window.addEventListener("popstate", invalidate);
    return () => {
      window.removeEventListener(USER_PREFERENCES_EVENT, invalidate);
      window.removeEventListener("storage", invalidate);
      window.removeEventListener("popstate", invalidate);
    };
  }, [queryClient, queryKey]);
}

// Query keys for TanStack Query
export const userPreferencesKeys = {
  userOS: ["userPreferences", "os"] as const,
  vpsIP: ["userPreferences", "vpsIP"] as const,
  detectedOS: ["userPreferences", "detectedOS"] as const,
  installMode: ["userPreferences", "installMode"] as const,
  sshUsername: ["userPreferences", "sshUsername"] as const,
  moduleProfile: ["userPreferences", "moduleProfile"] as const,
  wizardSetupProfile: ["userPreferences", "wizardSetupProfile"] as const,
  acfsRef: ["userPreferences", "acfsRef"] as const,
  createVPSChecklist: ["userPreferences", "createVPSChecklist"] as const,
  vpsReadinessSelection: ["userPreferences", "vpsReadinessSelection"] as const,
  checkedServices: ["userPreferences", "checkedServices"] as const,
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
 * Get the user's VPS IP address from localStorage or the in-memory fallback.
 * Host addresses are deliberately never imported from URL query parameters.
 */
export function getVPSIP(): string | null {
  if (typeof window === "undefined") return null;

  const volatileVPSIP = volatileVPSIPs.get(window);
  if (volatileVPSIP && isValidIP(volatileVPSIP)) {
    return volatileVPSIP;
  }
  const stored = safeGetItem(VPS_IP_KEY);
  if (stored && isValidIP(stored)) {
    return stored.trim();
  }

  return null;
}

/**
 * Save the user's VPS IP address to localStorage, with an in-memory fallback.
 * The URL is scrubbed even when durable browser storage is unavailable.
 */
export function setVPSIP(ip: string): boolean {
  if (typeof window === "undefined") return false;
  const normalized = ip.trim();
  if (!isValidIP(normalized)) {
    return false;
  }
  const didScrubURL =
    setQueryParam(VPS_IP_QUERY_KEY, null) || !urlContainsSensitiveState(window.location.href);
  if (!didScrubURL) return false;
  if (safeSetItem(VPS_IP_KEY, normalized)) {
    volatileVPSIPs.delete(window);
  } else {
    volatileVPSIPs.set(window, normalized);
  }
  emitUserPreferencesUpdate();
  return true;
}

function getPurchasePlannerSelection(): VPSReadinessSelection | null {
  return normalizeVPSReadinessSelection(getPrivateJSONPreference(VPS_READINESS_SELECTION_KEY));
}

export function getExistingVPSRelease(items: readonly string[]): string | null {
  const releases = VPS_UBUNTU_IMAGE_OPTIONS.filter((version) => items.includes(version));
  return releases.length === 1 ? releases[0] : null;
}

export function getInPlaceUbuntuRelease(items: readonly string[]): string | null {
  const release = getExistingVPSRelease(items);
  return items.includes(EXISTING_VPS) && release && release !== ACFS_RECOMMENDED_UBUNTU &&
    !items.includes(`upgrade-${release}-to-${ACFS_RECOMMENDED_UBUNTU}`) ? release : null;
}

function resolveVPSReadinessSelection(
  planner: VPSReadinessSelection | null,
  checklist: readonly string[],
): VPSReadinessSelection | null {
  if (!checklist.includes(EXISTING_VPS)) return planner;
  // A purchase estimate describes a different machine. Only the workload
  // preferences carry across to a host the visitor already operates.
  return {
    providerId: "other",
    planName: "custom plan",
    region: "not-listed",
    ubuntuVersion: getExistingVPSRelease(checklist) ?? "unknown",
    targetAgents: planner?.targetAgents ?? 10,
    workloadId: planner?.workloadId ?? "standard",
  };
}

export function getVPSReadinessSelection(): VPSReadinessSelection | null {
  return resolveVPSReadinessSelection(getPurchasePlannerSelection(), getCreateVPSChecklist());
}

export function setVPSReadinessSelection(selection: VPSReadinessSelection): boolean {
  const normalized = normalizeVPSReadinessSelection(selection);
  if (!normalized) return false;

  const didPersist = setPrivateJSONPreference(VPS_READINESS_SELECTION_KEY, normalized);
  if (didPersist) {
    emitUserPreferencesUpdate();
  }
  return didPersist;
}

// --- React Hooks for User Preferences ---
// Uses TanStack Query for SSR-safe reactive state backed by localStorage.
// Each hook returns [value, setter, loaded] to match the existing API.

/**
 * Hook to get and set the user's operating system.
 */
export function useUserOS(): [OperatingSystem | null, (os: OperatingSystem) => void, boolean] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.userOS);

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.userOS,
    queryFn: getUserOS,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setOS = useCallback(
    (newOS: OperatingSystem) => {
      if (setUserOS(newOS)) {
        queryClient.setQueryData(userPreferencesKeys.userOS, getUserOS());
      }
    },
    [queryClient],
  );

  return [data ?? null, setOS, status === "success"];
}

/**
 * Hook to get and set the VPS IP address.
 */
export function useVPSIP(): [string | null, (ip: string) => void, boolean] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.vpsIP);
  useEffect(() => {
    setQueryParam(VPS_IP_QUERY_KEY, null);
    const clearVolatileFallback = (event: StorageEvent) => {
      if (event.key === VPS_IP_KEY || event.key === null) {
        volatileVPSIPs.delete(window);
      }
    };
    window.addEventListener("storage", clearVolatileFallback);
    return () => window.removeEventListener("storage", clearVolatileFallback);
  }, []);

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.vpsIP,
    queryFn: getVPSIP,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setIP = useCallback(
    (newIP: string) => {
      const normalized = newIP.trim();
      if (setVPSIP(normalized)) {
        queryClient.setQueryData(userPreferencesKeys.vpsIP, getVPSIP());
      }
    },
    [queryClient],
  );

  return [data ?? null, setIP, status === "success"];
}

/** Cancel stale initial hydration before applying an explicit selection. */
export async function updateVPSReadinessQuery(
  queryClient: QueryClient,
  selection: VPSReadinessSelection,
): Promise<void> {
  const normalized = normalizeVPSReadinessSelection(selection);
  if (!normalized) return;
  await queryClient.cancelQueries({ queryKey: userPreferencesKeys.vpsReadinessSelection, exact: true });
  if (setVPSReadinessSelection(normalized)) {
    queryClient.setQueryData(userPreferencesKeys.vpsReadinessSelection, normalized);
  }
}

export function useVPSReadinessSelection(source: "installation" | "purchase" = "installation"): [
  VPSReadinessSelection | null,
  (selection: VPSReadinessSelection) => void,
  boolean,
] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.vpsReadinessSelection);
  const [checklist, , checklistLoaded] = useCreateVPSChecklist();

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.vpsReadinessSelection,
    queryFn: getPurchasePlannerSelection,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setReadinessSelection = useCallback(
    (selection: VPSReadinessSelection) => updateVPSReadinessQuery(queryClient, selection),
    [queryClient],
  );

  const selection = useMemo(
    () => source === "purchase" ? data ?? null : resolveVPSReadinessSelection(data ?? null, checklist),
    [source, data, checklist],
  );
  return [selection, setReadinessSelection, status === "success" && checklistLoaded];
}

export function getCreateVPSChecklist(): string[] {
  return normalizeStringList(getPrivateJSONPreference(CREATE_VPS_CHECKLIST_KEY));
}

export function isCreateVPSChecklistComplete(items: readonly string[]): boolean {
  const selectedItems = new Set(normalizeStringList(items));
  if (selectedItems.has(EXISTING_VPS)) {
    return selectedItems.has(EXISTING_VPS_ADMIN) && getExistingVPSRelease(items) !== null;
  }
  return CREATE_VPS_REQUIRED_CHECKLIST_ITEMS.every((item) => selectedItems.has(item));
}

export function setCreateVPSChecklist(items: string[]): boolean {
  const didPersist = setPrivateJSONPreference(CREATE_VPS_CHECKLIST_KEY, normalizeStringList(items));
  if (didPersist) {
    emitUserPreferencesUpdate();
  }
  return didPersist;
}

export function useCreateVPSChecklist(): [string[], (items: string[]) => void, boolean] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.createVPSChecklist);

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.createVPSChecklist,
    queryFn: getCreateVPSChecklist,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setChecklist = useCallback(
    (items: string[]) => {
      const normalized = normalizeStringList(items);
      // The imperative getter and step validator see the same accepted value
      // as the checkboxes, including when only document memory is available.
      if (setCreateVPSChecklist(normalized)) {
        queryClient.setQueryData(userPreferencesKeys.createVPSChecklist, getCreateVPSChecklist());
      }
    },
    [queryClient],
  );

  return [data ?? [], setChecklist, status === "success"];
}

// --- Checked Services (accounts wizard step) ---

export function getCheckedServices(): string[] {
  return normalizeStringList(getPrivateJSONPreference(CHECKED_SERVICES_KEY));
}

export function setCheckedServices(serviceIds: string[]): boolean {
  const didPersist = setPrivateJSONPreference(CHECKED_SERVICES_KEY, normalizeStringList(serviceIds));
  if (didPersist) {
    emitUserPreferencesUpdate();
  }
  return didPersist;
}

export function useCheckedServices(): [string[], (serviceId: string) => void, boolean] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.checkedServices);

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.checkedServices,
    queryFn: getCheckedServices,
    staleTime: 0,
    gcTime: Infinity,
  });

  const toggleService = useCallback(
    (serviceId: string) => {
      const currentIds = getCheckedServices();
      const currentSet = new Set(currentIds);
      if (currentSet.has(serviceId)) {
        currentSet.delete(serviceId);
      } else {
        currentSet.add(serviceId);
      }
      const newIds = [...currentSet];
      if (setCheckedServices(newIds)) {
        queryClient.setQueryData(userPreferencesKeys.checkedServices, newIds);
      }
    },
    [queryClient],
  );

  return [data ?? [], toggleService, status === "success"];
}

/**
 * Hook to get the detected OS (from user agent).
 * Only runs on client side.
 */
export function useDetectedOS(): OperatingSystem | null {
  const { data: detectedOS } = useQuery({
    queryKey: userPreferencesKeys.detectedOS,
    queryFn: detectOS,
    staleTime: Infinity,
    gcTime: Infinity,
  });

  return detectedOS ?? null;
}

/**
 * Hook to track if the component is mounted (client-side hydrated).
 * Returns true on client, false on server.
 */
export function useMounted(): boolean {
  const [mounted, setMounted] = useState(false);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- hydration detection
    setMounted(true);
  }, []);

  return mounted;
}

// --- Install Mode ---

export function getInstallMode(): InstallMode {
  const fromQuery = getQueryParam(INSTALL_MODE_QUERY_KEY);
  if (fromQuery === "vibe" || fromQuery === "safe") return fromQuery;
  const stored = safeGetItem(INSTALL_MODE_KEY);
  if (stored === "vibe" || stored === "safe") return stored;
  return "vibe";
}

export function setInstallMode(mode: InstallMode): boolean {
  const storedOk = safeSetItem(INSTALL_MODE_KEY, mode);
  const urlOk = setQueryParam(INSTALL_MODE_QUERY_KEY, mode);
  if (storedOk || urlOk) {
    emitUserPreferencesUpdate();
  }
  return storedOk || urlOk;
}

export function useSavedInstallMode(): [InstallMode, (mode: InstallMode) => void, boolean] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.installMode);

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.installMode,
    queryFn: getInstallMode,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setMode = useCallback(
    (newMode: InstallMode) => {
      if (setInstallMode(newMode)) {
        queryClient.setQueryData(userPreferencesKeys.installMode, getInstallMode());
      }
    },
    [queryClient],
  );

  return [data ?? "vibe", setMode, status === "success"];
}

// --- SSH Username ---

export function getSSHUsername(): string {
  const fromQuery = normalizeSSHUsername(getQueryParam(SSH_USERNAME_QUERY_KEY));
  if (fromQuery) return fromQuery;
  const stored = normalizeSSHUsername(safeGetItem(SSH_USERNAME_KEY));
  if (stored) return stored;
  return "ubuntu";
}

export function setSSHUsername(username: string): boolean {
  const normalized = normalizeSSHUsername(username);
  if (!normalized) return false;
  const storedOk = safeSetItem(SSH_USERNAME_KEY, normalized);
  // Elide defaults only after durable storage accepted them; otherwise an old
  // stored username would silently win when the URL override disappears.
  const urlOk = setQueryParam(
    SSH_USERNAME_QUERY_KEY,
    storedOk && normalized === "ubuntu" ? null : normalized,
  );
  if (storedOk || urlOk) {
    emitUserPreferencesUpdate();
  }
  return storedOk || urlOk;
}

export function useSavedSSHUsername(): [string, (username: string) => void, boolean] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.sshUsername);

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.sshUsername,
    queryFn: getSSHUsername,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setUsername = useCallback(
    (newUsername: string) => {
      if (setSSHUsername(newUsername)) {
        queryClient.setQueryData(userPreferencesKeys.sshUsername, getSSHUsername());
      }
    },
    [queryClient],
  );

  return [data ?? "ubuntu", setUsername, status === "success"];
}

// --- ACFS Ref (git ref pin) ---

export function getACFSRef(): string | null {
  const queryRef = getQueryParam(ACFS_REF_QUERY_KEY);
  // An empty query value records a cleared pin against read-only storage.
  if (queryRef === "") return null;
  const fromQuery = normalizeGitRef(queryRef);
  if (fromQuery) return fromQuery;
  return normalizeGitRef(safeGetItem(ACFS_REF_KEY));
}

export function setACFSRef(ref: string | null): boolean {
  const raw = ref?.trim() ?? "";
  if (raw && !normalizeGitRef(raw)) {
    return false;
  }
  const value = raw ? normalizeGitRef(raw) : null;
  const storedOk = value ? safeSetItem(ACFS_REF_KEY, value) : safeSetItem(ACFS_REF_KEY, "");
  const urlOk = setQueryParam(ACFS_REF_QUERY_KEY, value ?? (storedOk ? null : ""));
  if (storedOk || urlOk) {
    emitUserPreferencesUpdate();
  }
  return storedOk || urlOk;
}

export function useSavedACFSRef(): [string | null, (ref: string | null) => void, boolean] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.acfsRef);

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.acfsRef,
    queryFn: getACFSRef,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setRef = useCallback(
    (newRef: string | null) => {
      if (setACFSRef(newRef)) {
        queryClient.setQueryData(userPreferencesKeys.acfsRef, getACFSRef());
      }
    },
    [queryClient],
  );

  return [data ?? null, setRef, status === "success"];
}

// --- Module Selection Profile ---

const VALID_WEB_PROFILES = new Set(
  manifestSelectionProfiles.filter((profile) => !profile.mode).map((profile) => profile.id),
);

export function getModuleProfile(): ModuleSelectionProfileId {
  const fromQuery = getQueryParam(MODULE_PROFILE_QUERY_KEY);
  if (fromQuery && VALID_WEB_PROFILES.has(fromQuery as ModuleSelectionProfileId)) {
    return fromQuery as ModuleSelectionProfileId;
  }
  const stored = safeGetItem(MODULE_PROFILE_KEY);
  if (stored && VALID_WEB_PROFILES.has(stored as ModuleSelectionProfileId)) {
    return stored as ModuleSelectionProfileId;
  }
  return "full";
}

export function setModuleProfile(profile: ModuleSelectionProfileId): boolean {
  if (!VALID_WEB_PROFILES.has(profile)) return false;
  const storedOk = safeSetItem(MODULE_PROFILE_KEY, profile);
  const urlOk = setQueryParam(
    MODULE_PROFILE_QUERY_KEY,
    storedOk && profile === "full" ? null : profile,
  );
  if (storedOk || urlOk) {
    emitUserPreferencesUpdate();
  }
  return storedOk || urlOk;
}

export function useSavedModuleProfile(): [
  ModuleSelectionProfileId,
  (profile: ModuleSelectionProfileId) => void,
  boolean,
] {
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.moduleProfile);

  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.moduleProfile,
    queryFn: getModuleProfile,
    staleTime: 0,
    gcTime: Infinity,
  });

  const setProfile = useCallback(
    (newProfile: ModuleSelectionProfileId) => {
      if (setModuleProfile(newProfile)) {
        queryClient.setQueryData(userPreferencesKeys.moduleProfile, getModuleProfile());
      }
    },
    [queryClient],
  );

  return [data ?? "full", setProfile, status === "success"];
}

// Saved hooks above remain the authority for review comparisons. Installation
// consumers see an atomic in-memory overlay, never imported query-cache values.
export function useInstallMode(): [InstallMode, (mode: InstallMode) => void, boolean] {
  return useInstallationPreference(useSavedInstallMode(), (installation) => installation.mode);
}

export function useSSHUsername(): [string, (username: string) => void, boolean] {
  return useInstallationPreference(useSavedSSHUsername(), (installation) => installation.username);
}

export function useACFSRef(): [string | null, (ref: string | null) => void, boolean] {
  return useInstallationPreference(useSavedACFSRef(), (installation) => installation.ref);
}

export function useModuleProfile(): [
  ModuleSelectionProfileId,
  (profile: ModuleSelectionProfileId) => void,
  boolean,
] {
  return useInstallationPreference(
    useSavedModuleProfile(),
    (installation) => installation.moduleSelection.profile ?? "full",
  );
}

function getWizardSetupProfile(): ModuleSelectionProfileId | null {
  // Shared profile links can withdraw inherited setup modules, never grant them.
  if (getQueryParam(WIZARD_SETUP_QUERY_KEY) === "none") return null;
  const value = getPrivateJSONPreference(WIZARD_SETUP_PROFILE_KEY);
  return typeof value === "string" && VALID_WEB_PROFILES.has(value as ModuleSelectionProfileId)
    ? (value as ModuleSelectionProfileId)
    : null;
}

/** Adding setup modules is an explicit choice for this saved profile only. */
function useSavedWizardSetup(): [boolean, (enabled: boolean) => void, boolean] {
  const [profile, , profileLoaded] = useSavedModuleProfile();
  const queryClient = useQueryClient();
  usePreferenceSync(userPreferencesKeys.wizardSetupProfile);
  const { data, status } = useQuery({
    queryKey: userPreferencesKeys.wizardSetupProfile,
    queryFn: getWizardSetupProfile,
    staleTime: 0,
    gcTime: Infinity,
  });
  const setEnabled = useCallback(
    (enabled: boolean) => {
      if (setPrivateJSONPreference(WIZARD_SETUP_PROFILE_KEY, enabled ? profile : null)) {
        // Only this explicit user action may lift a shared link's reset. Read
        // back the effective choice so blocked History writes stay fail-closed.
        setQueryParam(WIZARD_SETUP_QUERY_KEY, enabled ? null : "none");
        queryClient.setQueryData(userPreferencesKeys.wizardSetupProfile, getWizardSetupProfile());
        emitUserPreferencesUpdate();
      }
    },
    [profile, queryClient],
  );
  // A restored query is only a rendering cache. Clearing or withdrawing the
  // saved choice must not let cached data authorize extra install modules.
  return [
    data === profile && getWizardSetupProfile() === profile,
    setEnabled,
    profileLoaded && status === "success",
  ];
}

export function useWizardSetup(): [boolean, (enabled: boolean) => void, boolean] {
  return useInstallationPreference(useSavedWizardSetup(), () => false);
}

export function getSavedModuleSelection(): ModuleSelectionInput {
  const profile = getModuleProfile();
  return getGuidedModuleSelection(profile, getWizardSetupProfile() === profile);
}

/**
 * Fill the queries behind the saved installation choices during the first
 * render. The hooks below and above otherwise report `loaded: false` until an
 * effect has read the browser, which only a page being hydrated has to wait for.
 */
export function useSavedInstallationAtOnce(atOnce: boolean): void {
  const queryClient = useQueryClient();
  useState(() => {
    if (!atOnce) return;
    queryClient.setQueryData(userPreferencesKeys.installMode, getInstallMode());
    queryClient.setQueryData(userPreferencesKeys.moduleProfile, getModuleProfile());
    queryClient.setQueryData(userPreferencesKeys.wizardSetupProfile, getWizardSetupProfile());
    queryClient.setQueryData(userPreferencesKeys.acfsRef, getACFSRef());
    queryClient.setQueryData(userPreferencesKeys.sshUsername, getSSHUsername());
    queryClient.setQueryData(userPreferencesKeys.vpsIP, getVPSIP());
    queryClient.setQueryData(userPreferencesKeys.createVPSChecklist, getCreateVPSChecklist());
    queryClient.setQueryData(
      userPreferencesKeys.vpsReadinessSelection,
      getPurchasePlannerSelection(),
    );
  });
}

/** The review baseline includes any setup modules the user explicitly added. */
export function useSavedModuleSelection(): [ModuleSelectionInput, boolean] {
  const [profile, , profileLoaded] = useSavedModuleProfile();
  const [includePrerequisites, , prerequisitesLoaded] = useSavedWizardSetup();
  const selection = useMemo(
    () => getGuidedModuleSelection(profile, includePrerequisites),
    [profile, includePrerequisites],
  );
  return [selection, profileLoaded && prerequisitesLoaded];
}

/** Exact selectors must travel together; a profile ID alone loses custom skips. */
export function useModuleSelection(): [ModuleSelectionInput, boolean] {
  const [saved, loaded] = useSavedModuleSelection();
  const session = useWizardInstallation();
  const installation = session?.status === "active" ? session.installation : null;
  return [
    installation?.moduleSelection ?? saved,
    loaded && (!session || session.status === "saved" || session.status === "active"),
  ];
}
