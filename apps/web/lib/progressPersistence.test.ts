import { afterEach, describe, expect, test } from "bun:test";
import { QueryClient } from "@tanstack/react-query";
import { buildInstallCommand, buildShareURL } from "./commandBuilder";
import {
  analyticsContextContainsSensitiveState,
  analyticsPayloadIsPrivacySafe,
  commandCopyAnalyticsProperties,
  createGtag,
  disableAnalyticsForDocument,
  getAnalyticsPrivacyBoundarySnapshot,
  getAnalyticsPrivacyBoundaryServerSnapshot,
  GA_MEASUREMENT_ID,
  getFunnelData,
  getLessonFunnelData,
  getOrCreateUserId,
  isAnalyticsPrivacyAllowed,
  registerAnalyticsPrivacyBoundary,
  sanitizeAnalyticsReferrer,
  sendServerEvent,
  subscribeAnalyticsPrivacyBoundary,
} from "./analytics";
import { manifestSelectionProfiles } from "./generated/manifest-modules";
import { normalizeGitRef, normalizeSSHUsername } from "./inputValidation";
import {
  addCompletedLesson,
  COMPLETED_LESSONS_CHANGED_EVENT,
  COMPLETED_LESSONS_KEY,
  TOTAL_LESSONS,
} from "./lessonProgress";
import { getDebugInfo } from "./stepHelp";
import { detectOS } from "./userOS";
import {
  ACFS_REF_KEY,
  CREATE_VPS_CHECKLIST_KEY,
  EXISTING_VPS,
  EXISTING_VPS_ADMIN,
  getACFSRef,
  getCheckedServices,
  getCreateVPSChecklist,
  getInstallMode,
  getInPlaceUbuntuRelease,
  getSavedModuleSelection,
  getSSHUsername,
  getVPSIP,
  getVPSReadinessSelection,
  isCreateVPSChecklistComplete,
  setACFSRef,
  setCheckedServices,
  setCreateVPSChecklist,
  setInstallMode,
  setSSHUsername,
  setVPSIP,
  setVPSReadinessSelection,
  updateVPSReadinessQuery,
  userPreferencesKeys,
  type VPSReadinessSelection,
  VPS_READINESS_SELECTION_KEY,
  WIZARD_SETUP_PROFILE_KEY,
} from "./userPreferences";
import {
  isPrivateWizardPath,
  inspectSensitiveNavigationUrl,
  queryContainsSensitiveState,
  removeClickIds,
  sanitizeSensitiveNavigationUrl,
  stripSensitiveQueryState,
  urlContainsSensitiveState,
  vendorEventIsPrivacySafe,
  withCurrentSearch,
} from "./utils";
import {
  addCompletedStep,
  COMPLETED_STEPS_CHANGED_EVENT,
  COMPLETED_STEPS_KEY,
  canAccessWizardStep,
  getCompletedSteps,
  markStepComplete,
  setCompletedSteps,
} from "./wizardProgress";
import { TOTAL_STEPS } from "./wizardStepList";
import { getNextReachableWizardStep } from "./wizardSteps";

type StorageController = {
  dispatchCalls: Event[];
  getCurrentUrl: () => string | null;
  getStoredValue: (key: string) => string | null;
};

const originalWindow = globalThis.window;
const originalLocalStorage = globalThis.localStorage;
const originalNavigator = globalThis.navigator;
const VPS_IP_TEST_KEY = "agent-flywheel-vps-ip";
const SSH_USERNAME_TEST_KEY = "agent-flywheel-ssh-username";
const CHECKED_SERVICES_TEST_KEY = "agent-flywheel-checked-services";

function installMockBrowser(options?: {
  failReplaceState?: boolean;
  failSetItemForKey?: string;
  globalPrivacyControl?: boolean;
  initialValues?: Record<string, string>;
  maxTouchPoints?: number;
  navigatorDoNotTrack?: string;
  url?: string;
  userAgent?: string;
  windowDoNotTrack?: string;
}): StorageController {
  const dispatchCalls: Event[] = [];
  const storage = new Map(Object.entries(options?.initialValues ?? {}));
  let currentUrl = options?.url ? new URL(options.url) : null;
  let historyState: unknown = null;

  const windowValue = {
    doNotTrack: options?.windowDoNotTrack,
    dispatchEvent(event: Event) {
      dispatchCalls.push(event);
      return true;
    },
  };

  if (currentUrl) {
    Object.defineProperty(windowValue, "location", {
      configurable: true,
      get() {
        return currentUrl;
      },
    });
    Object.defineProperty(windowValue, "history", {
      configurable: true,
      value: {
        get state() {
          return historyState;
        },
        replaceState(state: unknown, _unused: string, url?: string | URL | null) {
          if (options?.failReplaceState) throw new Error("history blocked");
          historyState = state;
          if (url) {
            currentUrl = new URL(String(url), currentUrl?.href);
          }
        },
      },
    });
  }

  Object.defineProperty(globalThis, "window", {
    configurable: true,
    value: windowValue,
  });

  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: {
      getItem(key: string) {
        return storage.get(key) ?? null;
      },
      setItem(key: string, value: string) {
        if (key === options?.failSetItemForKey) {
          throw new Error("storage blocked");
        }
        storage.set(key, value);
      },
      removeItem(key: string) {
        storage.delete(key);
      },
    },
  });

  Object.defineProperty(globalThis, "navigator", {
    configurable: true,
    value: {
      globalPrivacyControl: options?.globalPrivacyControl,
      doNotTrack: options?.navigatorDoNotTrack,
      maxTouchPoints: options?.maxTouchPoints ?? 0,
      userAgent: options?.userAgent ?? "",
    },
  });

  return {
    dispatchCalls,
    getCurrentUrl() {
      return currentUrl?.toString() ?? null;
    },
    getStoredValue(key: string) {
      return storage.get(key) ?? null;
    },
  };
}

afterEach(() => {
  Object.defineProperty(globalThis, "window", {
    configurable: true,
    value: originalWindow,
  });
  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: originalLocalStorage,
  });
  Object.defineProperty(globalThis, "navigator", {
    configurable: true,
    value: originalNavigator,
  });
});

describe("visitor detection and analytics queue", () => {
  const MAC_SAFARI =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";

  test("an iPad, which sends a Mac user agent, is not taken for a Mac", () => {
    installMockBrowser({ userAgent: MAC_SAFARI });
    expect(detectOS()).toBe("mac");
    installMockBrowser({ userAgent: MAC_SAFARI, maxTouchPoints: 5 });
    expect(detectOS()).toBeNull();
  });

  test("gtag queues arguments objects, the only form Google's script reads", () => {
    const dataLayer: unknown[] = [];
    const gtag = createGtag(dataLayer);
    gtag("config", "G-TEST", { send_page_view: true });

    expect(dataLayer).toHaveLength(1);
    expect(Object.prototype.toString.call(dataLayer[0])).toBe("[object Arguments]");
    expect(Array.from(dataLayer[0] as ArrayLike<unknown>)).toEqual([
      "config",
      "G-TEST",
      { send_page_view: true },
    ]);
  });
});

describe("progress persistence guards", () => {
  test("addCompletedLesson ignores invalid lesson ids", () => {
    const current = [0, 1];

    expect(addCompletedLesson(current, -1)).toBe(current);
    expect(addCompletedLesson(current, TOTAL_LESSONS)).toBe(current);
  });

  test("the wizard's last page promises as many lessons as there are", async () => {
    const page = Bun.file(new URL("../app/wizard/launch-onboarding/page.tsx", import.meta.url));
    expect(await page.text()).toContain(`const TOTAL_LESSONS = ${TOTAL_LESSONS};`);
  });

  test("addCompletedStep ignores invalid step ids", () => {
    const current = [1, 2];

    expect(addCompletedStep(current, 0)).toBe(current);
    expect(addCompletedStep(current, TOTAL_STEPS + 1)).toBe(current);
  });

  test("setCompletedSteps only emits when persistence succeeds", () => {
    const successBrowser = installMockBrowser();
    expect(setCompletedSteps([3, 1, 1, 2, 2.5])).toBe(true);
    expect(successBrowser.getStoredValue(COMPLETED_STEPS_KEY)).toBe("[1,2,3]");
    expect(
      successBrowser.dispatchCalls.some((event) => event.type === COMPLETED_STEPS_CHANGED_EVENT),
    ).toBe(true);

    const failingBrowser = installMockBrowser({
      failSetItemForKey: COMPLETED_STEPS_KEY,
    });
    expect(setCompletedSteps([1, 2])).toBe(false);
    expect(failingBrowser.getStoredValue(COMPLETED_STEPS_KEY)).toBeNull();
    expect(
      failingBrowser.dispatchCalls.some((event) => event.type === COMPLETED_STEPS_CHANGED_EVENT),
    ).toBe(false);
  });

  test("wizard progress ignores fractional stored step ids", () => {
    const browser = installMockBrowser({
      initialValues: {
        [COMPLETED_STEPS_KEY]: JSON.stringify([1, 2, 2.5, 3]),
      },
    });

    expect(getCompletedSteps()).toEqual([1, 2, 3]);
    expect(getNextReachableWizardStep(getCompletedSteps()).id).toBe(4);
    expect(canAccessWizardStep(getCompletedSteps(), 4)).toBe(true);

    expect(markStepComplete(4)).toEqual([1, 2, 3, 4]);
    expect(browser.getStoredValue(COMPLETED_STEPS_KEY)).toBe("[1,2,3,4]");
  });

  test("stored wizard progress overrides and clears stale URL fallback state", () => {
    const browser = installMockBrowser({
      initialValues: {
        [COMPLETED_STEPS_KEY]: JSON.stringify([1, 2]),
      },
      url: "https://example.test/wizard/accounts?steps=1,2,3,4,5&ip=203.0.113.42&token=secret",
    });

    expect(getCompletedSteps()).toEqual([1, 2]);
    expect(setCompletedSteps([1, 2, 3])).toBe(true);
    expect(browser.getStoredValue(COMPLETED_STEPS_KEY)).toBe("[1,2,3]");
    expect(new URL(browser.getCurrentUrl() ?? "").search).toBe("");
  });

  test("malformed URL fallback progress grants no steps", () => {
    installMockBrowser({
      url: "https://example.test/wizard/accounts?steps=1evil,2",
    });

    expect(getCompletedSteps()).toEqual([]);
  });

  test("preference URL writers remove unrelated sensitive state themselves", () => {
    const browser = installMockBrowser({
      url: "https://example.test/wizard/accounts?mode=vibe&ip=203.0.113.42&unknown=value",
    });

    expect(setInstallMode("safe")).toBe(true);
    expect(new URL(browser.getCurrentUrl() ?? "").search).toBe("?mode=safe");
  });

  test("wizard step access follows contiguous completion", () => {
    expect(canAccessWizardStep([1, 2, 3], 4)).toBe(true);
    expect(canAccessWizardStep([1, 3], 3)).toBe(false);
    expect(getNextReachableWizardStep([1, 3]).slug).toBe("install-terminal");
  });

  test("markStepComplete falls back to persisted state on storage failure", () => {
    const browser = installMockBrowser({
      failSetItemForKey: COMPLETED_STEPS_KEY,
      initialValues: {
        [COMPLETED_STEPS_KEY]: JSON.stringify([1]),
        [COMPLETED_LESSONS_KEY]: JSON.stringify([0]),
      },
    });

    expect(markStepComplete(2)).toEqual([1]);
    expect(browser.getStoredValue(COMPLETED_STEPS_KEY)).toBe("[1]");
    expect(
      browser.dispatchCalls.some(
        (event) =>
          event.type === COMPLETED_STEPS_CHANGED_EVENT ||
          event.type === COMPLETED_LESSONS_CHANGED_EVENT,
      ),
    ).toBe(false);
  });

  test("create-vps checklist persistence normalizes values and only emits on success", () => {
    const successBrowser = installMockBrowser({
      initialValues: {
        [CREATE_VPS_CHECKLIST_KEY]: JSON.stringify(["region", "region", 42, "ubuntu"]),
      },
    });

    expect(getCreateVPSChecklist()).toEqual(["region", "ubuntu"]);
    expect(setCreateVPSChecklist(["password", "password", "created"])).toBe(true);
    expect(successBrowser.getStoredValue(CREATE_VPS_CHECKLIST_KEY)).toBe(
      JSON.stringify(["password", "created"]),
    );
    expect(successBrowser.dispatchCalls).toHaveLength(1);

    // Blocked storage keeps the wizard usable in memory (6fb5ad51): the write
    // reports success and notifies, but nothing reaches localStorage.
    const failingBrowser = installMockBrowser({
      failSetItemForKey: CREATE_VPS_CHECKLIST_KEY,
    });
    expect(setCreateVPSChecklist(["ubuntu"])).toBe(true);
    expect(failingBrowser.getStoredValue(CREATE_VPS_CHECKLIST_KEY)).toBeNull();
    expect(getCreateVPSChecklist()).toEqual(["ubuntu"]);
    expect(failingBrowser.dispatchCalls).toHaveLength(1);
  });

  test("create-vps checklist completion requires all wizard items", () => {
    expect(isCreateVPSChecklistComplete(["ubuntu", "region", "password"])).toBe(false);
    expect(isCreateVPSChecklistComplete(["region", "ubuntu", "created", "password"])).toBe(true);
    expect(isCreateVPSChecklistComplete(["region", "ubuntu", "created", "password", "extra"])).toBe(
      true,
    );
  });

  test("existing servers require their own supported release and admin access", () => {
    const purchased = ["ubuntu", "region", "password", "created"];
    expect(isCreateVPSChecklistComplete([EXISTING_VPS, ...purchased])).toBe(false);
    expect(isCreateVPSChecklistComplete([EXISTING_VPS, "24.04"])).toBe(false);
    for (const invalid of [[], ["25.10"], ["22.04", "24.04"]]) {
      expect(isCreateVPSChecklistComplete([EXISTING_VPS, EXISTING_VPS_ADMIN, ...invalid])).toBe(false);
    }
    const older = [EXISTING_VPS, EXISTING_VPS_ADMIN, "24.04"];
    expect(isCreateVPSChecklistComplete(older)).toBe(true);
    expect(getInPlaceUbuntuRelease(older)).toBe("24.04");
    expect(getInPlaceUbuntuRelease([...older, "upgrade-22.04-to-26.04"])).toBe("24.04");
    expect(getInPlaceUbuntuRelease([...older, "upgrade-24.04-to-26.04"])).toBeNull();
    expect(getInPlaceUbuntuRelease([EXISTING_VPS, "26.04"])).toBeNull();
  });

  test("an existing host's release reaches installation review without inheriting a purchase estimate", () => {
    installMockBrowser({ url: "https://example.com/wizard/create-vps" });
    setVPSReadinessSelection({
      providerId: "contabo", planName: "custom plan", region: "not-listed",
      ubuntuVersion: "26.04", workloadId: "heavy", targetAgents: 25,
    });
    const purchase = getVPSReadinessSelection();
    setCreateVPSChecklist([EXISTING_VPS]);
    expect(getVPSReadinessSelection()?.ubuntuVersion).toBe("unknown");
    setCreateVPSChecklist([EXISTING_VPS, EXISTING_VPS_ADMIN, "24.04"]);
    expect(getVPSReadinessSelection()).toEqual({
      providerId: "other", planName: "custom plan", region: "not-listed",
      ubuntuVersion: "24.04", workloadId: "heavy", targetAgents: 25,
    });
    setCreateVPSChecklist([]);
    expect(getVPSReadinessSelection()).toEqual(purchase);
  });

  test("checked services persistence normalizes values and only emits on success", () => {
    const successBrowser = installMockBrowser({
      initialValues: {
        [CHECKED_SERVICES_TEST_KEY]: JSON.stringify(["github", "github", 42, "codex-cli"]),
      },
    });

    expect(getCheckedServices()).toEqual(["github", "codex-cli"]);
    expect(setCheckedServices(["antigravity-cli", "antigravity-cli", "tailscale"])).toBe(true);
    expect(successBrowser.getStoredValue(CHECKED_SERVICES_TEST_KEY)).toBe(
      JSON.stringify(["antigravity-cli", "tailscale"]),
    );
    expect(successBrowser.dispatchCalls).toHaveLength(1);

    // Blocked storage keeps the wizard usable in memory (6fb5ad51).
    const failingBrowser = installMockBrowser({
      failSetItemForKey: CHECKED_SERVICES_TEST_KEY,
    });
    expect(setCheckedServices(["github"])).toBe(true);
    expect(failingBrowser.getStoredValue(CHECKED_SERVICES_TEST_KEY)).toBeNull();
    expect(getCheckedServices()).toEqual(["github"]);
    expect(failingBrowser.dispatchCalls).toHaveLength(1);
  });

  test("VPS readiness selection persistence normalizes wizard inputs", () => {
    const browser = installMockBrowser({
      initialValues: {
        [VPS_READINESS_SELECTION_KEY]: JSON.stringify({
          providerId: " contabo ",
          planName: "Cloud VPS 16",
          ubuntuVersion: "25.10",
          region: " us ",
          targetAgents: 10.8,
          workloadId: "standard",
        }),
      },
    });

    expect(getVPSReadinessSelection()).toEqual({
      providerId: "contabo",
      planName: "Cloud VPS 16",
      ubuntuVersion: "25.10",
      region: "us",
      targetAgents: 10,
      workloadId: "standard",
    });

    expect(
      setVPSReadinessSelection({
        providerId: "",
        planName: "",
        ubuntuVersion: "",
        region: "",
        targetAgents: Number.NaN,
        workloadId: "heavy",
      }),
    ).toBe(true);
    // A missing image is never fabricated into a release (cd75899a).
    const expectedSelection = {
      providerId: "other",
      planName: "custom plan",
      ubuntuVersion: "unknown",
      region: "not-listed",
      targetAgents: 10,
      workloadId: "heavy",
    };
    expect(browser.getStoredValue(VPS_READINESS_SELECTION_KEY)).toBe(
      JSON.stringify(expectedSelection),
    );
    expect(getVPSReadinessSelection()).toEqual(expectedSelection);
    expect(browser.dispatchCalls).toHaveLength(1);

    localStorage.setItem(
      VPS_READINESS_SELECTION_KEY,
      JSON.stringify({
        ...expectedSelection,
        targetAgents: 999,
      }),
    );
    expect(getVPSReadinessSelection()?.targetAgents).toBe(50);

    localStorage.setItem(
      VPS_READINESS_SELECTION_KEY,
      JSON.stringify({
        ...expectedSelection,
        targetAgents: -7,
      }),
    );
    expect(getVPSReadinessSelection()?.targetAgents).toBe(5);

    localStorage.setItem(
      VPS_READINESS_SELECTION_KEY,
      JSON.stringify({
        ...expectedSelection,
        targetAgents: 13,
      }),
    );
    expect(getVPSReadinessSelection()?.targetAgents).toBe(15);

    localStorage.setItem(
      VPS_READINESS_SELECTION_KEY,
      JSON.stringify({
        ...expectedSelection,
        targetAgents: null,
      }),
    );
    expect(getVPSReadinessSelection()?.targetAgents).toBe(10);

    localStorage.setItem(
      VPS_READINESS_SELECTION_KEY,
      JSON.stringify({
        ...expectedSelection,
        providerId: "OVH",
        planName: "retired plan",
        ubuntuVersion: "26.04",
        region: "retired-region",
      }),
    );
    // Unknown plans and regions are never upgraded to the provider's
    // recommended configuration, and a valid image is kept (cd75899a).
    expect(getVPSReadinessSelection()).toEqual({
      ...expectedSelection,
      providerId: "ovh",
      planName: "custom plan",
      ubuntuVersion: "26.04",
      region: "not-listed",
    });
  });

  test("VPS IP stays out of the URL when localStorage works", () => {
    const browser = installMockBrowser({
      url: "https://example.test/wizard/create-vps?os=mac&ip=192.0.2.10",
    });

    expect(getVPSIP()).toBeNull();
    expect(setVPSIP("10.0.0.50")).toBe(true);
    expect(browser.getStoredValue(VPS_IP_TEST_KEY)).toBe("10.0.0.50");
    expect(new URL(browser.getCurrentUrl() ?? "").searchParams.get("ip")).toBeNull();
    expect(getVPSIP()).toBe("10.0.0.50");
    expect(browser.dispatchCalls).toHaveLength(1);
  });

  test("sensitive query filtering is spelling-insensitive and preserves safe state", () => {
    const query =
      "?os=mac&vps_ip=192.0.2.10&API-KEY=secret&note=Bearer%20abc&server=203.0.113.42&mode=safe";

    expect(queryContainsSensitiveState(query)).toBe(true);
    expect(stripSensitiveQueryState(query)).toBe("os=mac&mode=safe");
    expect(
      queryContainsSensitiveState("?utm_source=docs&mode=vibe&profile=minimal&ref=v0.7.0"),
    ).toBe(false);
    expect(stripSensitiveQueryState("?mode=safe&profile=cloud-only")).toBe(
      "mode=safe&profile=cloud-only",
    );
    expect(queryContainsSensitiveState("?profile=safe")).toBe(true);
    for (const { id, mode } of manifestSelectionProfiles) {
      expect([id, queryContainsSensitiveState(`?profile=${id}`)]).toEqual([id, Boolean(mode)]);
    }
    expect(queryContainsSensitiveState("?profile=unknown-profile")).toBe(true);
    expect(queryContainsSensitiveState("?from=verify-key-connection")).toBe(false);
    expect(queryContainsSensitiveState("?from=arbitrary-low-entropy-value")).toBe(true);
    expect(stripSensitiveQueryState("?utm_source=docs&unknown=value&mode=vibe")).toBe(
      "utm_source=docs&mode=vibe",
    );
    expect(queryContainsSensitiveState("?ref=github_pat_0123456789abcdefghijklmnopqrstuv")).toBe(
      true,
    );
    expect(queryContainsSensitiveState("?ref=sk-proj-0123456789abcdefghijklmnopqrstuvwxyz")).toBe(
      true,
    );
    expect(queryContainsSensitiveState("?ref=hvs.0123456789abcdefghijklmnopqrstuvwxyz")).toBe(true);
    expect(queryContainsSensitiveState("?ref=F1a9B2c8D4e7G6h3J5k0L9m8N7p6Q5r4S3t2U1v0")).toBe(true);
    expect(queryContainsSensitiveState("?ref=0123456789abcdef0123456789abcdef01234567")).toBe(
      false,
    );
    expect(
      queryContainsSensitiveState("?ref=feature%2F1234-add-support-for-cloudflare-workers"),
    ).toBe(false);
    expect(normalizeGitRef("feature/1234-add-support-for-cloudflare-workers")).toBe(
      "feature/1234-add-support-for-cloudflare-workers",
    );
    const fragmentedToken = "AbCdEfGhIjKlMnOpQrSt/1234567890aBcDeFgHiJ/UVWXYZabcdef01234567"; // ubs:ignore[js.security.hardcoded-secrets] Fabricated alphabet/number fixture exercises opaque-credential rejection; no live credential.
    expect(normalizeGitRef(fragmentedToken)).toBeNull();
    expect(queryContainsSensitiveState(`?utm_content=${encodeURIComponent(fragmentedToken)}`)).toBe(
      true,
    );
    expect(normalizeGitRef("feature/QwErTyUiOpAsDfGhJkLzXcVbNmPoIuYtReWq")).toBeNull();
    expect(normalizeGitRef(`ghp_${"a".repeat(36)}`)).toBeNull();
    expect(normalizeGitRef(`sk-proj-${"a".repeat(32)}`)).toBeNull();
    expect(normalizeGitRef("risk-proj-deployment-hardening-changes")).toBe(
      "risk-proj-deployment-hardening-changes",
    );
    expect(normalizeGitRef("npm_dependency-upgrade-and-cleanup")).toBe(
      "npm_dependency-upgrade-and-cleanup",
    );
    expect(normalizeGitRef(`npm_${"a".repeat(36)}`)).toBeNull();
    expect(normalizeGitRef("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUV")).toBeNull();
    expect(normalizeSSHUsername("a".repeat(33))).toBeNull();
    expect(
      stripSensitiveQueryState("?mode=safe&ref=sk-proj-0123456789abcdefghijklmnopqrstuvwxyz"),
    ).toBe("mode=safe");
  });

  test("the analytics API itself fails closed on sensitive URL state", () => {
    installMockBrowser({
      url: "https://example.test/wizard/run-installer?mode=safe&ip=2001%3Adb8%3A%3A7",
    });
    expect(isAnalyticsPrivacyAllowed()).toBe(false);

    installMockBrowser({
      url: "https://example.test/get-started?mode=safe&ref=v0.7.0",
    });
    expect(isAnalyticsPrivacyAllowed()).toBe(true);

    installMockBrowser({
      url: "https://example.test/wizard/run-installer?mode=safe&ref=v0.7.0",
    });
    expect(isAnalyticsPrivacyAllowed()).toBe(false);

    disableAnalyticsForDocument();
    expect(isAnalyticsPrivacyAllowed()).toBe(false);
  });

  test("analytics readiness stays off through hydration until a boundary is installed", () => {
    installMockBrowser({ url: "https://example.test/get-started?mode=safe" });
    expect(getAnalyticsPrivacyBoundaryServerSnapshot()).toBe(false);
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(false);
    const snapshots: boolean[] = [];
    const unsubscribe = subscribeAnalyticsPrivacyBoundary(() => {
      snapshots.push(getAnalyticsPrivacyBoundarySnapshot());
    });
    const releaseFirst = registerAnalyticsPrivacyBoundary();
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(true);
    expect(getAnalyticsPrivacyBoundaryServerSnapshot()).toBe(false);
    const releaseSecond = registerAnalyticsPrivacyBoundary();
    releaseFirst();
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(true);
    releaseFirst();
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(true);
    releaseSecond();
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(false);
    expect(snapshots).toEqual([true, true, true, false]);
    unsubscribe();
  });

  test("taint immediately notifies analytics consumers and cannot be cleared by remounting", () => {
    installMockBrowser({ url: "https://example.test/get-started" });
    const snapshots: boolean[] = [];
    const unsubscribe = subscribeAnalyticsPrivacyBoundary(() => {
      snapshots.push(getAnalyticsPrivacyBoundarySnapshot());
    });
    const release = registerAnalyticsPrivacyBoundary();
    disableAnalyticsForDocument();
    expect(snapshots).toEqual([true, false]);
    release();
    const releaseRemount = registerAnalyticsPrivacyBoundary();
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(false);
    unsubscribe();
    const notificationCount = snapshots.length;
    releaseRemount();
    expect(snapshots.length).toBe(notificationCount);
  });

  test("an installed boundary cannot admit a private document or enable another window", () => {
    installMockBrowser({ url: "https://example.test/wizard/run-installer" });
    const releasePrivate = registerAnalyticsPrivacyBoundary();
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(false);
    installMockBrowser({ url: "https://example.test/get-started" });
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(false);
    releasePrivate();
    const releasePublic = registerAnalyticsPrivacyBoundary();
    expect(getAnalyticsPrivacyBoundarySnapshot()).toBe(true);
    releasePublic();
  });

  test("explicit planner writes cancel stale hydration before it can overwrite a draft", async () => {
    const oldSelection: VPSReadinessSelection = {
      providerId: "contabo", planName: "Cloud VPS 16", ubuntuVersion: "25.10",
      region: "us", targetAgents: 10, workloadId: "standard",
    };
    const chosenSelection: VPSReadinessSelection = { ...oldSelection, ubuntuVersion: "26.04", targetAgents: 15 };
    // Same real QueryClient protocol with and without the repair: the old
    // uncancelled initial query must visibly overwrite the cache as a control.
    for (const cancelHydration of [false, true]) {
      installMockBrowser({ url: "https://example.test/wizard/rent-vps" });
      const client = new QueryClient({ defaultOptions: { queries: { retry: false, gcTime: Infinity } } });
      let finishOld: ((value: VPSReadinessSelection) => void) | undefined;
      const pending = client.fetchQuery({
        queryKey: userPreferencesKeys.vpsReadinessSelection,
        queryFn: () => new Promise<VPSReadinessSelection>((resolve) => { finishOld = resolve; }),
      });
      // Cancellation is the expected negative outcome for the old request.
      const settled = pending.catch(() => undefined);
      expect(finishOld).toBeDefined();
      if (cancelHydration) {
        await updateVPSReadinessQuery(client, chosenSelection);
      } else {
        expect(setVPSReadinessSelection(chosenSelection)).toBe(true);
        client.setQueryData(userPreferencesKeys.vpsReadinessSelection, chosenSelection);
      }
      finishOld!(oldSelection);
      await settled;
      await Promise.resolve();
      expect(client.getQueryData(userPreferencesKeys.vpsReadinessSelection)).toEqual(
        cancelHydration ? chosenSelection : oldSelection,
      );
      expect(getVPSReadinessSelection()).toEqual(chosenSelection);
      client.clear();
    }
  });

  test("planner query writes remain visible when durable storage is unavailable", async () => {
    installMockBrowser({ url: "https://example.test/wizard/rent-vps", failSetItemForKey: VPS_READINESS_SELECTION_KEY });
    const client = new QueryClient({ defaultOptions: { queries: { gcTime: Infinity } } });
    const selection: VPSReadinessSelection = {
      providerId: "contabo", planName: "Cloud VPS 16", ubuntuVersion: "24.04",
      region: "us", targetAgents: 15, workloadId: "standard",
    };
    await updateVPSReadinessQuery(client, selection);
    expect(client.getQueryData(userPreferencesKeys.vpsReadinessSelection)).toEqual(selection);
    expect(getVPSReadinessSelection()).toEqual(selection);
    client.clear();
  });

  test.skipIf(!GA_MEASUREMENT_ID)("server analytics waits for the boundary and sends a cancellable public request", async () => {
    installMockBrowser({ url: "https://example.test/" });
    const originalFetch = globalThis.fetch;
    const requests: RequestInit[] = [];
    let release: (() => void) | undefined;
    try {
      globalThis.fetch = (async (_input, init) => {
        requests.push(init ?? {});
        return new Response(null, { status: 204 });
      }) as typeof fetch;
      const params = { conversion_type: "wizard_start", conversion_value: 0 } as const;
      await sendServerEvent("conversion", params);
      expect(requests).toHaveLength(0);
      release = registerAnalyticsPrivacyBoundary();
      await sendServerEvent("conversion", params);
      expect(requests).toHaveLength(1);
      expect(requests[0].signal).toBeInstanceOf(AbortSignal);
      disableAnalyticsForDocument();
      await sendServerEvent("conversion", params);
      expect(requests).toHaveLength(1);
    } finally {
      globalThis.fetch = originalFetch;
      release?.();
    }
  });

  test("analytics admission fails closed on sensitive referrer state", () => {
    expect(
      analyticsContextContainsSensitiveState(
        "?mode=safe",
        "https://example.test/wizard?ip=203.0.113.42",
      ),
    ).toBe(true);
    expect(
      analyticsContextContainsSensitiveState("?mode=safe", "https://203.0.113.42/wizard"),
    ).toBe(true);
    expect(
      analyticsContextContainsSensitiveState(
        "?mode=safe",
        "https://docs.example.test/guide?utm_source=search",
      ),
    ).toBe(false);
    expect(
      analyticsContextContainsSensitiveState("?mode=safe", "", "https://203.0.113.42/get-started"),
    ).toBe(true);
    expect(
      analyticsContextContainsSensitiveState("?mode=safe", "", "https://[2001:db8::7]/get-started"),
    ).toBe(true);
  });

  test("a visit from an Android app counts, unless its address holds something sensitive", () => {
    const gmail = "android-app://com.google.android.gm/";
    expect(analyticsContextContainsSensitiveState("", gmail)).toBe(false);
    expect(sanitizeAnalyticsReferrer(gmail)).toEqual({
      referrer: "android-app://com.google.android.gm",
      domain: "com.google.android.gm",
    });
    for (const referrer of [
      `${gmail}https/example.test/203.0.113.42`,
      `${gmail}?token=secret`,
      "ios-app://123/",
    ]) {
      expect(analyticsContextContainsSensitiveState("", referrer), referrer).toBe(true);
      expect(sanitizeAnalyticsReferrer(referrer), referrer).toEqual({ referrer: "", domain: "" });
    }
  });

  test("analytics admission honors every supported global privacy signal", () => {
    installMockBrowser({
      globalPrivacyControl: true,
      url: "https://example.test/get-started?mode=safe",
    });
    expect(isAnalyticsPrivacyAllowed()).toBe(false);

    installMockBrowser({
      navigatorDoNotTrack: "1",
      url: "https://example.test/get-started?mode=safe",
    });
    expect(isAnalyticsPrivacyAllowed()).toBe(false);

    installMockBrowser({
      windowDoNotTrack: "1",
      url: "https://example.test/get-started?mode=safe",
    });
    expect(isAnalyticsPrivacyAllowed()).toBe(false);
  });

  test("full URL privacy checks cover host, userinfo, path, hash, and encoding", () => {
    expect(urlContainsSensitiveState("https://example.test/learn#pricing")).toBe(false);
    expect(urlContainsSensitiveState("https://user:pass@example.test/learn")).toBe(true);
    expect(urlContainsSensitiveState("https://example.test/learn/203.0.113.7")).toBe(true);
    expect(urlContainsSensitiveState("https://example.test/learn#token=secret")).toBe(true);
    expect(urlContainsSensitiveState("https://example.test/learn#password=hunter2")).toBe(true);
    expect(urlContainsSensitiveState("https://example.test/learn#foo=bar&token=secret")).toBe(true);
    expect(urlContainsSensitiveState("https://example.test/learn#foo?access_token=secret")).toBe(
      true,
    );
    expect(urlContainsSensitiveState("https://example.test/token/secret")).toBe(true);
    expect(urlContainsSensitiveState("https://example.test/docs/code/examples")).toBe(false);
    expect(
      urlContainsSensitiveState(
        "https://example.test/callback/0123456789abcdef0123456789abcdef01234567",
      ),
    ).toBe(true);
    expect(urlContainsSensitiveState(`https://example.test/learn#sk-proj-${"a".repeat(32)}`)).toBe(
      true,
    );
    expect(urlContainsSensitiveState(`https://example.test/learn/sk-proj-${"a".repeat(32)}`)).toBe(
      true,
    );
    const encodedToken = `sk-proj-${"%61".repeat(32)}`;
    expect(urlContainsSensitiveState(`https://example.test/learn/${encodedToken}`)).toBe(true);
    expect(
      urlContainsSensitiveState(`https://example.test/learn/${encodeURIComponent(encodedToken)}`),
    ).toBe(true);
    expect(urlContainsSensitiveState("https://example.test/learn/hello%2520world")).toBe(false);
    expect(urlContainsSensitiveState("https://example.test/learn#%E0%A4%A")).toBe(true);
  });

  test("history destinations are sanitized before vendor scripts can observe them", () => {
    expect(
      sanitizeSensitiveNavigationUrl(
        "/wizard/run-installer?mode=safe&ip=203.0.113.42#run",
        "https://example.test/get-started?utm_source=docs",
      ),
    ).toBe("https://example.test/wizard/run-installer?mode=safe#run");
    expect(
      sanitizeSensitiveNavigationUrl(
        "https://other.example/wizard?ip=203.0.113.42",
        "https://example.test/get-started",
      ),
    ).toBe("https://other.example/wizard?ip=203.0.113.42");
    expect(
      sanitizeSensitiveNavigationUrl(
        "/learn/203.0.113.42?mode=safe#pricing",
        "https://example.test/get-started",
      ),
    ).toBe("https://example.test/?mode=safe#pricing");
    expect(
      sanitizeSensitiveNavigationUrl(
        `/learn?mode=safe#sk-proj-${"a".repeat(32)}`,
        "https://example.test/get-started",
      ),
    ).toBe("https://example.test/learn?mode=safe");
    expect(
      sanitizeSensitiveNavigationUrl(
        "https://user:pass@example.test/learn?mode=safe",
        "https://example.test/get-started",
      ),
    ).toBe("https://example.test/learn?mode=safe");
    let coercions = 0;
    const statefulDestination = {
      toString() {
        coercions += 1;
        return coercions === 1
          ? "/get-started?mode=safe"
          : "/get-started?token=second-coercion-secret";
      },
    };
    expect(
      sanitizeSensitiveNavigationUrl(
        statefulDestination as unknown as URL,
        "https://example.test/get-started",
      ),
    ).toBe("/get-started?mode=safe");
    expect(coercions).toBe(1);
    let primitiveCoercions = 0;
    const primitiveDestination = {
      [Symbol.toPrimitive](hint: string) {
        primitiveCoercions += 1;
        expect(hint).toBe("string");
        return "/get-started?mode=vibe";
      },
      toString() {
        throw new Error("native string coercion must prefer Symbol.toPrimitive");
      },
    };
    expect(
      sanitizeSensitiveNavigationUrl(
        primitiveDestination as unknown as URL,
        "https://example.test/get-started",
      ),
    ).toBe("/get-started?mode=vibe");
    expect(primitiveCoercions).toBe(1);
    expect(() =>
      sanitizeSensitiveNavigationUrl(
        {
          [Symbol.toPrimitive]() {
            throw new Error("coercion failed");
          },
        } as unknown as URL,
        "https://example.test/get-started",
      ),
    ).toThrow("coercion failed");
    expect(() =>
      sanitizeSensitiveNavigationUrl(
        Symbol("destination") as unknown as URL,
        "https://example.test/get-started",
      ),
    ).toThrow("History URL cannot be a Symbol");
    expect(
      sanitizeSensitiveNavigationUrl(null, "https://example.test/get-started?token=secret"),
    ).toBe("https://example.test/get-started");
    expect(
      sanitizeSensitiveNavigationUrl(undefined, "https://example.test/get-started?mode=safe"),
    ).toBeUndefined();
    expect(isPrivateWizardPath("/wizard/run-installer")).toBe(true);
    expect(isPrivateWizardPath("/learn/commands")).toBe(false);
  });

  test("click IDs leave the address without marking the visit as sensitive", () => {
    const href =
      "https://example.test/omarchy?fbclid=IwAR0123456789abcdefABCDEF0123456789&utm_source=fb&gclid=Cj0KCQiA&gad_source=1#install";
    expect(inspectSensitiveNavigationUrl(href, href)).toEqual({
      value: "https://example.test/omarchy?utm_source=fb#install",
      sensitiveStateDetected: false,
      sensitiveStateRemoved: false,
    });
    const onlyIds = "https://example.test/?gclid=a&fbclid=b";
    expect(sanitizeSensitiveNavigationUrl(onlyIds, onlyIds)).toBe("https://example.test/");

    // Whatever comes along with one is judged as before.
    const withToken = "https://example.test/?fbclid=a&token=secret";
    expect(inspectSensitiveNavigationUrl(withToken, withToken)).toEqual({
      value: "https://example.test/",
      sensitiveStateDetected: true,
      sensitiveStateRemoved: true,
    });
    expect(queryContainsSensitiveState("?notfbclid=a")).toBe(true);

    expect(removeClickIds("?mode=safe&utm_term=a+b%20c")).toBe("?mode=safe&utm_term=a+b%20c");
    expect(removeClickIds("fbclid=a&os=mac")).toBe("os=mac");
    expect(removeClickIds("?fbclid")).toBe("");
  });

  test("the debug info to share says there is an address, not which", () => {
    installMockBrowser({ url: "https://example.test/wizard/ssh-connect" });
    expect(getDebugInfo(6)).toContain("VPS IP: not entered");
    expect(setVPSIP("203.0.113.42")).toBe(true);
    expect(getDebugInfo(6)).toContain("VPS IP: entered");
    expect(getDebugInfo(6)).not.toContain("203.0.113.42");
  });

  test("vendor events require both queued and live URLs to be public and safe", () => {
    expect(
      vendorEventIsPrivacySafe(
        "https://example.test/get-started?ip=203.0.113.42",
        "https://example.test/get-started?mode=safe",
      ),
    ).toBe(false);
    expect(
      vendorEventIsPrivacySafe(
        "https://example.test/get-started?mode=safe",
        "https://example.test/get-started?token=secret",
      ),
    ).toBe(false);
    expect(
      vendorEventIsPrivacySafe(
        "https://example.test/get-started?mode=safe",
        "https://example.test/get-started?utm_source=docs",
      ),
    ).toBe(true);
    expect(
      vendorEventIsPrivacySafe(
        "https://example.test/wizard/run-installer?mode=safe",
        "https://example.test/get-started",
      ),
    ).toBe(false);
  });

  test("navigation merging projects both URLs and preserves explicit state and hash", () => {
    installMockBrowser({
      url: "https://example.test/wizard/accounts?mode=vibe&utm_source=docs&ip=203.0.113.7",
    });

    expect(
      withCurrentSearch(
        "/wizard/windows-terminal-setup?from=verify-key-connection&mode=safe#pricing",
      ),
    ).toBe(
      "/wizard/windows-terminal-setup?utm_source=docs&from=verify-key-connection&mode=safe#pricing",
    );
    expect(withCurrentSearch("/wizard/accounts?ip=203.0.113.7#pricing")).toBe(
      "/wizard/accounts?mode=vibe&utm_source=docs#pricing",
    );
  });

  test("analytics referrers retain acquisition origin without query or path state", () => {
    expect(
      sanitizeAnalyticsReferrer(
        "https://example.test/wizard/run-installer?ip=2001%3Adb8%3A%3A7#secret",
      ),
    ).toEqual({
      referrer: "",
      domain: "",
    });
    expect(sanitizeAnalyticsReferrer("https://docs.example.test/guide?utm_source=search")).toEqual({
      referrer: "https://docs.example.test",
      domain: "docs.example.test",
    });
    expect(sanitizeAnalyticsReferrer("http://localhost:3000/learn").referrer).toBe("http://localhost:3000");
    expect(sanitizeAnalyticsReferrer("javascript:alert(1)")).toEqual({ referrer: "", domain: "" });
    expect(sanitizeAnalyticsReferrer("https://203.0.113.7/private?token=secret")).toEqual({
      referrer: "",
      domain: "",
    });
    expect(sanitizeAnalyticsReferrer("https://[2001:db8::7]/private")).toEqual({
      referrer: "",
      domain: "",
    });
  });

  test("command-copy analytics retain measurements but never command bytes", () => {
    const command = "ssh -i ~/.ssh/acfs_ed25519 ubuntu@203.0.113.42";
    const properties = commandCopyAnalyticsProperties(command);

    expect(properties).toEqual({ command_length: command.length });
    expect(JSON.stringify(properties)).not.toContain("203.0.113.42");
    expect(JSON.stringify(properties)).not.toContain("ssh");
  });

  test("analytics sinks reject poisoned payloads but accept minted identifiers", () => {
    const token = `sk-proj-${"a".repeat(32)}`;
    expect(analyticsPayloadIsPrivacySafe({ source: "203.0.113.42" })).toBe(false);
    expect(analyticsPayloadIsPrivacySafe({ nested: { campaign: token } })).toBe(false);
    expect(analyticsPayloadIsPrivacySafe({ token: "even-low-entropy" })).toBe(false); // ubs:ignore[js.security.hardcoded-secrets] Deliberately nonsensitive value proves token field names are rejected regardless of entropy.
    expect(
      analyticsPayloadIsPrivacySafe({
        user_id: "user_1787576346000_abc123xyz",
        funnel_id: "lesson_funnel_1787576346000_abc123xyz",
        source: "docs",
        landing_page: "/learn",
      }),
    ).toBe(true);
  });

  test("poisoned persistent analytics identities are regenerated or rejected", () => {
    const browser = installMockBrowser({
      initialValues: {
        acfs_user_id: "203.0.113.42",
        acfs_funnel_data: JSON.stringify({
          sessionId: "funnel_1787576346000_abc123xyz",
          startedAt: new Date().toISOString(),
          currentStep: 1,
          maxStepReached: 1,
          stepTimestamps: { 1: { entered: new Date().toISOString() } },
          completedSteps: [],
          source: "203.0.113.42",
          medium: "none",
          campaign: "none",
        }),
        acfs_lesson_funnel_data: JSON.stringify({
          sessionId: `sk-proj-${"a".repeat(32)}`,
          startedAt: new Date().toISOString(),
          currentLesson: 0,
          maxLessonReached: 0,
          lessonTimestamps: {},
          completedLessons: [],
          source: "direct",
          medium: "none",
          campaign: "none",
        }),
      },
      url: "https://example.test/learn",
    });

    const userId = getOrCreateUserId();
    expect(userId).toMatch(/^user_\d{10,16}_[a-z0-9]{6,16}$/);
    expect(userId).not.toContain("203.0.113.42");
    expect(browser.getStoredValue("acfs_user_id")).toBe(userId);
    expect(getFunnelData()).toBeNull();
    expect(getLessonFunnelData()).toBeNull();
  });

  test("VPS IP uses memory without leaking into the URL when localStorage is blocked", () => {
    const browser = installMockBrowser({
      failSetItemForKey: VPS_IP_TEST_KEY,
      url: "https://example.test/wizard/create-vps?os=mac",
    });

    expect(setVPSIP("10.0.0.50")).toBe(true);
    expect(browser.getStoredValue(VPS_IP_TEST_KEY)).toBeNull();
    expect(new URL(browser.getCurrentUrl() ?? "").searchParams.get("ip")).toBeNull();
    expect(getVPSIP()).toBe("10.0.0.50");
    expect(browser.dispatchCalls).toHaveLength(1);
  });

  test("VPS IP setter reports failure when a sensitive URL cannot be scrubbed", () => {
    const browser = installMockBrowser({
      failReplaceState: true,
      initialValues: { [VPS_IP_TEST_KEY]: "192.0.2.10" },
      url: "https://example.test/wizard/create-vps?ip=203.0.113.7",
    });

    expect(setVPSIP("10.0.0.50")).toBe(false);
    expect(browser.getStoredValue(VPS_IP_TEST_KEY)).toBe("192.0.2.10");
    expect(browser.dispatchCalls).toHaveLength(0);
  });

  test("a fresh in-memory VPS IP overrides stale durable state after a failed write", () => {
    const browser = installMockBrowser({
      failSetItemForKey: VPS_IP_TEST_KEY,
      initialValues: {
        [VPS_IP_TEST_KEY]: "192.0.2.10",
      },
      url: "https://example.test/wizard/create-vps",
    });

    expect(getVPSIP()).toBe("192.0.2.10");
    expect(setVPSIP("2001:db8::50")).toBe(true);
    expect(browser.getStoredValue(VPS_IP_TEST_KEY)).toBe("192.0.2.10");
    expect(getVPSIP()).toBe("2001:db8::50");
  });

  test("ACFS ref persistence rejects invalid refs without clearing the saved ref", () => {
    const browser = installMockBrowser({
      initialValues: {
        [ACFS_REF_KEY]: "v1.2.3",
      },
    });

    expect(getACFSRef()).toBe("v1.2.3");
    expect(setACFSRef("bad ref")).toBe(false);
    expect(getACFSRef()).toBe("v1.2.3");
    expect(browser.getStoredValue(ACFS_REF_KEY)).toBe("v1.2.3");
    expect(browser.dispatchCalls).toHaveLength(0);

    expect(setACFSRef(null)).toBe(true);
    expect(getACFSRef()).toBeNull();
    expect(browser.getStoredValue(ACFS_REF_KEY)).toBe("");
    expect(browser.dispatchCalls).toHaveLength(1);
  });

  test("ACFS refs reject credential-shaped state while preserving public pins", () => { // ubs:ignore[js.security.hardcoded-secrets] Test title contains no secret; the test body remains scanned.
    const token = "hvs.0123456789abcdefghijklmnopqrstuvwxyz"; // ubs:ignore[js.security.hardcoded-secrets] Public fabricated alphabet/number fixture, never a Vault-issued credential.
    const commit = "0123456789abcdef0123456789abcdef01234567";
    const browser = installMockBrowser({
      initialValues: { [ACFS_REF_KEY]: "feature/new-tool" },
      url: `https://example.test/wizard/run-installer?ref=${encodeURIComponent(token)}`,
    });

    expect(getACFSRef()).toBe("feature/new-tool");
    expect(setACFSRef(token)).toBe(false);
    expect(browser.getStoredValue(ACFS_REF_KEY)).toBe("feature/new-tool");
    expect(normalizeGitRef("glpat-0123456789abcdefghijklmnop")).toBeNull();
    expect(normalizeGitRef(`npm_${"a".repeat(36)}`)).toBeNull();
    expect(normalizeGitRef("sbp_0123456789abcdefghijklmnop")).toBeNull();
    expect(normalizeGitRef("AIza0123456789abcdefghijklmnopqrstuv")).toBeNull();
    expect(normalizeGitRef("F1a9B2c8D4e7G6h3J5k0L9m8N7p6Q5r4S3t2U1v0")).toBeNull();
    expect(normalizeGitRef("feature/F1a9B2c8D4e7G6h3J5k0L9m8N7p6Q5r4S3t2U1v0")).toBeNull();
    expect(normalizeGitRef(commit)).toBe(commit);
    expect(normalizeGitRef("feature/new-tool")).toBe("feature/new-tool");
  });

  test("SSH username persistence rejects root as an ACFS target user", () => {
    expect(normalizeSSHUsername("root")).toBeNull();

    const queryBrowser = installMockBrowser({
      url: "https://example.test/wizard/run-installer?user=root",
    });
    expect(getSSHUsername()).toBe("ubuntu");
    expect(queryBrowser.dispatchCalls).toHaveLength(0);

    const storedBrowser = installMockBrowser({
      initialValues: {
        [SSH_USERNAME_TEST_KEY]: "root",
      },
      url: "https://example.test/wizard/run-installer",
    });
    expect(getSSHUsername()).toBe("ubuntu");
    expect(setSSHUsername("root")).toBe(false);
    expect(storedBrowser.getStoredValue(SSH_USERNAME_TEST_KEY)).toBe("root");
    expect(storedBrowser.dispatchCalls).toHaveLength(0);
  });
});

describe("shared installation reconstruction", () => {
  for (const profile of ["full", "minimal", "agents-only", "cloud-only", "stack-only"] as const) {
    for (const ref of [null, "release/reviewed"]) {
      test("preserves " + profile + " with " + (ref ?? "no pin") + " over unrelated saved choices", () => {
        const sender = {
          ip: "203.0.113.42", os: "linux" as const, username: "ubuntu",
          mode: "safe" as const, ref, moduleSelection: { profile },
        };
        installMockBrowser({ url: "https://example.test/wizard/run-installer?utm_source=sender" });
        const shared = buildShareURL(sender);
        const initialValues = {
          [SSH_USERNAME_TEST_KEY]: "old-user",
          [ACFS_REF_KEY]: "release/old",
          "agent-flywheel-module-profile": "cloud-only",
          "agent-flywheel-install-mode": "vibe",
          [WIZARD_SETUP_PROFILE_KEY]: JSON.stringify(profile),
          [VPS_IP_TEST_KEY]: "203.0.113.99",
        };
        const browser = installMockBrowser({ initialValues, url: shared });
        const expected = buildInstallCommand(sender.mode, sender.ref, sender.username, sender.moduleSelection);
        const received = () => buildInstallCommand(
          getInstallMode(), getACFSRef(), getSSHUsername(), getSavedModuleSelection(),
        );
        expect(received()).toBe(expected);
        expect(getSavedModuleSelection()).toEqual({ profile });
        expect(getVPSIP()).toBe("203.0.113.99");
        for (const [key, value] of Object.entries(initialValues)) {
          expect(browser.getStoredValue(key)).toBe(value);
        }
        expect(shared).not.toContain(sender.ip);
        expect(shared).not.toContain("utm_source");

        const next = withCurrentSearch("/wizard/status-check");
        expect(new URL(next, shared).searchParams.get("setup")).toBe("none");
        expect(new URL(next, shared).searchParams.get("ref")).toBe(ref ?? "");
        installMockBrowser({ initialValues, url: new URL(next, shared).toString() });
        expect(received()).toBe(expected);
        expect(getSavedModuleSelection()).toEqual({ profile });
      });
    }
  }

  test("navigation permits only a setup withdrawal, never a URL-granted opt-in", () => {
    const shared = "os=linux&user=ubuntu&mode=safe&profile=cloud-only&ref=&setup=none";
    expect(queryContainsSensitiveState("?" + shared)).toBe(false);
    expect(stripSensitiveQueryState("?" + shared)).toBe(shared);
    for (const value of ["true", "1", "cloud-only", "full", ""]) {
      expect(queryContainsSensitiveState("?setup=" + value)).toBe(true);
      expect(stripSensitiveQueryState("?setup=" + value)).toBe("");
      installMockBrowser({
        url: "https://example.test/wizard/run-installer?profile=cloud-only&setup=" + value,
      });
      expect(getSavedModuleSelection()).toEqual({ profile: "cloud-only" });
    }
  });
});
