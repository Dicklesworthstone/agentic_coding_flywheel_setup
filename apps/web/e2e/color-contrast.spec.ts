import { errors, expect, test, type Locator, type Page } from "@playwright/test";
import { COMPLETE_GUIDE_PROMPT_COUNT } from "../lib/complete-guide";
import { LESSONS } from "../lib/lessons";
import { WIZARD_STEP_LIST } from "../lib/wizardStepList";

/**
 * Regression guard for the 2026-10-07 contrast sweep (bd-hsncl, bd-152ke):
 * axe-core color-contrast reported 0 nodes at 390px and only the exempt
 * decoration below at 1280px. Covers the routes and densest lessons that
 * sweep fixed; every Playwright project (desktop and mobile) runs it.
 */
// Playwright compiles specs here to CommonJS, so require.resolve is available.
const AXE_SOURCE = require.resolve("axe-core/axe.min.js");

// The 8rem section numerals on long guides are aria-hidden, unselectable pure
// decoration (WCAG 1.4.3 exempts it). Nothing else is excluded.
const DECORATIVE = '[aria-hidden="true"].select-none';

const ROUTES = [
  "/",
  "/learn",
  "/learn/welcome",
  "/learn/github-cli",
  "/learn/real-world-case-study",
  "/learn/bv",
  "/flywheel",
  "/core-flywheel",
  "/complete-guide",
  "/tldr",
  "/cloud-agents",
  ...WIZARD_STEP_LIST.map(({ slug }) => `/wizard/${slug}`),
  "/wizard/windows-terminal-setup",
];

/** Opens a page. For a step of the wizard, the ones before it are done. */
async function visit(page: Page, route: string): Promise<void> {
  if (route.startsWith("/wizard/")) {
    const step = WIZARD_STEP_LIST.find(({ slug }) => route === `/wizard/${slug}`)?.id ?? 12;
    await page.addInitScript((done) => {
      localStorage.setItem("agent-flywheel-user-os", "mac");
      localStorage.setItem("agent-flywheel-vps-ip", "203.0.113.42");
      localStorage.setItem("agent-flywheel-wizard-completed-steps", JSON.stringify(Array.from({ length: done }, (_, i) => i + 1)));
    }, step - 1);
    // The last step only opens for a doctor run that was ticked off.
    if (step === WIZARD_STEP_LIST.length) {
      await page.goto("/wizard/status-check");
      await page.locator("#flywheel-doctor").click();
      await expect(page.locator("#flywheel-doctor")).toHaveAttribute("data-state", "checked");
    }
  }
  await page.goto(route);
  await page.waitForLoadState("networkidle", { timeout: 10000 }).catch(() => {});
  if (route.startsWith("/wizard/")) await expect(page.locator("main h1")).toBeVisible();
  expect(new URL(page.url()).pathname).toBe(route);
}

// Scroll-reveal content below the fold is still fading in until it has been in
// view; measure the settled colors a reader sees, not an animation frame.
async function settle(page: Page): Promise<void> {
  await page.evaluate(async () => {
    const step = Math.max(200, Math.floor(window.innerHeight * 0.8));
    for (let y = 0; y < document.documentElement.scrollHeight; y += step) {
      window.scrollTo(0, y);
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
    window.scrollTo(0, 0);
    const running = document.getAnimations().map((animation) => animation.finished.catch(() => undefined));
    await Promise.race([Promise.all(running), new Promise((resolve) => setTimeout(resolve, 3000))]);
  });
}

async function contrastViolations(page: Page): Promise<string[]> {
  await settle(page);
  return scanContrast(page);
}

/** Scan an already-settled page without traversing it a second time. */
async function scanContrast(page: Page): Promise<string[]> {
  await page.addScriptTag({ path: AXE_SOURCE });
  // axe files text as "incomplete", which no assertion here sees, when a layer
  // lies over it or an ancestor paints a pseudo-element. The site's film grain
  // does the first and its section glows the second, so most text went unjudged.
  await page.addStyleTag({ content: "body > .bg-noise { display: none; }" });
  return page.evaluate(async (decorative) => {
    type AxeNode = { target: string[]; failureSummary?: string };
    type AxeResult = { violations: { nodes: AxeNode[] }[] };
    const axe = (window as unknown as { axe: { run: (context: unknown, options: unknown) => Promise<AxeResult> } }).axe;
    // Text counts as it ends up. An exhibit that plays by itself can start a fade at any time.
    for (const animation of document.getAnimations()) {
      if (animation.timeline === document.timeline && animation.effect?.getComputedTiming().endTime !== Infinity) animation.finish();
    }
    const result = await axe.run(
      { include: [["body"]], exclude: [[decorative]] },
      {
        runOnly: { type: "rule", values: ["color-contrast"] },
        resultTypes: ["violations"],
        checks: { "color-contrast": { options: { ignorePseudo: true } } },
      },
    );
    return result.violations.flatMap((violation) =>
      violation.nodes.map((node) => `${node.target.join(" ")} :: ${(node.failureSummary ?? "").split("\n")[1] ?? ""}`.trim()),
    );
  }, DECORATIVE);
}

test.describe("Color contrast (WCAG 1.4.3)", () => {
  test.use({ contextOptions: { reducedMotion: "reduce" } });

  for (const route of ROUTES) {
    test(`${route} has no color-contrast violations`, async ({ page }) => {
      // The scan walks every element; the complete guide is the longest page
      // on the site and takes ~29s alone in WebKit, so it gets triple time.
      if (route === "/complete-guide") test.slow();
      await visit(page, route);
      expect(await contrastViolations(page)).toEqual([]);
    });
  }
});

// A visitor who follows links keeps the stylesheets of the pages before, in the
// order they came. So between two of them, it must never matter which is later.
test.describe("Stylesheets in another order", () => {
  test.use({ contextOptions: { reducedMotion: "reduce" } });

  const routes = [
    ...ROUTES,
    "/learn/commands",
    "/learn/tools/ntm",
    "/glossary",
    "/troubleshooting",
    "/workflow",
    "/local-vm",
    "/omarchy",
    "/docs/security",
  ];
  for (const route of routes) {
    test(`${route} looks the same`, async ({ page }) => {
      if (route === "/complete-guide") test.slow();
      await visit(page, route);
      for (const guide of await page.getByRole("button", { name: /Make it simpler/ }).all()) await guide.click();
      const { sheets, changed } = await page.evaluate(async () => {
        for (const details of document.querySelectorAll("details")) details.open = true;
        // The first is globals.css. Copies of the others can be put in any order at once.
        const [, ...links] = document.querySelectorAll<HTMLLinkElement>('link[rel="stylesheet"]');
        const sheets = await Promise.all(
          links.map(async (link) => {
            const sheet = new CSSStyleSheet();
            sheet.replaceSync(await (await fetch(link.href)).text());
            link.disabled = true;
            return sheet;
          }),
        );
        const still = new CSSStyleSheet();
        still.replaceSync("*, ::before, ::after { animation: none !important; transition: none !important; }");
        const names = new Set<string>();
        const collect = (rules: CSSRuleList) => {
          for (const rule of rules) {
            if ("style" in rule) for (const name of rule.style as CSSStyleDeclaration) names.add(name);
            if ("cssRules" in rule) collect(rule.cssRules as CSSRuleList);
          }
        };
        for (const { cssRules } of sheets) collect(cssRules);
        const elements = [...document.body.querySelectorAll("*")].filter((element) => !element.parentElement?.closest("svg"));
        const look = (order: CSSStyleSheet[]) => {
          document.adoptedStyleSheets = [...order, still];
          return elements.map((element) =>
            ["", "::before", "::after"].map((pseudo) => {
              const style = getComputedStyle(element, pseudo || undefined);
              if (pseudo && /^(?:none|normal)$/.test(style.content)) return [`${pseudo}: none`];
              return [...names].map((name) => `${name}: ${style.getPropertyValue(name)}`);
            }),
          );
        };
        // What the order changes comes back with it. A script's fade that's still going,
        // or WebKit's scrollbar on its way out, is different the third time as well.
        const before = look(sheets);
        const reversed = look([...sheets].reverse());
        const again = look(sheets);
        const changed = elements.flatMap((element, i) =>
          before[i].flatMap((styles, part) => {
            const other = styles.filter((style, at) => style !== reversed[i][part][at] && style === again[i][part][at]);
            return other.length ? [`<${element.localName} class="${element.getAttribute("class") ?? ""}"> ${other.slice(0, 6).join("; ")}`] : [];
          }),
        );
        return { sheets: sheets.length, changed: changed.slice(0, 12) };
      });
      expect(sheets).toBeGreaterThan(1);
      expect(changed).toEqual([]);
    });
  }
});

/** Informative text must meet our 12px design floor after CSS/SVG scaling. */
async function tinyLabels(page: Page): Promise<string[]> {
  const requireLessonBody = new URL(page.url()).pathname.startsWith("/learn/");
  return page.evaluate(({ decorative, requireLessonBody }) => {
    const root = document.querySelector("main");
    if (!root) throw new Error("Missing instructional main content");
    const failures: string[] = [];
    let bodyLabels = 0;
    for (const element of root.querySelectorAll("*")) {
      // Measure the actual text-bearing element, not an ancestor inheriting
      // the same font. Visually hidden accessibility text is not a label.
      if (element.closest(`${decorative}, .sr-only`)) continue;
      const text = Array.from(element.childNodes)
        .filter((node) => node.nodeType === Node.TEXT_NODE)
        .map((node) => node.textContent ?? "")
        .join(" ").trim();
      if (!text) continue;
      const rect = element.getBoundingClientRect();
      if (!rect.width || !rect.height) continue;
      let hidden = false;
      let cssScale = 1;
      for (let ancestor: Element | null = element; ancestor; ancestor = ancestor.parentElement) {
        const style = getComputedStyle(ancestor);
        if (style.visibility !== "visible" || Number(style.opacity) === 0) {
          hidden = true;
          break;
        }
        if (style.transform !== "none") {
          const matrix = new DOMMatrixReadOnly(style.transform);
          cssScale *= Math.min(
            Math.hypot(matrix.m11, matrix.m12, matrix.m13),
            Math.hypot(matrix.m21, matrix.m22, matrix.m23),
          );
        }
        if (style.scale && style.scale !== "none") {
          const axes = style.scale.split(/\s+/).slice(0, 2).map((value) =>
            Number.parseFloat(value) / (value.endsWith("%") ? 100 : 1),
          );
          cssScale *= Math.min(...axes);
        }
      }
      if (hidden) continue;
      if (element.closest("article")) bodyLabels += 1;
      let size = Number.parseFloat(getComputedStyle(element).fontSize);
      if (element instanceof SVGGraphicsElement) {
        const matrix = element.getScreenCTM();
        if (!matrix) throw new Error("Missing rendered SVG text transform");
        size *= Math.min(Math.hypot(matrix.a, matrix.b), Math.hypot(matrix.c, matrix.d));
      } else {
        size *= cssScale;
      }
      if (size < 11.95) failures.push(`${element.tagName}: ${text.slice(0, 90)} (${size.toFixed(2)}px)`);
    }
    if (requireLessonBody && bodyLabels === 0) {
      throw new Error("No visible instructional text was measured in the lesson body");
    }
    return failures;
  }, { decorative: DECORATIVE, requireLessonBody });
}

/** Informative SVG labels must not depend on faint, translucent white paint. */
async function faintWhiteSvgLabels(page: Page): Promise<string[]> {
  return page.evaluate((decorative) => {
    const failures: string[] = [];
    for (const label of document.querySelectorAll("main svg text")) {
      if (label.closest(`${decorative}, .sr-only`)) continue;
      const text = label.textContent?.trim();
      const bounds = label.getBoundingClientRect();
      if (!text || !bounds.width || !bounds.height) continue;
      const style = getComputedStyle(label);
      const paint = style.fill.match(/^rgba?\(([^)]+)\)$/)?.[1].split(/[,\s/]+/).map(Number);
      if (!paint || paint.slice(0, 3).some((channel) => channel !== 255)) continue;
      let opacity = (paint[3] ?? 1) * Number(style.fillOpacity);
      let visible = true;
      for (let ancestor: Element | null = label; ancestor; ancestor = ancestor.parentElement) {
        const inherited = getComputedStyle(ancestor);
        if (inherited.visibility !== "visible" || Number(inherited.opacity) === 0) {
          visible = false;
          break;
        }
        opacity *= Number(inherited.opacity);
      }
      if (visible && opacity <= 0.55) failures.push(`${text.slice(0, 90)} (${opacity.toFixed(2)} alpha)`);
    }
    return failures;
  }, DECORATIVE);
}

test.describe("Instructional text readability (bd-64cg3)", () => {
  test.use({ contextOptions: { reducedMotion: "reduce" } });
  const readingRoutes = [
    ...LESSONS.map((lesson) => `/learn/${lesson.slug}`),
    "/complete-guide", "/core-flywheel", "/tldr", "/cloud-agents", "/", "/flywheel",
  ];

  test.beforeEach(async ({ page }) => {
    await page.addInitScript((ids) => {
      localStorage.setItem("acfs-learning-hub-completed-lessons", JSON.stringify(ids));
    }, LESSONS.map((lesson) => lesson.id));
  });

  for (const route of readingRoutes) {
    test(`${route} keeps readable labels and contains horizontal overflow`, async ({ page }) => {
      test.setTimeout(60000);
      const runtimeErrors: string[] = [];
      page.on("pageerror", (error) => runtimeErrors.push(error.message));
      await page.goto(route);
      await expect(page.locator("main")).toBeVisible();
      if (route.startsWith("/learn/")) {
        await expect(page.locator("main article section").first()).toBeVisible();
        await expect(page.getByRole("status", { name: "Loading lesson" })).toHaveCount(0);
        expect(await page.locator("main article").innerText()).not.toContain("Lesson content not found");
      }
      await settle(page);
      // Labels count at their final size: some exhibits scale in on their own.
      await expect.poll(() => tinyLabels(page)).toEqual([]);
      const widths = await page.evaluate(() => ({
        content: document.documentElement.scrollWidth,
        viewport: document.documentElement.clientWidth,
      }));
      expect(widths.content).toBe(widths.viewport);
      if (route.startsWith("/learn/")) {
        // Secondary lesson colors must work without the old inherited repair.
        // This is a no-op for migrated pages and reveals legacy class regressions.
        await page.locator("main").evaluate((main) => main.classList.remove("text-aa-floor"));
        expect(await scanContrast(page)).toEqual([]);
        expect(await faintWhiteSvgLabels(page)).toEqual([]);
      }
      expect(runtimeErrors).toEqual([]);
    });
  }

  test("font guard detects a tiny informative label", async ({ page }) => {
    await page.goto("/learn/welcome");
    await expect(page.locator("main")).toBeVisible();
    await settle(page);
    await page.evaluate(() => {
      const label = document.createElement("p");
      label.textContent = "Readability negative control";
      label.style.fontSize = "10px";
      document.querySelector("main")!.append(label);
      const scaledLabel = document.createElement("p");
      scaledLabel.textContent = "Scaled readability negative control";
      scaledLabel.style.fontSize = "12px";
      scaledLabel.style.transform = "scale(0.75)";
      document.querySelector("main")!.append(scaledLabel);
      const individualScale = document.createElement("p");
      individualScale.textContent = "Individual scale negative control";
      individualScale.style.fontSize = "12px";
      individualScale.style.scale = "0.75";
      document.querySelector("main")!.append(individualScale);

      const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      svg.setAttribute("viewBox", "0 0 200 80");
      svg.setAttribute("width", "100");
      svg.setAttribute("height", "40");
      for (const [index, [text, fontSize]] of [
        ["Tiny SVG negative control", "10"],
        ["Scaled SVG negative control", "12"],
      ].entries()) {
        const label = document.createElementNS(svg.namespaceURI, "text");
        label.textContent = text;
        label.setAttribute("x", "0");
        label.setAttribute("y", String(20 + index * 30));
        label.setAttribute("font-size", fontSize);
        svg.append(label);
      }
      document.querySelector("main")!.append(svg);
    });
    expect(await tinyLabels(page)).toContain("P: Readability negative control (10.00px)");
    expect(await tinyLabels(page)).toContain("P: Scaled readability negative control (9.00px)");
    expect(await tinyLabels(page)).toContain("P: Individual scale negative control (9.00px)");
    expect(await tinyLabels(page)).toContain("text: Tiny SVG negative control (5.00px)");
    expect(await tinyLabels(page)).toContain("text: Scaled SVG negative control (6.00px)");
  });

  test("contrast guard rejects faint text and accepts the semantic token", async ({ page }) => {
    await page.goto("/learn/welcome");
    await expect(page.locator("main article section").first()).toBeVisible();
    await settle(page);
    await page.evaluate(() => {
      const label = document.createElement("p");
      label.id = "lesson-contrast-control";
      label.textContent = "Readable secondary text control";
      Object.assign(label.style, {
        position: "fixed", top: "80px", left: "80px", zIndex: "9999",
        padding: "12px", fontSize: "16px", backgroundColor: "#000",
        color: "rgba(255,255,255,0.3)",
      });
      document.querySelector("main")!.append(label);
    });
    const faint = await scanContrast(page);
    expect(faint.some((violation) => violation.includes("lesson-contrast-control"))).toBe(true);
    await page.evaluate(() => {
      const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
      svg.id = "lesson-svg-color-control";
      svg.setAttribute("width", "280");
      svg.setAttribute("height", "48");
      Object.assign(svg.style, { position: "fixed", top: "140px", left: "40px", zIndex: "9999" });
      const label = document.createElementNS(svg.namespaceURI, "text");
      label.textContent = "SVG color policy control";
      label.setAttribute("x", "8");
      label.setAttribute("y", "24");
      label.setAttribute("font-size", "16");
      label.setAttribute("fill", "rgba(255,255,255,0.35)");
      svg.append(label);
      document.querySelector("main")!.append(svg);
    });
    expect(await faintWhiteSvgLabels(page)).toContain("SVG color policy control (0.35 alpha)");
    await page.locator("#lesson-svg-color-control").evaluate((svg) => {
      svg.style.opacity = "0.25";
      svg.querySelector("text")!.setAttribute("fill", "white");
    });
    // Even reduced-motion CSS finishes a transition on the next paint.
    await expect.poll(() => faintWhiteSvgLabels(page)).toContain("SVG color policy control (0.25 alpha)");
    await page.locator("#lesson-contrast-control").evaluate((label) => {
      label.style.removeProperty("color");
      label.classList.add("text-muted-foreground");
    });
    await page.locator("#lesson-svg-color-control").evaluate((svg) => {
      svg.querySelector("text")!.setAttribute("fill", "var(--muted-foreground)");
      svg.style.removeProperty("opacity");
    });
    await expect.poll(() => scanContrast(page)).toEqual([]);
    await expect.poll(() => faintWhiteSvgLabels(page)).toEqual([]);
  });

  test("graph controls wait for hydration", async ({ browser, baseURL }) => {
    const context = await browser.newContext({ javaScriptEnabled: false, baseURL });
    try {
      const page = await context.newPage();
      await page.goto("/learn/bv");
      await expect(page.getByRole("button", { name: "Run Triage", exact: true, includeHidden: true })).toBeDisabled();
      const database = page.getByRole("button", { name: /^DB:/, includeHidden: true });
      await expect(database).toHaveAttribute("aria-disabled", "true");
      await expect(database).toHaveAttribute("tabindex", "-1");
    } finally {
      await context.close();
    }
  });

  test("graph nodes support keyboard selection without lesson navigation", async ({ page }) => {
    await page.goto("/learn/bv");
    const region = page.getByRole("region", { name: "Beads dependency graph (scrolls sideways when needed)", exact: true });
    const database = region.getByRole("button", { name: /^DB:/ });
    await expect(database).toHaveAttribute("aria-disabled", "false");
    await region.focus();
    await page.keyboard.press("Tab");
    await expect(database).toBeFocused();
    const ring = database.locator('[data-node-focus-ring="DB"]');
    await expect.poll(() => ring.evaluate((element) => Number(getComputedStyle(element).opacity))).toBe(1);
    await expect(database).toHaveAttribute("aria-pressed", "false");
    await page.keyboard.press("Enter");
    await expect(database).toHaveAttribute("aria-pressed", "true");
    await page.keyboard.press("Space");
    await expect(database).toHaveAttribute("aria-pressed", "false");
    await expect(database).toBeFocused();
    expect(new URL(page.url()).pathname).toBe("/learn/bv");
    await page.keyboard.press("Tab");
    const auth = region.getByRole("button", { name: /^AUTH:/ });
    await expect(auth).toBeFocused();
    // SVG node focus must stay local for both native arrow panning and the
    // letter shortcut used by the surrounding lesson. Wait for asynchronous
    // navigation, so an immediate URL check cannot hide a leaked shortcut.
    const originalURL = page.url();
    for (const key of ["ArrowRight", "l"]) {
      await auth.press(key);
      await expect(page.waitForURL((url) => url.href !== originalURL, { timeout: 1000 }))
        .rejects.toBeInstanceOf(errors.TimeoutError);
      await expect(auth).toBeFocused();
    }
    const run = page.getByRole("button", { name: "Run Triage", exact: true });
    // Keep the control above the fixed phone lesson-navigation bar. A native
    // click still has to pass visibility, stability and pointer-hit checks.
    await run.evaluate((button) => button.scrollIntoView({ block: "center", behavior: "instant" }));
    await run.click();
    await expect(page.getByRole("button", { name: "Quick Wins", exact: true })).toBeVisible();
    await auth.focus();
    await page.keyboard.press("Enter");
    await expect(auth).toHaveAttribute("aria-pressed", "true");
    const details = page.getByRole("region", { name: "Details for AUTH", exact: true });
    await expect(details).toContainText("Auth refactor");
    await page.keyboard.press("Space");
    await expect(auth).toHaveAttribute("aria-pressed", "false");
    await expect(details).toHaveCount(0);
    expect(new URL(page.url()).pathname).toBe("/learn/bv");
  });

  test("graph analysis keeps dimmed node identifiers readable", async ({ page }) => {
    await page.goto("/learn/bv");
    await expect(page.locator("main article section").first()).toBeVisible();
    const run = page.getByRole("button", { name: "Run Triage", exact: true });
    await run.evaluate((button) => button.scrollIntoView({ block: "center", behavior: "instant" }));
    await run.click();
    await expect(page.getByRole("button", { name: "Quick Wins", exact: true })).toBeVisible();
    for (const mode of ["Quick Wins", "Critical Path", "Bottlenecks", "Cycles"]) {
      const control = page.getByRole("button", { name: mode, exact: true });
      await control.evaluate((button) => button.scrollIntoView({ block: "center", behavior: "instant" }));
      await control.click();
      await expect(control).toHaveAttribute("aria-pressed", "true");
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(
        await page.evaluate(() => document.documentElement.clientWidth),
      );
      const dimmedShapes = page.locator('main svg g[opacity="0.3"], main svg g[opacity="0.25"]');
      expect(await dimmedShapes.count()).toBeGreaterThan(0);
      // The analysis still dims non-matching shapes, but their identifiers
      // must not inherit that dimming or disappear from the graph.
      await expect(dimmedShapes.locator("text")).toHaveCount(0);
      const identifiers = page.locator('main svg text').filter({ hasText: /^(DB|AUTH|API)$/ });
      await expect(identifiers).toHaveCount(3);
      expect(await faintWhiteSvgLabels(page)).toEqual([]);
    }
  });

  test("reduced motion hydrates cleanly and follows preference changes", async ({ page }) => {
    const runtimeErrors: string[] = [];
    page.on("pageerror", (error) => runtimeErrors.push(error.message));
    await page.goto("/core-flywheel");
    const stillDot = page.locator('svg[aria-label="Core loop diagram with six stages arranged in a circle"] circle[r="4"][fill-opacity="0.8"]');
    await expect(stillDot).toHaveCount(1);
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await expect(stillDot).toHaveCount(0);
    await page.emulateMedia({ reducedMotion: "reduce" });
    await expect(stillDot).toHaveCount(1);
    expect(runtimeErrors).toEqual([]);
  });

  test("the keyboard of commands stops typing when motion is turned off", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await page.goto("/learn/commands");
    // A key is down for a tenth of a second. waitFor looks in every frame;
    // toHaveCount looks once a second and can miss them all.
    const pressed = page.locator("a[data-down]");
    await pressed.waitFor({ state: "attached" });
    await page.emulateMedia({ reducedMotion: "reduce" });
    // Typing never pauses for longer than 900 ms, so this much quiet means it has
    // stopped. A busy browser can take half a second to tell the page.
    await expect(async () => {
      const changes = await page.evaluate(
        () =>
          new Promise<number>((resolve) => {
            let count = 0;
            const watch = new MutationObserver((seen) => (count += seen.length));
            watch.observe(document.body, { subtree: true, attributeFilter: ["data-down"] });
            setTimeout(() => {
              watch.disconnect();
              resolve(count);
            }, 1500);
          }),
      );
      expect(changes).toBe(0);
    }).toPass({ timeout: 8000 });
    await expect(pressed).toHaveCount(0);
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await pressed.waitFor({ state: "attached" });
  });

  test("font guard rejects an empty lesson body", async ({ page }) => {
    await page.goto("/learn/welcome");
    await expect(page.locator("main article section").first()).toBeVisible();
    await page.evaluate(() => {
      document.querySelector("main article")!.replaceChildren();
    });
    await expect(tinyLabels(page)).rejects.toThrow("No visible instructional text was measured in the lesson body");
  });

  test("reduced motion shows the simulated desktop with its install finished", async ({ page }) => {
    await page.goto("/omarchy");
    const desktop = page.getByRole("group", { name: "A simulated Omarchy desktop" });
    await desktop.scrollIntoViewIfNeeded();
    await expect(desktop.getByText("Agent Flywheel stack installed")).toBeVisible();
    const swap = desktop.getByRole("button", { name: "Put ntm in the big tile" });
    // Playwright's visibility allows opacity-zero content, which is how a
    // window looks while it opens. Require real visual opacity.
    await expect.poll(() => swap.evaluate((element) => {
      let opacity = 1;
      for (let node: Element | null = element; node; node = node.parentElement) {
        opacity *= Number(getComputedStyle(node).opacity);
      }
      return opacity;
    })).toBe(1);
    // The windows lean out of the page over the wallpaper, and still have to
    // get the clicks that land on them.
    await swap.click();
    await expect(swap).toHaveAttribute("aria-pressed", "true");
    await desktop.getByRole("button", { name: "Workspace 2" }).click();
    await expect(swap).toBeHidden();
    await expect(desktop.getByText("Only the wallpaper on this one.")).toBeVisible();
  });

  test("diagram keyboard scrolling preserves the lesson, while main navigation still works", async ({ page }) => {
    await page.goto("/learn/ntm-core");
    // The hotkey handler is deliberately inactive until stored progress loads.
    await expect(page.locator('a[aria-label="Next lesson"]')).toHaveAttribute("href", "/learn/ntm-palette");
    await settle(page);
    const scroller = page.getByRole("region", { name: "NTM cockpit diagram (scrolls sideways on small screens)" });
    await expect(scroller).toBeVisible();
    // Force a narrow, realistic nested container even in the desktop project.
    await scroller.evaluate((element) => {
      element.style.maxWidth = "300px";
      element.scrollLeft = 0;
    });
    const originalURL = page.url();
    await scroller.focus();
    await scroller.press("ArrowRight");
    // Router navigation is asynchronous; an immediate URL check can pass before
    // the wrong shortcut navigates. Only a bounded navigation timeout is expected.
    await expect(page.waitForURL((url) => url.href !== originalURL, { timeout: 1000 }))
      .rejects.toBeInstanceOf(errors.TimeoutError);
    await expect.poll(() => scroller.evaluate((element) => element.scrollLeft)).toBeGreaterThan(0);
    await page.locator("main").focus();
    await page.keyboard.press("ArrowRight");
    await expect(page).toHaveURL(/\/learn\/ntm-palette$/);
  });

  test("core diagram stage buttons and arrow keys drive only their own controls", async ({ page }) => {
    await page.goto("/core-flywheel");
    await settle(page);
    // The ring scales to its column, so there is no sideways scroller to pan
    // any more. The SVG is hidden on phones but stays in the DOM, so this
    // finds the exhibit (the diagram grid's parent) at every width.
    const ring = page.locator('svg[aria-label="Core loop diagram with six stages arranged in a circle"]');
    const exhibit = ring.locator("xpath=ancestor::div[contains(@class, 'grid')][1]/..");
    await expect(exhibit.getByRole("heading", { name: "Plan", exact: true })).toBeVisible();
    if (await ring.isVisible()) {
      // Where the ring shows (md and up), it fits its grid column.
      expect(await ring.evaluate((svg) => {
        const column = svg.closest("div.grid > div");
        return column ? svg.getBoundingClientRect().width - column.getBoundingClientRect().width : Infinity;
      })).toBeLessThanOrEqual(1);
    }
    // Space must activate the real stage button, not the window's auto-tour.
    const stageButton = page.getByRole("button", { name: "Go to stage: Encode" });
    await stageButton.focus();
    await stageButton.press("Space");
    await expect(exhibit.getByRole("heading", { name: "Encode", exact: true })).toBeVisible();
    await page.locator("main").evaluate((element) => element.focus({ preventScroll: true }));
    await page.keyboard.press("ArrowLeft");
    await expect(exhibit.getByRole("heading", { name: "Plan", exact: true })).toBeVisible();
    await page.evaluate(() => window.scrollTo(0, 0));
    await page.keyboard.press("ArrowRight");
    await page.waitForTimeout(500);
    await expect(exhibit.getByRole("heading", { name: "Plan", exact: true })).toBeVisible();
  });
});

/** Presses `key` with nothing focused and reports whether a window keydown
 *  handler claimed it (called preventDefault, or stopped the event). */
async function windowClaimsKey(page: Page, key: string): Promise<boolean> {
  await page.evaluate(() => {
    (document.activeElement as HTMLElement | null)?.blur();
    delete document.body.dataset.keyClaimed;
    // Added after the exhibits' listeners, so it runs after them and sees
    // whether any of them called preventDefault. If one stopped the event,
    // this never runs and the unset flag counts as claimed.
    window.addEventListener("keydown", (event) => {
      document.body.dataset.keyClaimed = String(event.defaultPrevented);
    }, { once: true });
  });
  await page.keyboard.press(key);
  return (await page.locator("body").getAttribute("data-key-claimed")) !== "false";
}

test.describe("Guide exhibit auto-play toggles", () => {
  test.use({ contextOptions: { reducedMotion: "no-preference" } });

  test("keep a fixed name, report state, leave page keys alone, and drop out with reduced motion", async ({ page }) => {
    await page.goto("/complete-guide");
    // The visible On/Paused suffix is aria-hidden, so the name never changes.
    const flywheelTour = page.getByRole("button", { name: "Auto-Tour", exact: true });
    await expect(flywheelTour).toHaveAttribute("aria-pressed", "true");

    await page.goto("/core-flywheel");
    // Core loop, artifact ladder, operating rhythm.
    const toggles = page.getByRole("button", { name: /^Auto-(Tour|Play)$/ });
    await expect(toggles).toHaveCount(3);
    const ladder = toggles.nth(1);
    await ladder.scrollIntoViewIfNeeded();
    await expect(ladder).toHaveAttribute("aria-pressed", "false");
    await ladder.click();
    await expect(ladder).toHaveAttribute("aria-pressed", "true");
    await expect(ladder).toHaveAccessibleName("Auto-Play");

    // Exhibits may take only Left/Right on the window. With an exhibit on
    // screen and nothing focused, Space, Up/Down and a bare letter belong to
    // the page. Each of these four exhibits has a window handler that acts
    // only while the exhibit is on screen, so each is checked in turn. Its
    // handler is registered once the exhibit first scrolls into view, so
    // ArrowRight must be claimed before the page keys count as left alone.
    const exhibits: Array<[string, Locator]> = [
      ["core loop", toggles.nth(0)],
      ["artifact ladder", ladder],
      ["operating rhythm", toggles.nth(2)],
      ["human/agent timeline", page.getByRole("heading", { name: "Who Does What in the Core Loop" })],
    ];
    const claimed: string[] = [];
    for (const [name, target] of exhibits) {
      await expect.poll(async () => {
        await target.scrollIntoViewIfNeeded();
        return windowClaimsKey(page, "ArrowRight");
      }, { message: `${name} handles ArrowRight while on screen` }).toBe(true);
      for (const key of ["Space", "ArrowDown", "ArrowUp", "r"]) {
        // Space and Down scroll the page, so bring the exhibit back first.
        await target.scrollIntoViewIfNeeded();
        if (await windowClaimsKey(page, key)) claimed.push(`${name}: ${key}`);
      }
    }
    expect(claimed).toEqual([]);
    // Stepping by hand paused the ladder's auto-play, and no page key
    // switched it back on.
    await expect(ladder).toHaveAttribute("aria-pressed", "false");
    // Auto-play never runs with Reduce Motion, so its toggles are not offered.
    await page.emulateMedia({ reducedMotion: "reduce" });
    await expect(toggles).toHaveCount(0);
  });
});

test.describe("Guide covers and exhibits under the hand", () => {
  for (const route of ["/core-flywheel", "/complete-guide"]) {
    test(`${route} cover lets the pointer through to its scene`, async ({ page }) => {
      await page.goto(route);
      // The text lies in a layer over the scene. Without WebGL the scene's
      // element is still there, so this needs no graphics card. It comes once
      // the page has nothing else to do, which on a busy computer takes a while.
      await expect(page.locator("main .touch-pan-y").first()).toBeAttached({ timeout: 30_000 });
      const reachesScene = await page.locator('main svg[viewBox="-100 -100 200 200"]').first().evaluate((still) => {
        const box = still.getBoundingClientRect();
        const hit = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2);
        return hit?.closest(".touch-pan-y") != null;
      });
      expect(reachesScene).toBe(true);
    });
  }

  test("a button that has nothing left to do keeps the focus", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await page.goto("/core-flywheel");
    const start = page.getByRole("button", { name: "Start simulation", exact: true });
    await start.scrollIntoViewIfNeeded();
    await start.focus();
    await page.keyboard.press("Enter");
    await expect(start).toBeDisabled();
    await expect(start).toBeFocused();
  });
});

test.describe("Complete guide crash recovery", () => {
  test.use({ contextOptions: { reducedMotion: "no-preference" } });

  async function readProgress(page: Page): Promise<number> {
    const value = await page.getByRole("progressbar", { name: "ScarletCave progress" }).getAttribute("aria-valuenow");
    if (value === null || !/^\d+$/.test(value)) throw new Error("Missing numeric simulation progress");
    return Number(value);
  }

  test("pause, manual advance and resume control real simulation progress", async ({ page }) => {
    await page.goto("/complete-guide");
    const simulation = page.getByRole("region", { name: "Fungible Agent Crash Recovery", exact: true });
    await simulation.scrollIntoViewIfNeeded();
    await expect.poll(() => readProgress(page)).toBeGreaterThan(10);
    await simulation.getByRole("button", { name: "Pause simulation", exact: true }).click();
    const paused = await readProgress(page);
    await page.waitForTimeout(600);
    expect(await readProgress(page)).toBe(paused);
    await simulation.getByRole("button", { name: "Advance simulation by one second" }).click();
    await expect.poll(() => readProgress(page)).toBeGreaterThan(paused);
    const advanced = await readProgress(page);
    await simulation.getByRole("button", { name: "Resume simulation", exact: true }).click();
    await expect.poll(() => readProgress(page)).toBeGreaterThan(advanced);
  });

  test("reduced motion allows manual recovery and completion without autoplay", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await page.goto("/complete-guide");
    const simulation = page.getByRole("region", { name: "Fungible Agent Crash Recovery", exact: true });
    await simulation.scrollIntoViewIfNeeded();
    const progress = simulation.getByRole("progressbar", { name: "ScarletCave progress" });
    await expect(progress).toHaveAttribute("aria-valuenow", "10");
    await page.waitForTimeout(600);
    await expect(progress).toHaveAttribute("aria-valuenow", "10");
    const agent = simulation.getByRole("button", { name: "Kill agent ScarletCave", exact: true });
    await agent.click();
    if (await agent.getByText("Tap again to kill", { exact: true }).isVisible()) await agent.click();
    await expect(simulation.getByRole("button", { name: "Agent ScarletCave is crashed" })).toBeDisabled();
    const advance = simulation.getByRole("button", { name: "Advance simulation by one second" });
    // The real simulation advances at least one percent per tick. Sixty
    // manual seconds cover all eight beads without mocking its randomness.
    for (let step = 0; step < 60 && await advance.isEnabled(); step++) await advance.click();
    await expect(simulation.getByText(/^Recovered:/)).toHaveText(/Recovered:\s*[1-9]/);
    await expect(simulation.getByText(/^Completed:/)).toHaveText("Completed: 8");
    await expect(advance).toBeDisabled();
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await expect(simulation.getByRole("button", { name: "Pause simulation", exact: true })).toBeDisabled();
    await expect(simulation.locator(".animate-pulse")).toHaveCount(0);
    await page.emulateMedia({ reducedMotion: "reduce" });
    await simulation.getByRole("button", { name: "Reset Swarm" }).click();
    await expect(progress).toHaveAttribute("aria-valuenow", "10");
    await page.waitForTimeout(600);
    await expect(progress).toHaveAttribute("aria-valuenow", "10");
    await expect(advance).toBeEnabled();
    // With every worker crashed, preserve one bookkeeping step before idle.
    const workers = simulation.getByRole("button", { name: /^Kill agent / });
    while (await workers.count() > 0) {
      const worker = workers.first();
      await worker.click();
      if (await worker.getByText("Tap again to kill", { exact: true }).isVisible()) await worker.click();
    }
    await advance.click();
    await expect(simulation.getByText(/^Orphaned:/)).toHaveText("Orphaned: 6");
    await expect(advance).toBeDisabled();
  });

  test("scrolling away stops progress and returning resumes it", async ({ page }) => {
    await page.goto("/complete-guide");
    const simulation = page.getByRole("region", { name: "Fungible Agent Crash Recovery", exact: true });
    await simulation.scrollIntoViewIfNeeded();
    await expect.poll(() => readProgress(page)).toBeGreaterThan(10);
    await page.evaluate(() => window.scrollTo({ top: 0, behavior: "instant" }));
    await expect.poll(async () => {
      const bounds = await simulation.boundingBox();
      return bounds !== null && bounds.y > (page.viewportSize()?.height ?? 0);
    }).toBe(true);
    await page.waitForTimeout(300);
    const offscreen = await readProgress(page);
    await page.waitForTimeout(600);
    expect(await readProgress(page)).toBe(offscreen);
    await simulation.scrollIntoViewIfNeeded();
    await expect.poll(() => readProgress(page)).toBeGreaterThan(offscreen);
  });
});

test.describe("Complete guide prompt panels", () => {
  test.use({ contextOptions: { reducedMotion: "reduce" } });

  for (const width of [1280, 375, 320]) {
    test(`prompt headers keep full titles and usable Copy targets at ${width}px`, async ({ page }) => {
      await page.setViewportSize({ width, height: 900 });
      await page.goto("/complete-guide");
      const copies = page.getByRole("button", { name: /^Copy prompt:/ });
      await expect(copies).toHaveCount(COMPLETE_GUIDE_PROMPT_COUNT);
      await expect(copies.first()).toBeVisible();
      expect(await copies.evaluateAll((buttons) => buttons.flatMap((button) => {
        const toolbar = button.parentElement;
        const title = toolbar?.querySelector("span");
        if (!toolbar || !title) return ["Missing prompt header"];
        const control = button.getBoundingClientRect();
        const label = title.getBoundingClientRect();
        const header = toolbar.getBoundingClientRect();
        const fits = toolbar.scrollWidth <= toolbar.clientWidth + 1
          && title.scrollWidth <= title.clientWidth + 1
          && label.right <= control.left
          && control.right <= header.right
          && control.width >= 44 && control.height >= 44;
        return fits ? [] : [button.getAttribute("aria-label")];
      }))).toEqual([]);
      const copy = page.getByRole("button", { name: "Copy prompt: Operator 8: Feedback-to-Infrastructure Closure", exact: true });
      await copy.focus();
      await expect(copy).toBeFocused();
      await expect(copy).toBeInViewport();
      // No sideways overflow. Compare with clientWidth, not the viewport width:
      // desktop WebKit draws the site's styled 8px page scrollbar in the layout.
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(
        await page.evaluate(() => document.documentElement.clientWidth),
      );
    });
  }
});

test.describe("Complete guide reduced motion", () => {
  test.use({ contextOptions: { reducedMotion: "reduce" } });

  for (const preference of ["reduce", "no-preference"] as const) {
    test(`section navigation supports keyboard activation and browser history (${preference})`, async ({ page }) => {
      await page.emulateMedia({ reducedMotion: preference });
      await page.goto("/complete-guide");
      const originalURL = page.url();
      const rail = page.getByRole("navigation", { name: "On this page", exact: true });
      await page.locator("#workflow").evaluate((section) => section.scrollIntoView({ block: "start", behavior: "instant" }));
      await expect(rail.locator('a[aria-current="location"]')).toHaveCount(1);
      const planning = rail.locator('a[href="#planning"]');
      await planning.focus();
      await planning.press("Enter");
      await expect(page).toHaveURL(`${originalURL}#planning`);
      // The navigation is a sticky sidebar on wide screens and a sticky bar
      // above the article on narrow ones: either way the target heading must
      // land fully in view without sitting under it.
      await expect.poll(async () => {
        const heading = await page.locator("#planning h2").boundingBox();
        const navigation = await rail.boundingBox();
        const viewport = page.viewportSize();
        if (heading === null || navigation === null || viewport === null) return false;
        const overlaps = heading.x < navigation.x + navigation.width
          && navigation.x < heading.x + heading.width
          && heading.y < navigation.y + navigation.height
          && navigation.y < heading.y + heading.height;
        return !overlaps && heading.y >= 0 && heading.y + heading.height <= viewport.height;
      }).toBe(true);
      await page.goBack();
      await expect(page).toHaveURL(originalURL);
      await page.goForward();
      await expect(page).toHaveURL(`${originalURL}#planning`);
    });
  }

  test("on a phone, tabbing through the contents strip keeps the focused link in view", async ({ page, browserName }) => {
    // Without reduced motion: Safari dropped the smooth scroll, not the instant one.
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto("/complete-guide");
    const strip = page.getByRole("navigation", { name: "On this page", exact: true }).getByRole("list").first();
    await strip.getByRole("link").first().focus();
    for (let step = 0; step < 5; step++) {
      await page.keyboard.press(browserName === "webkit" ? "Alt+Tab" : "Tab");
      await expect.poll(() => strip.evaluate((list) => {
        const link = document.activeElement!.getBoundingClientRect();
        const box = list.getBoundingClientRect();
        return list.contains(document.activeElement) && link.left >= box.left && link.right <= box.right;
      }), `link ${step + 2}`).toBe(true);
    }
  });

  test("section navigation preserves modified clicks in a new tab", async ({ page, context }) => {
    await page.goto("/complete-guide");
    const originalURL = page.url();
    const rail = page.getByRole("navigation", { name: "On this page", exact: true });
    await page.locator("#workflow").evaluate((section) => section.scrollIntoView({ block: "start", behavior: "instant" }));
    await expect(rail.locator('a[aria-current="location"]')).toHaveCount(1);
    const [other] = await Promise.all([
      context.waitForEvent("page", { timeout: 5000 }),
      rail.locator('a[href="#planning"]').click({ modifiers: ["ControlOrMeta"] }),
    ]);
    try {
      await expect(other).toHaveURL(`${originalURL}#planning`);
      expect(page.url()).toBe(originalURL);
    } finally {
      await other.close();
    }
  });

  test("plan exhibits reveal instructional text before scrolling", async ({ page }) => {
    await page.goto("/complete-guide");
    for (const label of ["Hybrid plan quality", "Human plan"]) {
      const exhibit = page.getByText(label, { exact: true }).first()
        .locator("xpath=ancestor::*[contains(@class, 'group/viz')][1]");
      expect(await exhibit.getByRole("button").count()).toBeGreaterThan(0);
      await expect.poll(() => exhibit.evaluate((root) => {
        const hidden: string[] = [];
        for (const element of root.querySelectorAll("*")) {
          if (element.closest('[aria-hidden="true"], .sr-only')) continue;
          const text = Array.from(element.childNodes)
            .filter((node) => node.nodeType === Node.TEXT_NODE)
            .map((node) => node.textContent ?? "").join(" ").trim();
          if (!text || !element.getBoundingClientRect().width) continue;
          for (let ancestor: Element | null = element; ancestor; ancestor = ancestor.parentElement) {
            if (Number(getComputedStyle(ancestor).opacity) === 0) {
              hidden.push(text);
              break;
            }
          }
        }
        return hidden;
      })).toEqual([]);
      expect(await exhibit.getByRole("button").evaluateAll((buttons) => buttons
        .filter((button) => button.scrollWidth > button.clientWidth + 1)
        .map((button) => button.textContent?.trim()))).toEqual([]);
    }
    expect(await page.evaluate(() => window.scrollY)).toBe(0);
  });

  test("all guide sections are fully visible without scrolling", async ({ page }) => {
    const runtimeErrors: string[] = [];
    page.on("pageerror", (error) => runtimeErrors.push(error.message));
    await page.goto("/complete-guide");
    const sections = page.locator("main section[id]");
    await expect(sections).toHaveCount(11);
    await expect.poll(() => sections.evaluateAll((elements) => elements.map((element) => {
      let opacity = 1;
      for (let node: Element | null = element; node; node = node.parentElement) {
        opacity *= Number(getComputedStyle(node).opacity);
      }
      return opacity;
    }))).toEqual(Array.from({ length: 11 }, () => 1));
    expect(await page.evaluate(() => window.scrollY)).toBe(0);
    expect(runtimeErrors).toEqual([]);
  });
});
