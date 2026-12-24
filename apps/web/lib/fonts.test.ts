/**
 * Every font is downloaded once, and what stands in for it while it loads never
 * shows on a finished page.
 */

import { describe, expect, test } from "bun:test";
import { readdirSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import nextConfig from "../next.config";

const APP = fileURLToPath(new URL("../app", import.meta.url));
const require = createRequire(import.meta.url);
const read = (path: string) => readFileSync(join(APP, path), "utf8");

describe("next.config webpack", () => {
  // The same call Next makes to build its own rules.
  const { getNextFontLoader } = require("next/dist/build/webpack/config/blocks/css/loaders/next-font");
  const configure = (deploymentId?: string) => {
    const rules = ["google", "local"].map((from) => ({
      oneOf: [{ use: getNextFontLoader({ experimental: {}, deploymentId, isServer: true }, () => {}, from) }],
    }));
    nextConfig.webpack!({ module: { rules } }, { dev: false, isServer: true, config: { deploymentId } } as never);
    return rules.flatMap(({ oneOf }) => oneOf[0].use as { loader: string; ident?: string }[]);
  };

  test("names each font loader after the deployment, and no other loader", () => {
    const idents = (id: string) => configure(id).map(({ ident }) => ident);
    const [first, second] = [idents("dpl_one"), idents("dpl_two")];
    expect(new Set(first.filter(Boolean)).size).toBe(2);
    expect(configure("dpl_one").filter(({ ident }) => ident).every(({ loader }) => loader === "next-font-loader")).toBe(true);
    expect(first.filter((ident) => ident && second.includes(ident))).toEqual([]);
  });

  test("leaves builds without a deployment as they are", () => {
    expect(configure().some(({ ident }) => ident)).toBe(false);
  });

  test("stops if Next has moved the font loader", () => {
    expect(() =>
      nextConfig.webpack!({ module: { rules: [{ oneOf: [] }] } }, { dev: false, isServer: true, config: {} } as never),
    ).toThrow("font loader");
  });
});

describe("stand-ins", () => {
  const faces = [...read("fonts/stand-ins.css").matchAll(/@font-face \{([^}]*)\}/g)].map(([, body]) => ({
    family: body.match(/font-family: "([^"]+)"/)![1],
    ranges: [...(body.match(/unicode-range: ([^;]*)/)?.[1] ?? "").matchAll(/U\+([0-9A-F]+)(?:-([0-9A-F]+))?/g)].map(
      ([, from, to]) => [parseInt(from, 16), parseInt(to ?? from, 16)],
    ),
  }));
  // Every font of the site, wherever under app/ it is set up.
  const lists = readdirSync(APP, { recursive: true, encoding: "utf8" })
    .filter((path) => /\.tsx?$/.test(path) && read(path).includes('from "next/font/'))
    .flatMap((path) => [...read(path).matchAll(/fallback: \[([^\]]*)\]/g)])
    .map(([, list]) => [...list.matchAll(/(["'`])(.*?)\1/g)].map(([, , name]) => name));

  test("every one that is listed exists, and every one that exists is listed", () => {
    expect(lists).toHaveLength(3);
    // The signs come last, so that one the web font lacks looks the same before
    // and after. Only the system's own fonts may follow.
    const own = lists.map((list) => list.slice(0, list.findIndex((name) => name.endsWith("signs")) + 1));
    for (const list of own) expect(list.length).toBeGreaterThan(1);
    expect(own.flat().sort()).toEqual([...new Set(faces.map(({ family }) => family))].sort());
  });

  test("their names are read alike by `next dev`, the build and the browser", () => {
    // Turbopack copies a name into JavaScript between double quotes, as it is,
    // and the minifier drops its quotes in CSS. So it has to be plain words that
    // need neither, and the first can't be a generic family: "Serif stand-in"
    // is ignored.
    const word = "-?[a-z_][a-z0-9_-]*";
    const generic = /^(serif|sans-serif|monospace|cursive|fantasy|system-ui|ui-[a-z-]+|math|emoji|fangsong) /i;
    for (const name of [...lists.flat(), ...faces.map(({ family }) => family)]) {
      expect(name).toMatch(new RegExp(`^${word}( ${word})*$`, "i"));
      expect(name).not.toMatch(generic);
    }
  });

  test("they only cover characters the web font has", () => {
    const fontkit = require("next/dist/compiled/@next/font/dist/fontkit").default;
    const files: Record<string, string[]> = {
      Mono: ["JetBrainsMono"],
      Sans: ["InstrumentSans"],
      Guide: ["InstrumentSerif-Regular", "InstrumentSerif-Italic"],
    };
    for (const { family, ranges } of faces) {
      if (family.endsWith("signs")) continue;
      expect(ranges.length).toBeGreaterThan(0);
      for (const file of files[family.split(" ")[0]]) {
        const has = new Set<number>((fontkit.default ?? fontkit)(readFileSync(join(APP, `fonts/${file}.woff2`))).characterSet);
        const lacks = ranges.flatMap(([from, to]) =>
          Array.from({ length: to - from + 1 }, (_, i) => from + i).filter((code) => !has.has(code)),
        );
        expect({ family, file, lacks }).toEqual({ family, file, lacks: [] });
      }
    }
  });
});
