/**
 * Pages only wait for the styles they use, and it makes no difference to what
 * they look like: not on a first visit, and not after following links through
 * other pages, whose stylesheets stay.
 */

import { describe, expect, test } from "bun:test";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { createRequire } from "node:module";
import { basename, dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const WEB = fileURLToPath(new URL("..", import.meta.url));
const require = createRequire(import.meta.url);
const postcss = createRequire(require.resolve("@tailwindcss/postcss"))("postcss");
const tailwind = require("@tailwindcss/postcss");
const split = require("../scripts/split-utilities.cjs");
const { specificity, family } = split as { specificity(selector: string): number; family(property: string): string };

const GLOBALS = "app/globals.css";
const configured = (await import("../postcss.config.mjs")).default.plugins as Record<string, { sheets?: Record<string, string[]> }>;
const sheets = Object.values(configured).find((options) => options.sheets)!.sheets!;
const files = [GLOBALS, ...Object.keys(sheets)];

type Utility = { selector: string; prop: string; value: string; important: boolean; around: string; level: number; order: number };
type Node = { type: string; name: string; params: string; selectors: string[]; prop: string; value: string; important?: boolean; nodes?: Node[] };

const build = async (file: string, production?: boolean): Promise<Node & { toString(): string }> => {
  const plugins = [tailwind({ base: WEB, optimize: true }), ...(production === undefined ? [] : [split({ sheets, base: WEB, production })])];
  return (await postcss(plugins).process(readFileSync(join(WEB, file), "utf8"), { from: join(WEB, file) })).root;
};

/** Every declaration of every utility, in the order of the file. */
const utilitiesIn = (root: Node) => {
  const found: Utility[] = [];
  const walk = (parent: Node, around: string, level: number) => {
    for (const node of parent.nodes ?? []) {
      const sublayer = node.type === "atrule" && node.name === "layer" ? Number(node.params.match(/^u(\d+)$/)?.[1]) : NaN;
      if (node.type === "rule") {
        for (const selector of node.selectors) {
          for (const { type, prop, value, important } of node.nodes!) {
            if (type === "decl") found.push({ selector, prop, value, important: !!important, around, level, order: found.length });
          }
        }
      } else if (!Number.isNaN(sublayer)) walk(node, around, sublayer);
      else if (node.type === "atrule" && !/keyframes|property/.test(node.name)) walk(node, `${around}@${node.name} ${node.params}`, level);
    }
  };
  for (const node of root.nodes!) if (node.name === "layer" && node.params === "utilities") walk(node, "", 0);
  return found;
};
const keyOf = ({ selector, prop, value, around }: Utility) => `${around}|${selector}|${prop}:${value}`;

const [plain, ...built] = await Promise.all([build(GLOBALS), ...files.map((file) => build(file, true))]);
const before = utilitiesIn(plain);
const after = built.map(utilitiesIn);

describe("split-utilities", () => {
  test("reads specificity as browsers do", () => {
    const cases: [string, number][] = [
      [".flex", 1000],
      [".md\\:p-4", 1000],
      [".\\32 xl\\:p-4:hover", 2000],
      [".a::before", 1001],
      [":where(.space-y-4 > :not(:last-child))", 0],
      [".group-hover\\:x:is(:where(.group):hover *)", 2000],
      [".x:is(.dark *, #a .b)", 1_002_000],
      [".\\[\\&_a\\]\\:p-1 a", 1001],
      [".x[data-state=\"a]b\"]", 2000],
      [".x:nth-child(2n + 1 of .y)", 3000],
      [".x:not(.y, a)", 2000],
      [".w-\\[calc\\(1px\\,2px\\)\\]", 1000],
    ];
    for (const [selector, expected] of cases) expect([selector, specificity(selector)]).toEqual([selector, expected]);
  });

  test("knows which properties can set the same thing", () => {
    const same = [
      ["inset", "top", "inset-inline"],
      ["gap", "row-gap", "column-gap"],
      ["padding", "padding-inline-start", "padding-left"],
      ["border", "border-color", "border-inline-width", "border-top-left-radius"],
      ["overflow", "overflow-x"],
      ["flex", "flex-grow", "flex-wrap"],
      ["font", "font-size", "line-height"],
      ["background", "background-color", "-webkit-background-clip"],
      ["place-content", "justify-content", "align-content"],
      ["grid-area", "grid-column", "grid-row-start"],
      ["width", "inline-size"],
      ["columns", "column-count"],
      ["text-wrap", "white-space"],
      ["transition", "transition-property"],
      ["animation", "animation-delay"],
    ];
    for (const properties of same) expect(new Set(properties.map(family)).size).toBe(1);
    expect(family("--tw-ring-color")).not.toBe(family("--tw-ring-shadow"));
  });

  test("keeps every utility", () => {
    const kept = new Set(after.flat().map(keyOf));
    // That it read the site's styles at all. How many there are goes down with every page that has its own.
    expect(before.length).toBeGreaterThan(1000);
    expect(before.filter((utility) => !kept.has(keyOf(utility))).map(keyOf)).toEqual([]);
    const known = new Set(before.map(keyOf));
    expect(after.flat().filter((utility) => !known.has(keyOf(utility))).map(keyOf)).toEqual([]);
  });

  test("moves a good part of them out of globals.css", () => {
    expect(after[0].length).toBeLessThan(before.length * 0.6);
    expect(after.slice(1).every(({ length }) => length > 500)).toBe(true);
  });

  test("lets the same rule win as in one file, whichever sheets are there and in any order", () => {
    // Where a declaration comes in the cascade of the one file.
    const rank = new Map<string, number>();
    [...before]
      .sort((a, b) => specificity(a.selector) - specificity(b.selector) || a.order - b.order)
      .forEach((utility, i) => rank.set(`${utility.important}|${keyOf(utility)}`, i));
    const rivals = new Map<string, (Utility & { sheet: number; rank: number; weight: number })[]>();
    after.forEach((utilities, sheet) => {
      for (const utility of utilities) {
        const name = `${utility.important}|${family(utility.prop)}`;
        if (!rivals.has(name)) rivals.set(name, []);
        rivals.get(name)!.push({ ...utility, sheet, rank: rank.get(`${utility.important}|${keyOf(utility)}`)!, weight: specificity(utility.selector) });
      }
    });

    const orderIn = after.map((utilities) => new Map(utilities.map((utility) => [keyOf(utility), utility.order])));
    let compared = 0;
    const wrong: string[] = [];
    for (const group of rivals.values()) {
      group.sort((a, b) => a.rank - b.rank);
      for (let i = 0; i < group.length; i += 1) {
        for (let j = i + 1; j < group.length; j += 1) {
          const [weaker, stronger] = [group[i], group[j]];
          if (weaker.prop === stronger.prop && weaker.value === stronger.value) continue;
          compared += 1;
          // In the same sublayer, the stronger one has to follow in the weaker one's own sheet
          // (a utility in two sheets has the same number in both), or weigh more by itself.
          const follows = orderIn[weaker.sheet].get(keyOf(stronger))! > weaker.order;
          const holds = stronger.important
            ? stronger.level === weaker.level && follows
            : stronger.level > weaker.level || (stronger.level === weaker.level && (stronger.weight > weaker.weight || follows));
          if (!holds) wrong.push(`${files[weaker.sheet]} ${keyOf(weaker)} beats ${files[stronger.sheet]} ${keyOf(stronger)}`);
        }
      }
    }
    expect(compared).toBeGreaterThan(100_000);
    expect(wrong.slice(0, 5)).toEqual([]);
  }, 60_000);

  test("names all its layers in globals.css, which every page loads first", () => {
    const order = built[0].toString().match(/@layer (u0(?:,\s*u\d+)*);/)![1].split(/,\s*/);
    expect(order).toEqual(order.map((_, i) => `u${i}`));
    expect(Math.max(...after.flat().map(({ level }) => level))).toBeLessThan(order.length);
  });

  test("has the keyframes of every animation that a component names in a style attribute", () => {
    const keyframesIn = (css: string) => [...css.matchAll(/@keyframes\s+([\w-]+)/g)].map(([, name]) => name);
    const everywhere = keyframesIn(built[0].toString());
    const components = ["app", "components"].flatMap((folder) =>
      readdirSync(join(WEB, folder), { recursive: true, encoding: "utf8" })
        .filter((path) => path.endsWith(".tsx"))
        .map((path) => join(folder, path)),
    );
    const named = components.flatMap((file) => {
      const source = readFileSync(join(WEB, file), "utf8");
      const names = [...source.matchAll(/\banimation(?:Name)?: *[`"']([a-z][\w-]*)|\banimate-\[([a-z][a-z-]*)/gi)].map(([, style, name]) => style ?? name);
      const defined = new Set([...everywhere, ...keyframesIn(source)]);
      return names.map((name) => ({ animation: `${name} in ${file}`, defined: defined.has(name) }));
    });
    expect(named.length).toBeGreaterThan(5);
    expect(named.filter(({ defined }) => !defined).map(({ animation }) => animation)).toEqual([]);
  });

  test("leaves the development server's styles alone", async () => {
    const [globals, ...others] = await Promise.all(files.map((file) => build(file, false)));
    expect(globals.toString()).toBe(plain.toString());
    expect(others.map(({ nodes }) => nodes)).toEqual(others.map(() => []));
  }, 60_000);
});

describe("pages", () => {
  const fileOf = (from: string, name: string) => {
    if (!/^(?:\.|@\/)/.test(name)) return undefined;
    const path = name.startsWith("@/") ? join(WEB, name.slice(2)) : resolve(dirname(from), name);
    return ["", ".ts", ".tsx", ".mjs", ".js", "/index.ts", "/index.tsx"].map((end) => path + end).find((file) => existsSync(file) && statSync(file).isFile());
  };
  const transpiler = new Bun.Transpiler({ loader: "tsx" });
  const imports = new Map<string, string[]>();
  /** Everything a file imports, itself or through others, at once or on demand. */
  const reach = (file: string, seen = new Set<string>()) => {
    if (seen.has(file)) return seen;
    seen.add(file);
    if (!/\.(?:[jt]sx?|mjs)$/.test(file)) return seen;
    if (!imports.has(file)) {
      // The transpiler drops imports of types, and of anything that's never used.
      const names = transpiler.scanImports(readFileSync(file, "utf8")).map(({ path }) => path);
      imports.set(file, names.flatMap((name) => fileOf(file, name) ?? []));
    }
    for (const next of imports.get(file)!) reach(next, seen);
    return seen;
  };
  const app = readdirSync(join(WEB, "app"), { recursive: true, encoding: "utf8" }).map((path) => join(WEB, "app", path));
  const pages = app
    .filter((path) => /\/(?:page|not-found|error|global-error)\.tsx$/.test(path))
    .map((page) => {
      const layouts = app.filter((path) => /\/(?:layout|loading|template)\.tsx$/.test(path) && page.startsWith(`${dirname(path)}/`));
      const seen = new Set<string>();
      for (const file of [...layouts, page]) reach(file, seen);
      return { page: relative(WEB, page), files: [...seen].map((file) => relative(WEB, file)) };
    });

  test("that use the lessons' or guides' components also load their utilities", () => {
    for (const [sheet, folders] of Object.entries(sheets)) {
      const using = pages.filter(({ files }) => files.some((file) => file !== sheet && folders.some((folder) => file.startsWith(folder))));
      expect(using.length).toBeGreaterThan(0);
      expect(using.filter(({ files }) => !files.includes(sheet)).map(({ page }) => `${page} without ${sheet}`)).toEqual([]);
    }
  });

  test("share at most one CSS module besides the site's own two", () => {
    // Shared modules are files of their own (next.config.ts), and a visitor may bring
    // them along in any order. With two on one page, that order could show.
    const modules = pages.map(({ page, files }) => ({ page, styles: files.filter((file) => file.endsWith(".module.css")) }));
    const site = ["home.module.css", "story.module.css"];
    const count = (style: string) => modules.filter(({ styles }) => styles.includes(style)).length;
    const crowded = modules
      .map(({ page, styles }) => ({ page, shared: styles.filter((style) => count(style) > 1 && !site.includes(basename(style))) }))
      .filter(({ shared }) => shared.length > 1);
    expect(crowded).toEqual([]);
  });
});
