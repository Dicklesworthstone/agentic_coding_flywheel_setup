import { expect, type Locator, type Page, test } from "@playwright/test";

/**
 * The underlined terms on the home page. On a phone, tapping one opens its
 * explanation in a BottomSheet; on a computer, pointing at it opens a tooltip.
 */

const PHONE = { width: 375, height: 812 };

async function openHome(page: Page) {
  await page.goto("/");
  // Before this the page doesn't answer to taps yet.
  await page.locator("html[data-started]").waitFor({ state: "attached" });
}

/** An open sheet that isn't moving stands on the bottom edge of the screen. */
async function expectAtRest(dialog: Locator) {
  await expect
    .poll(async () => {
      const box = await dialog.boundingBox();
      return box && Math.round(box.y + box.height);
    })
    .toBe(PHONE.height);
}

async function openSheet(page: Page) {
  await page.setViewportSize(PHONE);
  await openHome(page);

  const term = page.getByTestId("jargon-term").first();
  const dialog = page.getByRole("dialog");
  await term.click();
  await expect(dialog).toBeVisible();
  await expectAtRest(dialog);
  const box = await dialog.boundingBox();
  if (!box) throw new Error("The open sheet has no size");
  return { term, dialog, box };
}

test.describe("BottomSheet Component", () => {
  test("bottom sheet opens with correct ARIA attributes", async ({ page }) => {
    const { term, dialog } = await openSheet(page);

    await expect(dialog).toHaveAttribute("aria-modal", "true");
    await expect(dialog).toHaveAttribute("aria-label", /\S/);
    await expect(term).toHaveAttribute("aria-expanded", "true");
  });

  test("escape key closes bottom sheet", async ({ page }) => {
    const { dialog } = await openSheet(page);

    await page.keyboard.press("Escape");
    await expect(dialog).not.toBeVisible();
  });

  test("backdrop click closes bottom sheet", async ({ page }) => {
    const { dialog, box } = await openSheet(page);

    // Halfway between the top of the screen and the sheet.
    await page.mouse.click(PHONE.width / 2, box.y / 2);
    await expect(dialog).not.toBeVisible();
  });

  test("close button meets 44px touch target", async ({ page }) => {
    const { dialog } = await openSheet(page);

    const closeButton = dialog.getByRole("button", { name: "Close" });
    const button = await closeButton.boundingBox();
    expect(button?.width).toBeGreaterThanOrEqual(44);
    expect(button?.height).toBeGreaterThanOrEqual(44);

    await closeButton.click();
    await expect(dialog).not.toBeVisible();
  });

  test("swipe down gesture closes bottom sheet", async ({ page }) => {
    const { dialog, box } = await openSheet(page);

    const x = box.x + box.width / 2;
    const startY = box.y + 30;
    await page.mouse.move(x, startY);
    await page.mouse.down();
    for (let moved = 30; moved <= 300; moved += 30) {
      await page.mouse.move(x, startY + moved);
      await page.waitForTimeout(10);
    }
    // The sheet follows the finger, to within the last of its opening bounce.
    expect((await dialog.boundingBox())?.y).toBeCloseTo(box.y + 300, -1);
    await page.mouse.up();
    await expect(dialog).not.toBeVisible();
  });

  test("a short swipe lets the sheet go back up", async ({ page }) => {
    const { dialog, box } = await openSheet(page);

    const x = box.x + box.width / 2;
    await page.mouse.move(x, box.y + 30);
    await page.mouse.down();
    await page.mouse.move(x, box.y + 70);
    await page.waitForTimeout(150);
    expect((await dialog.boundingBox())?.y).toBeCloseTo(box.y + 40, -1);
    await page.mouse.up();
    await expectAtRest(dialog);
  });

  test("body scroll is locked when bottom sheet is open", async ({ page }) => {
    const { dialog } = await openSheet(page);
    const overflow = () => page.evaluate(() => document.body.style.overflow);

    expect(await overflow()).toBe("hidden");
    await page.keyboard.press("Escape");
    await expect(dialog).not.toBeVisible();
    expect(await overflow()).not.toBe("hidden");
  });
});

test.describe("BottomSheet Reduced Motion", () => {
  test("respects prefers-reduced-motion", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    const { dialog } = await openSheet(page);

    // It fades in where it belongs; sliding would leave a transform.
    expect(await dialog.evaluate((sheet) => getComputedStyle(sheet).transform)).toBe("none");

    await page.keyboard.press("Escape");
    await expect(dialog).not.toBeVisible();
  });
});

test.describe("Tooltip on a computer", () => {
  test.beforeEach(async ({ page }, testInfo) => {
    test.skip(/Mobile/i.test(testInfo.project.name), "Phones show the bottom sheet");
    await page.setViewportSize({ width: 1280, height: 800 });
    await openHome(page);
  });

  test("every explanation is completely on screen", async ({ page }) => {
    const definition = page.getByTestId("jargon-definition");
    const terms = await page.getByTestId("jargon-term").all();
    expect(terms.length).toBeGreaterThan(0);

    for (const term of terms) {
      await term.hover();
      await expect(definition).toBeInViewport({ ratio: 1 });

      // Beside the term, not over it.
      const word = await term.boundingBox();
      const box = await definition.boundingBox();
      if (!word || !box) throw new Error("The term or its explanation has no size");
      expect(box.y + box.height <= word.y || box.y >= word.y + word.height).toBe(true);

      await page.mouse.move(0, 0);
      await expect(definition).toHaveCount(0);
    }
  });

  test("escape closes the explanation", async ({ page }) => {
    const definition = page.getByTestId("jargon-definition");
    await page.getByTestId("jargon-term").first().hover();
    await expect(definition).toBeVisible();

    await page.keyboard.press("Escape");
    await expect(definition).toHaveCount(0);
  });
});
