import { describe, expect, test } from "bun:test";
import { jargonDictionary, type PageTerm } from "./jargon";
import * as hero from "./page-terms/hero";
import * as wizard from "./page-terms/wizard";
import * as wizardLaunch from "./page-terms/wizard-launch";
import * as wizardSetup from "./page-terms/wizard-setup";

describe("jargon dictionary", () => {
  test("a term explained on a page is the glossary's own entry, under its own key", () => {
    const terms: PageTerm[] = [hero, wizard, wizardLaunch, wizardSetup].flatMap((file) =>
      Object.values(file),
    );
    expect(terms.length).toBeGreaterThan(0);
    for (const term of terms) expect(jargonDictionary[term.key]).toBe(term);
  });

  test("every related term links to an entry that exists", () => {
    const dangling = Object.entries(jargonDictionary).flatMap(([key, entry]) =>
      (entry.related ?? [])
        .filter((related) => !(related in jargonDictionary) || related === key)
        .map((related) => `${key} -> ${related}`),
    );
    expect(dangling).toEqual([]);
  });
});
