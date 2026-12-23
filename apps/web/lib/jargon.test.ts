import { describe, expect, test } from "bun:test";
import { jargonDictionary } from "./jargon";

describe("jargon dictionary", () => {
  test("every related term links to an entry that exists", () => {
    const dangling = Object.entries(jargonDictionary).flatMap(([key, entry]) =>
      (entry.related ?? [])
        .filter((related) => !(related in jargonDictionary) || related === key)
        .map((related) => `${key} -> ${related}`),
    );
    expect(dangling).toEqual([]);
  });
});
