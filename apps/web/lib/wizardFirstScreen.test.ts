import { afterEach, describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { TEAM_PROFILE_SESSION_KEY } from "./teamProfileImport";
import { getUserOS, OS_KEY } from "./userOS";
import {
  CREATE_VPS_CHECKLIST_KEY,
  getCreateVPSChecklist,
  getSSHUsername,
  getVPSIP,
  SSH_USERNAME_KEY,
  VPS_IP_KEY,
} from "./userPreferences";
import { WIZARD_HOLD_ATTRIBUTE, wizardHoldScript } from "./wizardFirstScreen";
import { canAccessWizardStep, COMPLETED_STEPS_KEY, getCompletedSteps } from "./wizardProgress";
import { WIZARD_FORWARD_AT_FIRST, WIZARD_STEPS } from "./wizardSteps";

const originalWindow = globalThis.window;
const originalLocalStorage = globalThis.localStorage;

/** Another test file may have left these read-only, so they can't just be assigned. */
function setGlobals(window: unknown, localStorage: unknown) {
  Object.defineProperty(globalThis, "window", { configurable: true, value: window });
  Object.defineProperty(globalThis, "localStorage", { configurable: true, value: localStorage });
}

afterEach(() => setGlobals(originalWindow, originalLocalStorage));

function storage(values: Record<string, string>): Storage {
  const map = new Map(Object.entries(values));
  return {
    getItem: (key: string) => map.get(key) ?? null,
    setItem: (key: string, value: string) => void map.set(key, value),
    removeItem: (key: string) => void map.delete(key),
    clear: () => map.clear(),
    key: (index: number) => [...map.keys()][index] ?? null,
    get length() {
      return map.size;
    },
  };
}

interface Visitor {
  saved: Record<string, string>;
  session?: Record<string, string>;
  search?: string;
}

function held(step: number, { saved, session = {}, search = "" }: Visitor, optional = false) {
  const attributes: string[] = [];
  new Function("localStorage", "sessionStorage", "location", "document", wizardHoldScript(step, optional))(
    storage(saved),
    storage(session),
    { search },
    { documentElement: { setAttribute: (name: string) => attributes.push(name) } },
  );
  return attributes.includes(WIZARD_HOLD_ATTRIBUTE);
}

/** The rules of the layout and the pages, on their own readers of the same storage. */
function keepsStandardStep(step: number, { saved, search = "" }: Visitor) {
  const localStorage = storage(saved);
  const window = {
    localStorage,
    location: { search, href: `https://example.test/wizard/x${search}` },
    addEventListener() {},
    removeEventListener() {},
    dispatchEvent: () => true,
  };
  setGlobals(window, localStorage);
  const os = getUserOS();
  const ip = getVPSIP();
  const done = new Set(getCompletedSteps());
  if (os !== null) done.add(1);
  if (ip !== null) for (let implied = 1; implied <= 5; implied += 1) done.add(implied);
  if (!canAccessWizardStep([...done], step)) return false;
  if ([2, 3, 6].includes(step) && os === null) return false;
  if (step === 2 && os === "linux") return false;
  if ([6, 9, 10, 11, 12, 13].includes(step) && ip === null) return false;
  if (step >= 5 && getCreateVPSChecklist().includes("existing-vps")) return false;
  return step !== 10 || getSSHUsername() === "ubuntu";
}

describe("the wizard step in the server's HTML", () => {
  test("shows exactly when the visitor stays on that step's standard version", () => {
    const upTo = (count: number) => JSON.stringify(Array.from({ length: count }, (_, i) => i + 1));
    const all = [undefined, "[]", upTo(1), upTo(4), upTo(6), "[1,2,4,5,6,7,8]", upTo(8), upTo(12)];
    let shown = 0;
    let checked = 0;
    for (const steps of all) {
      for (const os of [undefined, "mac", "windows", "linux", "beos"]) {
        for (const ip of [undefined, "203.0.113.7"]) {
          for (const checklist of [undefined, '["ubuntu","region"]', '["existing-vps","existing-24.04"]']) {
            for (const username of [undefined, "ubuntu", "dev"]) {
              for (const search of ["", "?os=linux", "?user=ops"]) {
                const saved: Record<string, string> = {};
                if (steps) saved[COMPLETED_STEPS_KEY] = steps;
                if (os) saved[OS_KEY] = os;
                if (ip) saved[VPS_IP_KEY] = ip;
                if (checklist) saved[CREATE_VPS_CHECKLIST_KEY] = checklist;
                if (username) saved[SSH_USERNAME_KEY] = username;
                const visitor = { saved, search };
                for (const { id } of WIZARD_STEPS) {
                  const stays = keepsStandardStep(id, visitor);
                  if (held(id, visitor) === stays) {
                    throw new Error(`step ${id}: stays ${stays}, ${JSON.stringify(visitor)}`);
                  }
                  checked += 1;
                  if (stays) shown += 1;
                }
              }
            }
          }
        }
      }
    }
    expect(checked).toBeGreaterThan(20_000);
    expect(shown).toBeGreaterThan(1_000);
  });

  test("a pending team review hides every step, the first one too", () => {
    const session = { [TEAM_PROFILE_SESSION_KEY]: "pending" };
    const saved = { [VPS_IP_KEY]: "203.0.113.7", [OS_KEY]: "mac" };
    expect(held(1, { saved })).toBe(false);
    expect(held(4, { saved })).toBe(false);
    expect(held(1, { saved, session })).toBe(true);
    expect(held(4, { saved, session })).toBe(true);
  });

  test("the optional Windows guide needs only the server's address", () => {
    expect(held(11, { saved: {} }, true)).toBe(true);
    expect(held(11, { saved: { [VPS_IP_KEY]: "203.0.113.7" } }, true)).toBe(false);
  });

  test("unreadable storage keeps only step 1", () => {
    for (const { id } of WIZARD_STEPS) {
      let hidden = false;
      const blocked = {
        getItem() {
          throw new Error("SecurityError");
        },
      };
      new Function("localStorage", "sessionStorage", "location", "document", wizardHoldScript(id))(
        blocked,
        blocked,
        { search: "" },
        { documentElement: { setAttribute: () => (hidden = true) } },
      );
      expect(hidden).toBe(id > 1);
    }
  });

  test("the dock says what each page registers", () => {
    for (const { id, slug } of WIZARD_STEPS.slice(0, -1)) {
      const source = readFileSync(new URL(`../app/wizard/${slug}/page.tsx`, import.meta.url), "utf8");
      const registered = source.match(/useWizardForwardNav\(\{([\s\S]*?)\n {2}\}\)/)?.[1] ?? "";
      const { label } = WIZARD_FORWARD_AT_FIRST[id];
      if (id === 10) {
        expect(registered).toContain("label: forwardLabel");
        expect(source.match(/const forwardLabel = (.*);/)?.[1]).toBe(
          '`I\'m connected as ${sshUsername.trim() || "ubuntu"}`',
        );
      } else {
        expect(registered).toMatch(/\blabel: /);
        expect(registered).toContain(`"${label}"`);
      }
    }
  });
});
