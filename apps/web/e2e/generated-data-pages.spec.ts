import { expect, type Page, test } from "@playwright/test";
import { flywheelTools, workflowScenarios } from "../lib/flywheel";
import { tldrFlywheelTools, tldrJobs } from "../lib/tldr-content";

/**
 * E2E tests for pages that depend on manifest-generated data.
 *
 * These pages consume data from apps/web/lib/generated/* which is
 * derived from acfs.manifest.yaml via the manifest generator.
 *
 * Related bead: bd-31ps.1.4
 */

type ErrorCollector = {
  jsErrors: string[];
  failedRequests: Array<{ url: string; status: number }>;
};

/** Helper to set up error/request monitoring on a page */
function setupErrorMonitoring(page: Page): ErrorCollector {
  const collector: ErrorCollector = { jsErrors: [], failedRequests: [] };

  page.on("console", (msg) => {
    if (msg.type() === "error") {
      // Ignore expected console errors (favicon, analytics, etc.)
      const text = msg.text();
      const ignoredPatterns = [
        "favicon",
        "404",
        "Failed to load resource",
        "net::ERR_",
        "analytics",
        "gtag",
      ];
      const shouldIgnore = ignoredPatterns.some((pattern) =>
        text.toLowerCase().includes(pattern.toLowerCase()),
      );
      if (!shouldIgnore) {
        collector.jsErrors.push(`Console: ${text}`);
      }
    }
  });

  page.on("pageerror", (error) => {
    collector.jsErrors.push(`Page Error: ${error.message}`);
  });

  page.on("response", (response) => {
    // Track 4xx/5xx responses for critical JS/CSS assets only
    if (response.status() >= 400) {
      const url = response.url();
      // Only flag critical JS failures (not chunks that may be lazy-loaded)
      if (
        (url.includes(".js") && url.includes("/_next/static/chunks/pages/")) ||
        (url.includes(".js") && url.includes("/_next/static/chunks/app/"))
      ) {
        collector.failedRequests.push({ url, status: response.status() });
      }
    }
  });

  return collector;
}

async function waitForPageSettled(page: Page): Promise<void> {
  await page.waitForLoadState("domcontentloaded");
  // Allow some slack for pages with background requests
  await page.waitForLoadState("networkidle", { timeout: 5000 }).catch(() => {});
}

// A page that names another one here is left out of search results, and a link
// to it shared on Facebook or LinkedIn opens the other page's card.
test("every page in the sitemap has its own address and its own title", async ({ request }) => {
  const sitemap = await (await request.get("/sitemap.xml")).text();
  const queue = [...sitemap.matchAll(/<loc>(.*?)<\/loc>/g)].map(([, url]) => url);
  expect(queue.length).toBeGreaterThan(100);
  const pages: Array<{ url: string; canonical?: string; shared?: string; title?: string }> = [];
  await Promise.all(
    Array.from({ length: 6 }, async () => {
      for (let url = queue.pop(); url; url = queue.pop()) {
        const html = await (await request.get(new URL(url).pathname)).text();
        pages.push({
          url,
          canonical: html.match(/rel="canonical" href="([^"]*)"/)?.[1],
          shared: html.match(/property="og:url" content="([^"]*)"/)?.[1],
          title: html.match(/<title>([^<]*)<\/title>/)?.[1],
        });
      }
    }),
  );
  expect(pages.filter((page) => page.canonical !== page.url || page.shared !== page.url)).toEqual([]);
  const titles = pages.map((page) => page.title);
  expect(titles.filter((title, i) => !title || titles.indexOf(title) !== i)).toEqual([]);
});

test.describe("Flywheel Page (generated data)", () => {
  test("loads without JS errors or failed requests", async ({ page }) => {
    const { jsErrors, failedRequests } = setupErrorMonitoring(page);

    await page.goto("/flywheel");
    await waitForPageSettled(page);

    // Page has main heading
    await expect(page.locator("h1").first()).toBeVisible();

    // No errors
    expect(failedRequests).toEqual([]);
    expect(jsErrors).toEqual([]);
  });

  test("lists every generated tool, on the map and by name", async ({ page }) => {
    await page.goto("/flywheel");

    await expect(page.getByRole("heading", { level: 1 })).toContainText(`${flywheelTools.length} tools`);
    await expect(page.getByLabel("Choose a tool").locator("option")).toHaveCount(flywheelTools.length);

    const byName = page.getByRole("region", { name: `All ${flywheelTools.length}, by name.` });
    await expect(byName.getByRole("link")).toHaveCount(flywheelTools.length);
    for (const tool of flywheelTools) {
      await expect(byName.getByRole("link", { name: tool.name }).first()).toHaveAttribute("href", /^(\/learn\/tools\/|https:\/\/)/);
    }
  });

  test("the map shows what a tool plugs into, and its connections lead to the next tool", async ({ page }) => {
    await page.goto("/flywheel");

    const map = page.getByRole("region", { name: "What each tool plugs into" });
    const dcg = flywheelTools.find((tool) => tool.id === "dcg")!;
    await map.getByLabel("Choose a tool").selectOption("dcg");
    await expect(map.getByRole("heading", { level: 2 })).toContainText(dcg.name);
    const connections = map.getByRole("list").getByRole("button");
    await expect(connections).toHaveCount(dcg.connectsTo.length);
    await expect(connections.first()).toContainText(dcg.connectionDescriptions[dcg.connectsTo[0]]);

    // Following one replaces the button that was pressed, so focus goes to the new name.
    const next = flywheelTools.find((tool) => tool.id === dcg.connectsTo[0])!;
    await connections.first().click();
    const name = map.getByRole("heading", { level: 2 });
    await expect(name).toContainText(next.name);
    await expect(name).toBeFocused();
    await expect(name).toBeInViewport();
    await expect(map.getByRole("status").first()).toHaveText(`${next.shortName}, ${next.name}`);

    // The arrows go round the wheel and come back.
    await map.getByRole("button", { name: "Next tool" }).click();
    await expect(name).not.toContainText(next.name);
    await map.getByRole("button", { name: "Previous tool" }).click();
    await expect(name).toContainText(next.name);
  });

  test("a workflow opens where it was pressed", async ({ page }) => {
    await page.goto("/flywheel");

    const first = page.getByRole("button", { name: workflowScenarios[0].title });
    const last = page.getByRole("button", { name: workflowScenarios[workflowScenarios.length - 1].title });
    await expect(first).toHaveAttribute("aria-expanded", "true");
    await last.scrollIntoViewIfNeeded();
    const before = (await last.boundingBox())!.y;
    await last.click();
    await expect(last).toHaveAttribute("aria-expanded", "true");
    await expect(first).toHaveAttribute("aria-expanded", "false");
    await expect(page.getByText(workflowScenarios[workflowScenarios.length - 1].outcome)).toBeVisible();
    expect(Math.abs((await last.boundingBox())!.y - before)).toBeLessThan(4);
  });
});

test.describe("TL;DR Page (generated data)", () => {
  test("loads without JS errors or failed requests", async ({ page }) => {
    const { jsErrors, failedRequests } = setupErrorMonitoring(page);

    await page.goto("/tldr");
    await waitForPageSettled(page);

    // Page has main heading
    await expect(page.locator("h1").first()).toBeVisible();

    // No errors
    expect(failedRequests).toEqual([]);
    expect(jsErrors).toEqual([]);
  });

  test("lists every tool once, with its sentence showing", async ({ page }) => {
    await page.goto("/tldr");
    await waitForPageSettled(page);

    await expect(page.locator("details")).toHaveCount(tldrFlywheelTools.length);
    for (const { tools } of tldrJobs) {
      const { id, sentence } = tools[0];
      await expect(page.locator(`details#${id}`)).toContainText(sentence.replaceAll("`", ""));
      await expect(page.locator(`details#${id} summary p`).first()).toBeVisible();
    }
  });

  test("search looks inside closed entries and shows the line that matched", async ({ page }) => {
    await page.goto("/tldr");
    await waitForPageSettled(page);

    const search = page.getByRole("textbox", { name: "Search the tools" });
    await search.fill("tantivy");
    const entries = page.locator("details:not([hidden])");
    await expect(entries).not.toHaveCount(tldrFlywheelTools.length);
    for (const summary of await entries.locator("summary").all()) await expect(summary).toContainText(/tantivy/i);
    await expect(page.getByText(new RegExp(`of ${tldrFlywheelTools.length} tools`))).toBeVisible();

    await search.press("Escape");
    await expect(entries).toHaveCount(tldrFlywheelTools.length);
  });

  test("a link to a tool opens it, and so does a tool it works with", async ({ page }) => {
    await page.goto("/tldr#slb");
    const slb = page.locator("details#slb");
    await expect(slb).toHaveAttribute("open", "");
    await expect(slb).toBeInViewport();

    const partner = slb.getByRole("listitem").getByRole("link").first();
    const href = await partner.getAttribute("href");
    await partner.click();
    await expect(page).toHaveURL(new RegExp(`${href}$`));
    await expect(page.locator(`details${href}`)).toHaveAttribute("open", "");
    await expect(page.locator(`details${href}`)).toBeInViewport();
  });
});

test.describe("Learn Commands Page (generated data)", () => {
  test("loads without JS errors or failed requests", async ({ page }) => {
    const { jsErrors, failedRequests } = setupErrorMonitoring(page);

    await page.goto("/learn/commands");
    await waitForPageSettled(page);

    await expect(page.locator("h1").first()).toBeVisible();

    expect(failedRequests).toEqual([]);
    expect(jsErrors).toEqual([]);
  });

  test("renders command entries from generated data", async ({ page }) => {
    await page.goto("/learn/commands");
    await waitForPageSettled(page);

    // Commands page should have substantial content
    const textContent = await page.textContent("body");
    expect(textContent?.length).toBeGreaterThan(500);

    // Page should have multiple elements
    const elements = page.locator("div, section, article, table, tr");
    const count = await elements.count();
    expect(count).toBeGreaterThan(5);
  });

  test("includes manifest-generated utility commands", async ({ page }) => {
    await page.goto("/learn/commands");
    await waitForPageSettled(page);

    await expect(page.getByText("giil", { exact: true })).toBeVisible();
    await expect(page.getByText("Get Image from Internet Link", { exact: true })).toBeVisible();
  });

  test("finds PCR by acronym after generated command-name changes", async ({ page }) => {
    await page.goto("/learn/commands");
    await waitForPageSettled(page);

    await page.getByLabel("Search commands").fill("pcr");

    await expect(page.getByText("claude-post-compact-reminder", { exact: true })).toBeVisible();
    await expect(page.getByText("Post-Compact Reminder", { exact: true })).toBeVisible();
  });

  test("prefers canonical generated examples for matching manual commands", async ({ page }) => {
    await page.goto("/learn/commands");
    await waitForPageSettled(page);

    const search = page.getByLabel("Search commands");

    await search.fill("cass");
    await expect(page.getByText('cass search "auth error" --robot')).toBeVisible();
    await expect(page.getByText("cass --help")).toHaveCount(0);

    await search.fill("cm");
    await expect(page.getByText('cm context "task" --json')).toBeVisible();
    await expect(page.getByText("cm --help")).toHaveCount(0);

    await search.fill("ru");
    await expect(page.getByText("ru sync --parallel 4")).toBeVisible();
    await expect(page.getByText("ru sync -j4")).toHaveCount(0);
  });
});

test.describe("Learn Dashboard (generated data)", () => {
  test("loads without JS errors or failed requests", async ({ page }) => {
    const { jsErrors, failedRequests } = setupErrorMonitoring(page);

    await page.goto("/learn");
    await waitForPageSettled(page);

    await expect(page.locator("h1").first()).toBeVisible();

    expect(failedRequests).toEqual([]);
    expect(jsErrors).toEqual([]);
  });

  test("shows lesson navigation from generated index", async ({ page }) => {
    await page.goto("/learn");
    await waitForPageSettled(page);

    // Learn dashboard should show navigation links
    const links = page.locator("a[href]");
    const count = await links.count();
    expect(count).toBeGreaterThan(0);

    // Page should have substantial navigation content
    const navElements = page.locator("nav, [role='navigation'], [class*='nav'], ul li a");
    const navCount = await navElements.count();
    expect(navCount + count).toBeGreaterThan(3);
  });
});

test.describe("Tools catalog (folded into /tldr)", () => {
  test("/tools permanently redirects to /tldr", async ({ page }) => {
    const response = await page.goto("/tools");
    await waitForPageSettled(page);

    expect(response?.request().redirectedFrom()?.url()).toContain("/tools");
    expect(new URL(page.url()).pathname).toBe("/tldr");
  });

  test("/tldr exposes the catalog features: search plus CLI names", async ({ page }) => {
    const { jsErrors, failedRequests } = setupErrorMonitoring(page);

    await page.goto("/tldr");
    await waitForPageSettled(page);

    const searchInput = page.locator("input[type='text'], input[placeholder*='earch']");
    await expect(searchInput.first()).toBeVisible();

    // CLI names from the manifest render as chips on the cards
    await expect(page.locator("code", { hasText: /^bv$/ }).first()).toBeVisible();

    expect(failedRequests).toEqual([]);
    expect(jsErrors).toEqual([]);
  });
});

test.describe("Tool Detail Pages (generated data)", () => {
  // Sample tool pages - these use hand-maintained tool-data.tsx
  // which is merged with manifest data via manifest-adapter
  const toolSlugs = ["agent-mail", "beads", "cass", "dcg", "ru", "srps"];

  for (const slug of toolSlugs) {
    test(`/learn/tools/${slug} loads without JS errors`, async ({ page }) => {
      const { jsErrors, failedRequests } = setupErrorMonitoring(page);

      await page.goto(`/learn/tools/${slug}`);
      await waitForPageSettled(page);

      // Page should have content
      const heading = page.locator("h1").first();
      await expect(heading).toBeVisible();

      // Filter out non-critical console errors (404 for missing optional resources)
      const criticalErrors = jsErrors.filter(
        (err) =>
          !err.includes("favicon") &&
          !err.includes("404") &&
          !err.includes("Failed to load resource"),
      );
      expect(failedRequests).toEqual([]);
      expect(criticalErrors).toEqual([]);
    });
  }

  test("/learn/tools/ntm uses the canonical repository link", async ({ page }) => {
    await page.goto("/learn/tools/ntm");
    await waitForPageSettled(page);

    const html = await page.content();
    expect(html).toContain("https://github.com/Dicklesworthstone/ntm");
  });

  test("/learn/tools/pcr shows a hook usage example, not a raw installer pipe", async ({
    page,
  }) => {
    await page.goto("/learn/tools/pcr");
    await waitForPageSettled(page);

    const bodyText = await page.textContent("body");
    expect(bodyText).toContain("claude-post-compact-reminder");
    expect(bodyText).not.toContain("install-post-compact-reminder.sh");
    expect(bodyText).not.toContain("curl -fsSL");
  });

  test("/learn/tools/pt prefers the canonical manifest example", async ({ page }) => {
    await page.goto("/learn/tools/pt");
    await waitForPageSettled(page);

    // 4c3748ca: pt 2.1.0 has no --top; the manifest example is `pt scan --format json`.
    const bodyText = await page.textContent("body");
    expect(bodyText).toContain("pt scan --format json");
    expect(bodyText).not.toContain("pt --robot --top 10");
    expect(bodyText).not.toContain("pt --help");
  });

  test("/learn/tools/rch and /learn/tools/casr prefer canonical manifest examples", async ({
    page,
  }) => {
    await page.goto("/learn/tools/rch");
    await waitForPageSettled(page);

    let bodyText = await page.textContent("body");
    expect(bodyText).toContain("rch status");
    expect(bodyText).not.toContain("rch exec -- cargo build --release");

    await page.goto("/learn/tools/casr");
    await waitForPageSettled(page);

    bodyText = await page.textContent("body");
    expect(bodyText).toContain("casr resume cod <session-id>");
    expect(bodyText).not.toContain("casr providers");
  });
});
