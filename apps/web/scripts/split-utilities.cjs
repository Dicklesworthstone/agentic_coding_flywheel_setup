/**
 * Runs after Tailwind (postcss.config.mjs) in production builds.
 *
 * Tailwind writes one stylesheet with every utility on the site, and every page
 * waits for it before it shows anything. More than half of it is only used by
 * the exhibits in the lessons and in the two long guides. This moves those
 * utilities into stylesheets that only those pages load. Such a stylesheet is a
 * file with nothing but an import of globals.css; `sheets` in the options says
 * which folders each one serves.
 *
 * Which of two utilities wins depends on which comes later in the file, and
 * rules in different files no longer have that. So each utility goes into a
 * numbered sublayer of `@layer utilities`, and wherever two rules in different
 * sheets could set the same thing, the one that has to win gets a higher number.
 * The order in which the sheets arrive then makes no difference.
 *
 * `next dev` leaves everything in globals.css, as Tailwind wrote it.
 */

/* eslint-disable @typescript-eslint/no-require-imports -- Next only takes CommonJS plugins that say `postcss = true` */
const { readFileSync } = require("node:fs");
const { createRequire } = require("node:module");
const { extname, relative, sep } = require("node:path");

const ROOT = "app/globals.css";

/** A name in a selector, with its escapes: `md\:p-4`, `\32 xl\:flex`. */
const NAME = String.raw`(?:\\[0-9a-f]{1,6}\s?|\\[^0-9a-f]|[\w-]|[^\0-\x7f])+`;
const CLASS = new RegExp(`\\.(${NAME})`, "gi");
const unescape = (name) =>
  name.replace(/\\([0-9a-f]{1,6})\s?|\\(.)/gi, (_, hex, char) => (hex ? String.fromCodePoint(parseInt(hex, 16)) : char));

/** A character, or something whose brackets and commas don't count. */
const PIECE = /\\.|"[^"]*"|'[^']*'|[^]/g;
const depthAfter = (piece, depth) => depth + ("([".includes(piece) ? 1 : ")]".includes(piece) ? -1 : 0);

/** The selectors in a list. */
function selectorsIn(list) {
  const selectors = [""];
  let depth = 0;
  for (const [piece] of list.matchAll(PIECE)) {
    depth = depthAfter(piece, depth);
    if (piece === "," && depth === 0) selectors.push("");
    else selectors[selectors.length - 1] += piece;
  }
  return selectors.map((selector) => selector.trim());
}

const WEIGHTS = [
  [`#${NAME}`, 1e6],
  [`\\.${NAME}`, 1e3],
  [String.raw`\[(?:"[^"]*"|'[^']*'|[^\]])*\]`, 1e3],
  [String.raw`::[\w-]+(?:\([^)]*\))?`, 1],
  [String.raw`:(?:before|after|first-line|first-letter)(?![\w-])`, 1],
  [String.raw`:[\w-]+(?:\([^)]*\))?`, 1e3],
  [`[a-z]${NAME}|[a-z]`, 1],
  ["[^]", 0],
].map(([pattern, weight]) => [new RegExp(`^(?:${pattern})`, "i"), weight]);

/** Specificity as one number: ids by the million, classes by the thousand, elements. */
function specificity(selector) {
  let total = 0;
  for (let rest = selector; rest; ) {
    const [open, name] = rest.match(/^:(where|is|not|has|nth-child|nth-last-child)\(/) ?? [];
    if (!open) {
      const [pattern, weight] = WEIGHTS.find(([pattern]) => pattern.test(rest));
      total += weight;
      rest = rest.replace(pattern, "");
      continue;
    }
    let inside = "";
    let depth = 1;
    for (const [piece] of rest.slice(open.length).matchAll(PIECE)) {
      depth = depthAfter(piece, depth);
      if (!depth) break;
      inside += piece;
    }
    if (name.startsWith("nth")) total += 1e3 + specificity(inside.split(" of ")[1] ?? "");
    else if (name !== "where") total += Math.max(...selectorsIn(inside).map(specificity));
    rest = rest.slice(open.length + inside.length + 1);
  }
  return total;
}

/** Properties that can set the same thing get the same word. Rather one too many than one too few. */
function family(property) {
  if (property.startsWith("--")) return property;
  const name = property.replace(/^-(?:webkit|moz|ms|o)-/, "");
  if (/^(?:top|right|bottom|left)$/.test(name)) return "inset";
  if (/^(?:row|column)-gap$/.test(name)) return "gap";
  if (/^(?:width|height|inline-size|block-size|aspect-ratio)$/.test(name)) return "size";
  if (/^(?:align|justify)-/.test(name)) return "place";
  if (/^(?:line-height|letter-spacing)$/.test(name)) return "font";
  if (/^white-space/.test(name)) return "text";
  if (name === "columns") return "column";
  return name.split("-")[0];
}

/** Every selector of every rule in `@layer utilities`, with the at-rules around it, in the order of the file. */
function readUtilities(root) {
  const layers = root.nodes.filter(({ name, nodes, params }) => name === "layer" && params === "utilities" && nodes);
  const utilities = [];
  const others = [];
  const walk = (parent, around) => {
    for (const node of parent.nodes) {
      if (node.type === "atrule") {
        if (node.nodes && !/keyframes$|^font-face$|^property$/.test(node.name)) walk(node, [...around, node]);
        else others.push(node);
      }
      if (node.type !== "rule") continue;
      const nested = node.nodes.find(({ type }) => type !== "decl" && type !== "comment");
      if (nested) throw nested.error("split-utilities: Tailwind used to write its rules without nesting");
      for (const selector of selectorsIn(node.selector)) {
        // Layers count the other way round for `!important`, so those declarations stay together.
        for (const important of [false, true]) {
          const declarations = node.nodes.filter((d) => d.type === "decl" && !!d.important === important);
          if (declarations.length) utilities.push({ around, declarations, important, order: utilities.length, rule: node, selector });
        }
      }
    }
  };
  for (const layer of layers) walk(layer, []);
  return { layers, others, utilities };
}

/** Gives each utility the sheets it goes in (none: globals.css) and the number of its sublayer. */
function plan(utilities, sheetsOf) {
  const ownClass = new RegExp(`^\\.${NAME}`, "i");
  for (const utility of utilities) {
    // `.group-hover\:x:is(:where(.group):hover *)` is of no use on a page without its first class.
    const [first] = utility.selector.match(ownClass) ?? [utility.selector];
    utility.sheets = utility.important ? [] : sheetsOf([...first.matchAll(CLASS)].map(([, name]) => unescape(name)));
    utility.level = 0;
  }

  // In the order of the cascade, weakest first: each takes a higher number than any it has to beat in another sheet.
  const cascade = utilities
    .filter(({ important }) => !important)
    .map((utility) => ({ utility, weight: specificity(utility.selector), home: utility.sheets.join() }))
    .sort((a, b) => a.weight - b.weight || a.utility.order - b.utility.order);
  const seen = new Map();
  for (const { utility, home } of cascade) {
    const sets = utility.declarations.map(({ prop, value }) => ({ name: family(prop), text: `${prop}:${value}` }));
    for (const { name, text } of sets) {
      for (const rivals of name === "all" ? seen.values() : [seen.get(name), seen.get("all")]) {
        for (const rival of rivals?.values() ?? []) {
          if (rival.text !== text) utility.level = Math.max(utility.level, rival.level + (rival.home === home ? 0 : 1));
        }
      }
    }
    for (const { name, text } of sets) {
      if (!seen.has(name)) seen.set(name, new Map());
      // The same declaration from the same sheet: only the highest number matters.
      const key = `${home} ${text}`;
      const level = Math.max(utility.level, seen.get(name).get(key)?.level ?? 0);
      seen.get(name).set(key, { home, level, text });
    }
  }
}

/** The utilities as sublayers. Neighbours share their at-rules, and what was one rule stays one. */
function write(utilities, { AtRule, Rule }) {
  const levels = [...new Set(utilities.map(({ level }) => level))].sort((a, b) => a - b);
  return levels.map((level) => {
    const layer = new AtRule({ name: "layer", params: `u${level}`, nodes: [] });
    let last;
    let inside = layer;
    for (const utility of utilities.filter((u) => u.level === level)) {
      const { around, declarations, rule, selector } = utility;
      const together =
        last?.around.length === around.length &&
        around.every(({ name, params }, i) => name === last.around[i].name && params === last.around[i].params);
      if (!together) {
        inside = layer;
        for (const { name, params } of around) {
          inside.append(new AtRule({ name, params, nodes: [] }));
          inside = inside.last;
        }
      }
      if (together && last.rule === rule && last.important === utility.important) inside.last.selector += `,${selector}`;
      else inside.append(new Rule({ selector, nodes: declarations.map((d) => d.clone()) }));
      last = utility;
    }
    return layer;
  });
}

const plugin = ({ sheets, base = process.cwd(), production = process.env.NODE_ENV === "production" }) => ({
  postcssPlugin: "split-utilities",
  OnceExit(root, { AtRule, Rule, result }) {
    const nameOf = (path) => relative(base, path).split(sep).join("/");
    const file = nameOf(result.opts.from ?? "");
    if (file !== ROOT && !sheets[file]) return;
    if (!production) {
      if (file !== ROOT) root.removeAll();
      return;
    }

    // The class names in the files Tailwind read, for each sheet and for everything else.
    const { Scanner } = createRequire(require.resolve("@tailwindcss/postcss"))("@tailwindcss/oxide");
    const scanner = new Scanner({ sources: [{ base, pattern: "**/*", negated: false }] });
    scanner.scan();
    const namesIn = (wanted) =>
      new Set(
        new Scanner({}).scanFiles(
          scanner.files
            .filter((path) => !path.endsWith(".css") && ownerOf(nameOf(path)) === wanted)
            .map((path) => ({ content: readFileSync(path, "utf8"), extension: extname(path).slice(1) })),
        ),
      );
    const ownerOf = (name) => Object.keys(sheets).find((sheet) => sheets[sheet].some((folder) => name.startsWith(folder)));
    const names = new Map(Object.keys(sheets).map((sheet) => [sheet, namesIn(sheet)]));
    const elsewhere = namesIn(undefined);

    const { layers, others, utilities } = readUtilities(root);
    if (!layers.length) throw root.error("split-utilities: no @layer utilities. Does this still run after Tailwind?");
    plan(utilities, (classes) =>
      classes.some((name) => elsewhere.has(name)) ? [] : Object.keys(sheets).filter((sheet) => classes.some((name) => names.get(sheet).has(name))),
    );

    const layer = new AtRule({ name: "layer", params: "utilities", nodes: [] });
    if (file === ROOT) {
      // All the numbers, so that a sheet that comes later can't bring them in another order.
      const count = Math.max(...utilities.map(({ level }) => level)) + 1;
      layer.append(new AtRule({ name: "layer", params: Array.from({ length: count }, (_, i) => `u${i}`).join() }));
      layer.append(write(utilities.filter((u) => !u.sheets.length), { AtRule, Rule }));
      layer.append(others.map((node) => node.clone()));
      layers[0].before(layer);
      for (const old of layers) old.remove();
    } else {
      layer.append(write(utilities.filter((u) => u.sheets.includes(file)), { AtRule, Rule }));
      root.removeAll();
      root.append(layer);
    }
  },
});

module.exports = plugin;
module.exports.postcss = true;
module.exports.specificity = specificity;
module.exports.family = family;
