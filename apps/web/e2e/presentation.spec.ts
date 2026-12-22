import { expect, test } from "@playwright/test";
import sharp from "sharp";
import { PRESENTATION_SHEET_COUNT } from "../lib/social-image-routes";

/**
 * /presentation is a static document (public/presentation/), served through a
 * rewrite in next.config.ts and kept outside the app's layout. These checks
 * cover what a lost rewrite, a wrong asset path or a missing share-card route
 * would break. They run locally and against production.
 */

const two = (value: number) => String(value).padStart(2, "0");
const sheetLabel = (sheet: number) => `Sheet ${two(sheet)} of ${two(PRESENTATION_SHEET_COUNT)}`;

test.describe("Presentation deck", () => {
  test("serves the deck with its own assets and moves between sheets", async ({ page }) => {
    const problems: string[] = [];
    page.on("pageerror", (error) => problems.push(`page error: ${error.message}`));
    page.on("console", (message) => {
      if (message.type() === "error") problems.push(`console: ${message.text()}`);
    });
    page.on("response", (response) => {
      const { pathname } = new URL(response.url());
      if (response.status() >= 400 && pathname.startsWith("/presentation")) {
        problems.push(`${response.status()} ${pathname}`);
      }
    });

    const response = await page.goto("/presentation");
    expect(response?.status()).toBe(200);
    await expect(page).toHaveTitle(/^The Agent Flywheel/);
    await expect(page.locator("section.slide")).toHaveCount(PRESENTATION_SHEET_COUNT);
    await expect(page.locator("#tb-sheet")).toHaveText(sheetLabel(1));
    // deck.css arrived: without it the sheets would stack down the page.
    await expect(page.locator("#deck")).toHaveCSS("scroll-snap-type", "x mandatory");

    await page.keyboard.press("ArrowRight");
    await expect(page.locator("#tb-sheet")).toHaveText(sheetLabel(2));
    await expect(page).toHaveURL(/\/presentation#scale$/);
    expect(problems).toEqual([]);
  });

  test("a link to one sheet opens that sheet", async ({ page }) => {
    await page.goto("/presentation#walls");
    await expect(page.locator("#tb-sheet")).toHaveText(sheetLabel(5));
  });

  test("the share cards named in its head are full-size images", async ({ page, request }) => {
    await page.goto("/presentation");
    await expect(page.locator('link[rel="canonical"]')).toHaveAttribute(
      "href",
      "https://agent-flywheel.com/presentation",
    );
    for (const [selector, height] of [
      ['meta[property="og:image"]', 630],
      ['meta[name="twitter:image"]', 600],
    ] as const) {
      // The tags name the production origin; fetch the same path from the server under test.
      const url = new URL((await page.locator(selector).getAttribute("content")) ?? "");
      expect(url.origin).toBe("https://agent-flywheel.com");
      const image = await request.get(`${url.pathname}${url.search}`);
      expect(image.status()).toBe(200);
      expect(image.headers()["content-type"]).toContain("image/jpeg");
      const bytes = await image.body();
      expect(await sharp(bytes).metadata()).toMatchObject({ format: "jpeg", width: 1200, height });
      // A blank canvas compresses to a few KB; the drawn card is far larger.
      expect(bytes.length).toBeGreaterThan(40_000);
    }
  });
});
