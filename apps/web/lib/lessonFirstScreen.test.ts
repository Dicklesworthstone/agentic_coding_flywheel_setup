import { afterEach, describe, expect, test } from "bun:test";
import {
  ALL_DONE,
  LEARN_FIRST_SCREEN_SCRIPT,
  LESSON_DONE_ATTRIBUTE,
  LESSONS_BEGUN_ATTRIBUTE,
  lessonFirstScreenScript,
  SERVER_READY_ATTRIBUTE,
  START_LABELS,
} from "./lessonFirstScreen";
import { COMPLETED_LESSONS_KEY, getCompletedLessons, getNextUncompletedLesson } from "./lessonProgress";
import { LESSONS } from "./lessons";
import { COMPLETED_STEPS_KEY, getCompletedSteps } from "./wizardProgress";
import { TOTAL_STEPS } from "./wizardStepList";

const originalWindow = globalThis.window;
const originalLocalStorage = globalThis.localStorage;

/** Another test file may have left these read-only, so they can't just be assigned. */
function setGlobals(window: unknown, localStorage: unknown) {
  Object.defineProperty(globalThis, "window", { configurable: true, value: window });
  Object.defineProperty(globalThis, "localStorage", { configurable: true, value: localStorage });
}

afterEach(() => setGlobals(originalWindow, originalLocalStorage));

const reader = (values: Record<string, string>) => ({ getItem: (key: string) => values[key] ?? null });

function run(lesson: number, localStorage: unknown, search = "") {
  const set: string[] = [];
  new Function("localStorage", "location", "document", lessonFirstScreenScript(lesson))(
    localStorage,
    { search },
    { documentElement: { setAttribute: (name: string) => set.push(name) } },
  );
  return { serverReady: set.includes(SERVER_READY_ATTRIBUTE), lessonDone: set.includes(LESSON_DONE_ATTRIBUTE) };
}

const everyStep = Array.from({ length: TOTAL_STEPS }, (_, i) => i + 1);

describe("a lesson before the first paint", () => {
  test("agrees with what React reads a moment later", () => {
    const steps = [undefined, [], [1, 2, 3], everyStep, everyStep.slice(1), [...everyStep].reverse(), [...everyStep, 99], "x", null, { 1: 1 }];
    const lessons = [undefined, [], [0], [4], [0, 4], ["4"], "x", null];
    for (const step of steps) for (const lesson of lessons) {
      const saved: Record<string, string> = {};
      if (step !== undefined) saved[COMPLETED_STEPS_KEY] = JSON.stringify(step);
      if (lesson !== undefined) saved[COMPLETED_LESSONS_KEY] = JSON.stringify(lesson);
      const localStorage = reader(saved);
      setGlobals({ localStorage, location: { search: "", href: "https://example.test/learn/x" } }, localStorage);
      expect(run(4, localStorage)).toEqual({
        serverReady: getCompletedSteps().length === TOTAL_STEPS,
        lessonDone: getCompletedLessons().includes(4),
      });
    }
  });

  test("knows on /learn whether a lesson is done, and which one is next", () => {
    const all = LESSONS.map(({ id }) => id);
    const blocked = { getItem: () => { throw new Error("blocked"); } };
    for (const lesson of [undefined, [], [0], [0, 1, 2], [4, 7], [999], ["4"], "x", null, all, all.slice(1), [...all, 999], blocked]) {
      const localStorage = lesson === blocked ? blocked : reader(lesson === undefined ? {} : { [COMPLETED_LESSONS_KEY]: JSON.stringify(lesson) });
      setGlobals({ localStorage, location: { search: "", href: "https://example.test/learn" } }, localStorage);
      const set = new Set<string>();
      const styles: Record<string, string> = {};
      new Function("localStorage", "document", LEARN_FIRST_SCREEN_SCRIPT)(localStorage, {
        documentElement: {
          setAttribute: (name: string) => set.add(name),
          style: { setProperty: (name: string, value: string) => (styles[name] = value) },
        },
      });
      const done = getCompletedLessons();
      const next = getNextUncompletedLesson(done);
      expect([...set]).toEqual(done.length > 0 ? [LESSONS_BEGUN_ATTRIBUTE] : []);
      expect(styles).toEqual({
        "--start-button": JSON.stringify(next ? `${done.length ? START_LABELS.next : START_LABELS.first} ${next.id + 1}` : START_LABELS.guide),
        "--start-lesson": JSON.stringify(next?.title ?? ALL_DONE),
      });
    }
  });

  test("puts names on /learn that CSS and an inline script read as they are", () => {
    for (const { title } of LESSONS) expect(title).toMatch(/^[^"\\<\n]+$/);
  });

  test("leaves the page as it is for a new visitor, and when nothing can be read", () => {
    const untouched = { serverReady: false, lessonDone: false };
    const blocked = { getItem: () => { throw new Error("blocked"); } };
    expect(run(0, reader({}))).toEqual(untouched);
    expect(run(0, blocked)).toEqual(untouched);
    expect(run(0, reader({ [COMPLETED_STEPS_KEY]: "{", [COMPLETED_LESSONS_KEY]: "[" }))).toEqual(untouched);
  });

  test("doesn't take the saved steps over the ones in the address", () => {
    const saved = reader({ [COMPLETED_STEPS_KEY]: JSON.stringify(everyStep) });
    expect(run(0, saved).serverReady).toBe(true);
    expect(run(0, saved, "?steps=1,2").serverReady).toBe(false);
  });
});
